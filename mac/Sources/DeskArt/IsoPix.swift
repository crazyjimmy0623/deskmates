import Foundation

// Deskmates' isometric room engine (src/shared/iso.js), ported line for line. This file: colour
// steps, the Pix pixel grid sprites are painted into, floors and walls. Names follow the JS.
//
// World units: a floor tile is 16x16 units, z is height in the same units. Screen (fine pixels):
//   sx = x - y,  sy = (x + y) / 2 - z
// so a tile is a 32x16 diamond.

let TU = 16.0 // world units per tile
let WALL_H = 64.0 // the height wall patterns are painted for
let SLAB = 8.0 // thickness of the ground plate

/// JS `a % b` for numbers.
@inline(__always) func jsMod(_ a: Double, _ b: Double) -> Double { a.truncatingRemainder(dividingBy: b) }
@inline(__always) func jsFloor(_ v: Double) -> Double { v.rounded(.down) }
@inline(__always) func jsCeil(_ v: Double) -> Double { v.rounded(.up) }
@inline(__always) func D(_ i: Int) -> Double { Double(i) }
let PI = Double.pi

// ---- Colour steps -------------------------------------------------------------

/// r, g, b of a colour as iso.js reads it: '#rrggbb' or 'rgb(a)(...)', anything else is grey.
func isoRGB(_ c0: String) -> (Double, Double, Double) {
    var c = Substring(c0)
    if c.first == "*" { c = c.dropFirst() }
    let u = Array(c.utf8)
    if u.count == 7, u[0] == 35, u[1...].allSatisfy({ ($0 >= 48 && $0 <= 57) || ($0 | 32 >= 97 && $0 | 32 <= 102) }) {
        func hx(_ i: Int) -> Double { Double(Int(String(decoding: u[i..<i + 2], as: UTF8.self), radix: 16)!) }
        return (hx(1), hx(3), hx(5))
    }
    // /^rgba?\(\s*([\d.]+)[,\s]+([\d.]+)[,\s]+([\d.]+)/i
    var i = 0
    func lower(_ k: Int) -> UInt8 { k < u.count ? u[k] | 32 : 0 }
    if lower(0) == 114, lower(1) == 103, lower(2) == 98 {
        i = 3
        if lower(i) == 97 { i += 1 }
        if i < u.count, u[i] == 40 {
            i += 1
            func isSpace(_ b: UInt8) -> Bool { b == 32 || b == 9 || b == 10 || b == 13 || b == 12 || b == 11 }
            while i < u.count, isSpace(u[i]) { i += 1 }
            var nums: [Double] = []
            for k in 0..<3 {
                if k > 0 {
                    let s = i
                    while i < u.count, u[i] == 44 || isSpace(u[i]) { i += 1 }
                    if i == s { break }
                }
                let s = i
                while i < u.count, (u[i] >= 48 && u[i] <= 57) || u[i] == 46 { i += 1 }
                if i == s { break }
                nums.append(Double(String(decoding: u[s..<i], as: UTF8.self)) ?? .nan)
            }
            if nums.count == 3 { return (nums[0], nums[1], nums[2]) }
        }
    }
    return (128, 128, 128)
}

private var alphaCache: [String: Double] = [:]
/// Translucent colours (glass, water) are 'rgba(...)'; everything else is opaque.
func alphaOf(_ c: String) -> Double {
    if let a = alphaCache[c] { return a }
    var a = 1.0
    // /^rgba\([^)]*,\s*([\d.]+)\s*\)$/i
    let u = Array(c.utf8)
    if u.count > 6, u[0] | 32 == 114, u[1] | 32 == 103, u[2] | 32 == 98, u[3] | 32 == 97, u[4] == 40, u.last == 41,
       !u[5..<(u.count - 1)].contains(41), let comma = u.lastIndex(of: 44), comma >= 5 {
        let tail = String(decoding: u[(comma + 1)..<(u.count - 1)], as: UTF8.self).trimmingCharacters(in: .whitespaces)
        if !tail.isEmpty, tail.utf8.allSatisfy({ ($0 >= 48 && $0 <= 57) || $0 == 46 }) { a = Double(tail) ?? .nan }
    }
    alphaCache[c] = a
    return a
}

func isoHex(_ r: Double, _ g: Double, _ b: Double) -> String {
    func two(_ v: Double) -> String {
        let n = Int(max(0, min(255, jsRound(v))))
        return n < 16 ? "0" + String(n, radix: 16) : String(n, radix: 16)
    }
    return "#" + two(r) + two(g) + two(b)
}

private var stepCache: [String: String] = [:]
/// Mix toward a tint: darker steps lean violet-blue, lighter steps lean warm.
func step(_ c: String, _ k: Double) -> String {
    let key = "\(c)|\(k)"
    if let hit = stepCache[key] { return hit }
    let (r, g, b) = isoRGB(c)
    let out = k < 0
        ? isoHex(r * (1 + k) + 30 * -k * 0.25, g * (1 + k) + 20 * -k * 0.25, b * (1 + k) + 60 * -k * 0.25)
        : isoHex(r + (255 - r) * k + 10 * k, g + (255 - g) * k, b + (255 - b) * k * 0.7)
    stepCache[key] = out
    return out
}
func lt(_ c: String, _ k: Double = 0.18) -> String { step(c, k) }
func dk(_ c: String, _ k: Double = 0.22) -> String { step(c, -k) }

// ---- Pixel canvas ---------------------------------------------------------------

/// A box's three faces: lit top, mid left, dark right.
struct TLR { var t, l, r: String; init(_ t: String, _ l: String, _ r: String) { self.t = t; self.l = l; self.r = r } }

/// A colour, or a function of the colour already there (Pix.set leaves empty pixels empty).
enum PixC { case c(String), f((String) -> String) }

public struct IsoGlow { public var x, y, r: Double; public var c: String; public var pool: Bool }

/// A sprite is painted into a grid of colour strings, then edge-shaded and turned into a canvas.
public final class Pix {
    let w: Int, h: Int
    let ox: Double, oy: Double
    var px: [String?]
    var glows: [IsoGlow] = []
    var keep: [String?]? = nil

    init(_ w: Int, _ h: Int, _ ox: Double, _ oy: Double) {
        self.w = w; self.h = h; self.ox = ox; self.oy = oy
        px = [String?](repeating: nil, count: w * h)
    }

    func p(_ x: Double, _ y: Double, _ z: Double) -> (Double, Double) { (x - y + ox, (x + y) / 2 - z + oy) }

    func set(_ x0: Double, _ y0: Double, _ c: String) { set(x0, y0, .c(c)) }
    func set(_ x0: Double, _ y0: Double, _ f: @escaping (String) -> String) { set(x0, y0, .f(f)) }
    func set(_ x0: Double, _ y0: Double, _ pc: PixC) {
        let x = jsFloor(x0), y = jsFloor(y0)
        if !(x >= 0 && y >= 0 && x < Double(w) && y < Double(h)) { return }
        let i = Int(y) * w + Int(x)
        var c: String
        switch pc {
        case .c(let s): c = s
        case .f(let f):
            guard let under = px[i] else { return }
            c = f(under)
        }
        // A translucent colour over something solid mixes into it.
        let a = alphaOf(c)
        if a < 1, let under = px[i], alphaOf(under) == 1 {
            let (r1, g1, b1) = isoRGB(under)
            let (r2, g2, b2) = isoRGB(c)
            c = isoHex(r1 + (r2 - r1) * a, g1 + (g2 - g1) * a, b1 + (b2 - b1) * a)
        }
        px[i] = c
    }

    /// Fill a convex polygon (screen points) by pixel centres.
    func poly(_ pts: [(Double, Double)], _ c: PixC) {
        var y0 = Double.infinity, y1 = -Double.infinity
        for (_, y) in pts { y0 = min(y0, y); y1 = max(y1, y) }
        var y = jsFloor(y0)
        let yEnd = jsCeil(y1)
        var xs: [Double] = []
        while y < yEnd {
            let cy = y + 0.5
            xs.removeAll(keepingCapacity: true)
            for i in 0..<pts.count {
                let (ax, ay) = pts[i]
                let (bx, by) = pts[(i + 1) % pts.count]
                if (ay <= cy && by > cy) || (by <= cy && ay > cy) { xs.append(ax + ((cy - ay) / (by - ay)) * (bx - ax)) }
            }
            xs.sort()
            var i = 0
            while i + 1 < xs.count {
                var x = jsCeil(xs[i] - 0.5)
                let xe = jsCeil(xs[i + 1] - 0.5)
                while x < xe { set(x, y, c); x += 1 }
                i += 2
            }
            y += 1
        }
    }

    // Rectangles on the three visible planes, in world units.
    /// Plane y = const, facing the viewer's lower left.
    func left(_ x: Double, _ z: Double, _ w: Double, _ h: Double, _ c: PixC, _ y: Double) {
        poly([p(x, y, z), p(x + w, y, z), p(x + w, y, z + h), p(x, y, z + h)], c)
    }
    /// Plane x = const, facing lower right; u runs toward the viewer's right (-y).
    func right(_ y: Double, _ z: Double, _ d: Double, _ h: Double, _ c: PixC, _ x: Double) {
        poly([p(x, y, z), p(x, y - d, z), p(x, y - d, z + h), p(x, y, z + h)], c)
    }
    func top(_ x: Double, _ y: Double, _ w: Double, _ d: Double, _ c: PixC, _ z: Double) {
        poly([p(x, y, z), p(x + w, y, z), p(x + w, y + d, z), p(x, y + d, z)], c)
    }
    func left(_ x: Double, _ z: Double, _ w: Double, _ h: Double, _ c: String, _ y: Double) { left(x, z, w, h, .c(c), y) }
    func right(_ y: Double, _ z: Double, _ d: Double, _ h: Double, _ c: String, _ x: Double) { right(y, z, d, h, .c(c), x) }
    func top(_ x: Double, _ y: Double, _ w: Double, _ d: Double, _ c: String, _ z: Double) { top(x, y, w, d, .c(c), z) }

    /// A box with lit top, mid left face and dark right face.
    func box(_ x: Double, _ y: Double, _ z: Double, _ w: Double, _ d: Double, _ h: Double, _ c: String, _ rim: Bool = true) {
        box(x, y, z, w, d, h, TLR(lt(c, 0.16), c, dk(c, 0.32)), rim)
    }
    func box(_ x: Double, _ y: Double, _ z: Double, _ w: Double, _ d: Double, _ h: Double, _ col: TLR, _ rim: Bool = true) {
        right(y + d, z, d, h, col.r, x + w)
        left(x, z, w, h, col.l, y + d)
        top(x, y, w, d, col.t, z + h)
        if rim {
            left(x, z + h - 1, w, 1, lt(col.l, 0.16), y + d)
            right(y + d, z + h - 1, d, 1, lt(col.r, 0.1), x + w)
        }
    }

    func disc(_ x: Double, _ y: Double, _ z: Double, _ r: Double, _ c: String) {
        let (cx, cy) = p(x, y, z)
        var py = jsFloor(cy - r)
        while py <= jsCeil(cy + r) {
            var px = jsFloor(cx - r)
            while px <= jsCeil(cx + r) {
                let dx = px + 0.5 - cx, dy = py + 0.5 - cy
                if dx * dx + dy * dy <= r * r { set(px, py, c) }
                px += 1
            }
            py += 1
        }
    }

    func dot(_ x: Double, _ y: Double, _ z: Double, _ c: String, _ w: Double = 1, _ h: Double = 1) {
        let (sx, sy) = p(x, y, z)
        var j = 0.0
        while j < h {
            var i = 0.0
            while i < w { set(sx + i, sy + j, c); i += 1 }
            j += 1
        }
    }

    /// A light's bloom; a pool lies flat on the floor, twice as wide as it is deep.
    func glow(_ x: Double, _ y: Double, _ z: Double, _ r: Double, _ c: String, _ pool: Bool = false) {
        let (sx, sy) = p(x, y, z)
        glows.append(IsoGlow(x: sx, y: sy, r: r, c: c, pool: pool))
    }

    /// What `draw` paints here marks pixels edge() leaves alone (where the picture carries on into
    /// the next sprite) instead of colouring them.
    func keepEdge(_ draw: () -> Void) {
        let saved = px
        px = keep ?? [String?](repeating: nil, count: w * h)
        draw()
        keep = px
        px = saved
    }

    /// Outer pixels take a deeper shade of their own colour: no black outlines.
    func edge() {
        var out = px
        for y in 0..<h {
            for x in 0..<w {
                guard let c = px[y * w + x] else { continue }
                // Lit pixels ('*') stay lit: a one-pixel beacon or bulb is all edge.
                if c.hasPrefix("*") || alphaOf(c) < 1 || keep?[y * w + x] != nil { continue }
                func empty(_ dx: Int, _ dy: Int) -> Bool {
                    let nx = x + dx, ny = y + dy
                    return nx < 0 || ny < 0 || nx >= w || ny >= h || px[ny * w + nx] == nil
                }
                if empty(-1, 0) || empty(1, 0) || empty(0, -1) || empty(0, 1) { out[y * w + x] = Tone.shade(c) }
            }
        }
        px = out
    }

    func canvas(_ maker: CanvasMaker, _ flip: Bool = false) -> Ctx2D {
        let c = maker.make(w, h)
        var img = CanvasImageData(w, h)
        img.data.withUnsafeMutableBufferPointer { d in
            for y in 0..<h {
                for x in 0..<w {
                    guard let col = px[y * w + (flip ? w - 1 - x : x)] else { continue }
                    let (r, g, b) = isoRGB(col)
                    let i = (y * w + x) * 4
                    d[i] = clamped(r); d[i + 1] = clamped(g); d[i + 2] = clamped(b); d[i + 3] = clamped(jsRound(alphaOf(col) * 255))
                }
            }
        }
        c.putImageData(img, 0, 0)
        return c
    }
}

/// A Uint8ClampedArray store: clamp, round half to even.
@inline(__always) func clamped(_ v: Double) -> UInt8 {
    if !(v > 0) { return 0 }
    if v >= 255 { return 255 }
    return UInt8(v.rounded(.toNearestOrEven))
}

// ---- The moment an object is drawn at ---------------------------------------------

/// What an object's picture can depend on (JS objState(i)). `hour` is NaN when unknown, which
/// compares false like JS undefined.
public struct IsoMoment {
    public var frame: Int
    public var active: Bool
    public var hour: Double
    public var meeting: Bool
    public var weather: String?
    public var now: Double?
    public init(frame: Int = 0, active: Bool = false, hour: Double = .nan, meeting: Bool = false, weather: String? = nil, now: Double? = nil) {
        self.frame = frame; self.active = active; self.hour = hour; self.meeting = meeting; self.weather = weather; self.now = now
    }
}

// ---- Palettes ---------------------------------------------------------------------

/// A floor's colour, for the edge of a slab and the editor's swatches; the tiles themselves are
/// pictures in src/art (IsoRender floorTile).
public struct IsoFloorDef {
    public let base: String
}

/// Floors in JS key order.
let FLOOR_ORDER = ["wood", "tile", "carpet", "stone", "marble", "cyber", "neon", "terra", "magic", "plank", "sand", "grass", "checker", "tatami", "arcade", "boardwalk", "deck", "asphalt", "parquet"]
let FLOORS: [String: IsoFloorDef] = [
    "wood": IsoFloorDef(base: "#8a5a38"), "tile": IsoFloorDef(base: "#d9d2c4"), "carpet": IsoFloorDef(base: "#5a6fa8"),
    "stone": IsoFloorDef(base: "#77737a"), "marble": IsoFloorDef(base: "#e8e4ec"), "cyber": IsoFloorDef(base: "#262b40"),
    "neon": IsoFloorDef(base: "#2a1f3d"), "terra": IsoFloorDef(base: "#b35f3c"), "magic": IsoFloorDef(base: "#3e2f63"),
    "plank": IsoFloorDef(base: "#b07a4a"), "sand": IsoFloorDef(base: "#e8d29a"), "grass": IsoFloorDef(base: "#5f9a4e"),
    "checker": IsoFloorDef(base: "#e8e2d6"),
    "tatami": IsoFloorDef(base: "#d4ca96"),
    "arcade": IsoFloorDef(base: "#262b4c"),
    "boardwalk": IsoFloorDef(base: "#d8d0c0"),
    "deck": IsoFloorDef(base: "#6a7284"),
    "asphalt": IsoFloorDef(base: "#2e2e36"),
    "parquet": IsoFloorDef(base: "#b88a5a"),
]

/// Walls: base, trim and cap colours (glass walls are see-through); the pattern on each is a picture
/// in src/art (IsoRender wallPattern).
public struct IsoWallDef {
    public let base: String, trim: String
    public var cap: String? = nil
    public var glass = false
}

let WALL_ORDER = ["synth", "plum", "cream", "brick", "navy", "mint", "wood", "bamboo", "log", "stone", "glass", "cyber", "trellis", "shoji", "slats", "pine", "hull"]
let WALLS: [String: IsoWallDef] = [
    "synth": IsoWallDef(base: "#2a1d3f", trim: "#140e22"),
    "plum": IsoWallDef(base: "#7a3442", trim: "#4e1f2b"),
    "cream": IsoWallDef(base: "#e8d9bd", trim: "#a5825a"),
    "brick": IsoWallDef(base: "#a14b38", trim: "#5c2a1f"),
    "navy": IsoWallDef(base: "#2f3e66", trim: "#1b2440"),
    "mint": IsoWallDef(base: "#a8e0cf", trim: "#5f9c8c"),
    "wood": IsoWallDef(base: "#8a5a36", trim: "#5c3a22", cap: "#4a2e1a"),
    "bamboo": IsoWallDef(base: "#cfae6e", trim: "#8a6a3a", cap: "#7a5a30"),
    "log": IsoWallDef(base: "#8f5e38", trim: "#5c3a22", cap: "#4a2e1a"),
    "stone": IsoWallDef(base: "#6f6c78", trim: "#4c4a55"),
    "glass": IsoWallDef(base: "rgba(170,230,215,0.22)", trim: "#4f7a52", cap: "#5f8f5f", glass: true),
    "cyber": IsoWallDef(base: "#161b30", trim: "#0b0e1a"),
    "trellis": IsoWallDef(base: "#dde4d0", trim: "#7a8466", cap: "#5f6a4e"),
    "shoji": IsoWallDef(base: "#f2ecdc", trim: "#6e4c30", cap: "#5a3c24"),
    "slats": IsoWallDef(base: "#3a3634", trim: "#22201e", cap: "#1a1816"),
    "pine": IsoWallDef(base: "#d2ac80", trim: "#8a5e3a", cap: "#6a4628"),
    "hull": IsoWallDef(base: "#4a5470", trim: "#2e3448", cap: "#262b3c"),
]

// ---- Furniture definitions ----------------------------------------------------------------

/// A tile in front of a piece where a character works.
public struct IsoStation { public let dx: Int, dy: Int; init(_ dx: Int, _ dy: Int) { self.dx = dx; self.dy = dy } }
func front(_ w: Int, _ d: Int) -> [IsoStation] { (0..<w).map { IsoStation($0, d) } }

/// One entry of OBJECTS: footprint w x d tiles, h units tall, facing +y. Its pictures, and which
/// parts of the moment pick among them, are in src/art (Art.swift).
public struct IsoObjDef {
    public var w: Int, d: Int
    public var h: Double
    public var top: Double? = nil
    public var z: Double? = nil
    public var anim = false, wall = false, flat = false, onWater = false, plant = false
    public var station: String? = nil
    public var stations: [IsoStation]? = nil
    public var sit: [Double]? = nil
}
