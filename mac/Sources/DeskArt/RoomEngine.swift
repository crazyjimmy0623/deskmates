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
    public var name: String          // with ⭐ in front for the user, as room.js shows it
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
    static let TOOLBAR_H = 34.0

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
    static let POSE_SPEED: [String: Double] = ["command": 220, "game": 260, "type": 180, "read": 600, "paint": 400, "dance": 300, "rest": 160, "sleep": 1400, "wait": 250, "done": 200, "walk": 110]
    static let POSE_FRAMES: [String: Int] = ["walk": 4, "rest": 8]

    // ---- What the island hands in ----------------------------------------------------------
    /// Coins in hand.
    public var coins: () -> Int = { 0 }
    /// Everything unlocked (catalog ids: obj:desk, wall:brick, ...; land:10 / land:12 from before still count for free ground).
    public var owned: () -> [String] = { [] }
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
    var hint = ""
    var note = ""
    var said = ""
    var eraseKey = ""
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
    var buildHintKey = ""          // the storey a floor / wall click would repaint
    var paint: [String: String] = [:]  // the style in hand on the floor / wall shelves
    // Sparks (RoomSparks.swift) and a blueprint going up piece by piece.
    var bits: [Bit] = []
    var bitsAt = 0.0
    var assembling: Assembly? = nil
    var later: [() -> Void] = []       // the page's setTimeout(…, 0): after the island call is done

    final class View {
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
        var nextWander: Double
        var decideAt = 0.0
        var talking = false, moving = false, gone = false
        var talkTarget: String? = nil
        var talkUntil = 0.0
        // Picked up with the mouse (room.js drag): hangs from the pointer, at dragX/dragY canvas pixels.
        var dragging = false
        var dragX = 0.0, dragY = 0.0
        var shout: String? = nil      // what they say on landing
        var shoutUntil = 0.0
        let born: Double
        var leftAt: Double? = nil     // no longer in the list: fading out, then dropped
        init(_ actor: RoomActor, _ c: IsoCell, _ now: Double) {
            id = actor.id; self.actor = actor; cell = c.id; x = D(c.x); y = D(c.y); z = c.z; nextWander = now + 2000; born = now
        }
    }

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

    /// The biggest zoom that fits a card of maxW x maxH points (with the room page's toolbar).
    func maxZoom() -> Int {
        let S = Iso.size(room)
        guard let lim = limit else { return 4 }
        let fitH = Int(jsFloor((lim.h - RoomEngine.TOOLBAR_H) * dpr / S.h))
        let fitW = Int(jsFloor(lim.w * dpr / S.w))
        return max(1, min(4, min(fitH, fitW)))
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
            v.vy += 300 * dt
            v.drop = max(0, v.drop - v.vy * dt)
            if v.drop == 0 {
                v.vy = 0
                if v.fall0 > 0 { v.decideAt = now + 400 }      // landed from the pointer: a moment before heading off
                v.fall0 = 0
            }
        }
        if !v.dragging && v.fall0 == 0 && now >= v.decideAt {      // (not while falling from the pointer)
            decide(v, now)
            v.decideAt = now + 400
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
        if v.actor.state == "leaving" && v.path.isEmpty, let d = door(), v.cell == d.id { v.gone = true }
        v.moving = moving
    }

    /// The stations the room has furniture for (what Actors.stationsHere hands out).
    public var stations: Set<String> { Set(room.objects.compactMap { OBJECTS[$0.type]?.station }) }

    /// What the light depends on (the hour the room shows and the weather): when it changes the picture's light jumps.
    public func lightKey(now: Double) -> String { "\(hourOf(now))|\(IsoRenderer.weatherFor(weatherSetting, now) ?? "")" }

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
        ctx.save()
        ctx.translate(x, y)
        ctx.save()
        if facing < 0 { let t = ctx.getTransform(); ctx.setTransform(-1, 0, 0, 1, D(M.W) * unit + t.e, t.f) }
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
        var helperFrame: Int
        var key: String
        var alpha = 1.0
    }
    func look(_ v: View, _ now: Double) -> Look {
        let a = v.actor
        let z = D(zoom)
        var (pose, frame) = RoomEngine.poseFor(a, moving: v.moving, dragging: v.dragging, now: now, atStation: v.atStation)
        if v.talking && !v.moving && !v.dragging {
            pose = "rest"
            frame = Int(jsFloor(now / 300)) % 2
        }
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
        let key = "\(alpha)|\(a.skin)|\(a.accessory ?? "")|\(a.hue.map(String.init) ?? a.id)|\(pose)|\(frame)|\(v.facing)|\(x)|\(y)|\(f.x)|\(fy)|\(g.x)|\(g.y)|\(v.gone)|\(air)|\(min(a.helpers, 3))|\(a.helpers > 0 ? hf % 2 : 0)"
        return Look(pose: pose, frame: frame, x: x, y: y, fx: f.x, fy: fy, gx: g.x, gy: g.y, helperFrame: hf, key: key, alpha: alpha)
    }

    /// Let go of in the air: how far they still are from the landing on the way down (fine pixels).
    func fallOffset(_ v: View) -> (x: Double, y: Double) {
        guard !v.dragging, v.fall0 > 0, v.drop > 0 else { return (0, 0) }
        let k = v.drop / v.fall0        // 1 where they were let go, 0 on the ground
        return (v.fallDX * k, v.fallDY * k)
    }

    func drawView(_ ctx: Ctx2D, _ v: View, _ L: Look) {
        let a = v.actor
        let z = D(zoom)
        let u = 2 * z
        let base = v.gone ? 0.4 : 1.0
        if v.gone || L.alpha < 1 { ctx.globalAlpha = base * L.alpha }
        if !v.dragging && !(v.fall0 > 0 && v.drop > 0) {
            // A soft contact shadow (not in the air: carried, or falling from the pointer).
            ctx.fillStyle = .color("rgba(20,10,30,0.28)")
            ctx.beginPath()
            ctx.ellipse(L.gx * z, L.gy * z, 9 * z, 4 * z, 0, 0, PI * 2)
            ctx.fill()
        }
        // Helpers stand beside their owner, typing away.
        for i in 0..<max(0, min(a.helpers, 3)) {
            let side = i % 2 == 1 ? 1.0 : -1.0
            let off = (18 + jsFloor(D(i) / 2) * 14) * z * side
            RoomEngine.drawMini(ctx, u, L.x + off, L.y + 2 * z, a, "command", (L.helperFrame + i) % 2, side > 0 ? -1 : 1)
            if L.alpha < 1 { ctx.globalAlpha = base * L.alpha }
        }
        RoomEngine.drawMini(ctx, u, L.x, L.y, a, L.pose, L.frame, v.facing)
        ctx.globalAlpha = 1
    }

    /// The box a character's drawing stays inside (canvas pixels), helpers and glow included.
    func lookBox(_ L: Look) -> (Int, Int, Int, Int) {
        let z = D(zoom)
        return (Int(jsFloor(min(L.x - 48 * z, L.fx * z - 12 * z, L.gx * z - 12 * z))), Int(jsFloor(min(L.y - 10 * z, L.gy * z - 8 * z))),
                Int(jsCeil(max(L.x + 76 * z, L.fx * z + 12 * z, L.gx * z + 12 * z))), Int(jsCeil(max(L.y + 56 * z, L.fy * z + 8 * z, L.gy * z + 8 * z))))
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
        let weather = IsoRenderer.weatherFor(weatherSetting, now)
        let frame = Int(jsFloor(now / 250))
        return { i in IsoMoment(frame: frame, active: active.contains(i), hour: hour, meeting: meeting, weather: weather, now: now) }
    }

    /// The characters as boxes to sort in with the furniture.
    func extras(_ now: Double) -> [(IsoItem, View, Look)] {
        views.map { v in
            let L = look(v, now)
            // Sitting characters keep the box of the tile in front, so the sofa or bed stays behind them.
            var it = IsoItem(x0: v.x + 0.15, y0: v.y + 0.15, x1: v.x + 0.85, y1: v.y + 0.85, z0: v.z + 0.02, z1: v.z + 40) { [unowned self] ctx in self.drawView(ctx, v, L) }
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
        renderer.drawRoom(ctx, room, z, objState, extras(now).map(\.0), last: onTop)
        drawOrbs(ctx, now, z)
        drawTop(ctx, z, now)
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
        let night = hour >= 18 || hour < 6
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

    func picture(now: Double, to surfaces: RoomSurfaces?) -> RoomPicture? {
        guard renderer.maker is BitmapMaker else { return nil }
        if fast == nil { fast = FastFrame() }
        return fast!.render(self, now, to: surfaces)
    }

    // ---- Tags (the DOM name plates and bubbles of room.js) ------------------------------------

    static func mmss(_ ms: Double) -> String { "\(Int(jsFloor(ms / 60000))):\(String(format: "%02d", Int(jsFloor(jsMod(ms, 60000) / 1000))))" }

    /// What a character's bubble says, and its look (Common.bubbleFor, without the focus timer).
    public static func bubbleFor(_ a: RoomActor, now: Double) -> (text: String, kind: String)? {
        if let s = a.say, !s.isEmpty { return (s, "") }
        if a.kind == "user" || a.kind == "resident" { return nil }
        switch a.state {
        case "think": return (Words.t("💭 思考中", "💭 Thinking") + String(repeating: ".", count: 1 + Int(jsFloor(now / 400)) % 3), "")
        case "work": return ("\(a.icon.isEmpty ? "🛠️" : a.icon) \(a.label)".trimmingCharacters(in: .whitespaces), "")
        case "wait": return (Words.t("❗ 等你批准\(a.label.isEmpty ? "" : "：\(a.label)")", "❗ Needs your OK\(a.label.isEmpty ? "" : ": \(a.label)")"), "alert")
        case "done": return (Words.t("✨ 完成！", "✨ Done!"), "success")
        default: return nil
        }
    }

    /// Name plates and bubbles where the last picture put everyone (no bubbles while building).
    public func tags(now: Double) -> [RoomTag] {
        views.compactMap { v in
            guard let p = tagsNow[v.id] else { return nil }
            var b = editing || v.leftAt != nil ? nil : RoomEngine.bubbleFor(v.actor, now: now)
            if let s = v.shout, now < v.shoutUntil, v.leftAt == nil { b = (s, "") }
            return RoomTag(id: v.id, name: v.actor.kind == "user" ? "⭐ \(v.actor.name)" : v.actor.name, user: v.actor.kind == "user",
                           x: p.x, top: p.top, bottom: p.bottom, bubble: b?.text, bubbleKind: b?.kind ?? "", alpha: fade(v, now))
        }
    }

    // ---- Picking a character up (room.js mousedown / mousemove / mouseup) ---------------------

    /// Who is drawn over everything else: carried, or still falling from the pointer.
    var onTop: Set<String> { Set(views.filter { $0.dragging || ($0.fall0 > 0 && $0.drop > 0) }.map { "a" + $0.id }) }

    /// Pick the character up: they let go of their seat and hang from the pointer (fractions of the picture).
    public func grab(_ id: String, _ fx: Double, _ fy: Double) {
        guard !editing, let v = view(id), v.leftAt == nil else { return }
        v.dragging = true
        v.path = []
        v.drop = 0; v.vy = 0; v.fall0 = 0      // caught mid-fall: they hang right at the pointer
        releaseSpot(v)
        carry(id, fx, fy)
    }

    public func carry(_ id: String, _ fx: Double, _ fy: Double) {
        guard let v = view(id), v.dragging else { return }
        v.dragX = fx * D(width)
        v.dragY = fy * D(height)
    }

    /// Let go of: they fall at least this far (fine pixels), so it always reads as a fall.
    static let MIN_FALL = 6.0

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
        if let spot = landing(hx, hy) { place(v, spot) }
        v.path = []
        v.dragging = false
        // The fall starts where they hung: as high as they were over the landing (a little at least, and
        // longer the farther they have to go), and any sideways (or upward) difference closes up on the way down.
        let land = feetOf(v)
        let gap = land.y - hy
        let dx = hx - land.x
        v.drop = max(RoomEngine.MIN_FALL, gap, (dx * dx + gap * gap).squareRoot() / 2)
        v.vy = 0
        v.fall0 = v.drop
        v.fallDX = dx
        v.fallDY = v.drop - gap
        v.nextWander = now + 6000
        v.shout = [Words.t("唉唷！", "Ouch!"), Words.t("咚！", "Thud!"), Words.t("頭好暈…", "So dizzy…")][Int(now) % 3]
        v.shoutUntil = now + 1600
    }

    /// Whoever is still being carried lands where they hang (the window closed or the drag was cut short).
    public func letGo(now: Double) {
        for v in views where v.dragging { drop(v.id, v.dragX / D(max(1, width)), v.dragY / D(max(1, height)), now: now) }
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

