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

    /// Outer pixels take a deeper shade of their own colour: no black outlines.
    func edge() {
        var out = px
        for y in 0..<h {
            for x in 0..<w {
                guard let c = px[y * w + x] else { continue }
                // Lit pixels ('*') stay lit: a one-pixel beacon or bulb is all edge.
                if c.hasPrefix("*") || alphaOf(c) < 1 { continue }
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

let WOOD = "#9a6640"
let WOOD_D = "#6e4428"
let METAL = "#4a4f5e"
let SCREEN = "#7ad1ff"

public struct IsoFloorDef {
    public let base: String
    let draw: (Pix, Double, Double, Double) -> Void
}

/// Floors in JS key order.
let FLOOR_ORDER = ["wood", "tile", "carpet", "stone", "marble", "cyber", "neon", "terra", "magic", "plank", "sand", "grass"]
let FLOORS: [String: IsoFloorDef] = {
    var F: [String: IsoFloorDef] = [:]
    F["wood"] = IsoFloorDef(base: "#8a5a38") { P, x, y, z in // planks run along x
        let c = jsMod(x + y, 2) != 0 ? "#8a5a38" : "#94613c"
        P.top(x * TU, y * TU, TU, TU, c, z)
        P.top(x * TU, y * TU + 7, TU, 1, "#6e4428", z)
        P.top(x * TU, y * TU + 15, TU, 1, "#6e4428", z)
        P.top(x * TU + jsMod(y * 7, 12) + 2, y * TU, 1, 7, "#74492c", z)
        P.top(x * TU + jsMod(y * 5 + 6, 12) + 2, y * TU + 8, 1, 7, "#74492c", z)
    }
    F["tile"] = IsoFloorDef(base: "#d9d2c4") { P, x, y, z in
        P.top(x * TU, y * TU, TU, TU, jsMod(x + y, 2) != 0 ? "#d9d2c4" : "#c9c1b2", z)
        P.top(x * TU, y * TU, TU, 1, "#b3aa99", z)
        P.top(x * TU, y * TU, 1, TU, "#b3aa99", z)
    }
    F["carpet"] = IsoFloorDef(base: "#5a6fa8") { P, x, y, z in
        P.top(x * TU, y * TU, TU, TU, "#5a6fa8", z)
        if jsMod(x * 3 + y * 5, 4) == 0 { P.top(x * TU + 6, y * TU + 6, 2, 2, "#6c82bd", z) }
    }
    F["stone"] = IsoFloorDef(base: "#77737a") { P, x, y, z in
        P.top(x * TU, y * TU, TU, TU, jsMod(x * 7 + y * 3, 3) != 0 ? "#77737a" : "#6c6870", z)
        P.top(x * TU, y * TU, TU, 1, "#5a565e", z)
        P.top(x * TU + (jsMod(y, 2) != 0 ? 8 : 0), y * TU, 1, TU, "#5a565e", z)
    }
    F["marble"] = IsoFloorDef(base: "#e8e4ec") { P, x, y, z in
        P.top(x * TU, y * TU, TU, TU, jsMod(x + y, 2) != 0 ? "#e8e4ec" : "#dcd6e2", z)
        P.top(x * TU + 3, y * TU + jsMod(x * 5, 10) + 2, 9, 1, "#cfc8d8", z)
    }
    F["cyber"] = IsoFloorDef(base: "#262b40") { P, x, y, z in
        P.top(x * TU, y * TU, TU, TU, "#262b40", z)
        P.top(x * TU, y * TU, TU, 1, "#1a1e30", z)
        P.top(x * TU, y * TU, 1, TU, "#1a1e30", z)
        if jsMod(x + y * 3, 5) == 0 { P.top(x * TU + 7, y * TU + 7, 2, 2, "#36f9ff", z) }
    }
    F["neon"] = IsoFloorDef(base: "#2a1f3d") { P, x, y, z in
        P.top(x * TU, y * TU, TU, TU, jsMod(x + y, 2) != 0 ? "#2a1f3d" : "#33264a", z)
        P.top(x * TU, y * TU, TU, 1, "#ff3ea5", z)
    }
    F["terra"] = IsoFloorDef(base: "#b35f3c") { P, x, y, z in // terracotta, four small tiles per tile
        P.top(x * TU, y * TU, TU, TU, jsMod(x + y, 2) != 0 ? "#b35f3c" : "#a9583a", z)
        P.top(x * TU, y * TU, TU, 1, "#86432c", z)
        P.top(x * TU, y * TU, 1, TU, "#86432c", z)
        P.top(x * TU, y * TU + 8, TU, 1, "#97502f", z)
        P.top(x * TU + 8, y * TU, 1, TU, "#97502f", z)
        if jsMod(x * 5 + y * 3, 4) == 0 { P.top(x * TU + 2, y * TU + 2, 3, 1, "#c87452", z) }
    }
    F["magic"] = IsoFloorDef(base: "#3e2f63") { P, x, y, z in // a starry rug-like floor
        P.top(x * TU, y * TU, TU, TU, jsMod(x + y, 2) != 0 ? "#3e2f63" : "#46356f", z)
        P.top(x * TU, y * TU, TU, 1, "#2c2148", z)
        if jsMod(x * 5 + y * 3, 4) == 0 { P.top(x * TU + 7, y * TU + 6, 1, 3, "#e8c25a", z) }
        if jsMod(x * 5 + y * 3, 4) == 0 { P.top(x * TU + 6, y * TU + 7, 3, 1, "#e8c25a", z) }
    }
    F["plank"] = IsoFloorDef(base: "#b07a4a") { P, x, y, z in // deck boards run along y
        P.top(x * TU, y * TU, TU, TU, "#b07a4a", z)
        var i = 0.0
        while i < TU { P.top(x * TU + i, y * TU, 1, TU, "#8f5f36", z); i += 4 }
        if jsMod(x + y * 3, 3) == 0 { P.top(x * TU + 6, y * TU + jsMod(x * 5, 10) + 2, 2, 1, "#6e4628", z) }
    }
    F["sand"] = IsoFloorDef(base: "#e8d29a") { P, x, y, z in
        let n = { (k: Double) -> Double in let v = JSMath.sin((x + 7) * 12.9898 + (y + 3) * 78.233 + k * 37.719) * 43758.5453; return v - jsFloor(v) }
        P.top(x * TU, y * TU, TU, TU, jsMod(x * 5 + y, 3) != 0 ? "#e8d29a" : "#eed9a6", z)
        for i in 0..<6 {
            P.top(x * TU + jsFloor(n(D(i)) * 15), y * TU + jsFloor(n(D(i + 9)) * 15), 1, 1, i % 2 != 0 ? "#d9bf82" : "#f6e8c0", z)
        }
        // Ripples left by the wind, and now and then a shell.
        if n(20) < 0.5 { P.top(x * TU + 2, y * TU + 4 + jsFloor(n(21) * 8), 10, 1, "#dcc58c", z) }
        if n(30) < 0.15 {
            let (sx, sy) = P.p(x * TU + 4 + jsFloor(n(31) * 8), y * TU + 4 + jsFloor(n(32) * 8), z)
            P.set(sx, sy, "#f4c8c0"); P.set(sx + 1, sy, "#e8a8a0"); P.set(sx, sy - 1, "#fbe0dc")
        }
    }
    F["grass"] = IsoFloorDef(base: "#5f9a4e") { P, x, y, z in
        let n = { (k: Double) -> Double in let v = JSMath.sin((x + 3) * 12.9898 + (y + 5) * 78.233 + k * 37.719) * 43758.5453; return v - jsFloor(v) }
        P.top(x * TU, y * TU, TU, TU, jsMod(x * 3 + y, 4) != 0 ? "#5f9a4e" : "#6aa857", z)
        // Darker and lighter patches, then tufts of blades.
        if n(1) < 0.5 { P.top(x * TU + jsFloor(n(2) * 8), y * TU + jsFloor(n(3) * 8), 6, 5, "#578f47", z) }
        for i in 0..<4 {
            let (sx, sy) = P.p(x * TU + 2 + jsFloor(n(D(10 + i)) * 12), y * TU + 2 + jsFloor(n(D(20 + i)) * 12), z)
            P.set(sx, sy - 1, "#83c06c")
            P.set(sx + 1, sy - 2, "#9bd27f")
            P.set(sx + 2, sy - 1, "#4f8a42")
        }
        // A flower or two, sometimes a pebble.
        let petals = ["#ffffff", "#ffd65a", "#ff9ec0", "#b9a6ff"]
        for i in 0..<2 {
            if n(D(30 + i)) > 0.42 { continue }
            let (sx, sy) = P.p(x * TU + 3 + jsFloor(n(D(40 + i)) * 10), y * TU + 3 + jsFloor(n(D(50 + i)) * 10), z)
            let c = petals[Int(jsFloor(n(D(60 + i)) * D(petals.count)))]
            P.set(sx - 1, sy - 2, c); P.set(sx + 1, sy - 2, c); P.set(sx, sy - 3, c); P.set(sx, sy - 1, c)
            P.set(sx, sy - 2, "#f5b942")
        }
        if n(70) < 0.18 { P.top(x * TU + 4 + jsFloor(n(71) * 8), y * TU + 4 + jsFloor(n(72) * 8), 3, 2, "#9a958c", z) }
    }
    return F
}()

/// Walls: base colour plus a pattern painter on the inner face (u along the wall, v up).
public struct IsoWallDef {
    public let base: String, trim: String
    public var cap: String? = nil
    public var glass = false
    /// paint(F, len, h): F(u, v, w, h, colour).
    let paint: (_ F: (Double, Double, Double, Double, String) -> Void, _ len: Double, _ h: Double) -> Void
}

let WALL_ORDER = ["synth", "plum", "cream", "brick", "navy", "mint", "wood", "bamboo", "log", "stone", "glass", "cyber"]
let WALLS: [String: IsoWallDef] = {
    var W: [String: IsoWallDef] = [:]
    func each(_ from: Double, _ to: Double, _ by: Double, _ f: (Double) -> Void) { var u = from; while u < to { f(u); u += by } }
    // Patterns that ignore h use WALL_H, as their JS painters take only (F, len).
    W["synth"] = IsoWallDef(base: "#2a1d3f", trim: "#140e22") { F, len, _ in
        each(0, len, 12) { u in F(u, 6, 1, WALL_H - 8, "#34254d") }
        F(0, WALL_H - 9, len, 1, "*#ff3ea5")
        F(0, 10, len, 1, "*#c27bff")
    }
    W["plum"] = IsoWallDef(base: "#7a3442", trim: "#4e1f2b") { F, len, _ in
        each(6, len, 10) { u in F(u, 20, 1, WALL_H - 26, "#70303d") }
        F(0, 18, len, 2, "#5e2633")
    }
    W["cream"] = IsoWallDef(base: "#e8d9bd", trim: "#a5825a") { F, len, _ in
        each(4, len, 8) { u in F(u, 20, 1, WALL_H - 24, "#e0cfb0") }
        F(0, 18, len, 2, "#c9b08a")
    }
    W["brick"] = IsoWallDef(base: "#a14b38", trim: "#5c2a1f") { F, len, _ in
        var v = 8.0, row = 0
        while v < WALL_H - 4 {
            F(0, v, len, 1, "#7d3628")
            each(row % 2 != 0 ? 4 : 0, len, 9) { u in F(u, v + 1, 1, 5, "#7d3628") }
            v += 6; row += 1
        }
    }
    W["navy"] = IsoWallDef(base: "#2f3e66", trim: "#1b2440") { F, len, _ in
        each(8, len, 16) { u in F(u, 10, 1, WALL_H - 14, "#36477a") }
    }
    W["mint"] = IsoWallDef(base: "#a8e0cf", trim: "#5f9c8c") { F, len, _ in
        each(0, len, 12) { u in F(u, 24, 6, WALL_H - 28, "#9dd6c4") }
        F(0, 22, len, 2, "#7fbcaa")
    }
    W["wood"] = IsoWallDef(base: "#8a5a36", trim: "#5c3a22", cap: "#4a2e1a") { F, len, h in
        each(0, len, 5) { u in F(u, 6, 1, h - 8, "#7a4e2e") }
        F(0, h - 12, len, 1, "#6e4628")
    }
    W["bamboo"] = IsoWallDef(base: "#cfae6e", trim: "#8a6a3a", cap: "#7a5a30") { F, len, h in
        each(0, len, 4) { u in
            F(u, 6, 1, h - 16, "#b08f52")
            each(10 + jsMod(u, 8), h - 12, 14) { v in F(u, v, 3, 1, "#8a6a3a") }
        }
        // A band of thatch along the top.
        F(0, h - 10, len, 8, "#b8954f")
        each(1, len, 3) { u in F(u, h - 10, 1, 6 + jsMod(u, 3), "#9a7a3e") }
    }
    W["log"] = IsoWallDef(base: "#8f5e38", trim: "#5c3a22", cap: "#4a2e1a") { F, len, h in
        // Round logs laid one on another: a dark seam under each, a lit edge on top.
        each(6, h - 2, 8) { v in
            F(0, v, len, 1, "#5c3a22")
            F(0, v + 6, len, 1, "#a8744a")
            each(jsMod(v * 7, 13), len, 17) { u in F(u, v + 3, 3, 1, "#7a4c2c") }
        }
    }
    W["stone"] = IsoWallDef(base: "#6f6c78", trim: "#4c4a55") { F, len, h in
        var v = 6.0, row = 0
        while v < h - 4 {
            F(0, v, len, 1, "#5a5764")
            each(row % 2 != 0 ? 6 : 0, len, 13) { u in F(u, v + 1, 1, 8, "#5a5764") }
            v += 9; row += 1
        }
    }
    W["glass"] = IsoWallDef(base: "rgba(170,230,215,0.22)", trim: "#4f7a52", cap: "#5f8f5f", glass: true) { _, _, _ in }
    W["cyber"] = IsoWallDef(base: "#161b30", trim: "#0b0e1a") { F, len, _ in
        each(0, len, 16) { u in F(u, 8, 1, WALL_H - 10, "#22294a"); F(u + 6, 30, 4, 1, "#22294a") }
        F(0, WALL_H - 10, len, 1, "*#36f9ff")
        F(0, 12, len, 1, "*#ff3ea5")
    }
    return W
}()

// ---- Furniture definitions ----------------------------------------------------------------

/// A tile in front of a piece where a character works.
public struct IsoStation { public let dx: Int, dy: Int; init(_ dx: Int, _ dy: Int) { self.dx = dx; self.dy = dy } }
func front(_ w: Int, _ d: Int) -> [IsoStation] { (0..<w).map { IsoStation($0, d) } }

/// One entry of OBJECTS. draw(P, s) paints in local world units: footprint x in [0, w*16),
/// y in [0, d*16), facing +y. `reads`: which parts of the moment the picture depends on (JS works
/// this out from the draw function's source; here it is written down).
public struct IsoObjDef {
    public var w: Int, d: Int
    public var h: Double
    public var top: Double? = nil
    public var z: Double? = nil
    public var anim = false, wall = false, flat = false, onWater = false, plant = false
    public var station: String? = nil
    public var stations: [IsoStation]? = nil
    public var sit: [Double]? = nil
    public var reads: [String] = []
    let draw: (Pix, IsoMoment) -> Void
}

/// A filled circle on the plane y, centred at (u, v): something round facing out, like a dial or a flower.
func faceDisc(_ P: Pix, _ u: Double, _ v: Double, _ r: Double, _ c: String, _ y: Double) {
    var k = -jsFloor(r)
    while k <= jsFloor(r) {
        let half = (r * r - k * k).squareRoot()
        P.left(u - half, v + k, half * 2, 1, c, y)
        k += 1
    }
}
