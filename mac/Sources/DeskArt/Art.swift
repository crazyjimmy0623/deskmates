import CoreGraphics
import Foundation

/// src/shared/art.js: the game's pictures, PNG files under src/art, and src/art/manifest.js, which
/// says what each one holds (furniture, characters' parts, effects). A picture is read the first
/// time it is needed and kept.
public enum Art {
    /// Where src/art is: $DESKMATES_ART, the app's Resources/art, or found going up from the working
    /// folder or from the program (the checker and the tests run inside the repo).
    public static var directory: URL? = findDirectory()

    static func findDirectory() -> URL? {
        let fm = FileManager.default
        func holds(_ u: URL) -> Bool { fm.fileExists(atPath: u.appendingPathComponent("manifest.js").path) }
        if let env = ProcessInfo.processInfo.environment["DESKMATES_ART"], holds(URL(fileURLWithPath: env)) { return URL(fileURLWithPath: env) }
        if let r = Bundle.main.resourceURL?.appendingPathComponent("art"), holds(r) { return r }
        var starts = [URL(fileURLWithPath: fm.currentDirectoryPath)]
        if let exe = Bundle.main.executableURL { starts.append(exe.deletingLastPathComponent()) }
        for start in starts {
            var dir = start.standardizedFileURL
            for _ in 0..<10 {
                let u = dir.appendingPathComponent("src/art")
                if holds(u) { return u }
                let up = dir.deletingLastPathComponent()
                if up.path == dir.path { break }
                dir = up
            }
        }
        return nil
    }

    /// An object's entry: picture size and anchor, which parts of the moment it depends on, and
    /// pick: the picture for each combination of those (see art.js).
    struct ObjectArt {
        let file: String
        let w: Int, h: Int
        let ax: Double, ay: Double
        let reads: [String]
        let pick: [Int]
        let glows: [[IsoGlow]]
    }
    struct Manifest {
        var weathers: [String] = []
        var objects: [String: ObjectArt] = [:]
        var cast = Cast()
        var terrain = Terrain()
        /// Pictures outside the game (art.js ui): name -> file, dx, dy.
        var ui: [String: (file: String, dx: Int, dy: Int)] = [:]
    }

    /// Terrain (art.js terrain): one sheet of pictures painted in the reference colours of one colour
    /// list. A decal is a picture put down at (dx, dy) from a point; a face picture is a pattern in
    /// wall units (picture, u of its first column, z of its top row).
    struct Terrain {
        var sheet = ""
        var size = 16
        var colours: [String] = []
        var refs: [UInt32] = []
        var images: [(x: Int, y: Int, w: Int, h: Int)] = []
        var decals: [(img: Int, dx: Int, dy: Int)] = []
        /// Per tile of a plot (y * size + x): the decals there, in order.
        var floors: [String: [[Int]]] = [:]
        var ground: [String: [[Int]]] = [:]
        var weather: [String: [[Int]]] = [:]
        /// A wall's pattern, how often it repeats along the wall, and the pixels past the end of a wall
        /// of each length (in tiles).
        var walls: [String: (face: [Int], period: Int, over: [Int: [Int]])] = [:]
        var decor: [String: [[Int]]] = [:]
        var vines: [String: [Int: [Int]]] = [:]
        /// kind -> shape -> colouring -> (picture, x, y of it in the shape, shape's width, height)
        var pieces: [String: [[[Int]]]] = [:]
        var sky: [String: Int] = [:]
    }
    struct TerrainImage { let w: Int, h: Int; let px: [Int16] }

    /// A colour a part's palette entry stands for: fixed, one of the colours named by a skin or a
    /// mate ("@c.skin"), the shade, dark or lite of one, or a see-through one over another.
    indirect enum Expr {
        case colour(String), name(String), shade(Expr), dark(Expr), lite(Expr), over(Expr, Expr)

        static func from(_ v: Any?) -> Expr? {
            if let s = v as? String { return s.hasPrefix("@") ? .name(String(s.dropFirst())) : .colour(s) }
            guard let a = v as? [Any], let f = a.first as? String, a.count >= 2, let x = from(a[1]) else { return nil }
            switch f {
            case "shade": return .shade(x)
            case "dark": return .dark(x)
            case "lite": return .lite(x)
            case "over": return a.count >= 3 ? from(a[2]).map { .over(x, $0) } : nil
            default: return nil
            }
        }
    }
    /// One palette entry of a part: the colour its pixels are painted (nil: none, they only belong to
    /// a rect), whether it glows, and which of the part's rects its pixels belong to (-1: none).
    struct Entry { let expr: Expr?; let lit: Bool; let rect: Int }
    /// A part of a character or an effect (see art.js): its picture as palette entries (0: nothing),
    /// where it sits, and its rects' colours; box is where its own pixels reach, without the edge.
    struct CastPart {
        let x: Int, y: Int, w: Int, h: Int
        let px: [UInt8]
        let pal: [Entry]
        let box: [Int]
        let rects: [(expr: Expr, lit: Bool)]
    }
    struct GameAnim { let w, h, x, y, top: Int; let ms: [Int] }
    struct Cast {
        var sheet = ""
        var images: [(x: Int, y: Int, w: Int, h: Int, refs: [UInt32])] = []
        var parts: [String: [Any]] = [:]
        var fx: [String: [[String]]] = [:]
        var game: [String: (file: String, anims: [String: GameAnim])] = [:]
        var pictures: [String: String] = [:]
    }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var loaded: Manifest?
    nonisolated(unsafe) private static var images: [String: PngImage] = [:]

    static func read(_ name: String) -> [UInt8]? {
        guard let dir = directory, let d = FileManager.default.contents(atPath: dir.appendingPathComponent(name).path) else {
            NSLog("Deskmates art: %@ is missing", name)
            return nil
        }
        return [UInt8](d)
    }

    static func manifest() -> Manifest {
        lock.lock(); defer { lock.unlock() }
        if let m = loaded { return m }
        var m = Manifest()
        if let b = read("manifest.js"), let text = String(bytes: b, encoding: .utf8),
           let a = text.range(of: "/*json*/"), let z = text.range(of: "/*end*/", options: .backwards), a.upperBound <= z.lowerBound,
           let root = try? JSONSerialization.jsonObject(with: Data(text[a.upperBound..<z.lowerBound].utf8)) as? [String: Any] {
            m.weathers = root["weathers"] as? [String] ?? []
            for (type, any) in root["objects"] as? [String: Any] ?? [:] {
                guard let e = any as? [String: Any] else { continue }
                let num = { (k: String) -> Double in (e[k] as? NSNumber)?.doubleValue ?? 0 }
                let glows = (e["glows"] as? [[[Any]]] ?? []).map { list in
                    list.map { g in
                        IsoGlow(x: (g[0] as? NSNumber)?.doubleValue ?? 0, y: (g[1] as? NSNumber)?.doubleValue ?? 0, r: (g[2] as? NSNumber)?.doubleValue ?? 0,
                                c: g[3] as? String ?? "", pool: ((g[4] as? NSNumber)?.intValue ?? 0) != 0)
                    }
                }
                m.objects[type] = ObjectArt(file: e["file"] as? String ?? "", w: Int(num("w")), h: Int(num("h")), ax: num("ax"), ay: num("ay"),
                                            reads: e["reads"] as? [String] ?? [], pick: (e["pick"] as? [NSNumber] ?? []).map(\.intValue), glows: glows)
            }
            if let c = root["cast"] as? [String: Any] { m.cast = cast(c) }
            if let t = root["terrain"] as? [String: Any] { m.terrain = terrain(t) }
            for (name, v) in root["ui"] as? [String: [Any]] ?? [:] where v.count >= 3 {
                m.ui[name] = (v[0] as? String ?? "", (v[1] as? NSNumber)?.intValue ?? 0, (v[2] as? NSNumber)?.intValue ?? 0)
            }
        }
        loaded = m
        return m
    }

    private static func ints(_ v: Any?) -> [Int] { (v as? [NSNumber] ?? []).map(\.intValue) }

    static func cast(_ c: [String: Any]) -> Cast {
        var out = Cast()
        out.sheet = c["sheet"] as? String ?? ""
        out.images = (c["images"] as? [[Any]] ?? []).map { a in
            let n = a.prefix(4).map { ($0 as? NSNumber)?.intValue ?? 0 }
            let refs = (a.count > 4 ? a[4] as? [NSNumber] ?? [] : []).map { UInt32(truncatingIfNeeded: $0.int64Value) }
            return (n.count > 0 ? n[0] : 0, n.count > 1 ? n[1] : 0, n.count > 2 ? n[2] : 0, n.count > 3 ? n[3] : 0, refs)
        }
        out.parts = (c["parts"] as? [String: [Any]]) ?? [:]
        out.fx = (c["fx"] as? [String: [[String]]]) ?? [:]
        for (id, any) in c["game"] as? [String: Any] ?? [:] {
            guard let g = any as? [String: Any] else { continue }
            var anims: [String: GameAnim] = [:]
            for (name, a) in g["anims"] as? [String: [Any]] ?? [:] {
                let n = a.prefix(5).map { ($0 as? NSNumber)?.intValue ?? 0 }
                guard n.count == 5 else { continue }
                anims[name] = GameAnim(w: n[0], h: n[1], x: n[2], y: n[3], top: n[4], ms: a.count > 5 ? ints(a[5]) : [])
            }
            out.game[id] = (g["file"] as? String ?? "", anims)
        }
        out.pictures = c["pictures"] as? [String: String] ?? [:]
        return out
    }

    static func image(_ file: String) -> PngImage? {
        lock.lock(); defer { lock.unlock() }
        if let im = images[file] { return im }
        guard let b = read(file) else { return nil }
        do {
            let im = try Png.decode(b)
            images[file] = im
            return im
        } catch {
            NSLog("Deskmates art: %@: %@", file, String(describing: error))
            return nil
        }
    }

    /// A picture outside the game (art.js ui): the capsule machine, the build shelf's stairs, spiral and
    /// railing. RGBA, not premultiplied, and where it sits from the point it is put at.
    public static func ui(_ name: String) -> (w: Int, h: Int, data: [UInt8], dx: Int, dy: Int)? {
        guard let e = manifest().ui[name], let im = image(e.file) else { return nil }
        return (im.w, im.h, im.data, e.dx, e.dy)
    }

    /// The same as a CGImage, for SwiftUI.
    public static func uiImage(_ name: String) -> CGImage? {
        guard let u = ui(name) else { return nil }
        var b = u.data
        for i in stride(from: 0, to: b.count, by: 4) where b[i + 3] < 255 {
            let a = Int(b[i + 3])
            for k in 0..<3 { b[i + k] = UInt8((Int(b[i + k]) * a + 127) / 255) }
        }
        return CanvasBitmap.image(b, u.w, u.h)
    }

    /// A table entry: nothing, one decal, or a list of them.
    private static func list(_ v: Any?) -> [Int] {
        if let n = v as? NSNumber { return [n.intValue] }
        return ints(v)
    }

    static func terrain(_ t: [String: Any]) -> Terrain {
        var out = Terrain()
        out.sheet = t["sheet"] as? String ?? ""
        out.size = (t["size"] as? NSNumber)?.intValue ?? 16
        out.colours = t["colours"] as? [String] ?? []
        out.refs = (t["refs"] as? [NSNumber] ?? []).map { UInt32(truncatingIfNeeded: $0.int64Value) }
        out.images = (t["images"] as? [[NSNumber]] ?? []).map { a in (a[0].intValue, a[1].intValue, a[2].intValue, a[3].intValue) }
        out.decals = (t["decals"] as? [[NSNumber]] ?? []).map { a in (a[0].intValue, a[1].intValue, a[2].intValue) }
        func tables(_ k: String) -> [String: [[Int]]] {
            (t[k] as? [String: [Any]] ?? [:]).mapValues { $0.map { list($0) } }
        }
        out.floors = tables("floors")
        out.ground = tables("ground")
        out.weather = tables("weather")
        out.decor = tables("decor")
        for (id, any) in t["walls"] as? [String: [Any]] ?? [:] where any.count >= 4 {
            var over: [Int: [Int]] = [:]
            if any.count > 4, let o = any[4] as? [String: Any] { for (k, v) in o { if let n = Int(k) { over[n] = ints(v) } } }
            out.walls[id] = (ints(Array(any[0..<3])), (any[3] as? NSNumber)?.intValue ?? 1, over)
        }
        for (side, any) in t["vines"] as? [String: [String: Any]] ?? [:] {
            var m: [Int: [Int]] = [:]
            for (k, v) in any { if let n = Int(k) { m[n] = ints(v) } }
            out.vines[side] = m
        }
        out.pieces = (t["pieces"] as? [String: [[Any]]] ?? [:]).mapValues { shapes in shapes.map { cols in cols.map { ints($0) } } }
        out.sky = (t["sky"] as? [String: NSNumber] ?? [:]).mapValues(\.intValue)
        return out
    }

    nonisolated(unsafe) private static var terrainImages: [Int: TerrainImage] = [:]
    nonisolated(unsafe) private static var terrainLookup: [UInt32: Int16]?

    static func terrain() -> Terrain { manifest().terrain }

    /// A terrain picture as colour numbers, -1 where empty.
    static func terrainImage(_ i: Int) -> TerrainImage {
        let t = manifest().terrain
        let sheet = image(t.sheet)
        lock.lock(); defer { lock.unlock() }
        if let im = terrainImages[i] { return im }
        if terrainLookup == nil {
            var m: [UInt32: Int16] = [:]
            for (k, r) in t.refs.enumerated() { m[r] = Int16(k) }
            terrainLookup = m
        }
        guard i >= 0, i < t.images.count else { return TerrainImage(w: 0, h: 0, px: []) }
        let r = t.images[i]
        var px = [Int16](repeating: -1, count: r.w * r.h)
        if let sheet {
            for y in 0..<r.h { for x in 0..<r.w {
                let o = ((r.y + y) * sheet.w + r.x + x) * 4
                guard o + 3 < sheet.data.count, sheet.data[o + 3] != 0 else { continue }
                let v = UInt32(sheet.data[o]) << 24 | UInt32(sheet.data[o + 1]) << 16 | UInt32(sheet.data[o + 2]) << 8 | UInt32(sheet.data[o + 3])
                px[y * r.w + x] = terrainLookup?[v] ?? -1
            } }
        }
        let im = TerrainImage(w: r.w, h: r.h, px: px)
        terrainImages[i] = im
        return im
    }

    // ---- Characters ---------------------------------------------------------------------------

    nonisolated(unsafe) private static var partCache: [String: CastPart?] = [:]
    nonisolated(unsafe) private static var indexed: [Int: [UInt8]] = [:]

    /// A picture of the sheet as palette entries (1 + entry, 0 where empty), told apart by its colours.
    /// Call with the lock held; `sheet` read before taking it.
    private static func pictureIndex(_ i: Int, _ cast: Cast, _ sheet: PngImage?) -> [UInt8] {
        if let px = indexed[i] { return px }
        let im = cast.images[i]
        var px = [UInt8](repeating: 0, count: im.w * im.h)
        if let sheet {
            var lookup: [UInt32: UInt8] = [:]
            for (k, r) in im.refs.enumerated() { lookup[r] = UInt8(k + 1) }
            for y in 0..<im.h { for x in 0..<im.w {
                let o = ((im.y + y) * sheet.w + im.x + x) * 4
                guard o + 3 < sheet.data.count, sheet.data[o + 3] != 0 else { continue }
                let v = UInt32(sheet.data[o]) << 24 | UInt32(sheet.data[o + 1]) << 16 | UInt32(sheet.data[o + 2]) << 8 | UInt32(sheet.data[o + 3])
                px[y * im.w + x] = lookup[v] ?? 0
            } }
        }
        indexed[i] = px
        return px
    }

    static func part(_ key: String) -> CastPart? {
        let cast = manifest().cast
        lock.lock()
        if let hit = partCache[key] { lock.unlock(); return hit }
        lock.unlock()
        var p: CastPart? = nil
        if let e = cast.parts[key], e.count >= 5 {
            let img = (e[0] as? NSNumber)?.intValue ?? -1
            let pal = (e[3] as? [[Any]] ?? []).map { a -> Entry in
                Entry(expr: a.isEmpty ? nil : Expr.from(a[0]), lit: a.count > 1 && ((a[1] as? NSNumber)?.intValue ?? 0) != 0,
                      rect: a.count > 2 ? (a[2] as? NSNumber)?.intValue ?? -1 : -1)
            }
            let rects = (e.count > 5 ? e[5] as? [[Any]] ?? [] : []).compactMap { a -> (expr: Expr, lit: Bool)? in
                guard let x = Expr.from(a.first) else { return nil }
                return (x, a.count > 1 && ((a[1] as? NSNumber)?.intValue ?? 0) != 0)
            }
            let box = ints(e[4])
            if img >= 0, img < cast.images.count {
                let im = cast.images[img]
                let sheet = image(cast.sheet)
                let px: [UInt8] = { lock.lock(); defer { lock.unlock() }; return pictureIndex(img, cast, sheet) }()
                p = CastPart(x: (e[1] as? NSNumber)?.intValue ?? 0, y: (e[2] as? NSNumber)?.intValue ?? 0, w: im.w, h: im.h, px: px, pal: pal, box: box, rects: rects)
            } else {
                p = CastPart(x: 0, y: 0, w: 0, h: 0, px: [], pal: pal, box: box, rects: rects)
            }
        }
        lock.lock(); partCache[key] = .some(p); lock.unlock()
        return p
    }

    /// The parts of each frame of an effect.
    static func fx(_ kind: String) -> [[String]]? { manifest().cast.fx[kind] }

    /// Colours of a PNG region as "#rrggbb" ("#rrggbbaa" when see-through), nil where empty (art.js colours).
    static func colours(_ file: String, _ x0: Int, _ y0: Int, _ w: Int, _ h: Int) -> [String?] {
        var out = [String?](repeating: nil, count: w * h)
        guard let im = image(file) else { return out }
        for y in 0..<h { for x in 0..<w {
            let o = ((y0 + y) * im.w + x0 + x) * 4
            guard o + 3 < im.data.count else { continue }
            let a = im.data[o + 3]
            if a == 0 { continue }
            out[y * w + x] = String(format: "#%02x%02x%02x", im.data[o], im.data[o + 1], im.data[o + 2]) + (a == 255 ? "" : String(format: "%02x", a))
        } }
        return out
    }

    /// A game character's animations (Mia, Bunbun).
    static func game(_ id: String) -> (file: String, anims: [String: GameAnim])? { manifest().cast.game[id] }

    /// A whole picture's colours (the knight), and its width.
    static func picture(_ name: String) -> (px: [String?], w: Int, h: Int)? {
        guard let file = manifest().cast.pictures[name], let im = image(file) else { return nil }
        return (colours(file, 0, 0, im.w, im.h), im.w, im.h)
    }

    static func object(_ type: String) -> ObjectArt {
        manifest().objects[type] ?? ObjectArt(file: "", w: 1, h: 1, ax: 0, ay: 0, reads: [], pick: [0], glows: [[]])
    }

    static func objectIndex(_ e: ObjectArt, _ s: IsoMoment) -> Int {
        if e.pick.count == 1 { return e.pick[0] }
        let weathers = manifest().weathers
        var i = 0
        for k in e.reads {
            switch k {
            case "active": i = i * 2 + (s.active ? 1 : 0)
            case "meeting": i = i * 2 + (s.meeting ? 1 : 0)
            case "frame": i = i * 8 + ((s.frame % 8) + 8) % 8
            case "hour": i = i * 25 + (s.hour.isNaN ? 24 : (Int(jsFloor(s.hour)) % 24 + 24) % 24)
            default: i = i * weathers.count + (weathers.firstIndex(of: s.weather ?? "") ?? 0)
            }
        }
        return i < e.pick.count ? e.pick[i] : 0
    }
}
