import Foundation

// iso.js, the drawing: sprites for floors, walls, stairs, rails and furniture (cached), the depth
// sort, and drawRoom with its light map, glows, weather and grading. An IsoRenderer holds what the
// JS module keeps between calls (sprite cache, the scratch canvases) and draws through any
// CanvasMaker: the recorder for checking against the JavaScript, CanvasBitmap for real pixels.

extension Array {
    /// Array.prototype.sort with a comparator: stable, NaN counts as equal.
    func jsSorted(_ cmp: (Element, Element) -> Double) -> [Element] {
        enumerated().sorted { a, b in
            let c = cmp(a.element, b.element)
            if c < 0 { return true }
            if c > 0 { return false }
            return a.offset < b.offset
        }.map(\.element)
    }
}

/// A cached sprite with its anchor = the world point it was painted relative to.
public struct IsoSprite {
    public let canvas: Ctx2D
    public let ax: Double, ay: Double
    public let glows: [IsoGlow]
}

/// Something that needs depth sorting: a box in tile space with z in world units.
public struct IsoItem {
    public var x0, y0, x1, y1, z0, z1: Double
    var sprite: (() -> IsoSprite)? = nil
    public var wx = 0.0, wy = 0.0, wz = 0.0
    public var obj: Int? = nil
    public var stair: IsoCell? = nil
    /// Extra sortable things (characters, parcels) draw themselves.
    public var draw: ((Ctx2D) -> Void)? = nil
    /// Who this is from frame to frame (for the room's frame cache).
    var key = ""
    public init(x0: Double, y0: Double, x1: Double, y1: Double, z0: Double, z1: Double, draw: @escaping (Ctx2D) -> Void) {
        self.x0 = x0; self.y0 = y0; self.x1 = x1; self.y1 = y1; self.z0 = z0; self.z1 = z1; self.draw = draw
    }
    init(x0: Double, y0: Double, x1: Double, y1: Double, z0: Double, z1: Double, sprite: @escaping () -> IsoSprite, wx: Double, wy: Double, wz: Double,
         obj: Int? = nil, stair: IsoCell? = nil) {
        self.x0 = x0; self.y0 = y0; self.x1 = x1; self.y1 = y1; self.z0 = z0; self.z1 = z1; self.sprite = sprite
        self.wx = wx; self.wy = wy; self.wz = wz; self.obj = obj; self.stair = stair
    }
}

/// Light by the hour and the weather.
public struct IsoLight {
    public var ambient: [Double]? = nil
    public var glow: Double? = nil
    public var indoor: Double? = nil
    public var vignette: Double? = nil
    public var reach: Double? = nil
    public var warm: String? = nil
    public var sun: String? = nil
    public var sky: [String]? = nil
    public init() {}
}

private func hash(_ a: Double, _ b: Double) -> Double { let v = JSMath.sin(a * 12.9898 + b * 78.233) * 43758.5453; return v - jsFloor(v) }

struct Fall { let n: Double, T: Double, H: Double; let cols: [String] }
let FALL: [String: Fall] = [
    "rain": Fall(n: 2.6, T: 0.5, H: 120, cols: ["rgba(190,210,255,0.55)"]),
    "snow": Fall(n: 1.1, T: 7, H: 130, cols: ["rgba(255,255,255,0.95)", "rgba(230,238,255,0.85)"]),
    "petals": Fall(n: 0.7, T: 8, H: 140, cols: []),
    "leaves": Fall(n: 0.5, T: 9, H: 140, cols: []),
]
/// The aurora's two curtains: where each one's foot sits and how tall it is (shares of the picture's height), its phase, its strength.
let CURTAINS: [(foot: Double, tall: Double, ph: Double, k: Double)] = [(0.3, 0.2, 0, 1), (0.2, 0.14, 2.1, 0.6)]
/// The colour of each part of a curtain, and where it runs (shares of the curtain, from the foot up).
let AURORA: [(r: Int, g: Int, b: Int, k: Double, lo: Double, hi: Double)] = [
    (170, 255, 205, 0.75, 0, 0.1), (80, 232, 160, 0.42, 0.1, 0.45), (70, 170, 205, 0.24, 0.45, 0.78), (150, 110, 232, 0.14, 0.78, 1),
]
/// A firefly: a cross of light round a core of 2 x 2, fainter further out (how far out, colour).
let FIREFLY: [(r: Double, col: String)] = [(2, "rgba(255,196,70,0.18)"), (1, "rgba(255,222,110,0.45)"), (0, "#fdffc4")]
/// Fireworks' colours.
let FIREWORK: [(Int, Int, Int)] = [(255, 112, 104), (255, 210, 102), (122, 214, 255), (188, 136, 255), (132, 255, 168), (255, 146, 214)]
/// The full moon's colours, and its seas (centre and size as shares of its radius).
let MOON = (lit: "#fff6d8", sea: "rgba(222,206,160,0.9)", halo: ["rgba(255,244,210,0.16)", "rgba(255,244,210,0.08)"])
let MOON_SEAS: [(Double, Double, Double)] = [(-0.35, -0.25, 0.28), (0.2, -0.35, 0.2), (0.1, 0.15, 0.32), (-0.3, 0.35, 0.18)]
/// A bat's wings round its body (fine pixels), up and down.
let BAT_WINGS: [[(Double, Double)]] = [
    [(-4, -2), (-3, -1), (-2, -1), (-1, 0), (1, 0), (2, -1), (3, -1), (4, -2)],
    [(-4, 1), (-3, 1), (-2, 0), (-1, 0), (1, 0), (2, 0), (3, 1), (4, 1)],
]
/// Skies that are drawn (falling, or behind the house), and the ones drawn behind what is there.
public let SKY_DRAWN: Set<String> = ["rain", "snow", "petals", "leaves", "aurora", "fireflies", "fireworks", "fullmoon", "bats", "meteors", "lanterns", "milkyway", "ufo"]
public let SKY_BEHIND: Set<String> = ["aurora", "fireworks", "fullmoon", "bats", "meteors", "lanterns", "milkyway", "ufo"]
/// The meteors' tails, brightest next to the head (iso.js METEOR_TAIL); the Milky Way's stars; the UFO's rows
/// (left end, row, length, colour) and rim lights.
let METEOR_TAIL = ["#fffdf2", "#fff4cc", "#f2e2b0", "#d8cca8", "#b8b4a8", "#9a9cac", "#7e84a0", "#686e92"]
let MILKY = ["#ffffff", "#e4e0ff", "#b8b4e8"]
let UFO_ROWS: [(dx: Double, dy: Double, len: Double, c: String)] = [(-2, -4, 4, "#bff8ee"), (-3, -3, 6, "#8ee8dc"), (-6, -2, 12, "#d8dce6"), (-8, -1, 16, "#aab2c0"), (-6, 0, 12, "#6a7282")]
let UFO_LIGHTS = ["#ff6a6a", "#ffd84a", "#6affa8"]
/// A filled round of radius R round (cx, cy), a row at a time, in fine pixels times z.
func roundAt(_ ctx: Ctx2D, _ z: Double, _ cx: Double, _ cy: Double, _ R: Double, _ col: String) {
    ctx.fillStyle = .color(col)
    for dy in stride(from: -R, through: R, by: 1) {
        let half = jsFloor((R * R - dy * dy).squareRoot())
        ctx.fillRect((cx - half) * z, (cy + dy) * z, (half * 2 + 1) * z, z)
    }
}

public final class IsoRenderer {
    public let maker: CanvasMaker
    public init(maker: CanvasMaker) { self.maker = maker }

    // ---- Sprites -----------------------------------------------------------------------
    var spriteCache: [String: IsoSprite] = [:]
    /// Goes up whenever the cache is emptied (a picture cache keyed by sprite must start over).
    var spriteGeneration = 0
    func cached(_ key: String, _ make: () -> IsoSprite) -> IsoSprite {
        if let sp = spriteCache[key] { return sp }
        let sp = make()
        if spriteCache.count > 800 { spriteCache.removeAll(); tints.removeAll(); alphaMaps.removeAll(); spriteGeneration += 1 }
        spriteCache[key] = sp
        return sp
    }

    /// Paint into a Pix big enough for a w x d x h box (tiles, tiles, units) anchored at its origin.
    func renderSprite(_ w: Double, _ d: Double, _ h0: Double, _ paint: (Pix) -> Void, _ flip: Bool, _ below0: Double = 0) -> IsoSprite {
        let h = jsCeil(h0)
        let below = jsCeil(below0)
        let ox = d * TU + 8
        let oy = h + 8
        let P = Pix(Int(jsCeil((w + d) * TU) + 16), Int(jsCeil(((w + d) * TU) / 2) + h + below + 16), ox, oy)
        paint(P)
        P.edge()
        let W = D(P.w)
        return IsoSprite(canvas: P.canvas(maker, flip), ax: flip ? W - ox : ox, ay: oy,
                         glows: P.glows.map { g in var g = g; g.x = flip ? W - g.x : g.x; return g })
    }

    /// Furniture pictures come from src/art; the parts of the moment an object reads pick one.
    public func objectSprite(_ type: String, _ flip: Bool, _ s: IsoMoment) -> IsoSprite {
        let art = Art.object(type)
        let moment = art.reads.map { k -> String in
            switch k {
            case "frame": return String(s.frame % 8)
            case "active": return s.active ? "1" : "0"
            case "meeting": return s.meeting ? "1" : "0"
            case "hour": return s.hour.isNaN ? "" : jsNum(s.hour)
            default: return s.weather ?? ""
            }
        }
        let key = "\(type)|\(flip ? 1 : 0)|\(moment.joined(separator: "|"))"
        return cached(key) {
            let i = Art.objectIndex(art, s)
            let w = art.w, h = art.h
            let c = maker.make(w, h)
            var img = CanvasImageData(w, h)
            let n = w * h * 4
            if let src = Art.image(art.file)?.data, (i + 1) * n <= src.count {
                let base = i * n
                img.data.withUnsafeMutableBufferPointer { d in
                    src.withUnsafeBufferPointer { sp in
                        for y in 0..<h {
                            for x in 0..<w {
                                let a = (y * w + x) * 4
                                let b = base + (y * w + (flip ? w - 1 - x : x)) * 4
                                d[a] = sp[b]; d[a + 1] = sp[b + 1]; d[a + 2] = sp[b + 2]; d[a + 3] = sp[b + 3]
                            }
                        }
                    }
                }
            }
            c.putImageData(img, 0, 0)
            let W = D(w)
            let glows = i < art.glows.count ? art.glows[i] : []
            return IsoSprite(canvas: c, ax: flip ? W - art.ax : art.ax, ay: art.ay,
                             glows: glows.map { g in var g = g; g.x = flip ? W - g.x : g.x; return g })
        }
    }

    /// Brick courses on the two visible faces of a raised base, h units tall below its top.
    func brickFaces(_ P: Pix, _ w: Double, _ d: Double, _ h: Double, _ c: String) {
        let L = w * TU, Dp = d * TU
        let mortar = dk(c, 0.3)
        P.left(0, -h, L, h, c, Dp)
        P.right(Dp, -h, Dp, h, dk(c, 0.32), L)
        var v = 3.0, row = 0
        while v < h {
            var u = D(row % 2 != 0 ? 3 : 7) - 9, i = 0.0
            while u < L {
                let n = jsMod(D(row) * 7 + i * 13 + L, 9)
                if n == 0 || n == 4 { P.left(max(0, u + 1), -v + 1, 8, 4, n != 0 ? dk(c, 0.07) : lt(c, 0.06), Dp) }
                u += 9; i += 1
            }
            P.left(0, -v, L, 1, mortar, Dp)
            P.right(Dp, -v, Dp, 1, dk(mortar, 0.2), L)
            u = row % 2 != 0 ? 3 : 7
            while u < L { P.left(u, -v + 1, 1, 4, mortar, Dp); u += 9 }
            u = row % 2 != 0 ? 2 : 6
            while u < Dp { P.right(Dp - u, -v + 1, 1, 4, dk(mortar, 0.2), L); u += 9 }
            v += 5; row += 1
        }
    }

    /// Shadow on a floor: walls and taller ground throw a shadow to the right (+x), corners darken,
    /// a deck or loft overhead shades all of it.
    static let CAST = 0.5
    func shadeFloor(_ P: Pix, _ room: IsoRoom, _ f: Int, _ r: [Int]) {
        let lay = Iso.layoutOf(room)
        let a = lay.areas[f]
        func wallOn(_ plane: String, _ atv: Int, _ u: Int) -> IsoWall? { a.walls.first { !$0.facade && $0.plane == plane && $0.at == atv && u >= $0.from && u < $0.to } }
        func above(_ x: Int, _ y: Int) -> Bool { lay.tilesAt(x, y).contains { $0.z > a.z && room.zones[$0.f].thin } }
        func topAt(_ x: Int, _ y: Int) -> Double {
            lay.tilesAt(x, y).filter { !room.zones[$0.f].thin && room.zones[$0.f].kind != "water" }.map(\.z).reduce(-Double.infinity, max)
        }
        func dim(_ k: Double) -> PixC { .f { dk($0, k) } }
        for y in r[1]..<(r[1] + r[3]) {
            for x in r[0]..<(r[0] + r[2]) {
                let lx = D(x - r[0]) * TU, ly = D(y - r[1]) * TU
                if above(x, y) { P.top(lx, ly, TU, TU, dim(0.32), 0); continue }
                // How far into this tile the longest shadow from the left reaches.
                var reach = 0.0
                for k in 1...3 {
                    let gap = D(k - 1) * TU
                    if let wall = wallOn("x", x - k + 1, y) { reach = max(reach, wall.h * IsoRenderer.CAST - gap) }
                    let dz = topAt(x - k, y) - a.z
                    if dz > 0 { reach = max(reach, dz * IsoRenderer.CAST - gap) }
                }
                let cover = min(TU, jsRound(reach))
                if cover > 0 {
                    P.top(lx, ly, max(0, cover - 2), TU, dim(0.3), 0)
                    P.top(lx + max(0, cover - 2), ly, min(2, cover), TU, dim(0.15), 0)
                }
                if wallOn("x", x, y) != nil || lay.higher(x - 1, y, a.z) { P.top(lx, ly, 3, TU, dim(0.2), 0) }
                if wallOn("y", y, x) != nil || lay.higher(x, y - 1, a.z) { P.top(lx, ly, TU, 3, dim(0.34), 0); P.top(lx, ly + 3, TU, 3, dim(0.16), 0) }
            }
        }
    }

    /// A cliff of earth: dark soil in layers with stones, under a lip of turf when the top is grass.
    func earthFaces(_ P: Pix, _ w: Double, _ d: Double, _ h: Double, _ grass: Bool, _ sand: Bool = false) {
        let L = w * TU, Dp = d * TU
        P.left(0, -h, L, h, sand ? "#d9b77a" : "#6e4429", Dp)
        P.right(Dp, -h, Dp, h, sand ? "#b08d56" : "#4a2b1a", L)
        var v = 10.0
        while v < h {
            P.left(0, -v, L, 2, sand ? "#c9a46a" : "#5e3922", Dp)
            P.right(Dp, -v, Dp, 2, sand ? "#9a7a48" : "#3b2214", L)
            v += 11
        }
        var i = 0.0
        while i < (L + Dp) / 9 {
            let u = jsMod(i * 37, L)
            let v = 6 + jsMod(i * 23, max(4, h - 8))
            if v < h - 2 { P.left(u, -v, 3, 2, "#8a7a6a", Dp) }
            if v < h - 2 && u < Dp { P.right(Dp - u, -v, 3, 2, "#6a5c50", L) }
            i += 1
        }
        if grass {
            P.left(0, -4, L, 4, "#5f9a4e", Dp)
            P.right(Dp, -4, Dp, 4, "#4f8642", L)
            var u = 1.0
            while u < L { P.left(u, -6 - jsMod(u, 3), 2, 3, "#5f9a4e", Dp); u += 4 }
            u = 2
            while u < Dp { P.right(Dp - u, -6 - jsMod(u, 3), 2, 3, "#4f8642", L); u += 4 }
        }
    }

    /// Wooden posts under a deck, down to the ground (or the water), with a cross brace.
    func stiltPosts(_ P: Pix, _ w: Double, _ d: Double, _ z: Double) {
        var posts: [(Double, Double)] = []
        var x = 0.0
        while x <= w { posts.append((min(x, w) * TU - (x >= w ? 3 : 0), d * TU - 3)); x += 2 }
        if jsMod(w, 2) != 0 { posts.append((w * TU - 3, d * TU - 3)) }
        var y = 0.0
        while y < d { posts.append((w * TU - 3, y * TU)); y += 2 }
        for (x, y) in posts { P.box(x, y, -z, 3, 3, z - SLAB, TLR("#8a5a36", "#6e4428", "#55331d"), false) }
        if z > 30 {
            P.left(0, -z + 8, w * TU, 2, "#6e4428", d * TU - 1)
            P.right(d * TU, -z + 8, d * TU, 2, "#55331d", w * TU - 1)
        }
    }

    /// A tank of water seen through its glass sides: sand and stones below, a lit surface above.
    func waterBox(_ P: Pix, _ w: Double, _ d: Double, _ depth: Double, _ r: [Int], _ tropic: Bool = false) {
        let L = w * TU, Dp = d * TU
        P.box(0, 0, -depth - SLAB, L, Dp, SLAB, TLR(tropic ? "#f0dca8" : "#d8c48e", "#7a5a3a", "#5e4430"), false)
        var i = 0.0
        while i < w * d * 2 {
            let x = jsMod(i * 29 + D(r[0]) * 7, L)
            let y = jsMod(i * 17 + D(r[1]) * 5, Dp)
            if jsMod(i, 3) == 0 { P.box(x, y, -depth, 3, 2, 2, "#8a8478", false) }
            else if jsMod(i, 3) == 1 { P.box(x, y, -depth, 1, 1, 6 + jsMod(i, 5), "#4f9e57", false) }
            else { P.top(x, y, 2, 1, "#c9b27a", -depth) }
            i += 1
        }
        i = 0
        while i < max(1, (w * d) / 6) {
            let x = jsMod(i * 41 + 9, L - 8) + 4
            let y = jsMod(i * 23 + 5, Dp - 8) + 4
            P.dot(x, y, -depth / 2 - jsMod(i, 3) * 4, "#f0a35e", 3, 1)
            P.dot(x + 3, y, -depth / 2 - jsMod(i, 3) * 4, "#e07a3a", 1, 1)
            i += 1
        }
        // Caustics: wavy threads of light across the sand.
        var k = 0.0
        while k < w * d {
            let y = jsMod(k * 37 + D(r[1]) * 11, Dp - 4) + 2
            var x = 0.0
            while x < L {
                if JSMath.sin(x / 2.3 + k * 1.7) + JSMath.sin(x / 5.1 + k) > 1.3 {
                    P.top(x, y + jsRound(JSMath.sin(x / 3 + k) * 1.5), 1, 1, "rgba(255,250,210,0.45)", -depth)
                }
                x += 1
            }
            k += 1
        }
        P.left(0, -depth, L, depth, tropic ? "rgba(30,185,195,0.5)" : "rgba(30,110,190,0.62)", Dp)
        // Shafts of light slanting down through the water.
        var u = 6.0
        while u < L {
            var v = 0.0
            while v < depth { P.left(u + jsFloor(v / 3), -v - 1, 3, 1, "rgba(210,245,255,0.10)", Dp + 0.1); v += 1 }
            u += 19
        }
        P.right(Dp, -depth, Dp, depth, tropic ? "rgba(20,150,170,0.56)" : "rgba(20,85,160,0.68)", L)
        P.top(0, 0, L, Dp, tropic ? "rgba(70,215,210,0.5)" : "rgba(50,150,215,0.62)", 0)
        P.left(0, -1, L, 1, "rgba(235,250,255,0.85)", Dp)
        P.right(Dp, -1, Dp, 1, "rgba(235,250,255,0.85)", L)
        P.right(1, -depth, 1, depth, "rgba(235,250,255,0.45)", L)
    }

    /// The surface of a pool, one of eight frames: glints drifting across and sparkles winking.
    func waterSurface(_ room: IsoRoom, _ f: Int, _ r: [Int], _ frame: Int) -> IsoSprite {
        let w = D(r[2]), d = D(r[3])
        return cached("surf|\(Iso.layoutOf(room).id)|\(f)|\(r.map(String.init).joined(separator: ","))|\(frame)") {
            renderSprite(w, d, 4, { P in
                let L = w * TU, Dp = d * TU
                let fr = D(frame)
                var i = 0.0
                while i < w * d * 2 {
                    let x = jsMod(i * 31 + fr * (1 + jsMod(i, 3)), L + 6) - 3
                    let y = jsMod(i * 13 + D(r[1]) * 7, Dp - 2)
                    if x >= 0 && x < L - 5 { P.top(x, y, 4 + jsMod(i, 3), 1, "rgba(235,250,255,0.5)", 0) }
                    i += 1
                }
                i = 0
                while i < w * d {
                    if jsMod(i * 7 + fr, 8) > 1 { i += 1; continue }
                    let (sx, sy) = P.p(jsMod(i * 23 + 5, L), jsMod(i * 17 + 3, Dp), 0)
                    P.set(sx, sy, "rgba(255,255,255,0.95)")
                    P.set(sx - 1, sy, "rgba(255,255,255,0.5)")
                    P.set(sx + 1, sy, "rgba(255,255,255,0.5)")
                    i += 1
                }
            }, false)
        }
    }

    // ---- Terrain pictures (src/art) ------------------------------------------------------------
    // Floor tiles, the moss and weather on open ground, wall patterns and the clutter on walls and
    // decks are pictures (iso.js decal and the rest). A decal is what goes round a screen point, layer
    // by layer, each pixel set as any other drawing sets one.
    func decal(_ P: Pix, _ list: [Int]?, _ x: Double, _ y: Double) {
        guard let list else { return }
        let T = Art.terrain()
        for d in list where d >= 0 && d < T.decals.count {
            let e = T.decals[d]
            let im = Art.terrainImage(e.img)
            for j in 0..<im.h {
                for i in 0..<im.w {
                    let c = Int(im.px[j * im.w + i])
                    if c >= 0 { P.set(x + D(e.dx + i), y + D(e.dy + j), T.colours[c]) }
                }
            }
        }
    }
    /// The table of tile pictures covers a whole plot; past it, it repeats.
    func tileAt(_ list: [[Int]]?, _ x: Int, _ y: Int) -> [Int]? {
        guard let list else { return nil }
        let n = Art.terrain().size
        let i = (((y % n) + n) % n) * n + (((x % n) + n) % n)
        return i < list.count ? list[i] : nil
    }
    /// Tile (x, y) of a rect, x and y from the rect's corner.
    func floorTile(_ P: Pix, _ id: String, _ x: Int, _ y: Int) {
        let (ax, ay) = P.p(D(x) * TU, D(y) * TU, 0)
        decal(P, tileAt(Art.terrain().floors[id], x, y), ax, ay)
    }
    /// Clutter on a wall or under a deck, put down at a point (whole wall units): a picture for each
    /// way the point can fall on the pixel grid.
    func decor(_ P: Pix, _ key: String, _ x: Double, _ y: Double, _ z: Double) {
        let (ax, ay) = P.p(x, y, z)
        let fy = jsFloor(ay)
        guard let v = Art.terrain().decor[key], v.count == 2 else { return }
        decal(P, v[ay - fy != 0 ? 1 : 0], ax, fy)
    }
    /// A pattern in wall units, painted in runs of one colour along each row: run(u0, z, n, colour).
    func facePattern(_ e: [Int], _ L: Double, _ run: (Double, Double, Double, String) -> Void, _ period: Int = Int.max) {
        guard e.count >= 3 else { return }
        let im = Art.terrainImage(e[0])
        let u0 = e[1], top = e[2]
        let cols = Art.terrain().colours
        let n = Int(L)
        func at(_ j: Int, _ u: Int) -> Int {
            let k = (u % period) - u0
            return k >= 0 && k < im.w ? Int(im.px[j * im.w + k]) : -1
        }
        for j in 0..<im.h {
            var u = 0
            while u < n {
                let c = at(j, u)
                var len = 1
                while u + len < n && at(j, u + len) == c { len += 1 }
                if c >= 0 { run(D(u), D(top - j), D(len), cols[c]) }
                u += len
            }
        }
    }
    /// A wall's pattern along its length L; on some walls a few pixels reach past the end.
    func wallPattern(_ P: Pix, _ id: String, _ L: Double, _ plane: String) {
        guard let e = Art.terrain().walls[id] else { return }
        let run: (Double, Double, Double, String) -> Void = plane == "y"
            ? { u, z, n, c in P.left(u, z, n, 1, c, 0) }
            : { u, z, n, c in P.right(L - u, z, n, 1, c, 0) }
        facePattern(e.face, L, run, e.period)
        if let over = e.over[Int(L / TU)], over.count >= 3 {
            facePattern(over, D(over[1] + Art.terrainImage(over[0]).w), { u, z, n, c in run(L + u, z, n, c) })
        }
    }

    /// City clutter on a tall brick base, picked by the rect's position so a wall always looks the same.
    func facadeDetail(_ P: Pix, _ w: Double, _ d: Double, _ h: Double, _ seed: Double) {
        if h < 40 { return }
        let L = w * TU, Dp = d * TU
        func pick(_ k: Double) -> Double { jsMod(seed * 31 + k * 17, 97) }
        let metal = TLR("#7a8091", "#5a6075", "#474c5e")
        // Drainpipe down the front corner, with brackets.
        P.box(L - 5, Dp, -h, 2, 2, h - 3, metal, false)
        var v = 10.0
        while v < h - 6 { P.box(L - 6, Dp, -h + v, 4, 1, 1, "#3a3f50", false); v += 16 }
        // Aircon on a long wall, its pipe down to the ground.
        if L >= 48 {
            let u = 6 + jsMod(pick(1), max(1, L - 30))
            let v = -h + 10 + jsMod(pick(2), max(1, h - 30))
            decor(P, "aircon", u, Dp, v)
            P.box(u + 11, Dp + 1, -h + 1, 1, 1, v + h - 1, "#6a7080", false)
        }
        // A lit window on a tall wall.
        if h >= 56 && L >= 32 {
            let u = 4 + jsMod(pick(3), max(1, L - 22))
            decor(P, "window", u, Dp, 0)
            P.glow(u + 4, Dp + 2, -17, 10, "rgba(255,200,120,0.3)")
        }
        // A vent grille on the side.
        if Dp >= 32 {
            let u = 6 + jsMod(pick(4), max(1, Dp - 16))
            decor(P, "vent", L, Dp - u, -h + 22)
        }
        // Cables sagging across the top of the front.
        if L >= 32 {
            var u = 0.0
            while u < L { P.left(u, -7 - jsRound(3 * JSMath.sin((u / L) * PI)), 1, 1, "#2a2b33", Dp + 0.5); u += 1 }
        }
        // Ivy climbing from the ground.
        if jsMod(pick(5), 2) != 0 { decor(P, "ivy", jsMod(pick(6), max(1, L - 12)), Dp, -h + 2) }
    }

    /// Tiles open to the sky: outside, with nothing built above them.
    func exposed(_ room: IsoRoom, _ f: Int, _ x: Int, _ y: Int) -> Bool {
        let L = Iso.layoutOf(room)
        let a = L.areas[f]
        return a.kind != "room" && !L.tilesAt(x, y).contains { $0.z > a.z }
    }

    /// Ground left to the weather grows a little: moss in the joints of stone, a weed by the edge.
    func groundDetail(_ P: Pix, _ room: IsoRoom, _ f: Int, _ r: [Int]) {
        let (x0, y0, w, d) = (r[0], r[1], r[2], r[3])
        let T = Art.terrain()
        for y in y0..<(y0 + d) {
            for x in x0..<(x0 + w) {
                let floor = Iso.tileFloor(room, f, x, y) ?? ""
                if floor != "stone" && floor != "tile" && floor != "plank" { continue }
                if !exposed(room, f, x, y) { continue }
                let (ax, ay) = P.p(D(x - x0) * TU, D(y - y0) * TU, 0)
                decal(P, tileAt(T.ground[floor], x, y), ax, ay)
            }
        }
    }

    /// Snow lying, rain darkening the floor with puddles on it, fallen petals or leaves.
    func weatherFloor(_ P: Pix, _ room: IsoRoom, _ f: Int, _ r: [Int], _ weather: String) {
        let (x0, y0, w, d) = (r[0], r[1], r[2], r[3])
        let lay = Iso.layoutOf(room)
        let list = Art.terrain().weather[weather]
        for y in y0..<(y0 + d) {
            for x in x0..<(x0 + w) {
                if !exposed(room, f, x, y) { continue }
                let lx = D(x - x0) * TU, ly = D(y - y0) * TU
                if weather == "rain" { P.top(lx, ly, TU, TU, .f { dk($0, 0.12) }, 0) }
                if list != nil { let (ax, ay) = P.p(lx, ly, 0); decal(P, tileAt(list, x, y), ax, ay) }
            }
        }
        // Snow on the front lip as well, so the cover reads from the side.
        if weather == "snow" && lay.areas[f].kind != "room" {
            for x in x0..<(x0 + w) where exposed(room, f, x, y0 + d - 1) { P.left(D(x - x0) * TU, -2, TU, 3, "#e6edf8", D(d) * TU) }
            for y in y0..<(y0 + d) where exposed(room, f, x0 + w - 1, y) { P.right(D(d) * TU - D(y - y0) * TU, -2, TU, 3, "#cfd9ea", D(w) * TU) }
        }
    }

    func slabSprite(_ room: IsoRoom, _ f: Int, _ r: [Int], _ weather: String?) -> IsoSprite {
        let lay = Iso.layoutOf(room)
        let a = lay.areas[f]
        let floor = Iso.floorOf(room, f).floor
        let base = (WALLS[Iso.floorOf(room, 0).wall ?? ""] ?? WALLS["brick"]!).base
        let fl = FLOORS[floor ?? ""] ?? FLOORS["wood"]!
        let w = D(r[2]), d = D(r[3])
        let stilts = a.thin && a.base == "stilts"
        let depth = a.depth.flatMap { $0 != 0 ? $0 : nil } ?? 40
        let h = a.kind == "water" ? depth + SLAB : stilts ? a.z + SLAB : a.thin ? SLAB : a.z + SLAB
        let wet = a.kind != "room" && a.kind != "water" ? weather ?? "" : ""
        let key = "slab|\(lay.id)|\(f)|\(r.map(String.init).joined(separator: ","))|\(floor ?? "undefined")|\(base)|\(wet)"
        return cached(key) { renderSprite(w, d, 8, { P in
            if a.kind == "water" { waterBox(P, w, d, depth, r, floor == "sand"); return }
            if a.thin { // a floor on joists: a timber edge with a beam showing underneath
                if stilts { stiltPosts(P, w, d, a.z) }
                P.box(0, 0, -SLAB, w * TU, d * TU, SLAB, TLR(fl.base, "#5a3a2a", "#432a1e"), false)
                P.left(0, -SLAB, w * TU, 2, "#3a2418", d * TU)
                P.right(d * TU, -SLAB, d * TU, 2, "#2e1c13", w * TU)
                // Little lanterns hung under the front edge of a high outdoor deck.
                if a.kind != "room" && a.z >= 40 {
                    var u = 8.0
                    while u < w * TU - 4 {
                        if hash(D(r[0]) * 13 + u, D(r[1]) * 7) > 0.6 { u += 22; continue }
                        decor(P, "lantern", u, d * TU, 0)
                        P.glow(u, d * TU + 1, -SLAB - 9, 12, "rgba(255,200,120,0.4)")
                        u += 22
                    }
                }
                // Vines trailing off the front edges of a low outdoor deck.
                if a.kind != "room" && a.z <= 64 {
                    // A vine's picture: rows from the edge down (len of them), columns from u - 1 on
                    // the front, from u + 2 back along the side.
                    let cols = Art.terrain().colours
                    func vine(_ u: Double, _ len: Double, _ onLeft: Bool) {
                        guard let e = Art.terrain().vines[onLeft ? "left" : "right"]?[Int(u)], e.count >= 3 else { return }
                        let im = Art.terrainImage(e[0])
                        let k0 = D(e[1]), top = D(e[2])
                        var j = 0
                        while j < im.h && top - D(j) > -SLAB - len {
                            for i in 0..<im.w {
                                let c = Int(im.px[j * im.w + i])
                                if c < 0 { continue }
                                let k = k0 + D(i)
                                if onLeft { P.left(u - 1 + k, top - D(j), 1, 1, cols[c], d * TU + 0.5) } else { P.right(d * TU - u - 1 + k, top - D(j), 1, 1, cols[c], w * TU + 0.5) }
                            }
                            j += 1
                        }
                    }
                    var u = 3.0
                    while u < w * TU - 3 { if hash(D(r[0]) * 31 + u, D(r[1])) < 0.4 { vine(u, 6 + jsFloor(hash(u, D(r[1]) + 3) * 14), true) }; u += 7 }
                    u = 3
                    while u < d * TU - 3 { if hash(D(r[1]) * 31 + u, D(r[0])) < 0.4 { vine(u, 6 + jsFloor(hash(u, D(r[0]) + 5) * 14), false) }; u += 7 }
                }
            } else if a.z > 0 && a.base == "earth" { earthFaces(P, w, d, h, floor == "grass", floor == "sand") }
            else if a.z > 0 {
                brickFaces(P, w, d, h, base)
                facadeDetail(P, w, d, h - SLAB, D(r[0]) * 7 + D(r[1]) * 13 + D(f))
            } else if a.base == "earth" { earthFaces(P, w, d, SLAB + 6, floor == "grass", floor == "sand") }
            else { P.box(0, 0, -SLAB, w * TU, d * TU, SLAB, TLR(fl.base, dk(fl.base, 0.3), dk(fl.base, 0.45)), false) }
            for y in 0..<r[3] {
                for x in 0..<r[2] {
                    let id = Iso.tileFloor(room, f, r[0] + x, r[1] + y) ?? ""
                    floorTile(P, FLOORS[id] != nil ? id : FLOORS[floor ?? ""] != nil ? floor! : "wood", x, y)
                }
            }
            shadeFloor(P, room, f, r)
            if a.kind != "room" && a.kind != "water" { groundDetail(P, room, f, r) }
            if !wet.isEmpty { weatherFloor(P, room, f, r, wet) }
            // A lit lip along the front edges, so each layer reads as separate.
            P.left(0, -2, w * TU, 2, lt(fl.base, 0.2), d * TU)
            P.right(d * TU, -2, d * TU, 2, lt(fl.base, 0.1), w * TU)
            // A solid layer is cut into rects, one sprite each: where the same layer carries on behind or
            // beside this rect there is no dark edge, so blocks laid next to each other read as one piece.
            if !a.thin && a.kind != "water" {
                let x0 = r[0], y0 = r[1]
                func joins(_ x: Int, _ y: Int) -> Bool { Iso.tileIndex(room, x, y, f) >= 0 }
                let face = a.z > 0 ? h : a.base == "earth" ? SLAB + 6 : SLAB
                P.keepEdge {
                    for y in 0..<r[3] where joins(x0 - 1, y0 + y) { P.top(0, D(y) * TU, 2, TU, "#fff", 0) }
                    for x in 0..<r[2] where joins(x0 + x, y0 - 1) { P.top(D(x) * TU, 0, TU, 2, "#fff", 0) }
                    if joins(x0 - 1, y0 + r[3] - 1) { P.left(0, -face + 1, 2, face - 1, "#fff", d * TU) }
                    if joins(x0 + r[2] - 1, y0 - 1) { P.right(2, -face + 1, 2, face - 1, "#fff", w * TU) }
                }
            }
            // An arch under a base that has no street in front of it.
            if a.z > 0 && !a.thin && !Iso.layoutOf(room).areas[0].rects.contains(where: { $0[1] == r[1] + r[3] || $0[0] == r[0] + r[2] }) {
                let Dp = d * TU
                let R = min(10, Dp / 2 - 4)
                let leg = h - 16 - R
                var u = jsCeil(Dp / 2 - R)
                while u < Dp / 2 + R {
                    let q = u + 0.5 - Dp / 2
                    let top = leg + max(0, R * R - q * q).squareRoot()
                    P.right(Dp - u, -h, 1, top, dk(base, 0.6), w * TU)
                    u += 1
                }
            }
        }, false, h) }
    }

    func wallSprite(_ room: IsoRoom, _ f: Int, _ wall: IsoWall) -> IsoSprite {
        let plane = wall.plane, from = wall.from, to = wall.to, h = wall.h
        let wallId = wall.style.flatMap { $0.isEmpty ? nil : $0 } ?? Iso.floorOf(room, f).wall
        let w = WALLS[wallId ?? ""] ?? WALLS["plum"]!
        let L = D(to - from) * TU
        // Timber framing: a cap along the top and a post at the open end.
        let cap = w.cap ?? "#6e4a32"
        return cached("wall|\(f)|\(wall.text)|\(wallId ?? "undefined")") {
            renderSprite(plane == "y" ? D(to - from) : 1, plane == "y" ? 1 : D(to - from + 1), h + 6, { P in
                if w.glass {
                    let bar = TLR(lt(w.trim, 0.2), w.trim, dk(w.trim, 0.2))
                    if plane == "y" {
                        P.left(0, 0, L, h, w.base, 0)
                        var u = 0.0
                        while u <= L { P.box(min(u, L - 2), -2, 0, 2, 2, h, bar, false); u += TU }
                        for v in [0, h / 2, h - 2] { P.box(0, -2, v, L, 2, 2, bar, false) }
                        u = 4
                        while u < L { P.left(u, h / 2 + 6, 1, 10, "rgba(255,255,255,0.4)", 0.5); u += TU }
                    } else {
                        P.right(L, 0, L, h, w.base, 0)
                        var u = 0.0
                        while u <= L { P.box(-2, min(u, L - 2), 0, 2, 2, h, bar, false); u += TU }
                        for v in [0, h / 2, h - 2] { P.box(-2, 0, v, 2, L, 2, bar, false) }
                        u = 4
                        while u < L { P.right(L - u, h / 2 + 6, 1, 10, "rgba(255,255,255,0.4)", 0.5); u += TU }
                    }
                    return
                }
                if plane == "y" { // plane y = 0 in local space, running along x
                    P.box(0, -5, 0, L, 5, h, TLR(lt(w.trim, 0.25), w.base, w.trim), false)
                    wallPattern(P, wallId ?? "", L, "y")
                    P.left(0, 0, L, 5, w.trim, 0)
                    P.left(0, 5, L, 1, lt(w.trim, 0.2), 0)
                    P.left(0, 22, L, 2, dk(w.base, 0.14), 0)
                    P.left(0, 24, L, 1, lt(w.base, 0.12), 0)
                    P.left(0, 0, 3, h, dk(w.base, 0.12), 0)
                    P.box(L - 4, -1, 0, 4, 2, h, cap, false)
                    P.box(-1, -6, h, L + 1, 7, 3, TLR(lt(cap, 0.15), cap, dk(cap, 0.25)), false)
                } else { // plane x = 0, running along y
                    P.box(-5, -5, 0, 5, L + 5, h, TLR(lt(w.trim, 0.25), w.trim, dk(w.base, 0.08)), false)
                    wallPattern(P, wallId ?? "", L, "x")
                    P.right(L, 0, L, 5, w.trim, 0)
                    P.right(L, 5, L, 1, lt(w.trim, 0.15), 0)
                    P.right(L, 22, L, 2, dk(w.base, 0.2), 0)
                    P.right(L, 24, L, 1, lt(w.base, 0.06), 0)
                    P.box(-1, L - 4, 0, 2, 4, h, dk(cap, 0.1), false)
                    P.box(-6, -6, h, 7, L + 6, 3, TLR(lt(cap, 0.15), dk(cap, 0.1), dk(cap, 0.3)), false)
                }
            }, false)
        }
    }

    /// One stair tile: treads climbing the way the flight goes. Solid steps are stone built up from
    /// the ground; open ones are metal treads on a stringer.
    public func stairSprite(_ c: IsoCell, _ room: IsoRoom) -> IsoSprite {
        if c.style == "spiral" { return spiralSprite(c) }
        let h = c.z - c.base
        let fl = FLOORS[Iso.floorOf(room, c.f).floor ?? ""] ?? FLOORS["stone"]!
        let base = (WALLS[Iso.floorOf(room, 0).wall ?? ""] ?? WALLS["brick"]!).base
        let up = c.up != 0 ? c.up : -1
        let span = c.span ?? [c.z - c.rise / 2, c.z + c.rise / 2]
        let lo = span[0] - c.z, hi = span[1] - c.z
        let TREADS = max(3, min(6, jsRound((hi - lo) / 7)))
        let key = "stair|\(c.style)|\(c.dir)|\(up)|\(jsNum(h))|\(jsNum(lo))|\(jsNum(hi))|\(fl.base)|\(base)"
        return cached(key) { renderSprite(1, 1, 16 + hi, { P in
            let Dt = TU / TREADS
            // Tread i (0 = lowest) as [u, height]: u is its start along the climb axis.
            var treads = (0..<Int(TREADS)).map { i -> (Double, Double) in
                (up > 0 ? D(i) * Dt : TU - D(i + 1) * Dt, lo + ((hi - lo) * D(i + 1)) / TREADS)
            }
            // Back to front, so nearer treads paint over the ones behind.
            treads = treads.jsSorted { $0.0 - $1.0 }
            func at(_ u: Double, _ z0: Double, _ hh: Double, _ col: TLR, _ rim: Bool) {
                if c.dir == "x" { P.box(u, 0, z0, Dt, TU, hh, col, rim) } else { P.box(0, u, z0, TU, Dt, hh, col, rim) }
            }
            if c.style == "solid" {
                let stone = TLR(lt(fl.base, 0.08), base, dk(base, 0.32))
                for (u, z1) in treads { at(u, -h, z1 + h, stone, false) }
                for (u, z1) in treads {
                    // A worn lit nosing on each tread.
                    if c.dir == "x" { P.top(up > 0 ? u : u + Dt - 1, 0, 1, TU, lt(fl.base, 0.3), z1) }
                    else { P.top(0, up > 0 ? u : u + Dt - 1, TU, 1, lt(fl.base, 0.3), z1) }
                }
                return
            }
            let metal = TLR("#8a92aa", "#555c72", "#41475a")
            // Stringer along the open side, sloping with the treads.
            for (u, z1) in treads {
                if c.dir == "x" { P.box(u, TU - 2, z1 - 6, Dt, 2, 5, "#3a3f50", false) } else { P.box(TU - 2, u, z1 - 6, 2, Dt, 5, "#3a3f50", false) }
            }
            for (u, z1) in treads { at(u, z1 - 2, 2, metal, true) }
        }, false, max(h, -lo) + 8) }
    }

    /// A spiral stair in one tile: wooden treads winding round an iron pole.
    func spiralSprite(_ c: IsoCell) -> IsoSprite {
        let total = c.rise * 2
        let fx = c.from[0], fy = c.from[1], tx = c.to[0], ty = c.to[1]
        return cached("spiral|\(jsNum(c.rise))|\(fx - c.x),\(fy - c.y)|\(tx - c.x),\(ty - c.y)") { renderSprite(1, 1, 24 + c.rise, { P in
            let a0 = JSMath.atan2(D(fy - c.y), D(fx - c.x))
            let a1 = JSMath.atan2(D(ty - c.y), D(tx - c.x))
            var sweep = jsMod(jsMod(a1 - a0, PI * 2) + PI * 2, PI * 2)
            if sweep < PI / 2 { sweep += PI * 2 }
            if total > 80 { sweep += PI * 2 }
            let n = max(6, jsRound(total / 6))
            struct T { var a, z, x, y: Double }
            let treads = (0..<Int(n)).map { i -> T in
                let a = a0 + (sweep * (D(i) + 0.5)) / n
                return T(a: a, z: -c.rise + (total * D(i + 1)) / n, x: 8 + JSMath.cos(a) * 4.5, y: 8 + JSMath.sin(a) * 4.5)
            }
            let wood = TLR("#b07a4a", "#8a5a36", "#6e4428")
            func tread(_ t: T) {
                P.box(t.x - 3, t.y - 3, t.z - 2, 6, 6, 2, wood, false)
                let rx = 8 + JSMath.cos(t.a) * 7
                let ry = 8 + JSMath.sin(t.a) * 7
                P.box(rx - 0.5, ry - 0.5, t.z, 1, 1, 11, "#5a6075", false)
                P.box(rx - 1, ry - 1, t.z + 11, 2, 2, 1, "#8a92aa", false)
            }
            func order(_ p: T, _ q: T) -> Double { let d = (p.x + p.y) - (q.x + q.y); return d != 0 && !d.isNaN ? d : p.z - q.z }
            let behind = treads.filter { $0.x + $0.y < 16 }.jsSorted(order)
            let before = treads.filter { $0.x + $0.y >= 16 }.jsSorted(order)
            behind.forEach(tread)
            P.box(7, 7, -c.rise, 2, 2, total + 14, TLR("#9aa3b2", "#5a6075", "#41475a"), false)
            P.box(6.5, 6.5, c.rise + 13, 3, 3, 2, "#e8b13a", false)
            before.forEach(tread)
        }, false, c.rise + 8) }
    }

    /// A run of railing along one edge of a tile: posts and a top bar, maybe hung with fairy lights.
    func railSprite(_ room: IsoRoom, _ f: Int, _ plane: String, _ lights: Bool, _ k: Int) -> IsoSprite {
        let w = WALLS[Iso.floorOf(room, f).wall ?? ""] ?? WALLS["navy"]!
        let bulbs = ["#ffd65a", "#ff8fb1", "#7ad1ff", "#9dff8a"]
        return cached("rail|\(plane)|\(w.base)|\(lights ? String(k % 4) : "-")") { renderSprite(1, 1, 18, { P in
            let c = lt(w.base, 0.15)
            func at(_ u: Double, _ z: Double) -> (Double, Double, Double) { plane == "y" ? (u, -1, z) : (-1, u, z) }
            if plane == "y" {
                for u in [1.0, 8] { P.box(u, -2, 0, 2, 2, 14, c, false) }
                P.box(0, -2, 13, TU, 2, 2, lt(c, 0.2), false)
                P.box(0, -2, 6, TU, 2, 1, c, false)
            } else {
                for u in [1.0, 8] { P.box(-2, u, 0, 2, 2, 14, c, false) }
                P.box(-2, 0, 13, 2, TU, 2, lt(c, 0.2), false)
                P.box(-2, 0, 6, 2, TU, 1, c, false)
            }
            if lights {
                for (u, z, i) in [(3.0, 12.0, 0), (8, 11, 1), (13, 12, 2)] {
                    let p = at(u, z)
                    P.dot(p.0, p.1, p.2, "*\(bulbs[(k + i) % 4])", 1, 2)
                    let q = at(u, z - 1)
                    P.glow(q.0, q.1, q.2, 5, "rgba(255,214,120,0.28)")
                }
            }
        }, false) }
    }

    /// A little block of each kind, for the palette.
    public func blockSprite(_ id: String) -> IsoSprite {
        let b = BLOCKS[id] ?? BLOCKS["brick"]!
        return cached("block|\(id)") { renderSprite(1, 1, 8, { P in
            let fid = FLOORS[b["floor"]?.string ?? ""] != nil ? b["floor"]!.string! : "stone"
            let fl = FLOORS[fid]!
            if b["kind"]?.string == "water" { waterBox(P, 1, 1, 14, [0, 0]); return }
            if b["thin"]?.truthy ?? false {
                if b["base"]?.string == "stilts" { stiltPosts(P, 1, 1, 18) }
                P.box(0, 0, -SLAB, TU, TU, SLAB, TLR(fl.base, "#5a3a2a", "#432a1e"), false)
            } else if b["base"]?.string == "earth" { earthFaces(P, 1, 1, 16, true) }
            else { brickFaces(P, 1, 1, 16, (WALLS[b["wall"]?.string ?? ""] ?? WALLS["brick"]!).base) }
            // Just the block: walls are put up by hand now, so an indoor block comes without them.
            floorTile(P, fid, 0, 0)
        }, false, 24) }
    }

    // ---- The scene ----------------------------------------------------------------------
    /// Everything that needs depth sorting, as boxes in tile space with z in world units.
    public func sceneItems(_ room: IsoRoom, _ s: @escaping (Int) -> IsoMoment) -> [IsoItem] {
        let L = Iso.layoutOf(room)
        var items: [IsoItem] = []
        let e = 0.02
        let C = Iso.cells(room)
        for (f, a) in L.areas.enumerated() {
            for r in a.rects {
                let (x, y, w, d) = (D(r[0]), D(r[1]), D(r[2]), D(r[3]))
                let z0 = a.kind == "water" ? a.z - (a.depth.flatMap { $0 != 0 ? $0 : nil } ?? 40) - SLAB : a.thin ? a.z - SLAB : -SLAB
                items.append(IsoItem(x0: x, y0: y, x1: x + w - e, y1: y + d - e, z0: z0, z1: a.z, sprite: { [unowned self] in self.slabSprite(room, f, r, s(-1).weather) },
                                     wx: x * TU, wy: y * TU, wz: a.z))
                if a.kind == "water" {
                    items.append(IsoItem(x0: x, y0: y, x1: x + w - e, y1: y + d - e, z0: a.z - 0.02, z1: a.z - 0.001,
                                         sprite: { [unowned self] in self.waterSurface(room, f, r, (s(-1).frame % 8)) }, wx: x * TU, wy: y * TU, wz: a.z))
                }
            }
            for wall in a.walls {
                if wall.facade { continue }
                let at = D(wall.at), from = D(wall.from), to = D(wall.to)
                let (x0, x1, y0, y1) = wall.plane == "y" ? (from, to, at - 0.3, at - e) : (at - 0.3, at - e, from, to)
                items.append(IsoItem(x0: x0, y0: y0, x1: x1, y1: y1, z0: a.z, z1: a.z + wall.h, sprite: { [unowned self] in self.wallSprite(room, f, wall) },
                                     wx: (wall.plane == "y" ? from : at) * TU, wy: (wall.plane == "y" ? at : from) * TU, wz: a.z))
            }
            if !a.rails.isEmpty {
                // A railing on each edge it was put on that is still open: not inside the area, not
                // along a wall, and not where a neighbouring floor or the top of a flight meets it.
                func inside(_ x: Int, _ y: Int) -> Bool { a.rects.contains { x >= $0[0] && x < $0[0] + $0[2] && y >= $0[1] && y < $0[1] + $0[3] } }
                func onWall(_ plane: String, _ at: Int, _ u: Int) -> Bool { a.walls.contains { !$0.facade && $0.plane == plane && $0.at == at && u >= $0.from && u < $0.to } }
                func meets(_ x: Int, _ y: Int) -> Bool { C.at(x, y).contains { abs($0.z - a.z) <= 20 } || L.higher(x, y, a.z) }
                var k = 0
                let lights = a.lights
                for rl in a.rails {
                    let (plane, edge, u) = (rl.plane, rl.at, rl.u)
                    let sides = Iso.edgeSides(plane, edge, u)
                    let (p, q) = (sides[0], sides[1])
                    let (ix, iy) = inside(p.0, p.1) ? p : q
                    let (ox, oy) = ix == p.0 && iy == p.1 ? q : p
                    if inside(ox, oy) || onWall(plane, edge, u) || meets(ox, oy) { continue }
                    let n = k; k += 1
                    if plane == "y" {
                        items.append(IsoItem(x0: D(u), y0: D(edge) - 0.1, x1: D(u + 1), y1: D(edge) - e / 2, z0: a.z, z1: a.z + 16,
                                             sprite: { [unowned self] in self.railSprite(room, f, "y", lights, n) }, wx: D(u) * TU, wy: D(edge) * TU, wz: a.z))
                    } else {
                        items.append(IsoItem(x0: D(edge) - 0.1, y0: D(u), x1: D(edge) - e / 2, y1: D(u + 1), z0: a.z, z1: a.z + 16,
                                             sprite: { [unowned self] in self.railSprite(room, f, "x", lights, n) }, wx: D(edge) * TU, wy: D(u) * TU, wz: a.z))
                    }
                }
            }
        }
        for c in C.list where c.kind == "stair" {
            let z0 = c.style == "solid" ? c.base : c.z - c.rise
            items.append(IsoItem(x0: D(c.x), y0: D(c.y), x1: D(c.x) + 1 - e, y1: D(c.y) + 1 - e, z0: z0, z1: c.span.map { $0[1] } ?? c.z + c.rise / 2,
                                 sprite: { [unowned self] in self.stairSprite(c, room) }, wx: D(c.x) * TU, wy: D(c.y) * TU, wz: c.z, stair: c))
        }
        for (i, o) in room.objects.enumerated() {
            guard let def = OBJECTS[o.type] else { continue }
            let z = Iso.floorZ(room, o.f)
            let sprite = { [unowned self] in self.objectSprite(o.type, o.flip, s(i)) }
            let X = D(o.x), Y = D(o.y)
            if def.wall {
                let (x0, x1, y0, y1) = o.flip ? (X - 0.01, X, Y, Y + D(def.w)) : (X, X + D(def.w), Y - 0.01, Y)
                items.append(IsoItem(x0: x0, y0: y0, x1: x1, y1: y1, z0: z + 1, z1: z + (def.top ?? 60), sprite: sprite, wx: X * TU, wy: Y * TU, wz: z, obj: i))
                continue
            }
            let fp = Iso.footprint(o)!
            items.append(IsoItem(x0: D(fp.x), y0: D(fp.y), x1: D(fp.x + fp.w), y1: D(fp.y + fp.d), z0: z + (def.flat ? 0 : 0.02), z1: z + (def.flat ? 0.01 : def.h),
                                 sprite: sprite, wx: X * TU, wy: Y * TU, wz: z, obj: i))
        }
        return items
    }

    // Back to front: A is drawn first when it lies wholly behind or below B and B is not behind A.
    static let SEP_E = 1e-6
    static func sep(_ a: IsoItem, _ b: IsoItem) -> Bool { a.x1 <= b.x0 + SEP_E || a.y1 <= b.y0 + SEP_E || a.z1 <= b.z0 + SEP_E }
    static func drawnBefore(_ b: IsoItem, _ a: IsoItem) -> Bool { sep(b, a) && !sep(a, b) }
    static func outerOrder(_ a: IsoItem, _ b: IsoItem) -> Double {
        let d = a.z0 - b.z0
        return d != 0 && !d.isNaN ? d : (a.x0 + a.y0) - (b.x0 + b.y0)
    }
    public func sortItems(_ items: [IsoItem]) -> [IsoItem] { sortScene(items, []) }

    var order: (key: String, n: Int, before: [[Int]], outer: [Int])? = nil
    /// sortItems(scenery + extra): the scenery's own order is worked out once per room state.
    func sortScene(_ items: [IsoItem], _ extra: [IsoItem], key: String? = nil) -> [IsoItem] {
        let n = items.count
        let o: (key: String, n: Int, before: [[Int]], outer: [Int])
        if let key = key, let cached = order, cached.key == key, cached.n == n { o = cached } else {
            let before = items.indices.map { i in items.indices.filter { j in j != i && IsoRenderer.drawnBefore(items[j], items[i]) } }
            let outer = Array(items.indices).jsSorted { IsoRenderer.outerOrder(items[$0], items[$1]) }
            o = (key ?? "", n, before, outer)
            if key != nil { order = o }
        }
        let all = items + extra
        var out: [IsoItem] = []
        var mark = [Bool](repeating: false, count: all.count)
        func visit(_ i: Int) {
            if mark[i] { return }
            mark[i] = true
            let a = all[i]
            if i < n {
                for j in o.before[i] { visit(j) }
                for k in n..<all.count where IsoRenderer.drawnBefore(all[k], a) { visit(k) }
            } else {
                for j in 0..<all.count where j != i && IsoRenderer.drawnBefore(all[j], a) { visit(j) }
            }
            out.append(a)
        }
        let moving = Array(n..<all.count).jsSorted { IsoRenderer.outerOrder(all[$0], all[$1]) }
        var m = 0
        for i in o.outer {
            while m < moving.count && IsoRenderer.outerOrder(all[moving[m]], all[i]) < 0 { visit(moving[m]); m += 1 }
            visit(i)
        }
        while m < moving.count { visit(moving[m]); m += 1 }
        return out
    }

    // ---- Drawing --------------------------------------------------------------------------
    var held: (room: IsoRoom, o: (x: Double, y: Double))? = nil
    func origin(_ room: IsoRoom) -> (x: Double, y: Double) {
        if let h = held, h.room === room { return h.o }
        return Iso.origin(room)
    }
    func holding<T>(_ room: IsoRoom, _ fn: () -> T) -> T {
        if held != nil { return fn() }
        held = (room, Iso.origin(room))
        defer { held = nil }
        return fn()
    }
    func project(_ room: IsoRoom, _ x: Double, _ y: Double, _ z: Double) -> (x: Double, y: Double) {
        let o = origin(room)
        return (o.x + x - y, o.y + (x + y) / 2 - z)
    }

    public func blit(_ ctx: Ctx2D, _ room: IsoRoom, _ sp: IsoSprite, _ wx: Double, _ wy: Double, _ wz: Double, _ z: Double) {
        let p = project(room, wx, wy, wz)
        ctx.drawImage(sp.canvas, jsRound((p.x - sp.ax) * z), jsRound((p.y - sp.ay) * z), D(sp.canvas.width) * z, D(sp.canvas.height) * z)
    }
    func glows(_ ctx: Ctx2D, _ room: IsoRoom, _ sp: IsoSprite, _ wx: Double, _ wy: Double, _ wz: Double, _ z: Double, _ alpha: Double = 1) {
        if sp.glows.isEmpty { return }
        let p = project(room, wx, wy, wz)
        ctx.save()
        ctx.globalCompositeOperation = "lighter"
        ctx.globalAlpha = alpha
        for g in sp.glows {
            let x = (p.x - sp.ax + g.x) * z
            let y = (p.y - sp.ay + g.y) * z
            bloom(ctx, x, y, g.r * z, g.c, g.pool)
        }
        ctx.restore()
    }
    func bloom(_ ctx: Ctx2D, _ x: Double, _ y: Double, _ r: Double, _ c: String, _ pool: Bool) {
        ctx.save()
        ctx.translate(x, y)
        if pool { ctx.scale(1, 0.5) }
        let grad = ctx.createRadialGradient(0, 0, 0, 0, 0, r)
        grad.addColorStop(0, c)
        grad.addColorStop(1, "rgba(0,0,0,0)")
        ctx.fillStyle = .gradient(grad)
        ctx.fillRect(-r, -r, r * 2, r * 2)
        ctx.restore()
    }

    /// Light by the hour and the weather. After dark (and at dusk, and under rain) the room is lit
    /// with a light map; the day keeps its own colours, with a warm wash late in the afternoon.
    public static func lightFor(_ hour: Double, _ weather: String?) -> IsoLight {
        var L = IsoLight()
        if hour >= 20 || hour < 5 { L.ambient = [62, 70, 128]; L.glow = 0.9; L.indoor = 1; L.vignette = 0.45; L.reach = 1 }
        else if hour >= 18 || hour < 6 { L.ambient = [205, 150, 170]; L.glow = 0.8; L.indoor = 0.5; L.vignette = 0.25; L.reach = 0.7; L.warm = "rgba(255,130,70,0.08)" }
        else if hour >= 16 { L.warm = "rgba(255,170,90,0.08)"; L.sun = "rgba(255,236,200,0.12)"; L.glow = 0.9 }
        else { L.sun = "rgba(255,250,232,0.16)"; L.glow = 0.6 }
        if weather == "rain" {
            let k = [0.82, 0.86, 0.92]
            let a = L.ambient.map { am in am.enumerated().map { $0.element * k[$0.offset] } } ?? [222, 228, 240]
            let hadAmbient = L.ambient != nil
            L.sun = nil
            L.indoor = max(L.indoor ?? 0, 0.35)
            L.vignette = max(L.vignette ?? 0, hadAmbient ? 0.3 : 0.12)
            L.reach = L.reach.flatMap { $0 != 0 ? $0 : nil } ?? 0.5
            L.glow = (L.glow.flatMap { $0 != 0 ? $0 : nil } ?? 0.75) + 0.2
            L.ambient = a
        }
        if weather == "snow" {
            if let am = L.ambient { L.ambient = am.map { min(255, $0 + 18) } }
            else { L.sky = ["rgba(225,235,255,0.12)", "rgba(200,215,245,0.06)"] }
        }
        // The skies from the recruit machine are night things: under them the day goes dark as an evening
        // would. The aurora's dark is greener, with its own green light falling from above.
        let deep = hour >= 20 || hour < 5
        if weather == "aurora" {
            var A = IsoLight()
            A.ambient = deep ? [50, 92, 112] : [76, 112, 140]; A.glow = 0.9; A.indoor = deep ? 1 : 0.7; A.vignette = deep ? 0.45 : 0.35; A.reach = 1
            A.sky = ["rgba(120,255,190,0.12)", "rgba(120,255,190,0)"]
            L = A
        }
        if weather == "fireflies" && !deep {
            var F = IsoLight()
            F.ambient = [98, 100, 152]; F.glow = 0.9; F.indoor = 0.8; F.vignette = 0.38; F.reach = 0.9
            L = F
        }
        // Fireworks: a deep night. The full moon: a bright, silver one. Bats: a purple one.
        if weather == "fireworks" {
            var F = IsoLight()
            F.ambient = deep ? [54, 58, 112] : [70, 74, 128]; F.glow = 0.9; F.indoor = deep ? 1 : 0.8; F.vignette = 0.42; F.reach = 1
            L = F
        }
        if weather == "fullmoon" {
            var F = IsoLight()
            F.ambient = deep ? [96, 108, 158] : [106, 116, 164]; F.glow = 0.9; F.indoor = deep ? 0.9 : 0.7; F.vignette = 0.32; F.reach = 0.9
            F.sky = ["rgba(255,246,214,0.1)", "rgba(255,246,214,0)"]
            L = F
        }
        if weather == "bats" {
            var F = IsoLight()
            F.ambient = deep ? [74, 54, 112] : [90, 68, 128]; F.glow = 0.9; F.indoor = deep ? 1 : 0.8; F.vignette = 0.45; F.reach = 1
            F.sky = ["rgba(170,100,220,0.12)", "rgba(170,100,220,0)"]
            L = F
        }
        // Meteors and the Milky Way: a clear, deep blue night. Sky lanterns: a warm one. The UFO: a green one.
        if weather == "meteors" || weather == "milkyway" {
            var F = IsoLight()
            F.ambient = deep ? [52, 60, 118] : [68, 76, 134]; F.glow = 0.9; F.indoor = deep ? 1 : 0.8; F.vignette = 0.42; F.reach = 1
            F.sky = ["rgba(190,180,255,0.1)", "rgba(190,180,255,0)"]
            L = F
        }
        if weather == "lanterns" {
            var F = IsoLight()
            F.ambient = deep ? [96, 72, 92] : [108, 84, 104]; F.glow = 0.95; F.indoor = deep ? 1 : 0.8; F.vignette = 0.38; F.reach = 1
            F.sky = ["rgba(255,170,80,0.12)", "rgba(255,170,80,0)"]
            L = F
        }
        if weather == "ufo" {
            var F = IsoLight()
            F.ambient = deep ? [56, 88, 96] : [70, 102, 112]; F.glow = 0.9; F.indoor = deep ? 1 : 0.8; F.vignette = 0.42; F.reach = 1
            F.sky = ["rgba(140,255,190,0.1)", "rgba(140,255,190,0)"]
            L = F
        }
        return L
    }

    static func rgbaParts(_ c: String) -> [Double] {
        var out: [Double] = []
        var cur = ""
        for ch in c { if ch.isASCII && (ch.isNumber || ch == ".") { cur.append(ch) } else if !cur.isEmpty { out.append(Double(cur) ?? .nan); cur = "" } }
        if !cur.isEmpty { out.append(Double(cur) ?? .nan) }
        return out
    }
    static func mix(_ a: [Double], _ k: Double) -> String { "rgb(\(a.map { jsNum(jsRound(min(255, $0 * k))) }.joined(separator: ",")))" }

    var SUNMAP: Ctx2D? = nil
    /// Brighten what is drawn (and only that) by screening a colour over it.
    func screenOver(_ ctx: Ctx2D, _ color: String) {
        let W = ctx.width, H = ctx.height
        if SUNMAP == nil || SUNMAP!.width != W || SUNMAP!.height != H { SUNMAP = maker.make(W, H) }
        let g = SUNMAP!
        g.setTransform(1, 0, 0, 1, 0, 0)
        g.globalCompositeOperation = "copy"
        g.fillStyle = .color(color)
        g.fillRect(0, 0, D(W), D(H))
        g.globalCompositeOperation = "destination-in"
        g.drawImage(ctx, 0, 0)
        ctx.save()
        ctx.setTransform(1, 0, 0, 1, 0, 0)
        ctx.globalCompositeOperation = "screen"
        ctx.drawImage(g, 0, 0)
        ctx.restore()
    }

    var LIGHTMAP: Ctx2D? = nil
    func applyLightmap(_ ctx: Ctx2D, _ room: IsoRoom, _ z: Double, _ lights: [(IsoSprite, IsoItem)], _ light: IsoLight) {
        let W = ctx.width, H = ctx.height
        if LIGHTMAP == nil || LIGHTMAP!.width != W || LIGHTMAP!.height != H { LIGHTMAP = maker.make(W, H) }
        let g = LIGHTMAP!
        paintLight(g, ctx.getTransform(), room, z, lights, light)
        // Only over what is drawn, then multiplied in.
        g.globalCompositeOperation = "destination-in"
        g.drawImage(ctx, 0, 0)
        ctx.save()
        ctx.setTransform(1, 0, 0, 1, 0, 0)
        ctx.globalCompositeOperation = "multiply"
        ctx.drawImage(g, 0, 0)
        ctx.restore()
    }
    /// The light map itself (before it is cut to what is drawn): ambient, room light, every glow, vignette.
    func paintLight(_ g: Ctx2D, _ transform: CanvasMatrix, _ room: IsoRoom, _ z: Double, _ lights: [(IsoSprite, IsoItem)], _ light: IsoLight) {
        let W = g.width, H = g.height
        g.setTransform(1, 0, 0, 1, 0, 0)
        g.globalCompositeOperation = "source-over"
        g.globalAlpha = 1
        // Ambient, a touch brighter up top where the sky reaches.
        let amb = g.createLinearGradient(0, 0, 0, D(H))
        amb.addColorStop(0, IsoRenderer.mix(light.ambient!, 1.12))
        amb.addColorStop(1, IsoRenderer.mix(light.ambient!, 0.86))
        g.fillStyle = .gradient(amb)
        g.fillRect(0, 0, D(W), D(H))
        g.setTransform(transform)
        g.globalCompositeOperation = "lighter"
        for b in lightBlooms(room, z, lights, light) { bloom(g, b.x, b.y, b.r, b.c, b.pool) }
        g.setTransform(1, 0, 0, 1, 0, 0)
        if let vig = light.vignette, vig != 0, !vig.isNaN {
            let Wd = D(W), Hd = D(H)
            let v = g.createRadialGradient(Wd / 2, Hd * 0.55, min(Wd, Hd) * 0.22, Wd / 2, Hd * 0.55, max(Wd, Hd) * 0.72)
            v.addColorStop(0, "rgba(0,0,0,0)")
            v.addColorStop(1, "rgba(0,0,0,\(jsNum(vig)))")
            g.globalCompositeOperation = "source-over"
            g.fillStyle = .gradient(v)
            g.fillRect(0, 0, Wd, Hd)
        }
    }

    /// One bloom: a round gradient from colour c at (x, y) to nothing at r (a pool is half as tall); alpha is the pass's.
    typealias Bloom = (x: Double, y: Double, r: Double, c: String, pool: Bool, alpha: Double)
    /// The light map's blooms, in the order paintLight adds them.
    func lightBlooms(_ room: IsoRoom, _ z: Double, _ lights: [(IsoSprite, IsoItem)], _ light: IsoLight) -> [Bloom] {
        var out: [Bloom] = []
        // Lit rooms: a broad warm light over every indoor floor.
        if let indoor = light.indoor, indoor != 0, !indoor.isNaN {
            for a in Iso.layoutOf(room).areas where a.kind == "room" {
                for r in a.rects {
                    let (x, y, w, d) = (D(r[0]), D(r[1]), D(r[2]), D(r[3]))
                    let p = project(room, (x + w / 2) * TU, (y + d / 2) * TU, a.z + 24)
                    out.append((p.x * z, p.y * z, max(w, d) * TU * 1.05 * z, "rgba(255,196,128,\(jsNum(0.85 * indoor)))", false, 1))
                }
            }
        }
        // Every glow in the scene is a light: wider and stronger than its bloom.
        for (sp, it) in lights {
            let p = project(room, it.wx, it.wy, it.wz)
            for gl in sp.glows {
                let parts = IsoRenderer.rgbaParts(gl.c)
                let r = parts[0], gg = parts[1], b = parts[2], a = parts.count > 3 ? parts[3] : 1
                let x = (p.x - sp.ax + gl.x) * z
                let y = (p.y - sp.ay + gl.y) * z
                out.append((x, y, gl.r * z * (gl.pool ? 1.6 : 2.4), "rgba(\(jsNum(r)),\(jsNum(gg)),\(jsNum(b)),\(jsNum(min(1, a * 2 * (light.reach ?? .nan)))))", gl.pool, 1))
            }
        }
        return out
    }
    /// The glows' blooms, in the order glowPasses adds them.
    func glowBlooms(_ room: IsoRoom, _ z: Double, _ lights: [(IsoSprite, IsoItem)], _ light: IsoLight) -> [Bloom] {
        var out: [Bloom] = []
        var pass = light.glow ?? .nan
        while pass > 0 {
            for (sp, it) in lights where !sp.glows.isEmpty {
                let p = project(room, it.wx, it.wy, it.wz)
                for g in sp.glows { out.append(((p.x - sp.ax + g.x) * z, (p.y - sp.ay + g.y) * z, g.r * z, g.c, g.pool, min(1, pass))) }
            }
            pass -= 1
        }
        return out
    }

    /// Tiles open to the sky, where weather falls.
    func skyTiles(_ room: IsoRoom) -> [(x: Int, y: Int, z: Double)] {
        var out: [(x: Int, y: Int, z: Double)] = []
        for (f, a) in Iso.layoutOf(room).areas.enumerated() {
            for r in a.rects { for y in r[1]..<(r[1] + r[3]) { for x in r[0]..<(r[0] + r[2]) where exposed(room, f, x, y) { out.append((x, y, a.z)) } } }
        }
        return out
    }

    /// Falling petals and leaves: four shapes each, in three colourings (src/art).
    func drawPiece(_ ctx: Ctx2D, _ kind: String, _ turn: Int, _ flip: Bool, _ colouring: Int, _ x: Double, _ y: Double, _ z: Double) {
        guard let shapes = Art.terrain().pieces[kind], !shapes.isEmpty else { return }
        let e = shapes[((turn % shapes.count) + shapes.count) % shapes.count][colouring]
        guard e.count >= 5 else { return }
        let im = Art.terrainImage(e[0])
        let cols = Art.terrain().colours
        let (x0, y0, W, H) = (e[1], e[2], e[3], e[4])
        for j in 0..<H {
            for i in 0..<W {
                let ii = i - x0, jj = j - y0
                let c = ii >= 0 && jj >= 0 && ii < im.w && jj < im.h ? Int(im.px[jj * im.w + ii]) : -1
                if c < 0 { continue }
                ctx.fillStyle = .color(cols[c])
                ctx.fillRect((x + D(flip ? W - 1 - i : i)) * z, (y + D(j)) * z, z, z)
            }
        }
    }

    /// The aurora: two curtains of light up behind the house, swaying, brighter in streaks, drawn under what
    /// is already there (destination-over), in columns 2 fine pixels wide (iso.js drawAurora).
    func drawAurora(_ ctx: Ctx2D, _ z: Double, _ time: Double) {
        let w = jsCeil(D(ctx.width) / z)
        let h = jsCeil(D(ctx.height) / z)
        ctx.save()
        ctx.globalCompositeOperation = "destination-over"
        for c in CURTAINS {
            for x in stride(from: 0.0, to: w, by: 2) {
                let e = min(1, min(x / (w * 0.3), (w - x) / (w * 0.3)))
                let edge = e * e
                let ray = 0.55 + 0.45 * JSMath.sin(x * 0.21 + time * 0.8 + JSMath.sin(x * 0.06 + time * 0.25 + c.ph) * 2)
                let a = jsRound(ray * edge * c.k * 8) / 8
                if a <= 0 { continue }
                let sway = JSMath.sin(x * 0.018 + time * 0.12 + c.ph) * 0.6 + JSMath.sin(x * 0.047 - time * 0.07 + c.ph * 2) * 0.4
                let foot = jsRound(h * (c.foot + sway * 0.05))
                let tall = jsRound(h * c.tall * (0.75 + 0.25 * JSMath.sin(x * 0.031 + time * 0.2 + c.ph)))
                for p in AURORA {
                    let y0 = foot - jsRound(tall * p.hi)
                    let y1 = foot - jsRound(tall * p.lo)
                    if y1 <= y0 { continue }
                    ctx.fillStyle = .color("rgba(\(p.r),\(p.g),\(p.b),\(jsNum(p.k * a)))")
                    ctx.fillRect(x * z, y0 * z, 2 * z, (y1 - y0) * z)
                }
            }
        }
        ctx.restore()
    }

    /// Fireflies: little lights drifting low over the open ground, each over one spot for a while and then
    /// another, blinking slowly (iso.js drawFireflies).
    func drawFireflies(_ ctx: Ctx2D, _ room: IsoRoom, _ z: Double, _ time: Double) {
        let sky = skyTiles(room)
        if sky.isEmpty { return }
        let count = Int(min(64, max(8, jsRound(D(sky.count) * 0.5))))
        ctx.save()
        for i in 0..<count {
            let I = D(i)
            let run = time / 14 + hash(I, 7)
            let n = jsFloor(run)
            let t = run - n
            let blink = min(1, max(0, JSMath.sin(time * (1.3 + hash(I, 9)) + I * 2.1) * 0.8 + 0.4))
            let a = jsRound(blink * min(1, min(t / 0.1, (1 - t) / 0.1)) * 4) / 4
            if a <= 0 { continue }
            let cell = sky[Int(jsFloor(hash(I * 31 + n, 1) * D(sky.count)))]
            let sp = 0.6 + hash(I, 8) * 0.6
            let x = (D(cell.x) + 0.5 + JSMath.sin(time * 0.5 * sp + I * 1.7) * 0.45) * TU
            let y = (D(cell.y) + 0.5 + JSMath.cos(time * 0.37 * sp + I * 2.3) * 0.45) * TU
            let up = 5 + 9 * (0.5 + 0.5 * JSMath.sin(time * 0.8 * sp + I))
            let p = project(room, x, y, cell.z + up)
            let px = jsRound(p.x) * z
            let py = jsRound(p.y) * z
            // A cross of light round a core of 2 x 2, fainter further out.
            ctx.globalAlpha = a
            for f in FIREFLY {
                ctx.fillStyle = .color(f.col)
                ctx.fillRect(px - f.r * z, py, (2 + 2 * f.r) * z, 2 * z)
                if f.r != 0 { ctx.fillRect(px, py - f.r * z, 2 * z, (2 + 2 * f.r) * z) }
            }
        }
        ctx.restore()
    }

    /// Fireworks: shells going up behind the house and bursting into rings of sparks that spread, sag and fade,
    /// a few at a time, each its own colour; under what is there, in 2 x 2 fine pixels (iso.js drawFireworks).
    func drawFireworks(_ ctx: Ctx2D, _ z: Double, _ time: Double) {
        let w = jsCeil(D(ctx.width) / z)
        let h = jsCeil(D(ctx.height) / z)
        ctx.save()
        ctx.globalCompositeOperation = "destination-over"
        for i in 0..<5 {
            let I = D(i)
            let T = 3.2 + hash(I, 3) * 1.6
            let run = time / T + hash(I, 4)
            let n = jsFloor(run)
            let t = run - n
            let cx = jsRound(w * (0.1 + 0.8 * hash(I * 13 + n, 1)))
            let cy = jsRound(h * (0.1 + 0.2 * hash(I * 17 + n, 2)))
            let (r, g, b) = FIREWORK[Int(jsFloor(hash(I * 7 + n, 5) * D(FIREWORK.count)))]
            if t < 0.22 {
                // Going up: a bright head and a short warm trail.
                let y = jsRound(cy + h * 0.4 * (1 - t / 0.22))
                ctx.fillStyle = .color("rgba(255,236,200,0.9)")
                ctx.fillRect(cx * z, y * z, 2 * z, 2 * z)
                ctx.fillStyle = .color("rgba(255,190,130,0.35)")
                ctx.fillRect(cx * z, (y + 2) * z, 2 * z, 4 * z)
                continue
            }
            let k = (t - 0.22) / 0.78
            let a = jsRound((1 - k) * 8) / 8
            if a <= 0 { continue }
            let R = (4 + 15 * k.squareRoot()) * (0.75 + 0.5 * hash(I + n, 6))
            let drop = jsRound(k * k * 8)
            let spin = hash(I, n) * 6.283
            for j in 0..<14 {
                let ang = (D(j) / 14) * 6.283 + spin
                let dx = JSMath.cos(ang)
                let dy = JSMath.sin(ang)
                ctx.fillStyle = .color("rgba(\(r),\(g),\(b),\(jsNum(a)))")
                ctx.fillRect(jsRound(cx + dx * R) * z, jsRound(cy + dy * R * 0.9 + drop) * z, 2 * z, 2 * z)
                ctx.fillStyle = .color("rgba(\(r),\(g),\(b),\(jsNum(a * 0.4)))")
                ctx.fillRect(jsRound(cx + dx * R * 0.65) * z, jsRound(cy + dy * R * 0.585 + drop * 0.6) * z, 2 * z, 2 * z)
            }
            if k < 0.12 {
                ctx.fillStyle = .color("rgba(255,250,230,0.85)")
                ctx.fillRect((cx - 1) * z, (cy - 1) * z, 4 * z, 4 * z)
            }
        }
        ctx.restore()
    }

    /// The full moon up behind the house to the right, its seas a shade darker, a soft halo and a few stars
    /// twinkling; under what is there, front to back (iso.js drawMoon).
    func drawMoon(_ ctx: Ctx2D, _ z: Double, _ time: Double) {
        let w = jsCeil(D(ctx.width) / z)
        let h = jsCeil(D(ctx.height) / z)
        let R = max(7, jsRound(min(w, h) * 0.05))
        let cx = jsRound(w * 0.78)
        let cy = jsRound(h * 0.14) + R
        ctx.save()
        ctx.globalCompositeOperation = "destination-over"
        for (sx, sy, sr) in MOON_SEAS { roundAt(ctx, z, cx + jsRound(sx * R), cy + jsRound(sy * R), max(1, jsRound(sr * R)), MOON.sea) }
        roundAt(ctx, z, cx, cy, R, MOON.lit)
        roundAt(ctx, z, cx, cy, jsRound(R * 1.35), MOON.halo[0])
        roundAt(ctx, z, cx, cy, jsRound(R * 1.8), MOON.halo[1])
        for i in 0..<10 {
            let I = D(i)
            let a = jsRound((0.5 + 0.5 * JSMath.sin(time * (0.8 + hash(I, 2)) + I * 1.9)) * 4) / 4
            if a <= 0 { continue }
            ctx.fillStyle = .color("rgba(232,240,255,\(jsNum(a * 0.9)))")
            ctx.fillRect(jsRound(w * hash(I, 11)) * z, jsRound(h * 0.35 * hash(I, 12)) * z, z, z)
        }
        ctx.restore()
    }

    /// Bats flitting across the sky behind the house, wings up and down, each on its own wavering line; under
    /// what is there (iso.js drawBats).
    func drawBats(_ ctx: Ctx2D, _ z: Double, _ time: Double) {
        let w = jsCeil(D(ctx.width) / z)
        let h = jsCeil(D(ctx.height) / z)
        ctx.save()
        ctx.globalCompositeOperation = "destination-over"
        ctx.fillStyle = .color("#2a1c3a")
        for i in 0..<8 {
            let I = D(i)
            let T = 9 + hash(I, 3) * 7
            let run = time / T + hash(I, 4)
            let n = jsFloor(run)
            let t = run - n
            let dir: Double = hash(I * 5 + n, 7) < 0.5 ? 1 : -1
            let x = jsRound(dir > 0 ? -10 + (w + 20) * t : w + 10 - (w + 20) * t)
            let y = jsRound(h * (0.06 + 0.3 * hash(I * 3 + n, 8)) + JSMath.sin(time * 2.2 + I * 1.3) * 3)
            let flap = Int(jsFloor(time * (6 + hash(I, 9) * 3) + I)) % 2
            ctx.fillRect(x * z, (y - 1) * z, z, 3 * z)
            ctx.fillRect((x - 1) * z, y * z, 3 * z, z)
            for (dx, dy) in BAT_WINGS[flap] { ctx.fillRect((x + dx) * z, (y + dy) * z, z, z) }
        }
        ctx.restore()
    }

    /// Meteors: a shower of shooting stars behind the house, each a white head falling down to the left with
    /// its tail up to the right, growing as it goes, a few at a time; over a sky of still, faint stars.
    func drawMeteors(_ ctx: Ctx2D, _ z: Double, _ time: Double) {
        let w = jsCeil(D(ctx.width) / z)
        let h = jsCeil(D(ctx.height) / z)
        ctx.save()
        ctx.globalCompositeOperation = "destination-over"
        for i in 0..<6 {
            let I = D(i)
            let T = 2.4 + hash(I, 11) * 2.6
            let run = time / T + hash(I, 12)
            let n = jsFloor(run)
            let t = (run - n) * 2.5      // across the sky in the first two fifths of its turn, then gone a while
            if t >= 1 { continue }
            let far = 30 + hash(I * 3 + n, 15) * 24
            let x = jsRound(w * (0.3 + 0.7 * hash(I * 7 + n, 13)) - far * t)
            let y = jsRound(h * (0.02 + 0.2 * hash(I * 5 + n, 14)) + far * t * 0.5)
            ctx.fillStyle = .color("#ffffff")
            ctx.fillRect(x * z, (y - 1) * z, 2 * z, 2 * z)
            let tail = min(METEOR_TAIL.count, 2 + Int(jsFloor(t * 14)))
            for k in 0..<tail {
                ctx.fillStyle = .color(METEOR_TAIL[k])
                ctx.fillRect((x + 1 + D(k) * 2) * z, (y - 1 - D(k)) * z, 2 * z, z)
            }
        }
        ctx.fillStyle = .color("#c8d0f0")
        for i in 0..<18 { ctx.fillRect(jsFloor(w * hash(D(i), 16)) * z, jsFloor(h * 0.4 * hash(D(i), 17)) * z, z, z) }
        ctx.restore()
    }

    /// Sky lanterns: warm paper lanterns rising slowly behind the house and swaying, the flame in each
    /// flickering; far ones small, near ones bigger, a soft glow round them. Drawn under what is there, so
    /// front first (lanternAt, also for the icon).
    func lanternAt(_ ctx: Ctx2D, _ x: Double, _ y: Double, _ near: Bool, _ lit: String, _ z: Double) {
        if near {
            ctx.fillStyle = .color(lit)
            ctx.fillRect((x - 1) * z, (y + 1) * z, 3 * z, z)
            ctx.fillStyle = .color("#e8862e")
            ctx.fillRect((x + 1) * z, (y - 2) * z, z, 3 * z)
            ctx.fillStyle = .color("#ffb44e")
            ctx.fillRect((x - 1) * z, (y - 2) * z, 3 * z, 3 * z)
            ctx.fillStyle = .color("#d8762a")
            ctx.fillRect(x * z, (y - 3) * z, z, z)
            ctx.fillStyle = .color("rgba(255,180,90,0.22)")
            ctx.fillRect((x - 2) * z, (y - 3) * z, 5 * z, 6 * z)
        } else {
            ctx.fillStyle = .color(lit)
            ctx.fillRect(x * z, (y + 1) * z, 2 * z, z)
            ctx.fillStyle = .color("#f0a04a")
            ctx.fillRect(x * z, (y - 1) * z, 2 * z, 2 * z)
            ctx.fillStyle = .color("rgba(255,180,90,0.18)")
            ctx.fillRect((x - 1) * z, (y - 2) * z, 4 * z, 5 * z)
        }
    }
    func drawLanterns(_ ctx: Ctx2D, _ z: Double, _ time: Double) {
        let w = jsCeil(D(ctx.width) / z)
        let h = jsCeil(D(ctx.height) / z)
        ctx.save()
        ctx.globalCompositeOperation = "destination-over"
        for i in 0..<10 {
            let I = D(i)
            let T = 24 + hash(I, 21) * 16
            let run = time / T + hash(I, 22)
            let n = jsFloor(run)
            let t = run - n
            // Up either side of the house (the corners are what show round it), from a third of the way down.
            let side = hash(I * 3 + n, 23)
            let x = jsRound(w * (side < 0.5 ? 0.01 + 0.5 * side : 0.49 + 0.5 * side) + JSMath.sin(time * 0.8 + I * 2.1) * 2)
            let y = jsRound(h * (0.36 - 0.42 * t))
            let lit = Int(jsFloor(time * 6 + I * 5)) % 4 != 0 ? "#ffe9a0" : "#fff6d8"
            lanternAt(ctx, x, y, hash(I, 24) < 0.4, lit, z)
        }
        ctx.restore()
    }

    /// The Milky Way: a band of stars across the top of the sky behind the house, from low on the left up to
    /// the right, thick with them in its middle, in a haze of fainter ones; they twinkle, and a few big ones
    /// shine in a cross.
    func milkyAt(_ ctx: Ctx2D, _ w: Double, _ h: Double, _ z: Double, _ count: Int, _ time: Double) {
        for i in 0..<count {
            let I = D(i)
            let u = hash(I, 31)
            let v = hash(I, 32) + hash(I, 33) - 1      // across the band: most near its middle
            let x = jsFloor(w * u)
            let y = jsFloor(h * (0.12 - 0.09 * u + 0.05 * v))
            let tw = Int(jsFloor(time * 1.5 + hash(I, 34) * 7)) % 7
            ctx.fillStyle = .color(MILKY[tw == 0 ? 0 : i % 3 == 0 ? 1 : 2])
            ctx.fillRect(x * z, y * z, z, z)
            if I < D(count) / 18 {
                ctx.fillRect((x - 1) * z, y * z, 3 * z, z)
                ctx.fillRect(x * z, (y - 1) * z, z, 3 * z)
            }
        }
        ctx.fillStyle = .color("rgba(206,196,255,0.4)")
        for i in 0..<count * 3 {
            let I = D(i)
            let u = hash(I, 35)
            let v = hash(I, 36) + hash(I, 37) - 1
            ctx.fillRect(jsFloor(w * u) * z, jsFloor(h * (0.12 - 0.09 * u + 0.035 * v)) * z, z, z)
        }
    }
    func drawMilkyWay(_ ctx: Ctx2D, _ z: Double, _ time: Double) {
        let w = jsCeil(D(ctx.width) / z)
        let h = jsCeil(D(ctx.height) / z)
        ctx.save()
        ctx.globalCompositeOperation = "destination-over"
        milkyAt(ctx, w, h, z, 90, time)
        ctx.restore()
    }

    /// A UFO: a flying saucer hovering behind the house, drifting slowly back and forth and bobbing, its rim
    /// lights blinking round in turn; now and then it shines a green beam down. Front first (ufoAt).
    func ufoAt(_ ctx: Ctx2D, _ x: Double, _ y: Double, _ z: Double, _ blink: Int, _ beam: Int) {
        ctx.fillStyle = .color("#ffffff")
        ctx.fillRect((x - 1) * z, (y - 4) * z, z, z)
        for k in 0..<5 {
            ctx.fillStyle = .color(UFO_LIGHTS[(k + blink) % 3])
            ctx.fillRect((x - 6 + D(k) * 3) * z, (y - 1) * z, z, z)
        }
        for r in UFO_ROWS {
            ctx.fillStyle = .color(r.c)
            ctx.fillRect((x + r.dx) * z, (y + r.dy) * z, r.len * z, z)
        }
        ctx.fillStyle = .color("rgba(140,255,190,0.2)")
        for k in 0..<max(0, beam) {
            let s = D(k / 2)
            ctx.fillRect((x - 3 - s) * z, (y + 1 + D(k) * 2) * z, (6 + 2 * s) * z, 2 * z)
        }
    }
    func drawUfo(_ ctx: Ctx2D, _ z: Double, _ time: Double) {
        let w = jsCeil(D(ctx.width) / z)
        let h = jsCeil(D(ctx.height) / z)
        ctx.save()
        ctx.globalCompositeOperation = "destination-over"
        let x = jsRound(w * (0.5 + 0.42 * JSMath.sin(time * 0.13)))
        let y = jsRound(h * 0.07 + JSMath.sin(time * 1.3) * 2)
        ufoAt(ctx, x, y, z, Int(jsFloor(time * 4)) % 3, Int(jsFloor(time / 5)) % 3 == 0 ? 14 : 0)
        ctx.restore()
    }

    /// The picture of a sky from the recruit machine (its card, the route): a block of grass with the sky
    /// over it, in 1:1 fine pixels (iso.js skyIcon).
    public func skyIcon(_ kind: String) -> Ctx2D {
        let W = 40, H = 52
        let g = maker.make(W, H)
        if kind == "aurora" {
            for x in stride(from: 2, to: 38, by: 2) {
                let foot = 24 - jsRound(JSMath.sin((PI * D(x)) / 40) * 8)
                let tall = D(12 + ((x * 7) % 5))
                let a = x % 6 == 2 ? 1 : 0.8
                for p in AURORA {
                    let y0 = foot - jsRound(tall * p.hi)
                    let y1 = foot - jsRound(tall * p.lo)
                    if y1 <= y0 { continue }
                    g.fillStyle = .color("rgba(\(p.r),\(p.g),\(p.b),\(jsNum(min(1, p.k * a * 1.6))))")
                    g.fillRect(D(x), y0, 2, y1 - y0)
                }
            }
            g.fillStyle = .color("#e8f0ff")
            for (x, y) in [(4, 6), (35, 4), (9, 1), (30, 0)] { g.fillRect(D(x), D(y), 1, 1) }
        }
        if kind == "fireworks" {
            for (cx, cy, R, (r, gg, b)) in [(12.0, 10.0, 7.0, FIREWORK[1]), (29, 7, 6, FIREWORK[5]), (24, 18, 4, FIREWORK[2])] {
                for j in 0..<12 {
                    let ang = (D(j) / 12) * 6.283
                    g.fillStyle = .color("rgba(\(r),\(gg),\(b),1)")
                    g.fillRect(jsRound(cx + JSMath.cos(ang) * R), jsRound(cy + JSMath.sin(ang) * R), 1, 1)
                    g.fillStyle = .color("rgba(\(r),\(gg),\(b),0.5)")
                    g.fillRect(jsRound(cx + JSMath.cos(ang) * R * 0.6), jsRound(cy + JSMath.sin(ang) * R * 0.6), 1, 1)
                }
                g.fillStyle = .color("#fffbe8")
                g.fillRect(cx, cy, 1, 1)
            }
        }
        if kind == "fullmoon" {
            roundAt(g, 1, 27, 11, 13, MOON.halo[1])
            roundAt(g, 1, 27, 11, 10, MOON.halo[0])
            roundAt(g, 1, 27, 11, 7, MOON.lit)
            for (sx, sy, sr) in MOON_SEAS { roundAt(g, 1, 27 + jsRound(sx * 7), 11 + jsRound(sy * 7), max(1, jsRound(sr * 7)), MOON.sea) }
            g.fillStyle = .color("#e8f0ff")
            for (x, y) in [(4, 6), (10, 1), (14, 12)] { g.fillRect(D(x), D(y), 1, 1) }
        }
        if kind == "bats" {
            g.fillStyle = .color("#2a1c3a")
            for (x, y, flap) in [(8.0, 9.0, 0), (21, 4, 1), (32, 13, 0), (15, 17, 1)] {
                g.fillRect(x, y - 1, 1, 3)
                g.fillRect(x - 1, y, 3, 1)
                for (dx, dy) in BAT_WINGS[flap] { g.fillRect(x + dx, y + dy, 1, 1) }
            }
        }
        if kind == "meteors" {
            for (x, y) in [(24.0, 6.0), (12, 11), (27, 16)] {
                g.fillStyle = .color("#ffffff")
                g.fillRect(x, y - 1, 2, 2)
                for k in 0..<6 {
                    g.fillStyle = .color(METEOR_TAIL[k])
                    g.fillRect(x + 1 + D(k) * 2, y - 1 - D(k), 2, 1)
                }
            }
            g.fillStyle = .color("#e8f0ff")
            for (x, y) in [(4, 6), (9, 18), (21, 1)] { g.fillRect(D(x), D(y), 1, 1) }
        }
        // The lanterns, the Milky Way and the UFO are drawn front first (as under the house): onto nothing.
        g.save()
        g.globalCompositeOperation = "destination-over"
        if kind == "lanterns" { for (x, y, near) in [(8.0, 7.0, 1), (19, 13, 0), (28, 5, 1), (33, 16, 0), (12, 19, 0)] { lanternAt(g, x, y, near == 1, "#ffe9a0", 1) } }
        if kind == "milkyway" { milkyAt(g, 40, 52, 1, 40, 0) }
        if kind == "ufo" { ufoAt(g, 20, 8, 1, 0, 7) }
        g.restore()
        // The block (blockSprite: 48 x 64, drawn in 8..41 across and 16..47 down).
        g.drawImage(blockSprite("grass").canvas, -5, 4)
        // A picture's pixels, one fill each.
        func pixels(_ d: Int?) {
            let T = Art.terrain()
            guard let d, d >= 0, d < T.decals.count else { return }
            let e = T.decals[d]
            let im = Art.terrainImage(e.img)
            for j in 0..<im.h {
                for i in 0..<im.w {
                    let c = Int(im.px[j * im.w + i])
                    if c < 0 { continue }
                    g.fillStyle = .color(T.colours[c])
                    g.fillRect(D(e.dx + i), D(e.dy + j), 1, 1)
                }
            }
        }
        if kind == "aurora" || kind == "fullmoon" || kind == "meteors" || kind == "milkyway" { pixels(Art.terrain().sky["pine"]) }
        if kind == "fireworks" || kind == "bats" || kind == "lanterns" || kind == "ufo" { pixels(Art.terrain().sky["blades"]) }
        if kind == "fireflies" {
            pixels(Art.terrain().sky["blades"])
            for (x, y) in [(5, 14), (17, 6), (29, 10), (32, 21), (9, 24), (22, 18)] {
                for f in FIREFLY {
                    g.fillStyle = .color(f.col)
                    g.fillRect(D(x) - f.r, D(y), 2 + 2 * f.r, 2)
                    if f.r != 0 { g.fillRect(D(x), D(y) - f.r, 2, 2 + 2 * f.r) }
                }
            }
        }
        return g
    }

    /// Falling weather, worked out from the clock alone (and the skies from the recruit machine).
    func drawWeather(_ ctx: Ctx2D, _ room: IsoRoom, _ z: Double, _ now: Double, _ weather: String?) {
        if weather == "aurora" { drawAurora(ctx, z, now / 1000); return }
        if weather == "fireflies" { drawFireflies(ctx, room, z, now / 1000); return }
        if weather == "fireworks" { drawFireworks(ctx, z, now / 1000); return }
        if weather == "fullmoon" { drawMoon(ctx, z, now / 1000); return }
        if weather == "bats" { drawBats(ctx, z, now / 1000); return }
        if weather == "meteors" { drawMeteors(ctx, z, now / 1000); return }
        if weather == "lanterns" { drawLanterns(ctx, z, now / 1000); return }
        if weather == "milkyway" { drawMilkyWay(ctx, z, now / 1000); return }
        if weather == "ufo" { drawUfo(ctx, z, now / 1000); return }
        guard let w = weather, let kind = FALL[w] else { return }
        let sky = skyTiles(room)
        if sky.isEmpty { return }
        let time = now / 1000
        let count = Int(min(140, jsRound(D(sky.count) * kind.n)))
        ctx.save()
        for i in 0..<max(0, count) {
            let I = D(i)
            let run = time / kind.T + hash(I, 7)
            let n = jsFloor(run)
            let t = run - n
            let cell = sky[Int(jsFloor(hash(I * 31 + n, 1) * D(sky.count)))]
            var x = (D(cell.x) + hash(I + n, 3)) * TU
            var y = (D(cell.y) + hash(I + n, 4)) * TU
            let up = kind.H * (1 - t)
            let col = kind.cols.isEmpty ? "undefined" : kind.cols[i % kind.cols.count]
            if w == "rain" {
                x += up * 0.12
                if t > 0.9 {
                    let p = project(room, x, y, cell.z)
                    let k = (t - 0.9) / 0.1
                    ctx.strokeStyle = .color("rgba(210,225,255,\(jsNum(0.6 * (1 - k))))")
                    ctx.lineWidth = max(1, z / 2)
                    ctx.beginPath()
                    ctx.ellipse(p.x * z, p.y * z, (1 + k * 4) * z, (0.5 + k * 2) * z, 0, 0, PI * 2)
                    ctx.stroke()
                    continue
                }
                let p = project(room, x, y, cell.z + up)
                ctx.fillStyle = .color(col)
                ctx.fillRect(jsRound(p.x) * z, jsRound(p.y) * z, max(1, z / 2), 8 * z)
                continue
            }
            if w == "snow" {
                x += JSMath.sin(time * 1.3 + I) * 4
                y += JSMath.cos(time * 1.1 + I * 2) * 3
            } else {
                x += (1 - t) * 36 - 18 + JSMath.sin(time * 2 + I) * 5
                y += JSMath.sin(time * 1.5 + I * 3) * 6
            }
            let p = project(room, x, y, cell.z + up)
            ctx.globalAlpha = t > 0.92 ? (1 - t) / 0.08 : 1
            if w == "snow" {
                ctx.fillStyle = .color(col)
                let big = hash(I, 9) < 0.35
                ctx.fillRect(jsRound(p.x) * z, jsRound(p.y) * z, (big ? 2 : 1) * z, (big ? 2 : 1) * z)
                continue
            }
            // Petals and leaves tumble through their turns at their own pace.
            let turn = Int(jsFloor(time * (3 + hash(I, 11) * 3) + I))
            drawPiece(ctx, w, turn, hash(I, 12) < 0.5, i % 3, jsRound(p.x) - 2, jsRound(p.y) - 2, z)
        }
        ctx.restore()
    }

    func wash(_ ctx: Ctx2D, _ cols: [String]?, _ op: String) {
        guard let cols = cols, !cols.isEmpty else { return }
        let (a, b) = (cols[0], cols.count > 1 ? cols[1] : cols[0])
        let g = ctx.createLinearGradient(0, 0, 0, D(ctx.height))
        g.addColorStop(0, a)
        g.addColorStop(1, b)
        ctx.globalCompositeOperation = op
        ctx.fillStyle = .gradient(g)
        ctx.fillRect(0, 0, D(ctx.width), D(ctx.height))
    }

    /// Draw the whole room. `extra` are more sortable boxes (characters, parcels) that draw themselves.
    /// last: keys of extra items drawn after everything else (a character held by the pointer).
    public func drawRoom(_ ctx: Ctx2D, _ room: IsoRoom, _ z: Double, _ objState: @escaping (Int) -> IsoMoment, _ extra: [IsoItem] = [], _ light: IsoLight? = nil,
                         last: Set<String> = []) {
        holding(room) { drawRoomHeld(ctx, room, z, objState, extra, light, last) }
    }
    func drawRoomHeld(_ ctx: Ctx2D, _ room: IsoRoom, _ z: Double, _ objState: @escaping (Int) -> IsoMoment, _ extra: [IsoItem], _ light0: IsoLight?, _ last: Set<String>) {
        let st = objState(-1)
        let light = light0 ?? IsoRenderer.lightFor(st.hour.isNaN ? 12 : st.hour, st.weather)
        var lights: [(IsoSprite, IsoItem)] = []
        let key = "\(Iso.layoutOf(room).id)|\(JSONV.arr(room.objects.map(\.json)).stringify())"
        var order = sortScene(sceneItems(room, objState), extra, key: key)
        if !last.isEmpty { order = order.filter { !last.contains($0.key) } + order.filter { last.contains($0.key) } }
        for it in order {
            if let d = it.draw { d(ctx); continue }
            let sp = it.sprite!()
            blit(ctx, room, sp, it.wx, it.wy, it.wz, z)
            if !sp.glows.isEmpty { lights.append((sp, it)) }
        }
        // The light map when it is dark enough to need one; washes of colour otherwise.
        if light.ambient != nil { applyLightmap(ctx, room, z, lights, light) }
        if let sun = light.sun, !sun.isEmpty { screenOver(ctx, sun) }
        ctx.save()
        wash(ctx, light.sky, "source-atop")
        wash(ctx, light.warm.map { [$0] }, "source-atop")
        ctx.restore()
        glowPasses(ctx, room, z, lights, light)
        drawWeather(ctx, room, z, st.now ?? Date().timeIntervalSince1970 * 1000, st.weather)
        postFx(ctx, light)
    }

    /// Every glow bloomed on top, once per (part of a) pass the light asks for.
    func glowPasses(_ ctx: Ctx2D, _ room: IsoRoom, _ z: Double, _ lights: [(IsoSprite, IsoItem)], _ light: IsoLight) {
        var pass = light.glow ?? .nan
        while pass > 0 {
            for (sp, it) in lights { glows(ctx, room, sp, it.wx, it.wy, it.wz, z, min(1, pass)) }
            pass -= 1
        }
    }

    var POST: Ctx2D? = nil, BLOOM: Ctx2D? = nil
    /// Grade the picture a touch richer, then bloom: the bright parts, blurred, added back on top.
    func postFx(_ ctx: Ctx2D, _ light: IsoLight) {
        let W = ctx.width, H = ctx.height
        if POST == nil || POST!.width != W || POST!.height != H { POST = maker.make(W, H); BLOOM = maker.make(W, H) }
        let p = POST!
        p.setTransform(1, 0, 0, 1, 0, 0)
        p.globalCompositeOperation = "copy"
        p.filter = light.ambient != nil ? "saturate(1.15) contrast(1.06)" : "saturate(1.12) contrast(1.05)"
        p.drawImage(ctx, 0, 0)
        p.filter = "none"
        ctx.save()
        ctx.setTransform(1, 0, 0, 1, 0, 0)
        ctx.globalCompositeOperation = "copy"
        ctx.drawImage(p, 0, 0)
        ctx.restore()
        let strength = light.ambient != nil ? ((light.indoor ?? .nan) >= 1 ? 0.55 : 0.4) : 0.18
        let b = BLOOM!
        b.setTransform(1, 0, 0, 1, 0, 0)
        b.globalCompositeOperation = "copy"
        // Keep only what is bright (contrast pushes the rest to black), then spread it.
        b.filter = "brightness(0.7) contrast(2.6) blur(\(jsNum(max(2, jsRound(D(W) / 160))))px)"
        b.drawImage(p, 0, 0)
        b.filter = "none"
        b.globalCompositeOperation = "destination-in"
        b.drawImage(p, 0, 0)
        ctx.save()
        ctx.setTransform(1, 0, 0, 1, 0, 0)
        ctx.globalCompositeOperation = "lighter"
        ctx.globalAlpha = strength
        ctx.drawImage(b, 0, 0)
        ctx.restore()
    }

    // ---- Picking --------------------------------------------------------------------------
    var alphaMaps: [ObjectIdentifier: [UInt8]] = [:]
    func spriteHit(_ room: IsoRoom, _ sp: IsoSprite, _ wx: Double, _ wy: Double, _ wz: Double, _ fx: Double, _ fy: Double) -> Bool {
        let p = project(room, wx, wy, wz)
        let x = Int(jsFloor(fx - (p.x - sp.ax))), y = Int(jsFloor(fy - (p.y - sp.ay)))
        let c = sp.canvas
        if x < 0 || y < 0 || x >= c.width || y >= c.height { return false }
        let id = ObjectIdentifier(c)
        if alphaMaps[id] == nil { alphaMaps[id] = c.getImageData(0, 0, c.width, c.height).data }
        return alphaMaps[id]![(y * c.width + x) * 4 + 3] > 16
    }
    public enum Picked { case object(Int), stair(IsoCell), block(Iso.BlockHit) }
    var pickCache: (key: String, items: [IsoItem])? = nil
    /// Pixel-exact picking for deleting: furniture, a step, or else the block face there.
    public func pickAt(_ room: IsoRoom, _ fx: Double, _ fy: Double, _ s: @escaping (Int) -> IsoMoment) -> Picked? {
        let key = "\(Iso.layoutOf(room).id)|\(JSONV.arr(room.objects.map(\.json)).stringify())"
        if pickCache?.key != key { pickCache = (key, sortItems(sceneItems(room, s)).reversed()) }
        for it in pickCache!.items {
            if !spriteHit(room, it.sprite!(), it.wx, it.wy, it.wz, fx, fy) { continue }
            if let o = it.obj { return .object(o) }
            if let st = it.stair { return .stair(st) }
            break
        }
        guard let hit = Iso.pickBlock(room, fx, fy) else { return nil }
        return hit.stair.map { .stair($0) } ?? .block(hit)
    }
    var tints: [ObjectIdentifier: IsoSprite] = [:]
    /// A sprite washed over in one colour, for showing what a click would delete.
    public func tinted(_ sp: IsoSprite, _ color: String = "rgba(235,50,70,0.78)") -> IsoSprite {
        let id = ObjectIdentifier(sp.canvas)
        if let t = tints[id] { return t }
        let c = maker.make(sp.canvas.width, sp.canvas.height)
        c.drawImage(sp.canvas, 0, 0)
        c.globalCompositeOperation = "source-atop"
        c.fillStyle = .color(color)
        c.fillRect(0, 0, D(c.width), D(c.height))
        let t = IsoSprite(canvas: c, ax: sp.ax, ay: sp.ay, glows: [])
        tints[id] = t
        return t
    }

    /// Screen point (fine px) to the topmost area tile under it (water too when asked).
    public func tileAt(_ room: IsoRoom, _ fx: Double, _ fy: Double, water: Bool = false) -> Iso.TileAt? {
        let o = origin(room)
        let sx = fx - o.x
        let lay = Iso.layoutOf(room)
        let order = Array(lay.areas.indices).jsSorted { Iso.floorZ(room, $1) - Iso.floorZ(room, $0) }
        var best: Iso.TileAt? = nil
        for f in order {
            let s2 = (fy - o.y + Iso.floorZ(room, f)) * 2
            let x = Int(jsFloor((s2 + sx) / 2 / TU)), y = Int(jsFloor((s2 - sx) / 2 / TU))
            let here = water && lay.areas[f].kind == "water" ? lay.tilesAt(x, y).contains { $0.f == f } : Iso.cellAt(room, x, y, f) != nil
            if here && (best == nil || x + y > best!.x + best!.y + 2) { best = Iso.TileAt(x, y, f) }
        }
        return best
    }

    /// Screen point to a spot on some wall, for a wall item's position.
    public func wallAt(_ room: IsoRoom, _ fx: Double, _ fy: Double) -> (f: Int, flip: Bool, x: Int, y: Int)? {
        let o = origin(room)
        let sx = fx - o.x, sy = fy - o.y
        var best: (f: Int, flip: Bool, x: Int, y: Int, depth: Double)? = nil
        for (f, a) in Iso.layoutOf(room).areas.enumerated() {
            for wl in a.walls {
                let A = D(wl.at) * TU
                // On plane y = A: x = sx + A; on plane x = A: y = A - sx.
                let u = wl.plane == "y" ? sx + A : A - sx
                let z = (u + A) / 2 - sy
                if u < D(wl.from) * TU || u >= D(wl.to) * TU || z < a.z || z > a.z + wl.h { continue }
                let depth = u + A
                if let b = best, b.depth >= depth { continue }
                let along = Int(jsFloor(u / TU))
                best = wl.plane == "y" ? (f, false, along, wl.at, depth) : (f, true, wl.at, along, depth)
            }
        }
        return best.map { ($0.f, $0.flip, $0.x, $0.y) }
    }

    /// The tile edge under a screen point, for building walls: a wall already standing there, or the
    /// edge of the floor tile pointed at nearest the pointer.
    public func edgeAt(_ room: IsoRoom, _ fx: Double, _ fy: Double) -> Iso.WallEdge? {
        if let w = wallAt(room, fx, fy) {
            return w.flip ? Iso.WallEdge(plane: "x", at: w.x, u: w.y, f: w.f, x: w.x, y: w.y) : Iso.WallEdge(plane: "y", at: w.y, u: w.x, f: w.f, x: w.x, y: w.y)
        }
        guard let t = tileAt(room, fx, fy), t.f < room.zones.count, room.zones[t.f].kind != "water" else { return nil }
        let o = origin(room)
        let sx = fx - o.x
        let s2 = (fy - o.y + Iso.floorZ(room, t.f)) * 2
        let lx = (s2 + sx) / 2 / TU - D(t.x)
        let ly = (s2 - sx) / 2 / TU - D(t.y)
        let opts: [(Double, String, Int, Int)] = [(lx, "x", t.x, t.y), (1 - lx, "x", t.x + 1, t.y), (ly, "y", t.y, t.x), (1 - ly, "y", t.y + 1, t.x)]
        var best = opts[0]
        for c in opts.dropFirst() where c.0 < best.0 { best = c }   // the nearest, the first of equals
        return Iso.WallEdge(plane: best.1, at: best.2, u: best.3, f: t.f, x: t.x, y: t.y)
    }

    var mask: (key: String, data: [UInt8], w: Int, h: Int)? = nil
    /// Click-through mask: the diorama's silhouette at 1 fine pixel per pixel (needs a bitmap maker).
    public func solidAt(_ room: IsoRoom, _ fx: Double, _ fy: Double) -> Bool {
        let S = Iso.size(room)
        let o = origin(room)
        let key = "\(Iso.layoutOf(room).id)|\(jsNum(S.w))x\(jsNum(S.h))|\(jsNum(o.x)),\(jsNum(o.y))"
        if mask?.key != key {
            let c = maker.make(Int(S.w), Int(S.h))
            let bare = IsoRoom()
            bare.take(room)
            bare.objects = []
            for it in sceneItems(bare, { _ in IsoMoment(frame: 0, active: false, hour: 12) }) { blit(c, room, it.sprite!(), it.wx, it.wy, it.wz, 1) }
            mask = (key, c.getImageData(0, 0, Int(S.w), Int(S.h)).data, Int(S.w), Int(S.h))
        }
        let m = mask!
        if fx < 0 || fy < 0 || fx >= D(m.w) || fy >= D(m.h) { return false }
        return m.data[(Int(jsFloor(fy)) * m.w + Int(jsFloor(fx))) * 4 + 3] > 0
    }

    /// What 'auto' weather picks: mostly clear, sometimes rain, and in season snow, blossom or leaves. A sky
    /// pulled from the recruit machine (`own`: "aurora", "fireflies") comes now and then on a night that would be clear.
    public static func weatherFor(_ choice: String?, _ now: Double = Date().timeIntervalSince1970 * 1000, _ own: [String] = []) -> String? {
        if let c = choice, !c.isEmpty, c != "auto" { return c == "clear" ? nil : c }
        let r = hash(jsFloor(now / 10800000), 5)
        let date = Date(timeIntervalSince1970: now / 1000)
        let m = Calendar.current.component(.month, from: date) - 1
        let season: String? = m == 11 || m <= 1 ? "snow" : m <= 3 ? "petals" : m >= 8 && m <= 10 ? "leaves" : nil
        let hr = Calendar.current.component(.hour, from: date)
        let night = hr >= 20 || hr < 5
        if !own.isEmpty && night && r < 0.3 { return own[Int(jsFloor(hash(jsFloor(now / 10800000), 6) * D(own.count)))] }
        if r < 0.6 { return nil }
        if r < 0.8 { return "rain" }
        return season
    }
}
