import Foundation

// iso.js, the room model: zones (layers), tiles, flights of stairs, furniture; what is derived from
// them (walls, facades, walkable cells); blueprints, land and costs; building edits.
// The room is built, not drawn: the player decides the shape and the engine dresses it.
//   zones: what each layer is - height z, materials, and how it is finished:
//     kind 'room' grows walls on its back edges, 'outdoor' and 'street' stay open;
//     thin: a floor on joists over the space below (else a solid brick base to the ground);
//     rails: railing on open edges; lights: fairy lights on them;
//   tiles: [x, y, zone] - one per floor tile.
//   flights: stairs between zones, bottom step first.
//   walls: built by hand, one tile edge at a time: [plane, at, u, f, style].
//   rails: railings, also by hand, one tile edge at a time: [plane, at, u, f].
//   paint: floor styles painted on single tiles, "x,y,f" -> style.

public let STEP_Z = 32.0 // heights come in steps of half a storey

// ---- Data -----------------------------------------------------------------------------

/// A layer. Kept as ordered JSON fields, because a room's identity is its JSON text.
public struct IsoZone {
    public var kv: [(String, JSONV)]
    public init(_ kv: [(String, JSONV)]) { self.kv = kv }
    public subscript(_ k: String) -> JSONV? {
        get { kv.first { $0.0 == k }?.1 }
        set {
            if let i = kv.firstIndex(where: { $0.0 == k }) {
                if let v = newValue { kv[i].1 = v } else { kv.remove(at: i) }
            } else if let v = newValue { kv.append((k, v)) }
        }
    }
    public var name: String { get { self["name"]?.string ?? "" } set { self["name"] = .str(newValue) } }
    public var z: Double { self["z"]?.number ?? 0 }
    public var kind: String? { self["kind"]?.string }
    public var wall: String? { self["wall"]?.string }
    public var floor: String? { self["floor"]?.string }
    public var base: String? { self["base"]?.string }
    public var block: String? { self["block"]?.string }
    public var depth: Double? { self["depth"]?.number }
    public var thin: Bool { self["thin"]?.truthy ?? false }
    public var rails: Bool { self["rails"]?.truthy ?? false }
    public var lights: Bool { self["lights"]?.truthy ?? false }
    public var json: JSONV { .obj(kv) }
}

public struct IsoTile: Equatable { public var x, y, f: Int; public init(_ x: Int, _ y: Int, _ f: Int) { self.x = x; self.y = y; self.f = f } }

public struct IsoFlight: Equatable {
    public var from, to: Int
    public var style: String
    public var cells: [[Int]]
    public var bottom: [Int], top: [Int]
    public var json: JSONV {
        .obj([("from", .num(D(from))), ("to", .num(D(to))), ("style", .str(style)), ("cells", ints2(cells)), ("bottom", ints(bottom)), ("top", ints(top))])
    }
}

public struct IsoObject: Equatable {
    public var type: String
    public var x, y: Int
    public var flip: Bool
    public var f: Int
    public init(type: String, x: Int, y: Int, flip: Bool = false, f: Int = 0) { self.type = type; self.x = x; self.y = y; self.flip = flip; self.f = f }
    public var json: JSONV { .obj([("type", .str(type)), ("x", .num(D(x))), ("y", .num(D(y))), ("flip", .bool(flip)), ("f", .num(D(f)))]) }
}

/// A wall built by hand on one tile edge: [plane, at, u, f, style] - plane 'x' at x = at for y = u,
/// plane 'y' at y = at for x = u; f is the floor it stands on, style its pattern.
public struct IsoWallPiece: Equatable {
    public var plane: String
    public var at, u, f: Int
    public var style: String?
    public init(_ plane: String, _ at: Int, _ u: Int, _ f: Int, _ style: String?) { self.plane = plane; self.at = at; self.u = u; self.f = f; self.style = style }
    public var json: JSONV { .arr([.str(plane), .num(D(at)), .num(D(u)), .num(D(f)), style.map { .str($0) } ?? .null]) }
}

/// A railing put up by hand on one tile edge: [plane, at, u, f].
public struct IsoRailPiece: Equatable {
    public var plane: String
    public var at, u, f: Int
    public init(_ plane: String, _ at: Int, _ u: Int, _ f: Int) { self.plane = plane; self.at = at; self.u = u; self.f = f }
    public var json: JSONV { .arr([.str(plane), .num(D(at)), .num(D(u)), .num(D(f))]) }
}

func ints(_ a: [Int]) -> JSONV { .arr(a.map { .num(D($0)) }) }
func ints2(_ a: [[Int]]) -> JSONV { .arr(a.map(ints)) }
func xyKey(_ x: Int, _ y: Int) -> Int { x &* 1_000_003 &+ y }

public final class IsoRoom {
    public var iso = 5
    public var blueprint: String?
    public var land: Int? { didSet { keyed("land", land != nil) } }
    /// Hand-built walls; nil for a room from before walls were built by hand (derive works them out).
    public var walls: [IsoWallPiece]? = nil { didSet { derived = nil; keyed("walls", walls != nil) } }
    /// Hand-placed railings; nil for a room from before (derive puts them on every open edge of a railed layer).
    public var rails: [IsoRailPiece]? = nil { didSet { derived = nil; keyed("rails", rails != nil) } }
    /// Floor styles painted on single tiles ("x,y,f" -> style), in the order they were painted; nil when none.
    public var paint: [(String, String)]? = nil { didSet { derived = nil; keyed("paint", paint != nil) } }
    public func paintAt(_ k: String) -> String? { paint?.first { $0.0 == k }?.1 }
    /// The order of the room's keys, as a JS object keeps them (a key added later goes last).
    var keys = ["iso", "blueprint", "zones", "tiles", "flights", "door", "objects"]
    func keyed(_ k: String, _ on: Bool) {
        if on { if !keys.contains(k) { keys.append(k) } } else { keys.removeAll { $0 == k } }
    }
    // Any change to what the layout is made of drops the worked-out layout (derive makes it again).
    public var zones: [IsoZone] = [] { didSet { derived = nil } }
    public var tiles: [IsoTile] = [] { didSet { derived = nil } }
    public var flights: [IsoFlight] = [] { didSet { derived = nil } }
    public var door: [Int] = [0, 0] { didSet { derived = nil } }
    public var objects: [IsoObject] = []
    var derived: IsoLayout?
    var cellsCache: IsoCells?
    /// A house going up piece by piece keeps the finished house's frame (not saved), so the picture
    /// does not grow and jump while it builds.
    public var hold: (top: Double, bottom: Double, left: Double, right: Double)? = nil
    public init() {}

    /// JSON.stringify(room).
    public var json: JSONV {
        .obj(keys.compactMap { k -> (String, JSONV)? in
            switch k {
            case "iso": return (k, .num(D(iso)))
            case "blueprint": return (k, blueprint.map { .str($0) } ?? .null)
            case "land": return land.map { (k, .num(D($0))) }
            case "zones": return (k, .arr(zones.map(\.json)))
            case "tiles": return (k, .arr(tiles.map { ints([$0.x, $0.y, $0.f]) }))
            case "flights": return (k, .arr(flights.map(\.json)))
            case "walls": return walls.map { (k, .arr($0.map(\.json))) }
            case "rails": return rails.map { (k, .arr($0.map(\.json))) }
            case "paint": return paint.map { (k, .obj($0.map { ($0.0, .str($0.1)) })) }
            case "door": return (k, ints(door))
            case "objects": return (k, .arr(objects.map(\.json)))
            default: return nil
            }
        })
    }

    /// Becomes a copy of `other` (what Object.assign(r, JSON.parse(snapshot)) does).
    public func take(_ other: IsoRoom) {
        iso = other.iso; blueprint = other.blueprint; land = other.land; walls = other.walls; rails = other.rails; paint = other.paint
        zones = other.zones; tiles = other.tiles; flights = other.flights; door = other.door; objects = other.objects
        keys = other.keys
    }

    /// A room from its saved JSON (as Deskmates stores it).
    public static func from(json v: JSONV) -> IsoRoom {
        let r = IsoRoom()
        var seen: [String] = []
        for (k, val) in v.entries ?? [] {
            if r.keys.contains(k) || ["land", "walls", "rails", "paint"].contains(k), !seen.contains(k) { seen.append(k) }
            switch k {
            case "iso": r.iso = Int(val.number ?? 5)
            case "blueprint": r.blueprint = val.string
            case "land": r.land = val.number.map { Int($0) }
            case "rails":
                r.rails = val.array.map { list in
                    list.compactMap { w in
                        guard let a = w.array, a.count >= 4, let plane = a[0].string, let at = a[1].number, let u = a[2].number, let f = a[3].number else { return nil }
                        return IsoRailPiece(plane, Int(at), Int(u), Int(f))
                    }
                }
            case "paint": r.paint = val.entries.map { $0.compactMap { k, v in v.string.map { (k, $0) } } }
            case "walls":   // a wall needs its edge and floor; a broken entry is dropped
                r.walls = val.array.map { list in
                    list.compactMap { w in
                        guard let a = w.array, a.count >= 4, let plane = a[0].string, let at = a[1].number, let u = a[2].number, let f = a[3].number else { return nil }
                        return IsoWallPiece(plane, Int(at), Int(u), Int(f), a.count > 4 ? a[4].string : nil)
                    }
                }
            case "zones": r.zones = (val.array ?? []).map { IsoZone($0.entries ?? []) }
            case "tiles":      // a tile needs x, y and its zone; shorter entries are dropped instead of trapping
                r.tiles = (val.array ?? []).compactMap { t in let a = (t.array ?? []).map { Int($0.number ?? 0) }; return a.count >= 3 ? IsoTile(a[0], a[1], a[2]) : nil }
            case "flights":
                r.flights = (val.array ?? []).compactMap { fl in
                    func p(_ k: String) -> [Int] { (fl[k]?.array ?? []).map { Int($0.number ?? 0) } }
                    let cells = (fl["cells"]?.array ?? []).map { ($0.array ?? []).map { Int($0.number ?? 0) } }
                    // A flight of stairs needs its cells and both ends as (x, y); a broken one is dropped.
                    guard !cells.isEmpty, cells.allSatisfy({ $0.count >= 2 }), p("bottom").count >= 2, p("top").count >= 2 else { return nil }
                    return IsoFlight(from: Int(fl["from"]?.number ?? 0), to: Int(fl["to"]?.number ?? 0), style: fl["style"]?.string ?? "solid",
                                     cells: cells, bottom: p("bottom"), top: p("top"))
                }
            case "door": let d = (val.array ?? []).map { Int($0.number ?? 0) }; if d.count >= 2 { r.door = d }
            case "objects":
                r.objects = (val.array ?? []).map { o in
                    IsoObject(type: o["type"]?.string ?? "", x: Int(o["x"]?.number ?? 0), y: Int(o["y"]?.number ?? 0), flip: o["flip"]?.truthy ?? false, f: Int(o["f"]?.number ?? 0))
                }
            default: break
            }
        }
        // Keys the JSON did not have still come out (the room always has them), after the ones it had.
        r.keys = seen.filter { k in
            switch k {
            case "land": return r.land != nil
            case "walls": return r.walls != nil
            case "rails": return r.rails != nil
            case "paint": return r.paint != nil
            default: return true
            }
        }
            + ["iso", "blueprint", "zones", "tiles", "flights", "door", "objects"].filter { !seen.contains($0) }
        // Tiles and stairs that point at a zone the room does not have would index out of range later.
        let zones = r.zones.count
        if r.tiles.contains(where: { $0.f < 0 || $0.f >= zones }) { r.tiles = r.tiles.filter { $0.f >= 0 && $0.f < zones } }
        if r.flights.contains(where: { $0.from < 0 || $0.from >= zones || $0.to < 0 || $0.to >= zones }) {
            r.flights = r.flights.filter { $0.from >= 0 && $0.from < zones && $0.to >= 0 && $0.to < zones }
        }
        return r
    }
}

/// [plane, at, from, to, height, facade?, style]: plane 'y' runs along x at y = at (face toward +y),
/// plane 'x' runs along y at x = at (face toward +x). A built wall has its pattern (style); a facade has none.
public struct IsoWall: Equatable {
    public var plane: String
    public var at, from, to: Int
    public var h: Double
    public var facade: Bool
    public var style: String? = nil
    /// `${wall}` in JS.
    var text: String { "\(plane),\(at),\(from),\(to),\(jsNum(h))" + (facade ? ",facade" : ",,\(style ?? "")") }
}

public struct IsoArea {
    public var zone: IsoZone
    public var rects: [[Int]]
    public var walls: [IsoWall]
    public var z: Double { zone.z }
    public var kind: String? { zone.kind }
    public var thin: Bool { zone.thin }
    public var base: String? { zone.base }
    /// The railings standing on this floor's edges (not the zone's own `rails` flag, as in JS).
    public var rails: [IsoRailPiece] = []
    public var lights: Bool { zone.lights }
    public var depth: Double? { zone.depth }
}

public struct TileRef { public let f: Int; public let z: Double }

public final class IsoLayout {
    public let hash: String
    public let id: String
    public let areas: [IsoArea]
    public let flights: [IsoFlight]
    public let door: [Int]
    let at: [Int: [TileRef]]
    let zones: [IsoZone]
    init(hash: String, id: String, areas: [IsoArea], flights: [IsoFlight], door: [Int], at: [Int: [TileRef]], zones: [IsoZone]) {
        self.hash = hash; self.id = id; self.areas = areas; self.flights = flights; self.door = door; self.at = at; self.zones = zones
    }
    public func tilesAt(_ x: Int, _ y: Int) -> [TileRef] { at[xyKey(x, y)] ?? [] }
    /// Heights of the solid things around each tile, for railings and shadows.
    public func higher(_ x: Int, _ y: Int, _ z: Double) -> Bool { tilesAt(x, y).contains { $0.z > z && !zones[$0.f].thin } }
}

public struct IsoCell {
    public var id = 0
    public var x, y: Int
    public var z: Double
    public var f: Int
    public var kind: String
    public var rise: Double = 0
    public var dir = ""
    public var up = 0
    public var span: [Double]? = nil
    public var style = ""
    public var base: Double = 0
    public var from: [Int] = []
    public var to: [Int] = []
    public var json: JSONV {
        var kv: [(String, JSONV)] = [("x", .num(D(x))), ("y", .num(D(y))), ("z", .num(z)), ("f", .num(D(f))), ("kind", .str(kind))]
        if kind == "stair" {
            kv += [("rise", .num(rise)), ("dir", .str(dir)), ("up", .num(D(up))), ("span", .arr((span ?? []).map { .num($0) })), ("style", .str(style)),
                   ("base", .num(base)), ("from", ints(from)), ("to", ints(to))]
        }
        kv.append(("id", .num(D(id))))
        return .obj(kv)
    }
}

public final class IsoCells {
    public internal(set) var list: [IsoCell] = []
    var at: [Int: [Int]] = [:] // "x,y" -> cell ids
    var links: [Int: [Int]] = [:]
    let key: String
    init(key: String) { self.key = key }
    public func at(_ x: Int, _ y: Int) -> [IsoCell] { (at[xyKey(x, y)] ?? []).map { list[$0] } }
}

// ---- Blueprints and blocks --------------------------------------------------------------

/// Blueprints: finished little worlds to start from (shape, materials and furniture). Zones are
/// given as rects; objects as [zone, type, x, y, flip]. Taken from iso.js as JSON, keys in order.
public let BLUEPRINTS: JSONV = try! JSONV.parse(BLUEPRINTS_JSON)
public let BLUEPRINT_ORDER = BLUEPRINTS.entries!.map(\.0)

/// Building by hand, one block at a time: a block is a tile of some kind, half a storey tall.
public let BLOCKS: JSONV = try! JSONV.parse(#"{"brick":{"name":"磚地基","kind":"outdoor","wall":"brick","floor":"stone"},"grass":{"name":"草地","kind":"outdoor","base":"earth","wall":"brick","floor":"grass"},"deck":{"name":"木平台","kind":"outdoor","thin":true,"base":"stilts","rails":true,"wall":"wood","floor":"plank"},"room":{"name":"室內","kind":"room","wall":"cream","floor":"wood"},"loft":{"name":"閣樓","kind":"room","thin":true,"rails":true,"wall":"cream","floor":"wood"},"water":{"name":"水池","kind":"water","wall":"brick","floor":"stone","depth":40}}"#)

/// OBJECTS in JS key order.
public let OBJECT_ORDER: [String] = objectDefs.map(\.0)
public let OBJECTS: [String: IsoObjDef] = Dictionary(uniqueKeysWithValues: objectDefs)

let YARD: Set<String> = ["rock", "streetlamp", "telescope", "planter", "crate", "barrel", "signboard", "watertank", "antenna", "bin",
    "umbrella", "lounger", "surfboard", "tiki", "campfire", "logpile", "lantern", "bench", "mailbox", "fence", "swing",
    "fountain", "well", "birdhouse", "snowman", "gnome", "candycane", "sleigh", "rosearch", "cupid", "lovelock", "bigegg", "bunnystatue", "carrots", "eggcart", "burrow", "birdbath", "dragonhead", "paddles", "raceflag", "pavilion", "bbqgrill", "moongate", "gravestone", "scarecrow", "hauntedtree", "cafesign", "wateringcan", "flowercart", "toro", "tsukubai", "sandcastle", "cooler", "beachtoys", "footshower", "choppingblock", "steamvent"]
// 會亮的放自己一格（不管放地上、掛牆上還是院子）
let LIGHTS: Set<String> = ["lamp", "lavalamp", "candles", "walllamp", "stringlights", "neon", "streetlamp", "lantern", "tiki", "sparklers", "discoball", "djbooth", "glowsticks", "xmaslights", "reindeer", "lanterns", "palacelantern", "candledinner", "heartneon", "yatai", "paperlanterns", "rabbitlantern", "lanternpole", "starfruitlantern", "riverlanterns", "skylantern", "moonlamp", "jackolanterns", "skullcandles", "crystalball", "andon", "toro", "joysticklamp", "stagelight", "toadstoollamp", "plasmalamp", "holokoi", "fiberplant", "mineralcase"]

public let LAND_SIZES = [8, 10, 12]
/// Everyone starts on an 8x8 lawn; the ground can be laid out to 16 across, the first 64 squares free.
public let LAND_START = 8
public let LAND_MAX = 16
public let LAND_FREE = LAND_START * LAND_START

// ---- The engine's model functions -----------------------------------------------------------

public enum Iso {
    public static let TU = DeskArt.TU, SLAB = DeskArt.SLAB, STEP_Z = DeskArt.STEP_Z

    /// Which shelf of the editor a piece is kept on.
    public static func shelfOf(_ type: String) -> String? {
        guard let def = OBJECTS[type] else { return nil }
        return LIGHTS.contains(type) ? "lights" : YARD.contains(type) ? "yard" : def.plant || type == "plant" ? "plants" : def.wall ? "hang" : def.onWater ? "yard" : "furniture"
    }

    /// Split a set of tiles into rects, greedily: widest run first, then as deep as it goes.
    static func toRects(_ tiles: [(Int, Int)]) -> [[Int]] {
        var left = Set(tiles.map { xyKey($0.0, $0.1) })
        var seen = Set<Int>()
        var sorted: [(Int, Int)] = []
        for t in tiles where seen.insert(xyKey(t.0, t.1)).inserted { sorted.append(t) }
        sorted.sort { $0.1 != $1.1 ? $0.1 < $1.1 : $0.0 < $1.0 }
        var rects: [[Int]] = []
        for (x, y) in sorted {
            if !left.contains(xyKey(x, y)) { continue }
            var w = 1
            while left.contains(xyKey(x + w, y)) { w += 1 }
            var d = 1
            while (0..<w).allSatisfy({ left.contains(xyKey(x + $0, y + d)) }) { d += 1 }
            for j in 0..<d { for i in 0..<w { left.remove(xyKey(x + i, y + j)) } }
            rects.append([x, y, w, d])
        }
        return rects
    }

    struct Edge { var plane: String; var at: Int; var u: Int; var h: Double; var facade: Bool; var style: String? = nil }
    /// Merge unit edges into runs along u.
    static func runs(_ edges: [Edge]) -> [IsoWall] {
        var keys: [String] = []
        var groups: [String: (Edge, [Int])] = [:]
        for e in edges {
            let key = "\(e.plane)|\(e.at)|\(e.h)|\(e.facade)|\(e.style ?? "\u{0}")"
            if groups[key] == nil { keys.append(key); groups[key] = (e, []) }
            groups[key]!.1.append(e.u)
        }
        var out: [IsoWall] = []
        for key in keys {
            let (e, us0) = groups[key]!
            let us = us0.sorted()
            var start = us[0]
            for i in 1...us.count {
                if i < us.count && us[i] == us[i - 1] + 1 { continue }
                out.append(IsoWall(plane: e.plane, at: e.at, from: start, to: us[i - 1] + 1, h: e.h, facade: e.facade, style: e.style))
                if i < us.count { start = us[i] }
            }
        }
        return out
    }

    static func hashText(_ room: IsoRoom) -> String {
        JSONV.arr([.arr(room.zones.map(\.json)), .arr(room.tiles.map { ints([$0.x, $0.y, $0.f]) }), .arr(room.flights.map(\.json)), ints(room.door),
                   room.walls.map { .arr($0.map(\.json)) } ?? .null,
                   room.paint.map { .obj($0.map { ($0.0, .str($0.1)) }) } ?? .null, room.rails.map { .arr($0.map(\.json)) } ?? .null]).stringify()
    }

    /// Walls for a room from before they were built by hand, worked out once by the old rule: back
    /// edges of indoor floors, unless the floor carries on, rises behind, or a stair leads off there.
    public static func autoWalls(_ room: IsoRoom) -> [IsoWallPiece] {
        let zones = room.zones
        var at: [Int: [TileRef]] = [:]
        var mine = [[(Int, Int)]](repeating: [], count: zones.count)
        var mineSet = [Set<Int>](repeating: [], count: zones.count)
        for t in room.tiles {
            guard t.f >= 0 && t.f < zones.count else { continue }
            if mineSet[t.f].insert(xyKey(t.x, t.y)).inserted { mine[t.f].append((t.x, t.y)) }
            at[xyKey(t.x, t.y), default: []].append(TileRef(f: t.f, z: zones[t.f].z))
        }
        var stairAt: [Int: [Int]] = [:]
        for fl in room.flights { for c in fl.cells { stairAt[xyKey(c[0], c[1]), default: []] += [fl.from, fl.to] } }
        var out: [IsoWallPiece] = []
        for (f, zn) in zones.enumerated() where zn.kind == "room" {
            for (x, y) in mine[f] {
                for (dx, dy, plane, atv, u) in [(-1, 0, "x", x, y), (0, -1, "y", y, x)] {
                    let nk = xyKey(x + dx, y + dy)
                    let nb = at[nk] ?? []
                    if mineSet[f].contains(nk) || (stairAt[nk] ?? []).contains(f) { continue }
                    if nb.contains(where: { $0.z >= zn.z && !zones[$0.f].thin }) { continue }
                    if nb.contains(where: { $0.z == zn.z && zones[$0.f].kind != "water" }) { continue }
                    out.append(IsoWallPiece(plane, atv, u, f, zn.wall.flatMap { $0.isEmpty ? nil : $0 } ?? "cream"))
                }
            }
        }
        return out
    }
    /// The two tiles an edge lies between.
    static func edgeSides(_ plane: String, _ at: Int, _ u: Int) -> [(Int, Int)] { plane == "x" ? [(at - 1, u), (at, u)] : [(u, at - 1), (u, at)] }
    /// Walls standing on a floor that is still there.
    static func liveWalls(_ room: IsoRoom, _ has: (Int, Int, Int) -> Bool) -> [IsoWallPiece] {
        (room.walls ?? []).filter { w in
            guard let zn = zone(room, w.f), zn.kind != "water" else { return false }
            return edgeSides(w.plane, w.at, w.u).contains { has($0.0, $0.1, w.f) }
        }
    }

    /// Railings for a room from before they were put up by hand: every open edge of a layer marked rails
    /// (which of them show is still worked out as it is drawn).
    public static func autoRails(_ room: IsoRoom) -> [IsoRailPiece] {
        let zones = room.zones
        var mine = [[(Int, Int)]](repeating: [], count: zones.count)
        var mineSet = [Set<Int>](repeating: [], count: zones.count)
        for t in room.tiles where t.f >= 0 && t.f < zones.count {
            if mineSet[t.f].insert(xyKey(t.x, t.y)).inserted { mine[t.f].append((t.x, t.y)) }
        }
        var out: [IsoRailPiece] = []
        for (f, zn) in zones.enumerated() where zn.rails && zn.kind != "water" {
            for (x, y) in mine[f] {
                for (dx, dy, plane, atv, u) in [(-1, 0, "x", x, y), (1, 0, "x", x + 1, y), (0, -1, "y", y, x), (0, 1, "y", y + 1, x)] {
                    if !mineSet[f].contains(xyKey(x + dx, y + dy)) { out.append(IsoRailPiece(plane, atv, u, f)) }
                }
            }
        }
        return out
    }

    /// Everything drawable and walkable, worked out from zones, tiles and flights.
    public static func derive(_ room: IsoRoom) -> IsoLayout {
        if let d = room.derived { return d }
        let hash = hashText(room)
        let zones = room.zones
        var byZone = [[(Int, Int)]](repeating: [], count: zones.count)
        var at: [Int: [TileRef]] = [:]
        for t in room.tiles {
            guard t.f >= 0 && t.f < zones.count else { continue }
            byZone[t.f].append((t.x, t.y))
            at[xyKey(t.x, t.y), default: []].append(TileRef(f: t.f, z: zones[t.f].z))
        }
        func tilesAt(_ x: Int, _ y: Int) -> [TileRef] { at[xyKey(x, y)] ?? [] }
        let built = room.walls ?? autoWalls(room)
        let railed = room.rails ?? autoRails(room)
        var areas: [IsoArea] = []
        for (f, zn) in zones.enumerated() {
            var mineSet = Set<Int>()
            var mine: [(Int, Int)] = []
            for t in byZone[f] where mineSet.insert(xyKey(t.0, t.1)).inserted { mine.append(t) }
            // The walls built on this floor, each in its own pattern (or the floor's, for one not known).
            var edges: [Edge] = []
            if zn.kind != "water" {
                for w in built where w.f == f && edgeSides(w.plane, w.at, w.u).contains(where: { mineSet.contains(xyKey($0.0, $0.1)) }) {
                    edges.append(Edge(plane: w.plane, at: w.at, u: w.u, h: WALL_H, facade: false, style: w.style.flatMap { WALLS[$0] != nil ? $0 : nil } ?? zn.wall))
                }
            }
            let rails = zn.kind == "water" ? [] : railed.filter { rl in rl.f == f && edgeSides(rl.plane, rl.at, rl.u).contains { mineSet.contains(xyKey($0.0, $0.1)) } }
            areas.append(IsoArea(zone: zn, rects: toRects(mine), walls: runs(edges), rails: rails))
        }
        // Facades: the front faces of solid bases, down to whatever floor lies in front. They belong
        // to the zone in front, so wall items there are placed from that zone.
        var facadeEdges = [[Edge]](repeating: [], count: zones.count)
        for (f, zn) in zones.enumerated() {
            if zn.thin || zn.z <= 0 { continue }
            for (x, y) in byZone[f] {
                for (dx, dy, plane, atv, u) in [(1, 0, "x", x + 1, y), (0, 1, "y", y + 1, x)] {
                    let cands = tilesAt(x + dx, y + dy).filter { $0.z < zn.z && !zones[$0.f].thin }
                    var nb: TileRef? = nil
                    for c in cands where nb == nil || c.z > nb!.z { nb = c } // stable sort by z descending, first
                    guard let n = nb, !byZone[f].contains(where: { $0.0 == x + dx && $0.1 == y + dy }) else { continue }
                    facadeEdges[n.f].append(Edge(plane: plane, at: atv, u: u, h: zn.z - n.z, facade: true))
                }
            }
        }
        for f in areas.indices { areas[f].walls += runs(facadeEdges[f]) }
        var id: UInt32 = 5381
        for unit in hash.utf16 { id = (id &* 33) ^ UInt32(unit) }
        let out = IsoLayout(hash: hash, id: String(id, radix: 36), areas: areas, flights: room.flights, door: room.door, at: at, zones: zones)
        room.derived = out
        return out
    }
    public static func layoutOf(_ room: IsoRoom) -> IsoLayout { derive(room) }

    /// A blueprint's zones/tiles/flights, ready to be a room.
    static func fromSpec(_ bp: JSONV, into room: IsoRoom) {
        let zs = bp["zones"]!.array!
        room.zones = zs.map { IsoZone($0.entries!.filter { $0.0 != "rects" }) }
        room.tiles = []
        for (f, z) in zs.enumerated() {
            for r in z["rects"]!.array! {
                let a = r.array!.map { Int($0.number!) }
                for j in 0..<a[3] { for i in 0..<a[2] { room.tiles.append(IsoTile(a[0] + i, a[1] + j, f)) } }
            }
        }
        room.flights = bp["flights"]!.array!.map { fl in
            func p(_ k: String) -> [Int] { fl[k]!.array!.map { Int($0.number!) } }
            return IsoFlight(from: Int(fl["from"]!.number!), to: Int(fl["to"]!.number!), style: fl["style"]!.string!,
                             cells: fl["cells"]!.array!.map { $0.array!.map { Int($0.number!) } }, bottom: p("bottom"), top: p("top"))
        }
        room.door = bp["door"]!.array!.map { Int($0.number!) }
    }

    public static func floorZ(_ room: IsoRoom, _ f: Int) -> Double { f >= 0 && f < room.zones.count ? room.zones[f].z : 0 }
    public static func floorOf(_ room: IsoRoom, _ f: Int) -> IsoZone {
        f >= 0 && f < room.zones.count ? room.zones[f] : IsoZone([("wall", .str("brick")), ("floor", .str("stone"))])
    }
    /// The floor style of one tile: painted on its own, or the storey's.
    public static func tileFloor(_ room: IsoRoom, _ f: Int, _ x: Int, _ y: Int) -> String? {
        room.paintAt("\(x),\(y),\(f)").flatMap { $0.isEmpty ? nil : $0 } ?? floorOf(room, f).floor
    }
    /// Paint one tile (nil, or the storey's own style, clears it). Says whether anything changed.
    @discardableResult public static func paintTile(_ room: IsoRoom, _ x: Int, _ y: Int, _ f: Int, _ id: String?) -> Bool {
        guard let zn = zone(room, f), zn.kind != "water" else { return false }
        let k = "\(x),\(y),\(f)"
        let was = room.paintAt(k)
        let now = id.flatMap { !$0.isEmpty && $0 != zn.floor && FLOORS[$0] != nil ? $0 : nil }
        if was == now { return false }
        var p = room.paint ?? []
        if let now {
            if let i = p.firstIndex(where: { $0.0 == k }) { p[i].1 = now } else { p.append((k, now)) }
        } else { p.removeAll { $0.0 == k } }
        room.paint = p.isEmpty ? nil : p
        return true
    }
    /// A whole storey repainted: the tiles painted on their own there go back to it.
    public static func clearPaint(_ room: IsoRoom, _ f: Int) {
        guard let p = room.paint else { return }
        let keep = p.filter { Int($0.0.split(separator: ",").last ?? "") != f }
        room.paint = keep.isEmpty ? nil : keep
    }

    /// Every place a character can stand: open area tiles and each step of every open flight.
    public static func cells(_ room: IsoRoom) -> IsoCells {
        let L = layoutOf(room)
        if let c = room.cellsCache, c.key == L.id { return c }
        let C = IsoCells(key: L.id)
        func add(_ c0: IsoCell) -> Int {
            var c = c0
            c.id = C.list.count
            C.list.append(c)
            C.at[xyKey(c.x, c.y), default: []].append(c.id)
            return c.id
        }
        // A stair tile takes the place of the floor at its foot; solid steps, built up from the
        // ground, also take any lower floor beneath them.
        func taken(_ x: Int, _ y: Int, _ f: Int) -> Bool {
            L.flights.contains { fl in
                fl.cells.contains { $0[0] == x && $0[1] == y }
                    && (fl.style == "solid" ? L.areas[f].z <= L.areas[fl.from].z : L.areas[f].z >= L.areas[fl.from].z && L.areas[f].z < L.areas[fl.to].z)
            }
        }
        for (f, a) in L.areas.enumerated() {
            if a.kind == "water" { continue }
            for r in a.rects {
                for y in r[1]..<(r[1] + r[3]) { for x in r[0]..<(r[0] + r[2]) where !taken(x, y, f) { _ = add(IsoCell(x: x, y: y, z: a.z, f: f, kind: "floor")) } }
            }
        }
        func floorAt(_ x: Int, _ y: Int, _ f: Int) -> Int? { (C.at[xyKey(x, y)] ?? []).first { C.list[$0].kind == "floor" && C.list[$0].f == f } }
        func link(_ a: Int?, _ b: Int?) {
            guard let a = a, let b = b else { return }
            C.links[a, default: []].append(b)
            C.links[b, default: []].append(a)
        }
        // Side by side at the same height joins, even across areas (terrace to loft).
        for c in C.list {
            for (dx, dy) in [(1, 0), (0, 1)] {
                for o in C.at[xyKey(c.x + dx, c.y + dy)] ?? [] where C.list[o].kind == "floor" && C.list[o].z == c.z { link(c.id, o) }
            }
        }
        for fl in L.flights {
            let z0 = L.areas[fl.from].z
            let z1 = L.areas[fl.to].z
            let n = D(fl.cells.count)
            let rise = (z1 - z0) / (n + 1)
            var prev = floorAt(fl.bottom[0], fl.bottom[1], fl.from)
            // Treads face the way the flight climbs.
            let c0 = fl.cells[0]
            let c1 = fl.cells.count > 1 ? fl.cells[1] : fl.top
            let dir = c1[0] != c0[0] ? "x" : "y"
            let dv = dir == "x" ? c1[0] - c0[0] : c1[1] - c0[1]
            let up = dv > 0 ? 1 : dv < 0 ? -1 : -1
            for (k, cxy) in fl.cells.enumerated() {
                let span = [z0 + ((z1 - z0) * D(k)) / n, z0 + ((z1 - z0) * D(k + 1)) / n]
                let c = add(IsoCell(x: cxy[0], y: cxy[1], z: z0 + rise * D(k + 1), f: fl.from, kind: "stair", rise: rise, dir: dir, up: up, span: span,
                                    style: fl.style, base: fl.style == "solid" ? 0 : z0, from: fl.bottom, to: fl.top))
                link(prev, c)
                prev = c
            }
            link(prev, floorAt(fl.top[0], fl.top[1], fl.to))
        }
        room.cellsCache = C
        return C
    }
    public static func resetCells(_ room: IsoRoom) { room.cellsCache = nil }
    public static func cellAt(_ room: IsoRoom, _ x: Int, _ y: Int, _ f: Int) -> IsoCell? {
        cells(room).at(x, y).first { $0.kind == "floor" && $0.f == f }
    }
    public static func neighbours(_ room: IsoRoom, _ c: IsoCell) -> [IsoCell] { let C = cells(room); return (C.links[c.id] ?? []).map { C.list[$0] } }
    public static func door(_ room: IsoRoom) -> IsoCell? {
        let d = layoutOf(room).door
        return cellAt(room, d[0], d[1], d.count > 2 ? d[2] : 0)
    }

    /// Footprint in tiles, after flipping onto the left wall.
    public static func footprint(_ o: IsoObject) -> (x: Int, y: Int, w: Int, d: Int)? {
        guard let def = OBJECTS[o.type] else { return nil }
        return o.flip ? (o.x, o.y, def.d, def.w) : (o.x, o.y, def.w, def.d)
    }

    /// The wall of area f that holds a wall item at (x, y): flipped items hang on 'x' walls.
    static func wallFor(_ room: IsoRoom, _ f: Int, _ x: Int, _ y: Int, _ flip: Bool, _ w: Int) -> IsoWall? {
        let L = layoutOf(room)
        guard f >= 0 && f < L.areas.count else { return nil }
        return L.areas[f].walls.first { wl in
            flip ? wl.plane == "x" && wl.at == x && y >= wl.from && y + w <= wl.to
                 : wl.plane == "y" && wl.at == y && x >= wl.from && x + w <= wl.to
        }
    }

    public static func canPlace(_ room: IsoRoom, _ type: String, _ x: Int, _ y: Int, _ flip: Bool, _ f: Int, _ ignoreIndex: Int = -1) -> Bool {
        guard let def = OBJECTS[type] else { return false }
        let fp = footprint(IsoObject(type: type, x: x, y: y, flip: flip))!
        if def.wall {
            guard let wall = wallFor(room, f, x, y, flip, def.w), !((def.top ?? 60) > wall.h) else { return false }
            let along = flip ? y : x
            // Wall items may share a stretch of wall when one hangs above the other.
            for (i, o) in room.objects.enumerated() {
                guard let od = OBJECTS[o.type] else { continue }
                if i == ignoreIndex || !od.wall || o.flip != flip || o.f != f { continue }
                if (flip ? o.x : o.y) != (flip ? x : y) { continue }
                if (od.top ?? 60) <= (def.z ?? .nan) || (def.top ?? 60) <= (od.z ?? .nan) { continue }
                let oa = o.flip ? o.y : o.x
                if !(along + def.w <= oa || oa + od.w <= along) { return false }
            }
            return true
        }
        let lay = layoutOf(room)
        for ty in fp.y..<(fp.y + fp.d) {
            for tx in fp.x..<(fp.x + fp.w) {
                let ok = def.onWater
                    ? f >= 0 && f < lay.areas.count && lay.areas[f].kind == "water" && lay.tilesAt(tx, ty).contains { $0.f == f }
                    : cellAt(room, tx, ty, f) != nil
                if !ok { return false }
            }
        }
        for (i, o) in room.objects.enumerated() {
            guard let od = OBJECTS[o.type] else { continue }
            if i == ignoreIndex || od.wall || od.flat != def.flat || o.f != f { continue }
            let g = footprint(o)!
            if !(fp.x + fp.w <= g.x || g.x + g.w <= fp.x || fp.y + fp.d <= g.y || g.y + g.d <= fp.y) { return false }
        }
        return true
    }

    /// Tiles under a deck where one of its posts stands (matching stiltPosts), by height of the deck.
    static func postTiles(_ room: IsoRoom) -> [(Int, Int, Double)] {
        var out: [(Int, Int, Double)] = []
        for a in layoutOf(room).areas {
            if !a.thin || a.base != "stilts" { continue }
            for r in a.rects {
                let (x0, y0, w, d) = (r[0], r[1], r[2], r[3])
                var cols: [Int] = []
                var x = 0
                while x <= w { cols.append(min(x, w - 1)); x += 2 }
                cols.append(w - 1)
                for x in cols { out.append((x0 + x, y0 + d - 1, a.z)) }
                var y = 0
                while y < d { out.append((x0 + w - 1, y0 + y, a.z)); y += 2 }
            }
        }
        return out
    }

    /// Walkable cells (ids), with furniture taken out.
    public static func walkable(_ room: IsoRoom) -> Set<Int> {
        var blocked = Set<Int>()
        for (x, y, z) in postTiles(room) {
            for c in cells(room).at(x, y) where c.kind == "floor" && c.z < z { blocked.insert(c.id) }
        }
        for o in room.objects {
            guard let def = OBJECTS[o.type], !def.wall, !def.flat else { continue }
            let fp = footprint(o)!
            for y in fp.y..<(fp.y + fp.d) { for x in fp.x..<(fp.x + fp.w) { if let c = cellAt(room, x, y, o.f) { blocked.insert(c.id) } } }
        }
        return Set(cells(room).list.filter { !blocked.contains($0.id) }.map(\.id))
    }

    /// Where a parcel lands near a mate: an open floor tile within three steps, not theirs nor anyone
    /// else's (taken), best with nothing nearer the viewer to hide it (furniture, a post or a higher
    /// floor on the tile in front), then the nearest. As parcelSpot in iso.js.
    /// Something nearer the viewer would hide a little thing on this tile: furniture, a post or a higher
    /// floor on the tiles in front, two rows deep (parcelSpot; the room's ladybug). As hiddenTile in iso.js.
    public static func hiddenTile(_ room: IsoRoom, _ open: Set<Int>, _ c: IsoCell) -> Bool {
        let C = cells(room)
        return [(1, 0), (0, 1), (1, 1), (2, 1), (1, 2), (2, 2)].contains { dx, dy in
            C.at(c.x + dx, c.y + dy).contains { o in o.z > c.z + 4 || (o.kind == "floor" && o.z == c.z && !open.contains(o.id)) }
        }
    }
    public static func parcelSpot(_ room: IsoRoom, _ open: Set<Int>, _ from: IsoCell, _ taken: Set<Int> = []) -> IsoCell {
        var seen: [Int: Int] = [from.id: 0]
        var queue = [from]
        var best: IsoCell?
        var bestScore = Int.max
        var i = 0
        while i < queue.count {
            let c = queue[i]; i += 1
            let d = seen[c.id]!
            if c.kind == "floor" && c.id != from.id && !taken.contains(c.id) {
                let score = d + (hiddenTile(room, open, c) ? 10 : 0)
                if score < bestScore { best = c; bestScore = score }
            }
            if d < 3 { for o in neighbours(room, c) where seen[o.id] == nil && open.contains(o.id) { seen[o.id] = d + 1; queue.append(o) } }
        }
        return best ?? from
    }

    public struct Spot { public var type: String; public var cell, x, y, f, facing: Int; public var sit: [Double]?; public var objIndex: Int }
    public static func stationSpots(_ room: IsoRoom) -> [Spot] {
        let open = walkable(room)
        var spots: [Spot] = []
        for (index, o) in room.objects.enumerated() {
            guard let def = OBJECTS[o.type], let stations = def.stations else { continue }
            for st in stations {
                let x = o.x + (o.flip ? st.dy : st.dx)
                let y = o.y + (o.flip ? st.dx : st.dy)
                // The tile in front can belong to another layer at the same height.
                let z = floorZ(room, o.f)
                guard let c = cellAt(room, x, y, o.f) ?? cells(room).at(x, y).first(where: { $0.kind == "floor" && $0.z == z }), open.contains(c.id) else { continue }
                var facing = o.flip ? -1 : 1
                if st.dx >= def.w { facing = o.flip ? 1 : -1 }
                let sit = def.sit.map { o.flip ? [$0[1], $0[0], $0[2]] : $0 }
                spots.append(Spot(type: def.station ?? "", cell: c.id, x: x, y: y, f: c.f, facing: facing, sit: sit, objIndex: index))
            }
        }
        return spots
    }

    /// A fresh room from a blueprint, furnished on every layer.
    public static func generateRoom(_ id: String = "shop") -> IsoRoom {
        let known = BLUEPRINTS[id] != nil
        let bp = BLUEPRINTS[id] ?? BLUEPRINTS["shop"]!
        let room = IsoRoom()
        room.blueprint = known ? id : "shop"
        fromSpec(bp, into: room)
        room.walls = autoWalls(room)
        for o in bp["objects"]!.array! {
            let a = o.array!
            let f = Int(a[0].number!), type = a[1].string!, x = Int(a[2].number!), y = Int(a[3].number!)
            let flip = a.count > 4 ? a[4].truthy : false
            if canPlace(room, type, x, y, flip, f) { room.objects.append(IsoObject(type: type, x: x, y: y, flip: flip, f: f)) }
        }
        resetCells(room)
        return room
    }

    // ---- Land and costs ----------------------------------------------------------------
    // Everyone starts on an 8x8 lawn. The ground is the player's own to shape: any square of it can be
    // taken away (a hole), and more laid beside it, one square at a time, up to 16 across. The first
    // 64 squares are free (more for those who drew a bigger plot back when plots came from the recruit
    // machine); each one past that costs priceOf("land").
    public static func extentOf(_ room: IsoRoom) -> (w: Int, d: Int) {
        var w = 0, d = 0
        for t in room.tiles { w = max(w, t.x + 1); d = max(d, t.y + 1) }
        return (w, d)
    }
    /// How far across the ground reaches, at least the starting plot.
    public static func landOf(_ room: IsoRoom) -> Int {
        let e = extentOf(room)
        return max(e.w, e.d, LAND_START)
    }
    /// The squares of ground: every column with something standing in it, in the order first seen.
    static func landCols(_ room: IsoRoom) -> [(Int, Int)] {
        var seen = Set<Int>()
        return room.tiles.compactMap { seen.insert(xyKey($0.x, $0.y)).inserted ? ($0.x, $0.y) : nil }
    }
    public static func landCount(_ room: IsoRoom) -> Int { Set(room.tiles.map { xyKey($0.x, $0.y) }).count }
    /// Squares that cost nothing: the starting 64, or the plot drawn from the recruit machine before.
    public static func landFree(_ owned: [String] = []) -> Int { owned.contains("land:12") ? 144 : owned.contains("land:10") ? 100 : LAND_FREE }
    /// Everything moved by (dx, dy): ground, stairs, furniture, walls and the door.
    static func shiftRoom(_ room: IsoRoom, _ dx: Int, _ dy: Int) {
        if dx == 0 && dy == 0 { return }
        func mv(_ c: [Int]) -> [Int] { [c[0] + dx, c[1] + dy] }
        room.tiles = room.tiles.map { IsoTile($0.x + dx, $0.y + dy, $0.f) }
        room.flights = room.flights.map { fl in var f = fl; f.cells = fl.cells.map(mv); f.bottom = mv(fl.bottom); f.top = mv(fl.top); return f }
        for i in room.objects.indices { room.objects[i].x += dx; room.objects[i].y += dy }
        if let ws = room.walls { room.walls = ws.map { w in var v = w; if w.plane == "x" { v.at += dx; v.u += dy } else { v.at += dy; v.u += dx }; return v } }
        room.door = mv(room.door)
    }
    /// Ground laid behind or left of the plot: everything moves over so the corner stays at 0,0.
    static func settle(_ room: IsoRoom) {
        guard let mx = room.tiles.map(\.x).min(), let my = room.tiles.map(\.y).min() else { return }
        shiftRoom(room, -mx, -my)
    }
    static func isLawn(_ zn: IsoZone?) -> Bool {
        guard let zn = zn else { return false }
        return zn.z == 0 && zn.base == "earth" && zn.kind == "outdoor" && !zn.thin
    }
    static func zone(_ room: IsoRoom, _ f: Int) -> IsoZone? { f >= 0 && f < room.zones.count ? room.zones[f] : nil }
    /// Lawn on every free column of the plot.
    static func fillLawn(_ room: IsoRoom, _ n: Int) {
        let f = zoneFor(room, "grass", 0)
        let used = Set(room.tiles.map { xyKey($0.x, $0.y) })
        for y in 0..<n { for x in 0..<n where !used.contains(xyKey(x, y)) { room.tiles.append(IsoTile(x, y, f)) } }
    }
    /// Move to a plot of n x n; nil when it worked, else why not.
    public static func setLand(_ room: IsoRoom, _ n: Int) -> String? {
        func out(_ x: Int, _ y: Int) -> Bool { x >= n || y >= n }
        if room.tiles.contains(where: { out($0.x, $0.y) && !isLawn(zone(room, $0.f)) }) { return Words.t("外圍還有蓋好的東西，先拆掉才能換小塊的地", "Something is still built near the edge. Remove it before switching to a smaller plot") }
        if room.objects.contains(where: { o in let fp = footprint(o)!; return out(fp.x + fp.w - 1, fp.y + fp.d - 1) }) { return Words.t("外圍還有家具或植物，先收起來才能換小塊的地", "Furniture or plants are still near the edge. Put them away before switching to a smaller plot") }
        room.tiles = room.tiles.filter { !out($0.x, $0.y) }
        room.land = n
        fillLawn(room, n)
        tidy(room)
        return nil
    }
    /// Which block a layer is made of, for its price.
    public static func blockOf(_ zn: IsoZone) -> String {
        if let b = zn.block, !b.isEmpty { return b }
        if zn.kind == "water" { return "water" }
        if zn.thin { return zn.kind == "room" ? "loft" : "deck" }
        if zn.kind == "room" { return "room" }
        return zn.base == "earth" ? "grass" : "brick"
    }
    public static func roomCost(_ room: IsoRoom, _ priceOf: (String) -> Double, free: Double = Double(LAND_FREE)) -> Double {
        var total = max(0, D(landCount(room)) - free) * priceOf("land")
        for t in room.tiles {
            guard let zn = zone(room, t.f), !isLawn(zn) else { continue }
            let blocks = zn.thin || zn.kind == "water" ? 1 : max(1, jsRound(zn.z / STEP_Z))
            total += priceOf("block:\(blockOf(zn))") * blocks
        }
        for fl in room.flights { total += fl.style == "spiral" ? priceOf("block:spiral") : priceOf("block:stairs") * D(fl.cells.count) }
        for o in room.objects { total += priceOf("obj:\(o.type)") }
        total += D(room.walls?.count ?? 0) * priceOf("wallpiece")
        return total
    }
    public static func needsOf(_ room: IsoRoom) -> [String] {
        var need: [String] = []
        var seen = Set<String>()
        func add(_ s: String) { if seen.insert(s).inserted { need.append(s) } }
        for t in room.tiles {
            guard let zn = zone(room, t.f) else { continue }
            if isLawn(zn) { if zn.floor != "grass" { add("floor:\(zn.floor ?? "undefined")") }; continue }
            add("block:\(blockOf(zn))")
            add("floor:\(zn.floor ?? "undefined")")
            if let w = zn.wall, !w.isEmpty { add("wall:\(w)") }
        }
        for fl in room.flights { add(fl.style == "spiral" ? "block:spiral" : "block:stairs") }
        for o in room.objects { add("obj:\(o.type)") }
        for w in room.walls ?? [] { if let s = w.style, !s.isEmpty { add("wall:\(s)") } }
        for (_, id) in room.paint ?? [] { add("floor:\(id)") }
        return need
    }
    /// A blueprint built on an n x n square of ground: the design, and lawn on the rest.
    public static func blueprintRoom(_ id: String, _ n: Int = LAND_START) -> IsoRoom {
        blueprintRoom(id, cols: (0..<(n * n)).map { ($0 % n, $0 / n) })
    }
    /// A blueprint built on the ground a room has now (every square of it, lawn where the design leaves it).
    public static func blueprintRoom(_ id: String, ground: IsoRoom) -> IsoRoom { blueprintRoom(id, cols: landCols(ground)) }
    static func blueprintRoom(_ id: String, cols: [(Int, Int)]) -> IsoRoom {
        let room = generateRoom(id)
        room.land = nil
        let f = zoneFor(room, "grass", 0)
        var used = Set(landCols(room).map { xyKey($0.0, $0.1) })
        for (x, y) in cols where used.insert(xyKey(x, y)).inserted { room.tiles.append(IsoTile(x, y, f)) }
        room.walls = autoWalls(room)
        room.rails = autoRails(room)
        tidy(room)
        return room
    }
    /// A new player's plot: an 8x8 lawn with a desk, a server, books, a bell, a sofa and coffee under a tree.
    public static func starterRoom() -> IsoRoom {
        let room = IsoRoom()
        room.blueprint = nil
        room.walls = []
        room.keys = ["iso", "blueprint", "zones", "tiles", "flights", "walls", "door", "objects"]
        room.door = [7, 7]
        fillLawn(room, 8)
        room.zones[0].name = "草地"
        resetCells(room)
        for (type, x, y) in [("desk", 1, 1), ("server", 3, 1), ("bookshelf", 5, 1), ("table", 2, 4), ("bell", 5, 4), ("sofa", 1, 6),
                             ("coffee", 4, 6), ("plant", 0, 3), ("tree", 7, 0), ("bush", 6, 6), ("pine", 0, 0)] {
            if canPlace(room, type, x, y, false, 0) { room.objects.append(IsoObject(type: type, x: x, y: y, flip: false, f: 0)) }
        }
        resetCells(room)
        return room
    }

    // ---- Screen geometry -----------------------------------------------------------------
    /// Room canvas in fine pixels: world (0, 0, 0) lands at origin().
    public static func bounds(_ room: IsoRoom) -> (top: Double, bottom: Double, left: Double, right: Double) {
        let L = layoutOf(room)
        var top = 0.0, bottom = 0.0, left = 0.0, right = 0.0
        for a in L.areas {
            let walls = a.walls.filter { !$0.facade }
            // (JS tests the area's rails list here, which is always truthy.)
            let tall = !walls.isEmpty ? walls.map(\.h).max()! + 3 : 16.0
            // How far below the ground this area is drawn (as slabSprite draws it): a tank of water
            // goes down its whole depth and a bed of sand under it, bare earth a little deeper than a plate.
            let deep = (a.depth ?? 0) == 0 ? 40 : a.depth!
            let under = a.kind == "water" ? max(SLAB, deep + SLAB - a.z) : a.base == "earth" && !a.thin && !(a.z > 0) ? SLAB + 6 : SLAB
            for r in a.rects {
                let (x, y, w, d) = (D(r[0]), D(r[1]), D(r[2]), D(r[3]))
                top = max(top, a.z + tall - ((x + y) * TU) / 2)
                bottom = max(bottom, ((x + w + y + d) * TU) / 2 + under)
                left = max(left, (y + d - x) * TU)
                right = max(right, (x + w - y) * TU)
            }
        }
        // Furniture and plants stand taller than the walls around them.
        for o in room.objects {
            if let def = OBJECTS[o.type] { top = max(top, floorZ(room, o.f) + max(def.h, def.top ?? 0) - (D(o.x + o.y) * TU) / 2) }
        }
        if let h = room.hold { return (max(jsCeil(top) + 6, h.top), max(bottom, h.bottom), max(left, h.left), max(right, h.right)) }
        return (jsCeil(top) + 6, bottom, left, right)
    }
    public static func size(_ room: IsoRoom) -> (w: Double, h: Double) { let b = bounds(room); return (b.left + b.right + 40, b.top + b.bottom + 24) }
    public static func origin(_ room: IsoRoom) -> (x: Double, y: Double) { let b = bounds(room); return (b.left + 20, b.top + 12) }
    public static func project(_ room: IsoRoom, _ x: Double, _ y: Double, _ z: Double, origin o: (x: Double, y: Double)? = nil) -> (x: Double, y: Double) {
        let o = o ?? origin(room)
        return (o.x + x - y, o.y + (x + y) / 2 - z)
    }

    // ---- Building -----------------------------------------------------------------------
    /// The tile under a screen point (fine px) on the plane z.
    public static func pick(_ room: IsoRoom, _ fx: Double, _ fy: Double, _ z: Double) -> (x: Int, y: Int) {
        let o = origin(room)
        let sx = fx - o.x
        let s2 = (fy - o.y + z) * 2
        return (Int(jsFloor((s2 + sx) / 2 / TU)), Int(jsFloor((s2 - sx) / 2 / TU)))
    }
    static func tileIndex(_ room: IsoRoom, _ x: Int, _ y: Int, _ f: Int) -> Int { room.tiles.firstIndex { $0.x == x && $0.y == y && $0.f == f } ?? -1 }

    /// Whether laying ground at (x, y) would take the plot wider than `max` across, either way. A plot
    /// already wider (laid before the team's level capped it) keeps what it has, but grows no further.
    public static func growsPast(_ room: IsoRoom, _ x: Int, _ y: Int, _ max: Int) -> Bool {
        guard !room.tiles.isEmpty else { return false }
        let xs = room.tiles.map(\.x), ys = room.tiles.map(\.y)
        func span(_ v: Int, _ list: [Int]) -> Int { Swift.max(v, list.max()!) - Swift.min(v, list.min()!) + 1 }
        let w = span(xs[0], xs), d = span(ys[0], ys), w2 = span(x, xs), d2 = span(y, ys)
        return (w2 > w && w2 > max) || (d2 > d && d2 > max)
    }

    /// Lay a floor tile of zone f at (x, y). A solid floor buries any lower floor in its column.
    public static func addTile(_ room: IsoRoom, _ x: Int, _ y: Int, _ f: Int) -> String? {
        guard let zn = zone(room, f) else { return Words.t("沒有這一層", "No such level") }
        if tileIndex(room, x, y, f) >= 0 { return nil }
        let xs = [x] + room.tiles.map(\.x), ys = [y] + room.tiles.map(\.y)
        if xs.max()! - xs.min()! >= LAND_MAX || ys.max()! - ys.min()! >= LAND_MAX {
            return Words.t("地最大 \(LAND_MAX)×\(LAND_MAX)，這邊鋪不出去了", "The ground can be \(LAND_MAX)×\(LAND_MAX) at most: it can't go further this way")
        }
        let column = room.tiles.filter { $0.x == x && $0.y == y }
        if column.contains(where: { room.zones[$0.f].z > zn.z && !room.zones[$0.f].thin }) { return Words.t("上面有實心的地基，蓋不進去", "A solid foundation above is in the way") }
        room.tiles = room.tiles.filter { !($0.x == x && $0.y == y && (room.zones[$0.f].z == zn.z || (!zn.thin && room.zones[$0.f].z < zn.z))) }
        room.tiles.append(IsoTile(x, y, f))
        settle(room)
        tidy(room)
        return nil
    }

    static func stairsClash(_ room: IsoRoom, _ cells: [[Int]], _ ends: [[Int]]) -> String? {
        let steps = Set(room.flights.flatMap { $0.cells.map { xyKey($0[0], $0[1]) } })
        let landings = Set(room.flights.flatMap { [xyKey($0.bottom[0], $0.bottom[1]), xyKey($0.top[0], $0.top[1])] })
        if cells.contains(where: { steps.contains(xyKey($0[0], $0[1])) }) { return Words.t("這裡已經有樓梯了", "There are stairs here already") }
        if cells.contains(where: { landings.contains(xyKey($0[0], $0[1])) }) || ends.contains(where: { steps.contains(xyKey($0[0], $0[1])) }) { return Words.t("會擋住另一座樓梯的上下口", "That would block the end of another staircase") }
        return nil
    }

    public struct TileAt { public var x, y, f: Int; public init(_ x: Int, _ y: Int, _ f: Int) { self.x = x; self.y = y; self.f = f } }

    public static func addFlight(_ room: IsoRoom, _ a: TileAt, _ b: TileAt) -> String? {
        guard let za = zone(room, a.f)?.z, let zb = zone(room, b.f)?.z, za != zb else { return Words.t("樓梯要連接兩個不同高度的地方", "Stairs join two places at different heights") }
        if tileIndex(room, a.x, a.y, a.f) < 0 || tileIndex(room, b.x, b.y, b.f) < 0 { return Words.t("樓梯兩端都要是地板", "Both ends of the stairs need floor") }
        let (lo, hi) = za < zb ? (a, b) : (b, a)
        if lo.x != hi.x && lo.y != hi.y { return Words.t("樓梯要走直線：兩端要在同一排", "Stairs run straight: both ends must be in one row") }
        let n = abs(hi.x - lo.x) + abs(hi.y - lo.y) - 1
        let dz = abs(zb - za)
        if n < 1 || dz / D(n + 1) > STEP_Z { return Words.t("太陡了：這個高度至少要隔 \(jsNum(jsCeil(dz / STEP_Z))) 格", "Too steep: this height needs at least \(jsNum(jsCeil(dz / STEP_Z))) tiles between") }
        let dx = (hi.x - lo.x).signum(), dy = (hi.y - lo.y).signum()
        let cells = (0..<n).map { [lo.x + dx * ($0 + 1), lo.y + dy * ($0 + 1)] }
        if let clash = stairsClash(room, cells, [[lo.x, lo.y], [hi.x, hi.y]]) { return clash }
        let from = room.zones[lo.f]
        let style = !from.thin && from.kind != "room" ? "solid" : "open"
        room.flights.append(IsoFlight(from: lo.f, to: hi.f, style: style, cells: cells, bottom: [lo.x, lo.y], top: [hi.x, hi.y]))
        tidy(room)
        return nil
    }

    @discardableResult public static func removeFlightAt(_ room: IsoRoom, _ x: Int, _ y: Int) -> Bool {
        let before = room.flights.count
        room.flights = room.flights.filter { !$0.cells.contains { $0[0] == x && $0[1] == y } }
        if room.flights.count != before { tidy(room) }
        return room.flights.count != before
    }

    /// After an edit: drop stairs whose ends are gone or too steep, furniture that no longer fits,
    /// and keep the street door on a real tile.
    public static func tidy(_ room: IsoRoom) {
        resetCells(room)
        func has(_ x: Int, _ y: Int, _ f: Int) -> Bool { tileIndex(room, x, y, f) >= 0 }
        if room.walls != nil { room.walls = liveWalls(room, has) }
        if let rl = room.rails {
            room.rails = rl.filter { r in
                guard let zn = zone(room, r.f), zn.kind != "water" else { return false }
                return edgeSides(r.plane, r.at, r.u).contains { has($0.0, $0.1, r.f) }
            }
        }
        if let p = room.paint {
            let keep = p.filter { k, id in
                let n = k.split(separator: ",").map { Int($0) }
                guard n.count == 3, let x = n[0], let y = n[1], let f = n[2], FLOORS[id] != nil, let zn = zone(room, f), zn.kind != "water" else { return false }
                return has(x, y, f)
            }
            room.paint = keep.isEmpty ? nil : keep
        }
        room.flights = room.flights.filter { fl in
            has(fl.bottom[0], fl.bottom[1], fl.from) && has(fl.top[0], fl.top[1], fl.to)
                && abs(room.zones[fl.to].z - room.zones[fl.from].z) / (fl.style == "spiral" ? 5 : D(fl.cells.count + 1)) <= STEP_Z + 1
        }
        resetCells(room)
        let objs = room.objects
        room.objects = objs.enumerated().filter { canPlace(room, $0.element.type, $0.element.x, $0.element.y, $0.element.flip, $0.element.f, $0.offset) }.map(\.element)
        if !has(room.door[0], room.door[1], 0) {
            let zs = room.tiles.filter { $0.f == 0 }
            var best: IsoTile? = nil
            for t in zs where best == nil || t.x + t.y > best!.x + best!.y { best = t } // stable sort, first of the highest
            if let t = best { room.door = [t.x, t.y] }
        }
        resetCells(room)
    }

    // ---- Blocks -------------------------------------------------------------------------
    /// The open layer for this kind of block at height z, made if need be.
    public static func zoneFor(_ room: IsoRoom, _ id: String, _ z: Double) -> Int {
        let b = BLOCKS[id] ?? BLOCKS["brick"]!
        let bKind = b["kind"]?.string, bThin = b["thin"]?.truthy ?? false, bBase = b["base"]?.string ?? "", bWall = b["wall"]?.string
        if let found = room.zones.firstIndex(where: { zn in
            zn.z == z && (zn.block == id || ((zn.block ?? "").isEmpty && zn.kind == bKind && zn.thin == bThin && (zn.base ?? "") == bBase && (zn.kind != "room" || zn.wall == bWall)))
        }) { return found }
        var kv = b.entries!.filter { $0.0 != "name" }
        kv += [("name", .str("\(b["name"]!.string!) \(jsNum(z / STEP_Z / 2 + 1))F")), ("z", .num(z)), ("block", .str(id))]
        room.zones.append(IsoZone(kv))
        return room.zones.count - 1
    }

    /// A block face under a screen point, or a stair step.
    public struct BlockHit {
        public var x, y: Int
        public var f: Int = 0
        public var z: Double
        public var face: String? = nil
        public var stair: IsoCell? = nil
        public var ground = false
        public var score = 0.0
        public init(x: Int, y: Int, f: Int = 0, z: Double, face: String? = nil, stair: IsoCell? = nil, ground: Bool = false) {
            self.x = x; self.y = y; self.f = f; self.z = z; self.face = face; self.stair = stair; self.ground = ground
        }
    }
    public static func pickBlock(_ room: IsoRoom, _ fx: Double, _ fy: Double) -> BlockHit? {
        let o = origin(room)
        func inside(_ pts: [(Double, Double)]) -> Bool {
            var hit = false
            var j = pts.count - 1
            for i in 0..<pts.count {
                let (xi, yi) = pts[i], (xj, yj) = pts[j]
                if (yi > fy) != (yj > fy) && fx < ((xj - xi) * (fy - yi)) / (yj - yi) + xi { hit = !hit }
                j = i
            }
            return hit
        }
        func P(_ x: Int, _ y: Int, _ z: Double) -> (Double, Double) { let p = project(room, D(x) * TU, D(y) * TU, z, origin: o); return (p.x, p.y) }
        var best: BlockHit? = nil
        func consider(_ h: BlockHit, _ score: Double) { if best == nil || score > best!.score { var hh = h; hh.score = score; best = hh } }
        for t in room.tiles {
            guard let zn = zone(room, t.f) else { continue }
            let (x, y, f) = (t.x, t.y, t.f)
            let z = zn.z
            let low = zn.kind == "water" ? z - (zn.depth ?? 40) : zn.thin ? z - SLAB : min(-SLAB, z - STEP_Z)
            let score = D(x + y) * 1000 + z
            if inside([P(x, y, z), P(x + 1, y, z), P(x + 1, y + 1, z), P(x, y + 1, z)]) { consider(BlockHit(x: x, y: y, f: f, z: z, face: "top"), score + 2) }
            if inside([P(x, y + 1, z), P(x + 1, y + 1, z), P(x + 1, y + 1, low), P(x, y + 1, low)]) { consider(BlockHit(x: x, y: y, f: f, z: z, face: "left"), score + 1) }
            if inside([P(x + 1, y, z), P(x + 1, y + 1, z), P(x + 1, y + 1, low), P(x + 1, y, low)]) { consider(BlockHit(x: x, y: y, f: f, z: z, face: "right"), score + 1) }
        }
        for c in cells(room).list where c.kind == "stair" {
            if inside([P(c.x, c.y, c.z), P(c.x + 1, c.y, c.z), P(c.x + 1, c.y + 1, c.z), P(c.x, c.y + 1, c.z)]) {
                consider(BlockHit(x: c.x, y: c.y, z: c.z, stair: c), D(c.x + c.y) * 1000 + c.z + 3)
            }
        }
        return best
    }

    /// Where a new block would go for a face: on top, or beside it at the same height.
    public static func blockTarget(_ hit: BlockHit?) -> (x: Int, y: Int, z: Double)? {
        guard let hit = hit, hit.stair == nil else { return nil }
        if hit.face == "top" { return (hit.x, hit.y, hit.z + STEP_Z) }
        if hit.face == "left" { return (hit.x, hit.y + 1, hit.z) }
        return (hit.x + 1, hit.y, hit.z)
    }

    public static func placeBlock(_ room: IsoRoom, _ id: String, _ t0: (x: Int, y: Int, z: Double)?) -> String? {
        guard var t = t0 else { return Words.t("這裡放不了", "It can't go here") }
        if t.z > 8 * STEP_Z { return Words.t("太高了", "Too high") }
        if BLOCKS[id]?["kind"]?.string == "water" && t.z > 0 { t.z = 0 }
        // Railings are put up by hand: a new deck or loft comes without, whatever the layer says.
        if room.rails == nil { room.rails = autoRails(room) }
        return addTile(room, t.x, t.y, zoneFor(room, id, t.z))
    }

    /// Take away one block: a solid stack gets one block shorter; a deck, loft or pool goes. Nil when
    /// done, else why not.
    @discardableResult public static func removeBlock(_ room: IsoRoom, _ hit: BlockHit?) -> String? {
        guard let hit = hit else { return nil }
        if hit.stair != nil { removeFlightAt(room, hit.x, hit.y); return nil }
        let zn = room.zones[hit.f]
        let i = tileIndex(room, hit.x, hit.y, hit.f)
        if i < 0 { return nil }
        if isLawn(zn) && landCount(room) <= 1 { return Words.t("至少要留一格地", "At least one square of ground has to stay") }
        room.tiles.remove(at: i)
        if !zn.thin && zn.kind != "water" && zn.z > STEP_Z { room.tiles.append(IsoTile(hit.x, hit.y, zoneFor(room, blockOf(zn), zn.z - STEP_Z))) }
        // Nothing left standing here: paving or a block goes back to lawn; the lawn itself leaves a hole.
        if !isLawn(zn) && !room.tiles.contains(where: { $0.x == hit.x && $0.y == hit.y }) { room.tiles.append(IsoTile(hit.x, hit.y, zoneFor(room, "grass", 0))) }
        settle(room)
        tidy(room)
        return nil
    }

    // ---- Walls, one tile edge at a time ---------------------------------------------------------
    /// A tile edge to build a wall on: { plane, at, u, f } and the tile (x, y) it was found from.
    public struct WallEdge: Equatable {
        public var plane: String
        public var at, u, f, x, y: Int
        public init(plane: String, at: Int, u: Int, f: Int, x: Int, y: Int) { self.plane = plane; self.at = at; self.u = u; self.f = f; self.x = x; self.y = y }
    }
    public static func wallIndex(_ room: IsoRoom, _ e: WallEdge) -> Int {
        (room.walls ?? []).firstIndex { $0.plane == e.plane && $0.at == e.at && $0.u == e.u && $0.f == e.f } ?? -1
    }
    public static func railIndex(_ room: IsoRoom, _ e: WallEdge) -> Int {
        (room.rails ?? []).firstIndex { $0.plane == e.plane && $0.at == e.at && $0.u == e.u && $0.f == e.f } ?? -1
    }
    /// A railing on edge e: put up, or taken down if one is there.
    public static func toggleRail(_ room: IsoRoom, _ e: WallEdge?) -> String? {
        guard let e = e else { return Words.t("指到地板的邊才能放欄杆", "Point at the edge of a floor to put up a railing") }
        if zone(room, e.f)?.kind == "water" { return Words.t("水池邊放不了欄杆", "A railing can't go on the edge of a pool") }
        if room.rails == nil { room.rails = autoRails(room) }
        let i = railIndex(room, e)
        if i >= 0 { room.rails!.remove(at: i) } else { room.rails!.append(IsoRailPiece(e.plane, e.at, e.u, e.f)) }
        tidy(room)
        return nil
    }
    /// A wall of `style` on edge e: put up, or taken down if that same wall is there, or repainted.
    public static func toggleWall(_ room: IsoRoom, _ e: WallEdge?, _ style: String) -> String? {
        guard let e = e else { return Words.t("指到地板的邊才能蓋牆", "Point at the edge of a floor to build a wall") }
        if WALLS[style] == nil { return Words.t("先選一種牆", "Pick a wall first") }
        if room.walls == nil { room.walls = autoWalls(room) }
        let i = wallIndex(room, e)
        if i >= 0 && room.walls![i].style == style { room.walls!.remove(at: i) }
        else if i >= 0 { room.walls![i] = IsoWallPiece(e.plane, e.at, e.u, e.f, style) }
        else { room.walls!.append(IsoWallPiece(e.plane, e.at, e.u, e.f, style)) }
        tidy(room)
        return nil
    }

    public enum Plan { case plan(lo: TileAt, hi: TileAt, cell: [Int]?, from: Int?), error(String) }

    /// Stairs put down on a floor tile next to higher ground climb to it.
    public static func stairPlan(_ room: IsoRoom, _ hit: BlockHit?) -> Plan {
        guard let hit = hit, hit.stair == nil else { return .error(Words.t("這裡已經有樓梯了", "There are stairs here already")) }
        if hit.ground { return .error(Words.t("樓梯要放在地板上，旁邊要有比較高的地方", "Stairs go on a floor with something higher next to it")) }
        func floorAt(_ x: Int, _ y: Int, _ below: Double) -> IsoTile? {
            var best: IsoTile? = nil
            for t in room.tiles where t.x == x && t.y == y && room.zones[t.f].kind != "water" && room.zones[t.f].z < below {
                if best == nil || room.zones[t.f].z > room.zones[best!.f].z { best = t }
            }
            return best
        }
        var tile: (x: Int, y: Int, f: Int, z: Double)
        var dirs: [(Int, Int)]
        if hit.face == "top" {
            tile = (hit.x, hit.y, hit.f, hit.z)
            dirs = [(-1, 0), (0, -1), (1, 0), (0, 1)]
        } else {
            let (dx, dy) = hit.face == "left" ? (0, 1) : (1, 0)
            guard let t = floorAt(hit.x + dx, hit.y + dy, hit.z) else { return .error(Words.t("高台前面要有比較低的地板", "There must be lower floor in front of the raised level")) }
            tile = (t.x, t.y, t.f, room.zones[t.f].z)
            dirs = [(-dx, -dy)]
        }
        var why = Words.t("旁邊要有比較高的地方，樓梯才有地方爬", "Stairs need something higher next to them to climb")
        for (dx, dy) in dirs {
            var hiT: IsoTile? = nil
            for t in room.tiles where t.x == tile.x + dx && t.y == tile.y + dy && room.zones[t.f].kind != "water" && room.zones[t.f].z > tile.z {
                if hiT == nil || room.zones[t.f].z < room.zones[hiT!.f].z { hiT = t }
            }
            guard let hiTile = hiT else { continue }
            let hz = room.zones[hiTile.f].z
            for n in 1...8 {
                guard let lo = floorAt(tile.x - dx * n, tile.y - dy * n, hz) else { why = Words.t("樓梯底下要有地板可以落腳", "The foot of the stairs needs floor to stand on"); break }
                if (hz - room.zones[lo.f].z) / D(n + 1) > STEP_Z { why = Words.t("太高了，樓梯前面要留更多地板", "Too high: leave more floor in front of the stairs"); continue }
                return .plan(lo: TileAt(lo.x, lo.y, lo.f), hi: TileAt(hiTile.x, hiTile.y, hiTile.f), cell: nil, from: nil)
            }
        }
        return .error(why)
    }

    /// A spiral stair fits in one tile beside higher ground and climbs up to five storeys.
    public static func spiralPlan(_ room: IsoRoom, _ hit: BlockHit?) -> Plan {
        guard let hit = hit, hit.stair == nil else { return .error(Words.t("這裡已經有樓梯了", "There are stairs here already")) }
        if hit.ground || hit.face != "top" { return .error(Words.t("旋轉樓梯要放在地板頂面上，旁邊要有比較高的地方", "Spiral stairs go on top of a floor with something higher next to it")) }
        let T = (x: hit.x, y: hit.y, f: hit.f, z: hit.z)
        func zAt(_ x: Int, _ y: Int, _ pred: (Double) -> Bool) -> [IsoTile] {
            room.tiles.filter { $0.x == x && $0.y == y && room.zones[$0.f].kind != "water" && pred(room.zones[$0.f].z) }
        }
        var hi: IsoTile? = nil
        var hd = (0, 0)
        for (dx, dy) in [(-1, 0), (0, -1), (1, 0), (0, 1)] {
            var t: IsoTile? = nil
            for c in zAt(T.x + dx, T.y + dy, { $0 > T.z && $0 - T.z <= 5 * STEP_Z }) where t == nil || room.zones[c.f].z < room.zones[t!.f].z { t = c }
            if let t = t, hi == nil || room.zones[t.f].z < room.zones[hi!.f].z { hi = t; hd = (dx, dy) }
        }
        guard let hiT = hi else { return .error(Words.t("旁邊要有比較高的地方（最多五層）", "There must be something higher next to it (five levels at most)")) }
        // The way in: the opposite side first, then either side.
        for (dx, dy) in [(-hd.0, -hd.1), (hd.1, hd.0), (-hd.1, -hd.0)] {
            if let lo = zAt(T.x + dx, T.y + dy, { $0 == T.z }).first {
                return .plan(lo: TileAt(lo.x, lo.y, lo.f), hi: TileAt(hiT.x, hiT.y, hiT.f), cell: [T.x, T.y], from: T.f)
            }
        }
        return .error(Words.t("旋轉樓梯旁邊要有同高的地板可以走進去", "Spiral stairs need floor at the same height beside them to step in from"))
    }
    public static func placeSpiral(_ room: IsoRoom, _ hit: BlockHit?) -> String? {
        guard case .plan(let lo, let hi, let cell?, _) = spiralPlan(room, hit) else {
            if case .error(let e) = spiralPlan(room, hit) { return e }
            return nil
        }
        if let clash = stairsClash(room, [cell], [[lo.x, lo.y], [hi.x, hi.y]]) { return clash }
        let fl = IsoFlight(from: lo.f, to: hi.f, style: "spiral", cells: [cell], bottom: [lo.x, lo.y], top: [hi.x, hi.y])
        room.flights.append(fl)
        tidy(room)
        // JS asks whether that very flight survived tidy; flights are only ever filtered, and no
        // other flight can equal it (it would clash), so it survived when it is still the last one.
        return room.flights.last == fl ? nil : Words.t("這裡蓋不了旋轉樓梯", "Spiral stairs can't be built here")
    }
    public static func placeStairs(_ room: IsoRoom, _ hit: BlockHit?) -> String? {
        switch stairPlan(room, hit) {
        case .error(let e): return e
        case .plan(let lo, let hi, _, _): return addFlight(room, lo, hi)
        }
    }
}
