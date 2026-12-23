import CoreGraphics
import Foundation

// The room page without a DOM: Deskmates' room window (room.js) and its editor (editor.js) as one
// object the island drives. A room loaded from its saved JSON, everyone walking to the furniture that
// matches what they are doing, a picture of it all on demand, and building with the island's buttons.
//
// Same rules and the same drawing calls as the JavaScript (deskart-check room compares them call by
// call). What room.js puts in the DOM (name plates, bubbles, the info card) comes out as `tags()` for
// the island to draw itself.

/// One character in the room (what Deskmates' actor list gives the room window).
public struct RoomActor: Equatable {
    public var id: String
    public var kind: String          // user | ai | resident
    public var name: String
    public var state: String         // idle | think | work | wait | done | sleep | leaving
    public var station: String?
    public var skin: String
    public var accessory: String?
    public var hue: Int?
    public var say: String?          // what they are saying right now, if anything
    public var label: String
    public var icon: String
    public var helpers: Int
    public init(id: String, kind: String = "ai", name: String = "", state: String = "idle", station: String? = nil, skin: String = "office",
                accessory: String? = nil, hue: Int? = nil, say: String? = nil, label: String = "", icon: String = "", helpers: Int = 0) {
        self.id = id; self.kind = kind; self.name = name; self.state = state; self.station = station; self.skin = skin
        self.accessory = accessory; self.hue = hue; self.say = say; self.label = label; self.icon = icon; self.helpers = helpers
    }
}

/// Where a character is in the picture (canvas pixels), for the island's name plates and bubbles.
public struct RoomTag: Equatable {
    public var id: String
    public var name: String          // the user's gets a star in front where it is drawn (RoomStage nameTag, room.js)
    public var user: Bool
    public var x: Double             // centre, at the feet
    public var top: Double           // above the head (where the bubble sits)
    public var bottom: Double        // the feet (where the name plate hangs)
    public var bubble: String?
    public var bubbleKind: String    // "", alert, success
    public var alpha: Double = 1     // fading in on arrival, out once gone (fades on)
}

public final class RoomEngine {
    static let SPEED = 2.5 // tiles per second
    /// Characters fade in when they arrive and out when they leave the list (the app turns this on;
    /// room.js has no fades, so the checks keep it off).
    public var fades = false
    static let FADE_IN = 450.0, FADE_OUT = 380.0   // ms
    static let M = Sprites.MINI

    // Station -> acceptable furniture, best first.
    static let FALLBACK: [String: [String]] = [
        "code": ["code", "terminal"], "terminal": ["terminal", "code"], "read": ["read", "web"], "web": ["web", "read"],
        "write": ["write", "code", "read"], "art": ["art", "code"], "game": ["game", "code"], "music": ["music", "rest"], "chat": ["chat", "meeting", "code"],
        "meeting": ["meeting", "code"], "wait": ["wait"], "rest": ["rest", "coffee"], "coffee": ["coffee", "rest"],
    ]
    // Catalog.STATIONS' poses (DeskCore has the catalog; the pose is all the room needs).
    static let STATION_POSE: [String: String] = [
        "code": "type", "terminal": "command", "read": "read", "web": "read", "write": "type", "art": "paint", "game": "game",
        "music": "dance", "chat": "type", "meeting": "rest", "wait": "wait", "rest": "sleep", "coffee": "rest",
    ]
    /// 你按了幾下（DeskCore InputPulse；room.js Common.input）：你在書桌前的動作跟著換格，沒按就停著。nil＝不跟
    public var hands: (() -> Int)?
    static let WORK_POSES: Set<String> = ["type", "command", "read", "paint", "game"]
    static let POSE_SPEED: [String: Double] = ["command": 220, "game": 260, "type": 180, "read": 600, "paint": 400, "dance": 300, "rest": 160, "sleep": 1400, "wait": 250, "done": 200, "walk": 110]
    static let POSE_FRAMES: [String: Int] = ["walk": 4, "rest": 8]

    // ---- What the island hands in ----------------------------------------------------------
    /// Coins in hand.
    public var coins: () -> Int = { 0 }
    /// Everything unlocked (catalog ids: obj:desk, wall:brick, ...; land:10 / land:12 from before still count for free ground).
    public var owned: () -> [String] = { [] }
    /// How far across the ground may reach at the team's level, and the next level that lets it grow (nil at the top).
    public var landCap: () -> (max: Int, next: (level: Int, size: Int)?) = { (LAND_MAX, nil) }
    /// Pay (or, when negative, get back) coins; false when it could not be paid.
    public var spend: (Int) -> Bool = { _ in true }
    /// The room changed and should be saved (its JSON, as Deskmates stores it).
    public var saveRoom: (String) -> Void = { _ in }
    /// What building a catalog item costs (Catalog.priceOf).
    public var priceOf: (String) -> Int = { id in id == "block:spiral" ? 8 : id.hasPrefix("block:") ? 2 : 3 }
    /// A catalog item's name, nil when it is not in the catalog.
    public var itemName: (String) -> String? = { _ in nil }
    /// What a piece is called, also one that only comes with a blueprint (Catalog.nameOf); nil: itemName, else the id.
    public var nameOf: ((String) -> String)? = nil
    /// Settings: time of day (clock | day | dusk | night) and weather (auto | clear | rain | ...).
    public var timeOfDay = "clock"
    public var weatherSetting = "auto"
    /// The skies pulled from the recruit machine ("aurora", "fireflies", sorted): 'auto' brings them on some nights.
    public var ownedSkies: [String] = []
    /// Device pixels per point of the picture.
    public var dpr = 2.0
    public var random: () -> Double = { Double.random(in: 0..<1) }
    /// Milliseconds, as the page's performance.now (the sparks and a blueprint going up run on it).
    public var clock: () -> Double = { Date().timeIntervalSince1970 * 1000 }

    // ---- State -------------------------------------------------------------------------
    public private(set) var room: IsoRoom
    var zoomSetting = 2
    var limit: (w: Double, h: Double)? = nil
    var open = Set<Int>()
    var spots: [Iso.Spot] = []
    var claims: [Int: String] = [:]   // spot cell id -> actor id
    var views: [View] = []
    var orbs: [(x: Double, y: Double, r: Double, c: String, p: Double, sp: Double)] = []
    var lastAt: Double? = nil
    public private(set) var width = 0, height = 0   // canvas pixels
    var tagsNow: [String: (x: Double, top: Double, bottom: Double)] = [:]

    /// Draws with `maker` (a bitmap for pictures; the recorder for the checks).
    public let renderer: IsoRenderer
    var fast: FastFrame? = nil

    // Build mode (editor.js).
    var editing = false
    var mode = "build"
    var doomed: IsoRenderer.Picked? = nil
    var tab = "furniture"
    var tool: Tool? = nil
    var hover: Hover? = nil
    var note = ""
    var eraseMove: (Double, Double)? = nil
    var extents: [String: Int] = [:]
    // Building the house itself (editor.js `build`): the block or stairs in hand and what is under the mouse.
    var buildTool = "block"            // block | stairs | spiral
    var buildBlock = "brick"
    var buildHover: Iso.BlockHit? = nil
    var buildStairs: (room: IsoRoom?, steps: [IsoCell], err: String?)? = nil
    var zoneHover: Int? = nil
    var edgeHover: Iso.WallEdge? = nil    // the tile edge a wall click would build on
    var tileHover: Iso.TileAt? = nil      // the floor tile a click would repaint (Shift: zoneHover, the whole storey)
    var shiftKey = false                  // Shift held with the last mouse event
    var stairSpotsCache: (key: String, list: [(x: Int, y: Int, z: Double)]) = ("", [])
    var paint: [String: String] = [:]  // the style in hand on the floor / wall shelves
    // Sparks (RoomSparks.swift) and a blueprint going up piece by piece.
    var bits: [Bit] = []
    var bitsAt = 0.0
    var assembling: Assembly? = nil
    var ufos: [Double] = []            // when each UFO now crossing the sky set out (room.js state.fx 'ufo')
    var later: [() -> Void] = []       // the page's setTimeout(…, 0): after the island call is done

    final class View {
        var clipPose = ""
        var clipStart = 0.0
        let id: String
        var actor: RoomActor
        var cell: Int
        var x, y, z: Double
        var path: [IsoCell] = []
        var spot: Int? = nil
        var atStation = false
        var facing = 1
        var drop = 30.0, vy = 0.0
        // Let go of in the air: how far they hung from where they land (fine pixels), closed up as they fall.
        var fall0 = 0.0, fallDX = 0.0, fallDY = 0.0
        var hops = 0                  // bounces so far on this landing (room.js hops)
        var dustAt = 0.0              // when they came down hard (a puff of dust at the feet)
        var nextWander: Double
        var decideAt = 0.0
        var talking = false, moving = false, gone = false
        var talkTarget: String? = nil
        var talkUntil = 0.0
        var fightUntil = 0.0          // a bug to chase (room.js fightUntil) till then
        var bug: Bug? = nil
        // Picked up with the mouse (room.js drag): hangs from the pointer, at dragX/dragY canvas pixels.
        var dragging = false
        var dragX = 0.0, dragY = 0.0
        var shout: String? = nil      // what they say when picked up, shaken, landing, bumped
        var shoutUntil = 0.0
        // Carried: a pendulum under the pointer (Swing). Flung: knocked over on landing, sliding on over
        // the floor (tiles a second), afterimages behind them (room.js grab, dropAt, slideStep, trailOf).
        var sw: Swing? = nil
        var sway = 0.0                // degrees, this frame
        var swSaid = 0.0
        var hand: [(x: Double, y: Double, t: Double)] = []      // the pointer's last tenth of a second
        var knock: Knock? = nil
        var slide: (a: Double, b: Double)? = nil
        var flung: (a: Double, b: Double)? = nil
        var bumpAt = 0.0
        var trail: [TrailShot] = []
        var born: Double
        var leftAt: Double? = nil     // no longer in the list: fading out, then dropped
        init(_ actor: RoomActor, _ c: IsoCell, _ now: Double) {
            id = actor.id; self.actor = actor; cell = c.id; x = D(c.x); y = D(c.y); z = c.z; nextWander = now + 2000; born = now
        }
    }

    /// A ladybug running about the floor (room.js `v.bug`): its tile and where it is between tiles, the
    /// tiles still to run, which way it looks, and until when it is being swatted (0: not yet).
    final class Bug {
        var cell: Int
        var x, y, z: Double
        var path: [IsoCell] = []
        var facing = -1
        var swatUntil = 0.0
        init(_ c: IsoCell) { cell = c.id; x = D(c.x); y = D(c.y); z = c.z }
    }
    static let BUG_SPEED = 4.5      // tiles a second
    static let SWAT_MS = 1100.0

    /// Knocked over: which way, how far over (degrees) and how fast, and until when they lie there (0: not set yet).
    struct Knock { var side: Double; var a = 0.0; var v = 0.0; var until = 0.0 }
    /// Turned when drawn: whole steps of 6 degrees about (px, py), art pixels from the top left of the mini's box.
    struct Tilt: Equatable { var step: Int; var px: Int; var py: Int }
    /// One afterimage: where they were drawn (canvas pixels), and how.
    struct TrailShot { var x: Double, y: Double, t: Double; var pose: String; var frame: Int; var facing: Int; var tilt: Tilt?; var deg: Double }
    /// Minis drawn turned or flat in one colour, kept by what they show.
    var turned: [String: (canvas: Ctx2D, ox: Double, oy: Double)] = [:]

    public init(roomJSON: String? = nil, maker: CanvasMaker = BitmapMaker()) {
        renderer = IsoRenderer(maker: maker)
        room = RoomEngine.load(roomJSON) ?? Iso.starterRoom()
        layout()
    }

    // ---- The room ------------------------------------------------------------------------

    /// A saved room (iso 5, or the old iso 4 street corner carried over), nil when there is none.
    public static func load(_ json: String?) -> IsoRoom? {
        guard let json = json, let v = try? JSONV.parse(json) else { return nil }
        if v["iso"]?.number == 5 {
            let r = IsoRoom.from(json: v)
            // A room from before walls were built by hand gets the walls it always had, once.
            if r.walls == nil { r.walls = Iso.autoWalls(r) }
            if r.rails == nil { r.rails = Iso.autoRails(r) }
            return r
        }
        guard v["iso"]?.number == 4 else { return nil }
        // The street corner before the grid: the shop blueprint, keeping its furniture and materials.
        let out = Iso.generateRoom("shop")
        out.blueprint = "shop"
        out.objects = IsoRoom.from(json: .obj([("objects", v["objects"] ?? .arr([]))])).objects
        for (i, f) in (v["floors"]?.array ?? []).enumerated() where i < out.zones.count {
            if let w = f["wall"] { out.zones[i]["wall"] = w }
            if let fl = f["floor"] { out.zones[i]["floor"] = fl }
        }
        out.walls = Iso.autoWalls(out)
        out.rails = Iso.autoRails(out)
        return out
    }

    /// The room as Deskmates saves it.
    public var roomJSON: String { room.json.stringify() }

    /// A room from outside (the save file changed): taken unless it is the same room.
    public func setRoom(json: String?) {
        guard let r = RoomEngine.load(json) else { return }
        // A house going up shows only part of itself; the saved one is the finished house.
        if let a = assembling, r.json.stringify() == a.target.json.stringify() { return }
        if r.json.stringify() != room.json.stringify() { assembling = nil; setRoom(r) }
    }

    func setRoom(_ r: IsoRoom, save: Bool = false, relayout: Bool = true) {
        room = r
        Iso.resetCells(r)
        if relayout { layout() } else { rebuildNav() }
        if save { saveRoom(r.json.stringify()) }
    }

    /// The scale a picture of maxW x maxH points holds: half steps up to 4 (room.js halfStep), whole ones past it.
    /// Half steps are drawn at the next whole step, then shown smaller in the window.
    public static func displayScale(fitting ratio: Double) -> Double {
        ratio > 4.5 ? floor(ratio) : max(1, min(4, floor(ratio * 2) / 2))
    }

    func maxZoom() -> Int {
        let S = Iso.size(room)
        guard let lim = limit else { return 4 }
        let ratio = min(lim.h * dpr / S.h, lim.w * dpr / S.w)
        return Int(ceil(min(4, Self.displayScale(fitting: ratio))))
    }
    /// Device pixels per fine pixel.
    public var zoom: Int { limit != nil ? maxZoom() : max(1, min(maxZoom(), zoomSetting)) }

    /// Fit the picture into maxW x maxH points (the island's card); the size it comes out, in pixels.
    @discardableResult public func fit(maxW: Double, maxH: Double) -> (zoom: Int, width: Int, height: Int) {
        limit = (maxW, maxH)
        layout()
        return (zoom, width, height)
    }

    /// The picture changed size (room.js layout redraws the canvas at once then, before the nav is rebuilt).
    public var onResize: (() -> Void)? = nil

    func layout() {
        let S = Iso.size(room)
        let z = D(zoom)
        let (w, h) = (Int(S.w * z), Int(S.h * z))
        if w != width || h != height {
            width = w
            height = h
            onResize?()
        }
        rebuildNav()
    }

    // ---- Navigation ----------------------------------------------------------------------
    func cellOf(_ id: Int) -> IsoCell? { let l = Iso.cells(room).list; return id >= 0 && id < l.count ? l[id] : nil }
    func walkable(_ id: Int) -> Bool { open.contains(id) }
    func view(_ id: String?) -> View? { id.flatMap { i in views.first { $0.id == i } } }
    func spot(_ key: Int?) -> Iso.Spot? { key.flatMap { k in spots.first { $0.cell == k } } }

    func rebuildNav() {
        Iso.resetCells(room)
        open = Iso.walkable(room)
        spots = Iso.stationSpots(room)
        let valid = Set(spots.map(\.cell))
        for (key, id) in claims where !valid.contains(key) {
            claims[key] = nil
            if let v = view(id) { v.spot = nil; v.atStation = false }
        }
        for v in views {
            // Cell ids move when an upgrade opens a layer, so check the cell is still where we stand.
            let c0 = cellOf(v.cell)
            if c0 == nil || !walkable(v.cell) || c0!.x != Int(jsRound(v.x)) || c0!.y != Int(jsRound(v.y)) || abs(c0!.z - v.z) > 20 {
                if let c = nearestWalkable(v.x, v.y, v.z) { place(v, c) }
            }
            v.path = []
        }
    }

    func place(_ v: View, _ c: IsoCell) { v.cell = c.id; v.x = D(c.x); v.y = D(c.y); v.z = c.z }

    func nearestWalkable(_ x: Double, _ y: Double, _ z: Double = 0) -> IsoCell? {
        var best: IsoCell? = nil
        var bestD = Double.infinity
        for c in Iso.cells(room).list {
            if !walkable(c.id) || c.kind == "stair" { continue }
            let d = abs(D(c.x) - x) + abs(D(c.y) - y) + abs(c.z - z) / 20
            if d < bestD { bestD = d; best = c }
        }
        return best
    }

    // Breadth-first over cells; neighbours connect when they are at most a stair step apart.
    func findPath(_ from: Int, _ to: Int) -> [IsoCell]? {
        if !walkable(to) { return nil }
        var prev: [Int: Int] = [from: -1]
        guard let start = cellOf(from) else { return nil }
        var queue = [start]
        var head = 0
        while head < queue.count {
            let c = queue[head]; head += 1
            if c.id == to {
                var path: [IsoCell] = []
                var k = to
                while k != from { path.insert(cellOf(k)!, at: 0); k = prev[k]! }
                return path
            }
            for o in Iso.neighbours(room, c) {
                if !walkable(o.id) || prev[o.id] != nil { continue }
                prev[o.id] = c.id
                queue.append(o)
            }
        }
        return nil
    }

    @discardableResult func route(_ v: View, _ to: Int) -> Bool {
        var from = v.cell
        if cellOf(from) == nil || !walkable(from) { from = nearestWalkable(v.x, v.y, v.z)?.id ?? from }
        let path = cellOf(from) != nil ? findPath(from, to) : nil
        v.path = path ?? []
        return path != nil
    }

    // Characters arrive at, and leave from, the street door.
    func door() -> IsoCell? {
        let c = Iso.door(room)
        if let c = c, walkable(c.id) { return c }
        return nearestWalkable(D(c?.x ?? 0), D(c?.y ?? 0), 0)
    }

    func releaseSpot(_ v: View) {
        if let s = v.spot, claims[s] == v.id { claims[s] = nil }
        v.spot = nil
        v.atStation = false
    }

    static func desiredStation(_ a: RoomActor) -> String? {
        switch a.state {
        case "leaving": return "exit"
        case "think": return a.kind == "user" ? nil : "code"
        case "work": return a.station.flatMap { $0.isEmpty ? nil : $0 } ?? "code"
        case "wait": return "wait"
        case "sleep": return "rest"
        default: return nil
        }
    }

    func decide(_ v: View, _ now: Double) {
        // A bug about: after it, to a tile beside where it's going (not while it's being swatted).
        if let b = v.bug {
            releaseSpot(v)
            v.talking = false
            let goal = b.path.last?.id ?? b.cell
            guard let gc = cellOf(goal) else { return }
            let beside = Iso.neighbours(room, gc).contains { $0.id == (v.path.last?.id ?? v.cell) }
            if !beside && (b.path.isEmpty ? b.swatUntil == 0 : true) {
                let near = Iso.neighbours(room, gc).filter { walkable($0.id) }
                    .jsSorted { (abs(D($0.x) - v.x) + abs(D($0.y) - v.y)) - (abs(D($1.x) - v.x) + abs(D($1.y) - v.y)) }
                for o in near where route(v, o.id) { break }
            }
            return
        }
        if now < v.talkUntil, let talkTo = view(v.talkTarget) {
            releaseSpot(v)
            let tc = cellOf(talkTo.cell)
            let here = tc.map { Iso.neighbours(room, $0).contains { $0.id == v.cell } } ?? false
            if !here && v.path.isEmpty, let tc = tc {
                for o in Iso.neighbours(room, tc) where walkable(o.id) && route(v, o.id) { break }
            }
            v.talking = v.path.isEmpty
            return
        }
        v.talking = false
        let want = RoomEngine.desiredStation(v.actor)
        if want == "exit" {
            releaseSpot(v)
            if let d = door(), v.path.isEmpty, v.cell != d.id { route(v, d.id) }
            return
        }
        if let want = want {
            let prefs = RoomEngine.FALLBACK[want] ?? [want]
            if let current = spot(v.spot), prefs.contains(current.type) {
                if v.cell != current.cell && v.path.isEmpty { route(v, current.cell) }
                return
            }
            releaseSpot(v)
            for type in prefs {
                var free = spots.filter { $0.type == type && claims[$0.cell] == nil }
                if free.isEmpty { continue }
                func cost(_ s: Iso.Spot) -> Double { abs(D(s.x) - v.x) + abs(D(s.y) - v.y) + abs(Iso.floorZ(room, s.f) - v.z) / 10 }
                free = free.jsSorted { cost($0) - cost($1) }
                for s in free where route(v, s.cell) {
                    v.spot = s.cell
                    claims[s.cell] = v.id
                    return
                }
            }
        } else {
            releaseSpot(v)
        }
        // Idle: amble around, now and then up or down a floor.
        if v.path.isEmpty && now > v.nextWander && ["idle", "done", "think"].contains(v.actor.state) {
            v.nextWander = now + 5000 + random() * 9000
            let here = cellOf(v.cell)
            let options = Iso.cells(room).list.filter { c in
                c.kind == "floor" && walkable(c.id) && claims[c.id] == nil && (random() < 0.2 || c.f == here?.f)
            }
            var i = 0
            while i < 10 && !options.isEmpty {
                let c = options[Int(jsFloor(random() * D(options.count)))]
                let crowded = views.contains { o in o !== v && (o.path.last?.id ?? o.cell) == c.id }
                if !crowded && route(v, c.id) { break }
                i += 1
            }
        }
    }

    // ---- Actors ------------------------------------------------------------------------

    /// The characters in the room now (call when the list changes): newcomers drop in at the door,
    /// those no longer listed are gone.
    public func sync(_ actors: [RoomActor], now: Double) {
        var seen = Set<String>()
        for a in actors {
            seen.insert(a.id)
            var v = view(a.id)
            if v == nil {
                // Nowhere to stand (every tile taken away, or a room all water): they come in once there is.
                guard let start = door() ?? Iso.cells(room).list.first else { continue }
                v = View(a, start, now)
                views.append(v!)
            }
            v!.actor = a
            v!.decideAt = 0
            v!.leftAt = nil
        }
        for v in views where !seen.contains(v.id) {
            releaseSpot(v)
            if fades {
                if v.leftAt == nil { v.leftAt = now; v.path = [] }
            } else {
                views.removeAll { $0 === v }
            }
        }
    }

    /// Gone at once (carried out of the room window), not walking off or fading.
    public func remove(_ id: String) {
        guard let v = view(id) else { return }
        releaseSpot(v)
        views.removeAll { $0 === v }
    }

    /// Shown whole at once: flown in, not walking in through the door.
    public func unfade(_ id: String) { view(id)?.born = -RoomEngine.FADE_IN }

    /// A bug turns up a few tiles off and runs about the floor till `until` (ms; room.js fx 'bug'); they chase
    /// it, swat it when they catch up, and off it runs again.
    public func fight(_ id: String, until: Double) {
        guard let v = view(id) else { return }
        v.fightUntil = until
        v.decideAt = 0
        if v.bug == nil, let c = cellOf(v.cell), let start = bugTile(from: c, away: v, steps: 4) { v.bug = Bug(start) }
    }

    /// Where the bug runs to: the open floor tile within `steps` that is furthest from them (Manhattan, a
    /// hidden one counting 3 less, then the first found), not theirs nor anyone's; nil when there is none.
    func bugTile(from c: IsoCell, away v: View, steps: Int) -> IsoCell? {
        var seen: [Int: Int] = [c.id: 0]
        var queue = [c]
        var best: IsoCell? = nil
        var far = -Double.infinity
        var i = 0
        while i < queue.count {
            let k = queue[i]; i += 1
            let d = seen[k.id]!
            let raw = abs(D(k.x) - v.x) + abs(D(k.y) - v.y)
            let gap = raw - (Iso.hiddenTile(room, open, k) ? 3 : 0)
            if k.kind == "floor" && raw >= 2 && gap > far && !views.contains(where: { $0.cell == k.id }) { best = k; far = gap }
            if d < steps { for o in Iso.neighbours(room, k) where seen[o.id] == nil && walkable(o.id) { seen[o.id] = d + 1; queue.append(o) } }
        }
        return best
    }

    /// The bug this frame: runs its path, sits still being swatted, and once swatted runs off again.
    func bugStep(_ v: View, _ b: Bug, _ dt: Double, _ now: Double) {
        if let next = b.path.first {
            let dx = D(next.x) - b.x, dy = D(next.y) - b.y, dz = (next.z - b.z) / TU
            let dist = RoomEngine.hypot(dx, dy, dz), step = RoomEngine.BUG_SPEED * dt
            if dist <= step { b.cell = next.id; b.x = D(next.x); b.y = D(next.y); b.z = next.z; b.path.removeFirst() } else {
                b.x += dx / dist * step; b.y += dy / dist * step; b.z += (next.z - b.z) / dist * step
            }
            let sx = dx - dy
            if abs(sx) > 0.01 { b.facing = RoomEngine.sign(sx) }
            return
        }
        // Still: looking at them; caught up with (next to it), swatted a moment, then away it runs.
        let f = RoomEngine.sign((v.x - v.y) - (b.x - b.y))
        if f != 0 { b.facing = f }
        let near = abs(v.x - b.x) + abs(v.y - b.y) <= 1.6 && abs(v.z - b.z) < 4 && v.path.isEmpty && !v.dragging
        if b.swatUntil == 0 && near { b.swatUntil = now + RoomEngine.SWAT_MS }
        if b.swatUntil > 0 && now >= b.swatUntil, let c = cellOf(b.cell) {
            b.swatUntil = 0
            if let to = bugTile(from: c, away: v, steps: 4) { b.path = findPath(b.cell, to.id) ?? [] }
        }
    }

    /// The bug as something to sort in with the furniture (Iso 'ladybug', head to the left unless turned).
    func bugItems(_ now: Double) -> [IsoItem] {
        views.compactMap { v in
            guard let b = v.bug else { return nil }
            let st = IsoMoment(frame: Int(jsFloor(now / (b.path.isEmpty ? 260 : 70))) % 8)
            var it = IsoItem(x0: b.x + 0.3, y0: b.y + 0.3, x1: b.x + 0.7, y1: b.y + 0.7, z0: b.z + 0.01, z1: b.z + 6,
                             sprite: { [renderer] in renderer.objectSprite("ladybug", b.facing > 0, st) }, wx: b.x * TU, wy: b.y * TU, wz: b.z)
            it.key = "b" + v.id
            return it
        }
    }

    /// One character walks over to another and they chat for `duration` ms (Deskmates' talk effect).
    public func talk(_ id: String, to target: String, duration: Double, now: Double) {
        guard let v = view(id) else { return }
        v.talkTarget = target
        v.talkUntil = now + duration
        v.decideAt = 0
    }

    // Where a character's feet are, in fine pixels on the room canvas.
    func feetOf(_ v: View) -> (x: Double, y: Double) {
        let s = v.atStation ? spot(v.spot) : nil
        let sit = s?.sit ?? [0, 0, 0]
        return renderer.project(room, (v.x + 0.5) * TU + sit[0], (v.y + 0.5) * TU + sit[1], v.z + sit[2])
    }

    static func hypot(_ a: Double, _ b: Double, _ c: Double) -> Double {
        // V8's Math.hypot: scaled by the largest, Kahan-summed.
        let abs3 = [Swift.abs(a), Swift.abs(b), Swift.abs(c)]
        if abs3.contains(where: { $0.isNaN }) { return abs3.contains(.infinity) ? .infinity : .nan }
        let mx = abs3.max()!
        if mx == .infinity { return .infinity }
        if mx == 0 { return 0 }
        var sum = 0.0, comp = 0.0
        for v in abs3 {
            let n = v / mx
            let summand = n * n - comp
            let pre = sum + summand
            comp = (pre - sum) - summand
            sum = pre
        }
        return sum.squareRoot() * mx
    }
    static func sign(_ v: Double) -> Int { v > 0 ? 1 : v < 0 ? -1 : 0 }

    func updateView(_ v: View, _ dt: Double, _ now: Double) {
        if v.drop > 0 && !v.dragging {
            v.vy += RoomEngine.GRAVITY * dt
            v.drop = max(0, v.drop - v.vy * dt)
            // Thrown hard: leaning over the way they fly, so the landing tips them straight on over.
            if var k = v.knock { k.a += (k.side * 25 - k.a) * min(1, dt * 8); v.knock = k }
            if v.drop == 0 {
                // Let go of from the pointer: the word and a puff of dust on the first touch; down hard, a little
                // bounce (two at most) before they stay down. Knocked over, they tip instead.
                if v.fall0 > 0 && v.hops == 0 { landed(v, now) }
                if v.fall0 > 0 && v.knock == nil && v.vy > 170 && v.hops < 2 {
                    v.hops += 1
                    v.vy = -v.vy * 0.32
                    v.drop = 0.01
                } else {
                    v.vy = 0
                    v.hops = 0
                    if v.fall0 > 0 { v.decideAt = now + 400 }      // landed from the pointer: a moment before heading off
                    if var k = v.knock, k.v == 0 { k.v = k.side * 120; v.knock = k }
                    v.fall0 = 0
                }
            }
        }
        // Flung down: knocked over once landed, about the foot on the way they were going, faster and faster,
        // a bump on the floor, lying there a moment, then up again (drawView turns them in whole pixels).
        if var k = v.knock, !v.dragging, !(v.drop > 0) {
            if k.until == 0 { k.until = now + 1500 }
            let down = now < k.until
            (k.a, k.v) = Topple.step(a: k.a, w: k.v, side: k.side, dt: dt, down: down)
            if !down && k.a == 0 { v.knock = nil; v.decideAt = now + 300 } else { v.knock = k; v.decideAt = max(v.decideAt, now + 400) }
        }
        // Flying on with the throw or sliding once down: what they fly into bounces them back (slideStep).
        if v.slide != nil && !v.dragging { slideStep(v, dt, now) }
        swingStep(v, dt, now)
        if let b = v.bug {
            if now >= v.fightUntil { v.bug = nil; v.decideAt = 0 } else { bugStep(v, b, dt, now) }
        }
        if !v.dragging && v.fall0 == 0 && now >= v.decideAt {      // (not while falling from the pointer)
            decide(v, now)
            v.decideAt = now + (v.bug != nil ? 200 : 400)
        }
        var moving = false
        if !v.dragging, let next = v.path.first {
            let dx = D(next.x) - v.x
            let dy = D(next.y) - v.y
            let dz = (next.z - v.z) / TU
            let dist = RoomEngine.hypot(dx, dy, dz)
            let step = RoomEngine.SPEED * dt * (abs(dz) > 0.01 ? 0.8 : 1)
            if dist <= step {
                place(v, next)
                v.path.removeFirst()
            } else {
                v.x += (dx / dist) * step
                v.y += (dy / dist) * step
                v.z += ((next.z - v.z) / dist) * step
            }
            // Screen direction: +x walks down-right, +y walks down-left.
            let sx = dx - dy
            if abs(sx) > 0.01 { v.facing = RoomEngine.sign(sx) }
            moving = true
        }
        let s = spot(v.spot)
        v.atStation = s != nil && v.path.isEmpty && v.cell == s!.cell
        if v.atStation { v.facing = s!.facing }
        if v.talking, let t = view(v.talkTarget) {
            let f = RoomEngine.sign((t.x - t.y) - (v.x - v.y))
            if f != 0 { v.facing = f }
        }
        if let b = v.bug, !moving {
            let f = RoomEngine.sign((b.x - b.y) - (v.x - v.y))
            if f != 0 { v.facing = f }
        }
        if v.actor.state == "leaving" && v.path.isEmpty, let d = door(), v.cell == d.id { v.gone = true }
        v.moving = moving
    }

    /// The stations the room has furniture for (what Actors.stationsHere hands out).
    public var stations: Set<String> { Set(room.objects.compactMap { OBJECTS[$0.type]?.station }) }

    /// What the light depends on (the hour the room shows and the weather): when it changes the picture's light jumps.
    public func lightKey(now: Double) -> String { "\(hourOf(now))|\(weatherOf(now) ?? "")" }
    /// The weather the room shows (room.js weatherOf): the settings' choice, or the seasons' with the pulled skies.
    func weatherOf(_ now: Double) -> String? { IsoRenderer.weatherFor(weatherSetting, now, ownedSkies) }
    /// The skies from the machine darken the room as an evening would (IsoRenderer.lightFor).
    static let nightSkies: Set<String> = ["aurora", "fireflies", "fireworks", "fullmoon", "bats", "meteors", "lanterns", "milkyway", "ufo"]

    /// How much of a character shows: fading in after arriving, out after leaving (1 without fades).
    func fade(_ v: View, _ now: Double) -> Double {
        guard fades else { return 1 }
        let t = min(1, max(0, (now - v.born) / RoomEngine.FADE_IN))
        var a = t * t * (3 - 2 * t)
        if let l = v.leftAt { let o = min(1, max(0, (now - l) / RoomEngine.FADE_OUT)); a *= 1 - o * o }
        return (a * 20).rounded() / 20      // in twentieths: the fast picture redraws only when it changes
    }

    /// Moves everyone along to `now` (ms since 1970), by at most a quarter second.
    public func advance(now: Double) {
        if assembling != nil { stepAssembly(now: now) }
        let dt = min(0.25, (now - (lastAt ?? now)) / 1000)
        views.removeAll { v in v.leftAt.map { now - $0 >= RoomEngine.FADE_OUT } ?? false }
        for v in views where v.leftAt == nil { updateView(v, dt, now) }
        lastAt = now
    }

    /// Moves everyone by a fixed step (for the checks: the same steps on both sides).
    public func step(dt: Double, now: Double) {
        if assembling != nil { stepAssembly(now: now) }
        for v in views { updateView(v, dt, now) }
        lastAt = now
    }

    // ---- Drawing -----------------------------------------------------------------------

    static func poseFor(_ a: RoomActor, moving: Bool, dragging: Bool = false, now: Double, atStation: Bool) -> (pose: String, frame: Int) {
        var pose = "rest"
        if dragging { pose = "dangle" } else if moving { pose = "walk" } else {
            switch a.state {
            case "work":
                let st = a.station.flatMap { STATION_POSE[$0] != nil ? $0 : nil } ?? "code"
                pose = atStation ? STATION_POSE[st]! : "rest"
            case "wait": pose = "wait"
            case "done": pose = "done"
            case "sleep": pose = "sleep"
            default: pose = "rest"
            }
        }
        let speed = a.state == "think" && pose == "rest" ? 220 : POSE_SPEED[pose] ?? 700
        return (pose, Int(jsFloor(now / speed)) % (POSE_FRAMES[pose] ?? 2))
    }

    /// Sprites.drawMiniAt + paint(): a room-size character with its top-left at (x, y).
    static func drawMini(_ ctx: Ctx2D, _ unit: Double, _ x: Double, _ y: Double, _ a: RoomActor, _ pose: String, _ frame: Int, _ facing: Int) {
        let col = a.hue.map { ActorColors.hue($0) } ?? ActorColors.of(a.id)
        let groups = Sprites.buildMini(a.skin.isEmpty ? "office" : a.skin, pose, frame, col, accessory: a.accessory)
        paint(ctx, unit, x, y, groups, facing, M.W)
    }

    /// sprites.js paint(): the groups with their top-left at (x, y); `width`: how wide the art is, to turn it round.
    static func paint(_ ctx: Ctx2D, _ unit: Double, _ x: Double, _ y: Double, _ groups: [PGroup], _ facing: Int, _ width: Int) {
        ctx.save()
        ctx.translate(x, y)
        ctx.save()
        if facing < 0 { let t = ctx.getTransform(); ctx.setTransform(-1, 0, 0, 1, D(width) * unit + t.e, t.f) }
        let f = unit / D(Sprites.RES)
        let o = max(1, jsRound(f))
        func px(_ v: Int) -> Double { jsRound(D(v) * f) }
        func fill(_ r: PRect) {
            var c = r.c
            let lit = c.hasPrefix("*")
            if lit {
                c = String(c.dropFirst())
                ctx.shadowColor = c
                ctx.shadowBlur = unit * 2
            }
            ctx.fillStyle = .color(c)
            ctx.fillRect(px(r.x), px(r.y), px(r.x + r.w) - px(r.x), px(r.y + r.h) - px(r.y))
            if lit { ctx.shadowBlur = 0 }
        }
        for g in groups {
            for r in g.rects {
                ctx.fillStyle = .color(Tone.shade(r.c))
                ctx.fillRect(px(r.x) - o, px(r.y) - o, px(r.x + r.w) - px(r.x) + 2 * o, px(r.y + r.h) - px(r.y) + 2 * o)
            }
            for r in g.rects { fill(r) }
            for r in g.details { fill(r) }
        }
        ctx.restore()
        ctx.restore()
    }

    /// How a character will be drawn this frame (also what tells the cache it changed).
    struct Look {
        var pose: String, frame: Int, x: Double, y: Double, fx: Double, fy: Double
        var gx: Double, gy: Double      // the contact shadow: where they stand, or land when falling
        var near = 1.0                  // falling: how near the floor (the shadow grows and darkens), 1 standing
        var dust = 1.0                  // down hard: how far the puffs of dust are through (1: none)
        var tilt: Tilt? = nil
        var ghosts: [(shot: TrailShot, alpha: Double)] = []      // afterimages, oldest first
        var helperFrame: Int
        var key: String
        var alpha = 1.0
    }
    func look(_ v: View, _ now: Double) -> Look {
        let a = v.actor
        let z = D(zoom)
        var (pose, frame) = RoomEngine.poseFor(a, moving: v.moving, dragging: v.dragging, now: now, atStation: v.atStation)
        // 你的在工作：你按一下（一個鍵、一下滑鼠）換一格，沒按就停著（room.js drawView）
        if a.kind == "user", let n = hands?(), n > 0, RoomEngine.WORK_POSES.contains(pose), !v.moving, !v.dragging { frame = n % 2 }
        if v.talking && !v.moving && !v.dragging {
            pose = "rest"
            frame = Int(jsFloor(now / 300)) % 2
        }
        if let b = v.bug, b.swatUntil > now, !v.moving, !v.dragging {
            pose = "command"
            frame = Int(jsFloor(now / 160)) % 2
        }
        let motion = Sprites.imported(a.skin)
        var special = ""
        if v.dragging { special = "dangle" }
        else if v.fall0 > 0 && v.drop > 0 { special = "throw" }
        else if let k = v.knock { special = now < k.until ? "fall" : "rise" }
        let authored = motion?.clip(special) != nil
        if authored { pose = special }
        // 被丟、撞倒、爬起來，又沒有自己的動作：用站著的樣子轉（本來就躺著的睡姿再轉一次，會變成立起來）（room.js drawView）
        else if !special.isEmpty && special != "dangle" {
            pose = "rest"
            frame = Int(jsFloor(now / (RoomEngine.POSE_SPEED["rest"] ?? 700))) % (RoomEngine.POSE_FRAMES["rest"] ?? 2)
        }
        if v.clipPose != pose { v.clipPose = pose; v.clipStart = now }
        if let clip = motion?.clip(pose) { frame = 10000 + clip.index(Int(now - v.clipStart)) }
        let M = RoomEngine.M
        let g = v.dragging ? (x: v.dragX / z, y: v.dragY / z + D(M.feet) * 2 - 10) : feetOf(v)
        let o = fallOffset(v)
        let f = (x: g.x + o.x, y: g.y + o.y)
        let anchor = D(v.facing > 0 ? M.anchor : M.W - M.anchor) * 2
        let x = jsRound(f.x - anchor) * z
        let y = jsRound(f.y - D(M.feet) * 2 - v.drop) * z
        let hf = Int(jsFloor(now / 240))
        // Name plate and hit box go with their feet (also on the way down)
        let fy = f.y - v.drop
        let air = v.dragging || (v.fall0 > 0 && v.drop > 0)      // drawn over everything (onTop)
        let alpha = fade(v, now)
        var key = "\(alpha)|\(a.skin)|\(a.accessory ?? "")|\(Sprites.looksStamp)|\(a.hue.map(String.init) ?? a.id)|\(pose)|\(frame)|\(v.facing)|\(x)|\(y)|\(f.x)|\(fy)|\(g.x)|\(g.y)|\(v.gone)|\(air)|\(min(a.helpers, 3))|\(a.helpers > 0 ? hf % 2 : 0)"
        var L = Look(pose: pose, frame: frame, x: x, y: y, fx: f.x, fy: fy, gx: g.x, gy: g.y, helperFrame: hf, key: key, alpha: alpha)
        if air && !v.dragging { L.near = 1 - min(1, v.drop / 80) }
        if v.dustAt > 0 { L.dust = min(1, (now - v.dustAt) / 320) }
        // Turned: knocked over about a foot, or swinging from the head; the afterimages turned as they were.
        let fall = v.knock?.a ?? 0
        let deg = authored ? 0 : fall != 0 ? fall : abs(v.sway) >= 3 ? v.sway : 0
        if tiltStep(deg) != 0 { L.tilt = fall != 0 ? Tilt(step: tiltStep(deg), px: 14 + (fall > 0 ? 7 : -7), py: M.H * 2) : Tilt(step: tiltStep(deg), px: 14, py: 10) }
        trailOf(v, x, y, pose, frame, now, L.tilt, deg)
        for s in v.trail {
            let k = 1 - (now - s.t) / TrailRule.ms
            if k > 0 { L.ghosts.append((s, 0.5 * k * k)) }
        }
        if let t = L.tilt { key += "|t\(t.step),\(t.px)" }
        if L.near < 1 { key += "|n\(L.near)" }
        if L.dust < 1 { key += "|d\(L.dust)" }
        if !L.ghosts.isEmpty { key += "|g\(now)" }      // fading: a new picture every frame
        L.key = key
        return L
    }

    /// Let go of in the air: how far they still are from the landing on the way down (fine pixels).
    func fallOffset(_ v: View) -> (x: Double, y: Double) {
        guard !v.dragging, v.fall0 > 0, v.drop > 0 else { return (0, 0) }
        let k = min(1, v.drop / v.fall0)        // 1 where they were let go (or higher, thrown up), 0 on the ground
        return (v.fallDX * k, v.fallDY * k)
    }

    func drawView(_ ctx: Ctx2D, _ v: View, _ L: Look) {
        let a = v.actor
        let z = D(zoom)
        let u = 2 * z
        let base = v.gone ? 0.4 : 1.0
        if v.gone || L.alpha < 1 { ctx.globalAlpha = base * L.alpha }
        if !v.dragging {
            // A soft contact shadow where they stand, or where they will land: falling, it grows and darkens
            // as they near the floor (none while carried).
            ctx.fillStyle = .color("rgba(20,10,30,\(fixed3(0.1 + 0.18 * L.near)))")
            ctx.beginPath()
            ctx.ellipse(L.gx * z, L.gy * z, (5 + 4 * L.near) * z, (2 + 2 * L.near) * z, 0, 0, PI * 2)
            ctx.fill()
        }
        // Down hard: two little puffs of dust out to either side of the feet, gone in a third of a second.
        if L.dust < 1 {
            let d = L.dust
            ctx.fillStyle = .color("rgba(232,224,210,\(fixed3(0.7 * (1 - d))))")
            for side in [-1.0, 1.0] {
                ctx.fillRect(jsRound(L.gx + side * (6 + 7 * d) - 1) * z, jsRound(L.gy - 2 - 3 * d) * z, 2 * z, 2 * z)
                ctx.fillRect(jsRound(L.gx + side * (3 + 5 * d)) * z, jsRound(L.gy - 4 - 4 * d) * z, z, z)
            }
        }
        // Helpers stand beside their owner, typing away.
        for i in 0..<max(0, min(a.helpers, 3)) {
            let side = i % 2 == 1 ? 1.0 : -1.0
            let off = (18 + jsFloor(D(i) / 2) * 14) * z * side
            RoomEngine.drawMini(ctx, u, L.x + off, L.y + 2 * z, a, "command", (L.helperFrame + i) % 2, side > 0 ? -1 : 1)
            if L.alpha < 1 { ctx.globalAlpha = base * L.alpha }
        }
        // Carried or falling fast (or swinging fast under a still hand): afterimages in their colour behind them.
        if !L.ghosts.isEmpty {
            let tint = (a.hue.map { ActorColors.hue($0) } ?? ActorColors.of(a.id)).main
            for g in L.ghosts {
                ctx.globalAlpha = g.alpha * base * L.alpha
                drawTurned(ctx, u, g.shot.x, g.shot.y, a, g.shot.pose, g.shot.frame, g.shot.facing, g.shot.tilt, tint: tint)
            }
            ctx.globalAlpha = base * L.alpha
        }
        if let t = L.tilt { drawTurned(ctx, u, L.x, L.y, a, L.pose, L.frame, v.facing, t, tint: nil) }
        else { RoomEngine.drawMini(ctx, u, L.x, L.y, a, L.pose, L.frame, v.facing) }
        ctx.globalAlpha = 1
    }

    /// A mini turned by whole pixels about a point of its art (Common.drawMiniTilted), or flat in one colour
    /// (drawMiniTinted), or both: drawn at the art's own size, every pixel taken whole from the nearest one,
    /// then blown up square, so it stays pixel art. Kept by what it shows.
    func drawTurned(_ ctx: Ctx2D, _ unit: Double, _ x: Double, _ y: Double, _ a: RoomActor, _ pose: String, _ frame: Int, _ facing: Int, _ tilt: Tilt?, tint: String?) {
        let M = RoomEngine.M, P = 12, w = M.W * 2 + 2 * P, h = M.H * 2 + P
        let key = "\(a.skin)|\(a.accessory ?? "")|\(Sprites.looksStamp)|\(a.hue.map(String.init) ?? a.id)|\(pose)|\(frame)|\(facing)|\(tilt?.step ?? 0),\(tilt?.px ?? 0),\(tilt?.py ?? 0)|\(tint ?? "")"
        var hit = turned[key]
        if hit == nil {
            let A = renderer.maker.make(w, h)
            A.imageSmoothingEnabled = false
            RoomEngine.drawMini(A, 2, D(P), D(P), a, pose, frame, facing)
            if let tint {
                A.globalCompositeOperation = "source-in"
                A.fillStyle = .color(tint)
                A.fillRect(0, 0, D(w), D(h))
            }
            if let t = tilt {
                // Turned about (px, py): each pixel of the result from the nearest one of the art, then cut
                // down to what is drawn (ox, oy: where that starts, from the pivot).
                let src = A.getImageData(0, 0, w, h)
                let cx = D(t.px + P), cy = D(t.py + P)
                let reach = [(0.0, 0.0), (D(w), 0.0), (0.0, D(h)), (D(w), D(h))].map { (($0.0 - cx) * ($0.0 - cx) + ($0.1 - cy) * ($0.1 - cy)).squareRoot() }.max()!
                let Rr = Int(jsCeil(reach)) + 1, Dd = Rr * 2
                var out = CanvasImageData(Dd, Dd)
                let th = D(t.step) * PI / 180, co = cos(th), si = sin(th)
                var x0 = Dd, y0 = Dd, x1 = -1, y1 = -1
                for j in 0..<Dd {
                    let dy = D(j - Rr) + 0.5
                    for i in 0..<Dd {
                        let dx = D(i - Rr) + 0.5
                        let sx = Int(jsFloor(co * dx + si * dy + cx)), sy = Int(jsFloor(-si * dx + co * dy + cy))
                        guard sx >= 0, sx < w, sy >= 0, sy < h else { continue }
                        let k = (sy * w + sx) * 4
                        guard src.data[k + 3] != 0 else { continue }
                        let o = (j * Dd + i) * 4
                        out.data[o] = src.data[k]; out.data[o + 1] = src.data[k + 1]; out.data[o + 2] = src.data[k + 2]; out.data[o + 3] = src.data[k + 3]
                        x0 = min(x0, i); x1 = max(x1, i); y0 = min(y0, j); y1 = max(y1, j)
                    }
                }
                if x1 < x0 { x0 = 0; x1 = 0; y0 = 0; y1 = 0 }
                var cut = CanvasImageData(x1 - x0 + 1, y1 - y0 + 1)
                for j in 0..<cut.height {
                    for i in 0..<cut.width {
                        let s = ((y0 + j) * Dd + x0 + i) * 4, o = (j * cut.width + i) * 4
                        cut.data[o] = out.data[s]; cut.data[o + 1] = out.data[s + 1]; cut.data[o + 2] = out.data[s + 2]; cut.data[o + 3] = out.data[s + 3]
                    }
                }
                let B = renderer.maker.make(cut.width, cut.height)
                B.putImageData(cut, 0, 0)
                hit = (B, D(t.px - Rr + x0), D(t.py - Rr + y0))
            } else {
                hit = (A, D(-P), D(-P))
            }
            if turned.count > 160 { turned = [:] }
            turned[key] = hit
        }
        guard let pic = hit else { return }
        let s = unit / 2, was = ctx.imageSmoothingEnabled
        ctx.imageSmoothingEnabled = false
        ctx.drawImage(pic.canvas, jsRound(x + pic.ox * s), jsRound(y + pic.oy * s), jsRound(D(pic.canvas.width) * s), jsRound(D(pic.canvas.height) * s))
        ctx.imageSmoothingEnabled = was
    }

    /// Afterimages: where they were drawn every 30 ms while carried, falling, sliding or knocked over, and
    /// moving (or turning); each gone in a quarter of a second.
    func trailOf(_ v: View, _ x: Double, _ y: Double, _ pose: String, _ frame: Int, _ now: Double, _ tilt: Tilt?, _ deg: Double) {
        let last = v.trail.last
        let turning = tilt != nil && last != nil && abs(deg - (last!.tilt != nil ? last!.deg : 0)) > 8
        let up = v.dragging || (v.fall0 > 0 && v.drop > 0)
        if up || v.slide != nil || v.knock != nil {
            let far = last.map { now - $0.t >= TrailRule.every && (RoomEngine.hypot(x - $0.x, y - $0.y, 0) > 3 * D(zoom) || turning) } ?? true
            if far {
                v.trail.append(TrailShot(x: x, y: y, t: now, pose: pose, frame: frame, facing: v.facing, tilt: tilt, deg: deg))
                if v.trail.count > TrailRule.keep { v.trail.removeFirst() }
            }
        }
        while let first = v.trail.first, now - first.t > TrailRule.ms { v.trail.removeFirst() }
    }

    /// Carried: hung from the head under the pointer, swinging like a pendulum as the hand goes and stops;
    /// let go, it settles upright in a moment. Shaken about or swung right round, they say so.
    func swingStep(_ v: View, _ dt: Double, _ now: Double) {
        guard v.dragging || v.sw != nil else { return }
        let o = fallOffset(v)
        let fx = (v.dragging ? v.dragX / D(zoom) : feetOf(v).x) + o.x
        if v.sw == nil { v.sw = Swing() }
        v.sway = v.sw!.step(fx, dt, held: v.dragging)
        if v.dragging && now - v.swSaid > 1600 {
            let round = abs(v.sw!.a) > 2.6, hard = abs(v.sw!.w) > 7
            if round || hard {
                v.swSaid = now
                let lines = round
                    ? [Words.t("轉圈圈～！", "Wheeee!"), Words.t("世界在轉…", "The world is spinning…"), Words.t("哇——！", "Whoaaa!")]
                    : [Words.t("哇啊啊！", "Whoa!"), Words.t("不要搖啦！", "Stop shaking me!"), Words.t("好暈～", "So dizzy~"), Words.t("慢一點！", "Slow down!")]
                say(v, lines[Int(now) % lines.count], now)
            }
        }
        if !v.dragging && abs(v.sw!.a) < 0.02 && abs(v.sw!.w) < 0.1 { v.sw = nil; v.sway = 0 }
    }

    /// A character takes up BODY tiles each way from where they stand (their box in extras: x + 0.15 to x + 0.85),
    /// and all of it has to be on floor they can stand on: off the centre of a tile (slid, or let go of off its
    /// middle), no wall or furniture overlaps them, so none is drawn over them either.
    static let BODY = 0.35
    func openAt(_ v: View, _ x: Double, _ y: Double) -> IsoCell? {
        guard let c = Iso.cellAt(room, Int(jsRound(x)), Int(jsRound(y)), cellOf(v.cell)?.f ?? 0), walkable(c.id), abs(c.z - v.z) <= 4 else { return nil }
        return c
    }
    func fits(_ v: View, _ x: Double, _ y: Double) -> Bool {
        let B = RoomEngine.BODY
        return openAt(v, x - B, y - B) != nil && openAt(v, x + B, y - B) != nil && openAt(v, x - B, y + B) != nil && openAt(v, x + B, y + B) != nil
    }
    /// Not all on the floor: in toward the middle of their tile on one axis, or both.
    func fitIn(_ v: View) {
        if fits(v, v.x, v.y) { return }
        let cx = jsRound(v.x), cy = jsRound(v.y), lim = 0.5 - RoomEngine.BODY - 1e-6
        let x2 = cx + min(lim, max(-lim, v.x - cx)), y2 = cy + min(lim, max(-lim, v.y - cy))
        if fits(v, x2, v.y) { v.x = x2 }
        else if fits(v, v.x, y2) { v.y = y2 }
        else { v.x = x2; v.y = y2 }
    }

    /// Flung: once down they slide on over the floor (tiles a second), friction slowing them, more of it
    /// lying down. What they can't go onto (a wall, furniture, a drop, the edge) bounces them back; another
    /// character in the way is knocked along like a ball of the same weight, and over if hit hard.
    func slideStep(_ v: View, _ dt: Double, _ now: Double) {
        guard var s = v.slide else { return }
        var sp = (s.a * s.a + s.b * s.b).squareRoot()
        let fr = (v.drop > 0 ? 1.0 : v.knock != nil ? 8.0 : 6.0) * dt      // hardly any in the air
        if sp <= fr { v.slide = nil; return }
        s.a *= (sp - fr) / sp; s.b *= (sp - fr) / sp
        sp -= fr
        v.path = []
        v.decideAt = max(v.decideAt, now + 400)
        if !fits(v, v.x, v.y) { fitIn(v) }
        var nx = v.x + s.a * dt, ny = v.y + s.b * dt
        if !fits(v, nx, ny) {
            // Off whichever way is shut: bounce on that axis (both, into a corner).
            let hitX = !fits(v, nx, v.y), hitY = !fits(v, v.x, ny)
            if hitX || !hitY { s.a = -s.a * 0.45; nx = v.x }
            if hitY || !hitX { s.b = -s.b * 0.45; ny = v.y }
            if sp > 3 && now - v.bumpAt > 800 { v.bumpAt = now; say(v, Words.t("咚！", "Bonk!"), now) }
        }
        if fits(v, nx, ny), let c = openAt(v, nx, ny) { v.x = nx; v.y = ny; v.cell = c.id; v.z = c.z }
        let f = cellOf(v.cell)?.f ?? 0
        // Into someone: equal weights, some of it lost; hard, they go over.
        for o in views where o !== v && !o.dragging && !(o.drop > 0) && !o.gone && (cellOf(o.cell)?.f ?? 0) == f {
            let dx = o.x - v.x, dy = o.y - v.y, d = (dx * dx + dy * dy).squareRoot()
            if d >= 0.6 || d < 1e-6 { continue }
            let nx1 = dx / d, ny1 = dy / d
            let os = o.slide ?? (a: 0, b: 0)
            let rel = (s.a - os.a) * nx1 + (s.b - os.b) * ny1
            if rel <= 0 { continue }
            let j = rel * (1 + 0.6) / 2
            s.a -= j * nx1; s.b -= j * ny1
            o.slide = (os.a + j * nx1, os.b + j * ny1)
            o.path = []
            o.decideAt = max(o.decideAt, now + 400)
            if rel > 2.5 && o.knock == nil {
                let sx = screenX(nx1, ny1), side = sx < 0 ? -1.0 : 1.0
                o.knock = Knock(side: side, a: 0, v: side * 150, until: 0)
                say(o, Words.t("哎呀！", "Ow!"), now)
            }
        }
        v.slide = s
    }

    /// Which way a tile step goes across the screen (fine pixels): + is right.
    func screenX(_ a: Double, _ b: Double) -> Double {
        renderer.project(room, a * TU, b * TU, 0).x - renderer.project(room, 0, 0, 0).x
    }

    /// A screen speed (fine pixels a second) as tiles a second on the floor.
    func floorSpeed(_ sx: Double, _ sy: Double) -> (a: Double, b: Double) {
        let p0 = renderer.project(room, 0, 0, 0), pa = renderer.project(room, TU, 0, 0), pb = renderer.project(room, 0, TU, 0)
        let ax = pa.x - p0.x, ay = pa.y - p0.y, bx = pb.x - p0.x, by = pb.y - p0.y
        let det = ax * by - bx * ay
        if det == 0 { return (0, 0) }
        return ((sx * by - bx * sy) / det, (ax * sy - sx * ay) / det)
    }

    /// A word in their bubble for a moment (room.js say, as the room window shows it).
    func say(_ v: View, _ text: String, _ now: Double) {
        v.shout = text
        v.shoutUntil = now + 1200
    }

    /// The box a character's drawing stays inside (canvas pixels), helpers and glow included.
    func lookBox(_ L: Look) -> (Int, Int, Int, Int) {
        let z = D(zoom)
        var b = (min(L.x - 48 * z, L.fx * z - 12 * z, L.gx * z - 12 * z), min(L.y - 10 * z, L.gy * z - 8 * z),
                 max(L.x + 76 * z, L.fx * z + 12 * z, L.gx * z + 12 * z), max(L.y + 56 * z, L.fy * z + 8 * z, L.gy * z + 8 * z))
        // Turned (swung up over the head, lying on a side) and the afterimages reach further.
        if L.tilt != nil { b.0 = min(b.0, L.x - 60 * z); b.1 = min(b.1, L.y - 60 * z); b.2 = max(b.2, L.x + 90 * z); b.3 = max(b.3, L.y + 70 * z) }
        for g in L.ghosts { b.0 = min(b.0, g.shot.x - 60 * z); b.1 = min(b.1, g.shot.y - 60 * z); b.2 = max(b.2, g.shot.x + 90 * z); b.3 = max(b.3, g.shot.y + 70 * z) }
        return (Int(jsFloor(b.0)), Int(jsFloor(b.1)), Int(jsCeil(b.2)), Int(jsCeil(b.3)))
    }

    /// The hour the room shows: the settings can hold it at day, dusk or night, or follow the clock.
    func hourOf(_ now: Double) -> Double {
        switch timeOfDay {
        case "day": return 13
        case "dusk": return 18
        case "night": return 22
        default: return D(Calendar.current.component(.hour, from: Date(timeIntervalSince1970: now / 1000)))
        }
    }

    /// What the furniture shows this frame: which stations are in use, a meeting going on.
    func moment(_ now: Double) -> (Int) -> IsoMoment {
        var active = Set<Int>()
        var meeting = false
        for v in views where v.atStation {
            let s = spot(v.spot)
            if let s = s, v.actor.state == "work" || v.actor.state == "wait" { active.insert(s.objIndex) }
            if s?.type == "meeting" { meeting = true }
        }
        let hour = hourOf(now)
        let weather = weatherOf(now)
        let frame = Int(jsFloor(now / 250))
        return { i in IsoMoment(frame: frame, active: active.contains(i), hour: hour, meeting: meeting, weather: weather, now: now) }
    }

    /// The characters as boxes to sort in with the furniture.
    func extras(_ now: Double) -> [(IsoItem, View, Look)] {
        views.map { v in
            let L = look(v, now)
            // Sitting characters keep the box of the tile in front, so the sofa or bed stays behind them. Falling,
            // as high up as they are: over what they are higher than, behind what stands in front of them still.
            let up = !v.dragging && v.drop > 0 ? v.drop : 0
            var it = IsoItem(x0: v.x + 0.15, y0: v.y + 0.15, x1: v.x + 0.85, y1: v.y + 0.85, z0: v.z + 0.02 + up, z1: v.z + 40 + up) { [unowned self] ctx in self.drawView(ctx, v, L) }
            it.key = "a" + v.id
            let z = D(zoom), M = RoomEngine.M
            tagsNow[v.id] = (L.fx * z, L.y + (D(M.H) * 2 - 40) * z, L.fy * z)
            return (it, v, L)
        }
    }

    /// room.js draw(now): the whole picture on `ctx` (width x height), the slow, plain way.
    public func draw(_ ctx: Ctx2D, now: Double) {
        let z = D(zoom)
        ctx.setTransform(1, 0, 0, 1, 0, 0)
        ctx.clearRect(0, 0, D(ctx.width), D(ctx.height))
        let objState = moment(now)
        renderer.drawRoom(ctx, room, z, objState, extras(now).map(\.0) + bugItems(now), last: onTop)
        drawOrbs(ctx, now, z)
        drawUfos(ctx, z, now)
        drawTop(ctx, z, now)
    }

    // A UFO over the room when an AI compacts its context (room.js onFx 'ufo', drawn at the end of draw).
    static let UFO_MS = 6000.0
    /// One sets out from the right now. (Those gone by while nobody was looking are dropped here.)
    public func ufo(now: Double) { ufos = ufos.filter { now - $0 < RoomEngine.UFO_MS } + [now] }
    /// One is crossing now (the frame draws it over the finished picture).
    var flying: Bool { !ufos.isEmpty }
    /// Right to left along the top, bobbing, over everything; past its time it is dropped.
    func drawUfos(_ ctx: Ctx2D, _ z: Double, _ now: Double) {
        ufos.removeAll { now - $0 >= RoomEngine.UFO_MS }
        for start in ufos {
            guard let art = Sprites.fx("ufo", Int(jsFloor(now / 200)) % 2) else { return }
            let t = (now - start) / RoomEngine.UFO_MS
            let x = jsRound((D(width) / z) * (1 - t) - 32 * t) * z
            RoomEngine.paint(ctx, 2 * z, x, jsRound(4 + JSMath.sin(t * 12) * 4) * z, art.groups, -1, art.w)
        }
    }

    // Glowing orbs drifting around the diorama, like dust in neon light.
    /// Returns the device pixel box it drew in (nil when nothing showed).
    @discardableResult func drawOrbs(_ ctx: Ctx2D, _ now: Double, _ z: Double) -> (Int, Int, Int, Int)? {
        var drawn: (Int, Int, Int, Int)? = nil
        let S = Iso.size(room)
        if orbs.isEmpty {
            let cols = ["54,249,255", "194,123,255", "255,62,165", "255,200,120"]
            for i in 0..<9 {
                let x = random() * S.w, y = 20 + random() * (S.h - 60), r = 1.5 + random() * 2.5, p = random() * 6.28, sp = 0.3 + random() * 0.5
                orbs.append((x, y, r, cols[i % cols.count], p, sp))
            }
        }
        // After dark they are fireflies, warm and blinking; by day the neon colours dim to drifting motes.
        let hour = hourOf(now)
        let night = hour >= 18 || hour < 6 || weatherOf(now).map { RoomEngine.nightSkies.contains($0) } ?? false
        ctx.save()
        ctx.globalCompositeOperation = "lighter"
        for (i, o) in orbs.enumerated() {
            let t = now / 1000 * o.sp + o.p
            let x = (o.x + JSMath.sin(t) * 10) * z
            let y = (o.y + JSMath.cos(t * 0.7) * 8) * z
            let c = night ? ["255,226,120", "196,255,140"][i % 2] : o.c
            let k = night ? max(0, JSMath.sin(t * 2.3 + D(i))) : 0.6
            if k < 0.05 { continue }
            let g = ctx.createRadialGradient(x, y, 0, x, y, o.r * 4 * z)
            g.addColorStop(0, "rgba(\(c),\(jsNum(0.55 * k)))")
            g.addColorStop(0.35, "rgba(\(c),\(jsNum(0.18 * k)))")
            g.addColorStop(1, "rgba(\(c),0)")
            ctx.fillStyle = .gradient(g)
            ctx.fillRect(x - o.r * 4 * z, y - o.r * 4 * z, o.r * 8 * z, o.r * 8 * z)
            ctx.fillStyle = .color("rgba(\(c),\(jsNum(0.9 * k)))")
            ctx.fillRect(jsRound(x - z), jsRound(y - z), 2 * z, 2 * z)
            let R = max(o.r * 4 * z, 2 * z)
            let b = (Int(jsFloor(x - R)) - 2, Int(jsFloor(y - R)) - 2, Int(jsCeil(x + R)) + 2, Int(jsCeil(y + R)) + 2)
            drawn = drawn.map { (min($0.0, b.0), min($0.1, b.1), max($0.2, b.2), max($0.3, b.3)) } ?? b
        }
        ctx.restore()
        return drawn
    }

    /// The picture now, after moving everyone along (what the room window shows): on one of `surfaces`
    /// when given (straight to the screen), as an image otherwise.
    public func frame(now: Double, to surfaces: RoomSurfaces? = nil) -> RoomPicture? {
        advance(now: now)
        return picture(now: now, to: surfaces)
    }

    /// The picture now without moving anyone (cached: only what changed is drawn again).
    public func render(now: Double) -> CGImage? { picture(now: now, to: nil)?.image }

    /// Lets go of the picture and all it is drawn with (a few hundred MB for a big room); the next one starts
    /// from scratch, the sprites kept.
    public func forgetPicture() { fast = nil }

    func picture(now: Double, to surfaces: RoomSurfaces?) -> RoomPicture? {
        guard renderer.maker is BitmapMaker else { return nil }
        if fast == nil { fast = FastFrame() }
        return fast!.render(self, now, to: surfaces)
    }

    // ---- Tags (the DOM name plates and bubbles of room.js) ------------------------------------

    /// What a character's bubble says, and its look (Common.bubbleFor, without the focus timer).
    public static func bubbleFor(_ a: RoomActor, now: Double) -> (text: String, kind: String)? {
        if let s = a.say, !s.isEmpty { return (s, "") }
        if a.kind == "user" || a.kind == "resident" { return nil }
        switch a.state {
        case "think": return (Words.t("💭 思考中", "💭 Thinking") + String(repeating: ".", count: 1 + Int(jsFloor(now / 400)) % 3), "")
        case "work": return ("\(a.icon.isEmpty ? "🛠️" : a.icon) \(a.label)".trimmingCharacters(in: .whitespaces), "")
        case "wait": return (Words.t("❗ 等你批准\(a.label.isEmpty ? "" : "：\(a.label)")", "❗ Needs your OK\(a.label.isEmpty ? "" : ": \(a.label)")"), "alert")
        case "done": return (Words.t("✅ 完成！", "✅ Done!"), "success")
        default: return nil
        }
    }

    /// Name plates and bubbles where the last picture put everyone (no bubbles while building).
    public func tags(now: Double) -> [RoomTag] {
        views.compactMap { v in
            guard let p = tagsNow[v.id] else { return nil }
            var b = editing || v.leftAt != nil ? nil : RoomEngine.bubbleFor(v.actor, now: now)
            if let s = v.shout, now < v.shoutUntil, v.leftAt == nil { b = (s, "") }
            return RoomTag(id: v.id, name: v.actor.name, user: v.actor.kind == "user",
                           x: p.x, top: p.top, bottom: p.bottom, bubble: b?.text, bubbleKind: b?.kind ?? "", alpha: fade(v, now))
        }
    }

    // ---- Parcels (room.js onFx 'chest') ------------------------------------------------------

    /// The tile each parcel lies on, so the next one goes elsewhere.
    var parcelCells: [String: Int] = [:]
    /// Where parcel `id` lands for `actor` (or you): a free tile near them that nothing hides
    /// (Iso.parcelSpot), as a point in the picture before zoom. `keep`: the parcels still lying about.
    public func parcelSpot(_ id: String, near actor: String?, keep: Set<String>) -> (x: Double, y: Double)? {
        parcelCells = parcelCells.filter { keep.contains($0.key) }
        let C = Iso.cells(room)
        guard let v = view(actor) ?? views.first(where: { $0.actor.kind == "user" }), v.cell < C.list.count else { return nil }
        let taken = Set(views.map(\.cell)).union(parcelCells.filter { $0.key != id }.values)
        let c = Iso.parcelSpot(room, open, C.list[v.cell], taken)
        parcelCells[id] = c.id
        let p = renderer.project(room, (D(c.x) + 0.5) * TU, (D(c.y) + 0.5) * TU, c.z)
        return (p.x, p.y)
    }

    // ---- Picking a character up (room.js mousedown / mousemove / mouseup) ---------------------

    /// Who is drawn over everything else: carried, or still falling from the pointer.
    var onTop: Set<String> { Set(views.filter { $0.dragging }.map { "a" + $0.id }) }

    /// Pick the character up: they let go of their seat and hang from the pointer (fractions of the picture).
    public func grab(_ id: String, _ fx: Double, _ fy: Double, now: Double = 0) {
        guard !editing, let v = view(id), v.leftAt == nil else { return }
        v.dragging = true
        v.path = []
        v.drop = 0; v.vy = 0; v.fall0 = 0; v.hops = 0      // caught mid-fall: they hang right at the pointer
        v.knock = nil; v.hand = []; v.slide = nil; v.flung = nil; v.sw = nil; v.sway = 0
        // Picked up: a word as they go up (then shaking them gets more: swingStep).
        v.swSaid = now
        if now > 0 {
            let up = [Words.t("咦？", "Huh?"), Words.t("要去哪？", "Where to?"), Words.t("哇，好高！", "So high!"), Words.t("放我下來～", "Put me down~")]
            say(v, up[Int(now) % up.count], now)
        }
        releaseSpot(v)
        carry(id, fx, fy, now: now)
    }

    public func carry(_ id: String, _ fx: Double, _ fy: Double, now: Double = 0) {
        guard let v = view(id), v.dragging else { return }
        v.dragX = fx * D(width)
        v.dragY = fy * D(height)
        // The last tenth of a second of the hand: how fast it was going when let go (drop).
        v.hand.append((v.dragX, v.dragY, now))
        while v.hand.count > 2, now - v.hand[0].t > 100 { v.hand.removeFirst() }
    }

    /// Let go of from the pointer, the first touch of the floor: what they say, and dust when it was hard (room.js landed).
    func landed(_ v: View, _ now: Double) {
        v.shout = [Words.t("唉唷！", "Oof!"), Words.t("咚！", "Bonk!"), Words.t("頭好暈…", "So dizzy…")][Int(now) % 3]
        v.shoutUntil = now + 1600
        if v.vy > 170 || v.knock != nil { v.dustAt = now }
    }

    /// Let go of: they fall at least this far (fine pixels), so it always reads as a fall.
    static let MIN_FALL = 6.0
    static let GRAVITY = 900.0      // fine pixels a second, a second

    /// Where someone let go of with their feet at (hx, hy) (fine pixels) comes down: straight down onto the
    /// first floor under their feet they can stand on (the middle or either side; past furniture in the way),
    /// next to the first furniture when there is only furniture below, or, with no floor below at all, the
    /// floor nearest to their feet on screen.
    func landing(_ hx: Double, _ hy: Double) -> IsoCell? {
        let cells = Iso.cells(room).list
        // Only look where there is floor on screen (let go of outside the room: no scan at all).
        var x0 = Double.infinity, x1 = -Double.infinity, y0 = Double.infinity, y1 = -Double.infinity
        for c in cells {
            let p = renderer.project(room, (D(c.x) + 0.5) * TU, (D(c.y) + 0.5) * TU, c.z)
            x0 = min(x0, p.x - TU - 2); x1 = max(x1, p.x + TU + 2); y0 = min(y0, p.y - TU / 2 - 2); y1 = max(y1, p.y + TU / 2 + 2)
        }
        var blocked: Iso.TileAt? = nil
        if hx + 3 >= x0 && hx - 3 <= x1 {
            var y = max(hy, y0)
            let end = min(y1, D(height) / D(zoom))
            while y <= end {
                // under the middle of their feet and either side (a thin floor corner is not stepped over)
                let hits = [hx, hx - 3, hx + 3].compactMap { renderer.tileAt(room, $0, y) }
                for h in hits { if let c = Iso.cellAt(room, h.x, h.y, h.f), walkable(c.id) { return c } }
                if blocked == nil { blocked = hits.first }
                y += 1
            }
        }
        if let t = blocked { return nearestWalkable(D(t.x), D(t.y), Iso.floorZ(room, t.f)) }
        var best: IsoCell? = nil
        var bestD = Double.infinity
        for c in cells where walkable(c.id) && c.kind != "stair" {
            let p = renderer.project(room, (D(c.x) + 0.5) * TU, (D(c.y) + 0.5) * TU, c.z)
            let d = (p.x - hx) * (p.x - hx) + (p.y - hy) * (p.y - hy)
            if d < bestD { bestD = d; best = c }
        }
        return best
    }

    /// Let go: they fall from where they hang onto the floor below (landing) with a thud.
    public func drop(_ id: String, _ fx: Double, _ fy: Double, now: Double) {
        guard let v = view(id), v.dragging else { return }
        let p = finePoint(fx, fy)
        let hx = p.x, hy = p.y + D(RoomEngine.M.feet) * 2 - 10       // their feet (look's dragging point)
        if let spot = landing(hx, hy) {
            place(v, spot)
            // Straight down: on the tile, slid to right under the hand (as far as the tile goes).
            let o = floorSpeed(hx - feetOf(v).x, 0), m = max(abs(o.a), abs(o.b))
            let k = m > 0.45 ? 0.45 / m : 1
            v.x += o.a * k; v.y += o.b * k
            fitIn(v)
        }
        v.path = []
        v.dragging = false
        // The fall starts where they hung: as high as they were over the landing (a little at least, and
        // longer the farther they have to go), and any sideways (or upward) difference closes up on the way down.
        let land = feetOf(v)
        let gap = land.y - hy
        let dx = hx - land.x
        v.drop = max(RoomEngine.MIN_FALL, gap, (dx * dx + gap * gap).squareRoot() / 2)
        v.fall0 = v.drop
        v.fallDX = dx
        v.fallDY = v.drop - gap
        v.nextWander = now + 6000
        // The hand's speed when it let go (fine pixels a second): they keep going with most of it, so on screen
        // they leave the hand as fast as it moved and gravity bends them down from there. Sideways is over the
        // floor; up the screen is half up into the air, half on into the room; down the screen is mostly out
        // toward you, a little faster down. Over the floor at most 14 tiles a second (slideStep in the air:
        // furniture and walls bounce them back). The word comes on landing (landed).
        let h = v.hand, z = D(zoom)
        let span = h.count > 1 ? (h[h.count - 1].t - h[0].t) / 1000 : 0
        let vx = span > 0.02 ? (h[h.count - 1].x - h[0].x) / z / span : 0, vy = span > 0.02 ? (h[h.count - 1].y - h[0].y) / z / span : 0
        v.hand = []
        let fresh = h.last.map { now - $0.t < 120 } ?? false
        let speed = (vx * vx + vy * vy).squareRoot()
        let sx = vx * 0.8, sy = vy * 0.8
        v.vy = fresh ? min(300, max(-360, sy < 0 ? sy * 0.5 : sy * 0.3)) : 0
        v.hops = 0
        // Flung: knocked over on landing.
        if speed > 380 && fresh { v.knock = Knock(side: vx > 0 ? 1 : vx < 0 ? -1 : v.facing < 0 ? -1 : 1) }
        let fl = fresh ? floorSpeed(sx, sy < 0 ? sy * 0.5 : sy * 0.7) : (a: 0, b: 0)
        let fs = (fl.a * fl.a + fl.b * fl.b).squareRoot(), cap = min(1, 14 / (fs == 0 ? 1 : fs))
        v.slide = fs > 1 ? (fl.a * cap, fl.b * cap) : nil
        v.flung = nil
    }

    /// Whoever is still being carried lands where they hang (the window closed or the drag was cut short).
    public func letGo(now: Double) {
        for v in views where v.dragging { drop(v.id, v.dragX / D(max(1, width)), v.dragY / D(max(1, height)), now: now) }
    }

    /// The bug they are after (for the checks): where it is, and whether it is being swatted now.
    public func chasing(_ id: String, now: Double) -> (x: Double, y: Double, swat: Bool)? {
        guard let b = view(id)?.bug else { return nil }
        return (b.x, b.y, b.swatUntil > now)
    }

    /// Knocked over just now (lying down or getting up).
    public func tumbling(_ id: String) -> Bool { view(id)?.knock != nil }
    /// (For the checks) where the throw has them (not held, not walking a path: the paths' business), all of
    /// them on floor they can stand on (fits): no wall or furniture in them.
    public func clear(_ id: String) -> Bool { view(id).map { $0.dragging || !$0.path.isEmpty || fits($0, $0.x, $0.y) } ?? false }

    /// Standing again with nothing still going on: not knocked over, sliding or swinging, no afterimages left.
    public func settled(_ id: String) -> Bool {
        guard let v = view(id) else { return false }
        return standing(id) && v.knock == nil && v.slide == nil && v.flung == nil && v.sw == nil && v.trail.isEmpty
    }

    /// Back on a tile they can stand on, not carried and not falling.
    public func standing(_ id: String) -> Bool {
        guard let v = view(id) else { return false }
        return !v.dragging && v.drop == 0 && walkable(v.cell)
    }

    /// Everyone's walking state, one line each (what tools/deskart/record-room.js logs).
    public func debugLines() -> [String] {
        views.map { v in
            "pos \(v.id) \(jsNum(v.x)) \(jsNum(v.y)) \(jsNum(v.z)) cell \(v.cell) spot \(v.spot.map(String.init) ?? "null") at \(v.atStation) face \(v.facing) drop \(jsNum(v.drop)) path \(v.path.map { String($0.id) }.joined(separator: ",")) talk \(v.talking) gone \(v.gone)"
        }
    }

    /// Who stands where (for logic checks and the island): id, cell, tile, station spot type.
    public func whereabouts() -> [(id: String, x: Double, y: Double, z: Double, spot: String?, atStation: Bool, gone: Bool)] {
        views.map { v in (v.id, v.x, v.y, v.z, spot(v.spot)?.type, v.atStation, v.gone) }
    }
}

