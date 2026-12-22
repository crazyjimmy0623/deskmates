import Accelerate
import CoreGraphics
import CoreText
import Foundation
import ImageIO

// A real canvas for the Iso engine: a hand-rolled RGBA buffer (premultiplied floats), with the
// composite operations, gradients, transforms and filters iso.js uses. Pixel art, so images are
// sampled nearest-neighbour and shapes cover a pixel when its centre is inside.
//
// Approximations against a browser canvas (none of these is in the recorded diff, which compares the
// calls themselves): no anti-aliasing on fractional edges; radial gradients assume both circles
// share a centre (all iso.js ones do); strokes are a distance test; filters are applied in sRGB to
// the source image before it is drawn (saturate/contrast/brightness per the Filter Effects formulas,
// blur as three box blurs, the way browsers approximate a Gaussian); shadows (shadowBlur) only under
// rects, as a Gaussian of the rect.

public final class BitmapMaker: CanvasMaker {
    public init() {}
    public func make(_ w: Int, _ h: Int) -> Ctx2D { CanvasBitmap(w, h) }
}

public final class CanvasBitmap: Ctx2D {
    public let width: Int, height: Int
    /// Premultiplied r, g, b, a in 0...1, row-major from the top.
    public var px: [Float]
    /// Device pixels outside [x0, x1) x [y0, y1) are never touched (not part of the canvas API).
    public var clip: (x0: Int, y0: Int, x1: Int, y1: Int)? = nil
    /// When set, every shape and image drawn adds the device pixel box it could touch (not part of the canvas API).
    var touched: [(Int, Int, Int, Int)]? = nil

    enum Op: Int { case over, copy, lighter, dstIn, dstOut, dstOver, srcAtop, srcIn, screen, multiply, srcOut, dstAtop }
    static func op(_ s: String) -> Op {
        switch s {
        case "copy": return .copy
        case "lighter": return .lighter
        case "destination-in": return .dstIn
        case "destination-out": return .dstOut
        case "destination-over": return .dstOver
        case "source-atop": return .srcAtop
        case "source-in": return .srcIn
        case "screen": return .screen
        case "multiply": return .multiply
        case "source-out": return .srcOut
        case "destination-atop": return .dstAtop
        default: return .over
        }
    }
    /// Operations that clear what the shape does not cover.
    static func unbounded(_ o: Op) -> Bool { o == .copy || o == .srcIn || o == .dstIn || o == .srcOut || o == .dstAtop }

    struct State {
        var t = CanvasMatrix()
        var fillStyle = CanvasPaint.color("#000000")
        var strokeStyle = CanvasPaint.color("#000000")
        var lineWidth = 1.0
        var globalAlpha = 1.0
        var gco = "source-over"
        var op = Op.over
        var filter = "none"
        var smoothing = true
        var shadowColor = "rgba(0, 0, 0, 0)"
        var shadowBlur = 0.0
        var font = "10px sans-serif"
        var textBaseline = "alphabetic"
        var dash: [Double] = []
    }
    var st = State()
    var stack: [State] = []
    enum Sub { case ellipse(Double, Double, Double, Double); case poly([(Double, Double)], Bool) }
    var path: [Sub] = []   // in device space

    public init(_ w: Int, _ h: Int) { width = max(0, w); height = max(0, h); px = [Float](repeating: 0, count: max(0, w) * max(0, h) * 4) }

    public var fillStyle: CanvasPaint { get { st.fillStyle } set { st.fillStyle = newValue } }
    public var strokeStyle: CanvasPaint { get { st.strokeStyle } set { st.strokeStyle = newValue } }
    public var lineWidth: Double { get { st.lineWidth } set { st.lineWidth = newValue } }
    public var globalAlpha: Double { get { st.globalAlpha } set { st.globalAlpha = newValue } }
    public var globalCompositeOperation: String { get { st.gco } set { st.gco = newValue; st.op = CanvasBitmap.op(newValue) } }
    public var filter: String { get { st.filter } set { st.filter = newValue } }
    public var imageSmoothingEnabled: Bool { get { st.smoothing } set { st.smoothing = newValue } }
    public var shadowColor: String { get { st.shadowColor } set { st.shadowColor = newValue } }
    public var shadowBlur: Double { get { st.shadowBlur } set { st.shadowBlur = newValue } }
    public var font: String { get { st.font } set { st.font = newValue } }
    public var textBaseline: String { get { st.textBaseline } set { st.textBaseline = newValue } }
    public func setLineDash(_ segments: [Double]) { st.dash = segments.count % 2 == 1 ? segments + segments : segments }

    // ---- Text (CoreText, drawn as a coverage mask, then painted like any shape) ------------------
    func ctFont() -> CTFont {
        let size = RecordingCanvas.fontPx(st.font) * max(abs(st.t.a), abs(st.t.d))
        let bold = st.font.contains("bold")
        let base = CTFontCreateUIFontForLanguage(bold ? .emphasizedSystem : .system, CGFloat(max(1, size)), nil)
            ?? CTFontCreateWithName("Helvetica" as CFString, CGFloat(max(1, size)), nil)
        return base
    }
    func ctLine(_ text: String) -> CTLine {
        let attr = NSAttributedString(string: text, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): ctFont(),
                                                                 NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true])
        return CTLineCreateWithAttributedString(attr)
    }
    public func measureText(_ text: String) -> Double {
        let scale = max(abs(st.t.a), abs(st.t.d))
        return Double(CTLineGetTypographicBounds(ctLine(text), nil, nil, nil)) / (scale == 0 ? 1 : scale)
    }
    public func fillText(_ text: String, _ x: Double, _ y: Double) {
        let line = ctLine(text)
        var asc: CGFloat = 0, desc: CGFloat = 0
        let w = Int(ceil(CTLineGetTypographicBounds(line, &asc, &desc, nil))) + 2
        let h = Int(ceil(asc + desc)) + 2
        guard w > 2, h > 2, let mask = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(),
                                               bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return }
        mask.setFillColor(gray: 1, alpha: 1)
        mask.textPosition = CGPoint(x: 1, y: 1 + desc)
        CTLineDraw(line, mask)
        guard let data = mask.data?.assumingMemoryBound(to: UInt8.self) else { return }
        // Where the baseline goes, by textBaseline (top / middle / bottom; alphabetic otherwise).
        let (dx, dy) = dev(x, y)
        let base: Double
        switch st.textBaseline {
        case "top", "hanging": base = dy + Double(asc)
        case "middle": base = dy + Double(asc - desc) / 2
        case "bottom", "ideographic": base = dy - Double(desc)
        default: base = dy
        }
        let left = dx - 1, top = base - Double(asc) - 1
        let put = painter(Paint(st.fillStyle))
        box(left, top, left + Double(w), top + Double(h)) { p, px, py in
            let i = Int((px - left).rounded(.down)), j = Int((py - top).rounded(.down))
            guard i >= 0, j >= 0, i < w, j < h, data[j * w + i] >= 128 else { return }   // pixel art: covered or not
            put(p, px, py)
        }
    }

    public func save() { stack.append(st) }
    public func restore() { if let s = stack.popLast() { st = s } }
    public func translate(_ x: Double, _ y: Double) { st.t.translate(x, y) }
    public func scale(_ x: Double, _ y: Double) { st.t.scale(x, y) }
    public func setTransform(_ a: Double, _ b: Double, _ c: Double, _ d: Double, _ e: Double, _ f: Double) { st.t = CanvasMatrix(a, b, c, d, e, f) }
    public func getTransform() -> CanvasMatrix { st.t }

    // ---- Colour --------------------------------------------------------------------------
    typealias RGBA = (Float, Float, Float, Float) // premultiplied
    // Colours already read. Kept small: the room fades things by writing colours with ever-changing alpha
    // ("rgba(…,0.4372)"), and with no limit this grew by half a million strings in a day. Rooms are drawn
    // on their own queue and pictures on the main thread, so it is locked.
    private static var colorCache: [String: RGBA] = [:]
    private static let colorLock = NSLock()
    static func color(_ s: String) -> RGBA {
        colorLock.lock()
        let hit = colorCache[s]
        colorLock.unlock()
        if let hit { return hit }
        var out: RGBA = (0, 0, 0, 0)
        let t = s.trimmingCharacters(in: .whitespaces).lowercased()
        if t == "transparent" { out = (0, 0, 0, 0) }
        else if let (r, g, b, a) = Tone.rgbaOf(t) {
            let A = Float(max(0, min(1, a)))
            out = (Float(r / 255) * A, Float(g / 255) * A, Float(b / 255) * A, A)
        }
        colorLock.lock()
        if colorCache.count >= 8192 { colorCache.removeAll(keepingCapacity: true) }
        colorCache[s] = out
        colorLock.unlock()
        return out
    }

    static func lerp(_ a: RGBA, _ b: RGBA, _ t: Float) -> RGBA {
        (a.0 + (b.0 - a.0) * t, a.1 + (b.1 - a.1) * t, a.2 + (b.2 - a.2) * t, a.3 + (b.3 - a.3) * t)
    }

    /// A paint resolved for drawing: a flat colour, or gradient stops as colours.
    struct Paint {
        enum K { case flat, linear, radial }
        var k = K.flat
        var c: RGBA = (0, 0, 0, 0)
        var stops: [(Double, RGBA)] = []
        var x0 = 0.0, y0 = 0.0, dx = 0.0, dy = 0.0, len2 = 0.0, cx = 0.0, cy = 0.0, r0 = 0.0, r1 = 0.0
        init(_ p: CanvasPaint) {
            switch p {
            case .color(let s): c = CanvasBitmap.color(s)
            case .gradient(let g):
                stops = g.stops.map { ($0.0, CanvasBitmap.color($0.1)) }
                switch g.kind {
                case .linear(let a, let b, let x1, let y1):
                    k = .linear; x0 = a; y0 = b; dx = x1 - a; dy = y1 - b; len2 = dx * dx + dy * dy
                case .radial(_, _, let ra, let x1, let y1, let rb):
                    k = .radial; cx = x1; cy = y1; r0 = ra; r1 = rb
                }
            }
        }
        @inline(__always) func at(_ t0: Double) -> RGBA {
            guard let first = stops.first else { return (0, 0, 0, 0) }
            let t = max(0, min(1, t0))
            if t <= first.0 { return first.1 }
            var i = 1
            while i < stops.count {
                let (o0, c0) = stops[i - 1], (o1, c1) = stops[i]
                if t <= o1 { return o1 <= o0 ? c1 : CanvasBitmap.lerp(c0, c1, Float((t - o0) / (o1 - o0))) }
                i += 1
            }
            return stops[stops.count - 1].1
        }
        @inline(__always) func sample(_ ux: Double, _ uy: Double) -> RGBA {
            switch k {
            case .flat: return c
            case .linear: return at(len2 == 0 ? 0 : ((ux - x0) * dx + (uy - y0) * dy) / len2)
            case .radial:
                let d = ((ux - cx) * (ux - cx) + (uy - cy) * (uy - cy)).squareRoot()
                return at(r1 == r0 ? 0 : (d - r0) / (r1 - r0))
            }
        }
    }
    /// The paint's colour at a point in the user space it was defined in.
    static func sample(_ p: CanvasPaint, _ ux: Double, _ uy: Double) -> RGBA { Paint(p).sample(ux, uy) }

    // ---- Compositing ---------------------------------------------------------------------
    @inline(__always) static func blend(_ p: UnsafeMutablePointer<Float>, _ s: RGBA, _ op: Op) {
        let d: RGBA = (p[0], p[1], p[2], p[3])
        var o: RGBA
        switch op {
        case .over: let k = 1 - s.3; o = (s.0 + d.0 * k, s.1 + d.1 * k, s.2 + d.2 * k, s.3 + d.3 * k)
        case .copy: o = s
        case .lighter: o = (min(1, s.0 + d.0), min(1, s.1 + d.1), min(1, s.2 + d.2), min(1, s.3 + d.3))
        case .dstIn: o = (d.0 * s.3, d.1 * s.3, d.2 * s.3, d.3 * s.3)
        case .dstOut: o = (d.0 * (1 - s.3), d.1 * (1 - s.3), d.2 * (1 - s.3), d.3 * (1 - s.3))
        case .dstOver: o = (d.0 + s.0 * (1 - d.3), d.1 + s.1 * (1 - d.3), d.2 + s.2 * (1 - d.3), d.3 + s.3 * (1 - d.3))
        case .srcAtop: o = (s.0 * d.3 + d.0 * (1 - s.3), s.1 * d.3 + d.1 * (1 - s.3), s.2 * d.3 + d.2 * (1 - s.3), d.3)
        case .srcIn: o = (s.0 * d.3, s.1 * d.3, s.2 * d.3, s.3 * d.3)
        case .srcOut: o = (s.0 * (1 - d.3), s.1 * (1 - d.3), s.2 * (1 - d.3), s.3 * (1 - d.3))
        case .dstAtop: o = (d.0 * s.3 + s.0 * (1 - d.3), d.1 * s.3 + s.1 * (1 - d.3), d.2 * s.3 + s.2 * (1 - d.3), s.3)
        case .screen: o = (s.0 + d.0 - s.0 * d.0, s.1 + d.1 - s.1 * d.1, s.2 + d.2 - s.2 * d.2, s.3 + d.3 - s.3 * d.3)
        case .multiply:
            o = (s.0 * (1 - d.3) + d.0 * (1 - s.3) + s.0 * d.0, s.1 * (1 - d.3) + d.1 * (1 - s.3) + s.1 * d.1,
                 s.2 * (1 - d.3) + d.2 * (1 - s.3) + s.2 * d.2, s.3 + d.3 - s.3 * d.3)
        }
        p[0] = o.0; p[1] = o.1; p[2] = o.2; p[3] = o.3
    }

    func inverse(_ m: CanvasMatrix) -> CanvasMatrix? {
        let det = m.a * m.d - m.b * m.c
        if det == 0 || !det.isFinite { return nil }
        return CanvasMatrix(m.d / det, -m.b / det, -m.c / det, m.a / det, (m.c * m.f - m.d * m.e) / det, (m.b * m.e - m.a * m.f) / det)
    }

    /// The device pixel box drawing may touch (the clip, or the whole canvas).
    var bounds: (Int, Int, Int, Int) {
        guard let c = clip else { return (0, 0, width, height) }
        return (max(0, c.x0), max(0, c.y0), min(width, c.x1), min(height, c.y1))
    }

    @inline(__always) static func edge(_ v: Double) -> Int {
        v.isFinite ? Int(max(-1e9, min(1e9, (v - 0.5).rounded(.up)))) : (v < 0 ? -1_000_000_000 : 1_000_000_000)
    }

    /// Visits the device pixels a user-space rect covers (all of them for unbounded operations),
    /// giving each one's buffer address, its centre in user space, and whether it is inside the shape.
    func cover(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ body: (UnsafeMutablePointer<Float>, Double, Double, Bool) -> Void) {
        let m = st.t
        guard let inv = inverse(m), width > 0, height > 0 else { return }
        let all = CanvasBitmap.unbounded(st.op)
        let (bx0, by0, bx1, by1) = bounds
        let lo = (min(x, x + w), min(y, y + h)), hi = (max(x, x + w), max(y, y + h))
        var minX = Double.infinity, maxX = -Double.infinity, minY = Double.infinity, maxY = -Double.infinity
        for ux in [x, x + w] { for uy in [y, y + h] {
            let dx = m.a * ux + m.c * uy + m.e, dy = m.b * ux + m.d * uy + m.f
            minX = min(minX, dx); maxX = max(maxX, dx); minY = min(minY, dy); maxY = max(maxY, dy)
        } }
        let x0 = all ? bx0 : max(bx0, CanvasBitmap.edge(minX)), x1 = all ? bx1 : min(bx1, CanvasBitmap.edge(maxX))
        let y0 = all ? by0 : max(by0, CanvasBitmap.edge(minY)), y1 = all ? by1 : min(by1, CanvasBitmap.edge(maxY))
        if x0 >= x1 || y0 >= y1 { return }
        touched?.append((x0, y0, x1, y1))
        let W = width
        px.withUnsafeMutableBufferPointer { buf in
            let base = buf.baseAddress!
            if m.b == 0 && m.c == 0 {
                // Scale and translate only: rows and columns map independently.
                for py in y0..<y1 {
                    let uy = inv.d * (Double(py) + 0.5) + inv.f
                    let rowIn = uy >= lo.1 && uy < hi.1
                    if !rowIn && !all { continue }
                    var p = base + (py * W + x0) * 4
                    for pxx in x0..<x1 {
                        let ux = inv.a * (Double(pxx) + 0.5) + inv.e
                        let inside = rowIn && ux >= lo.0 && ux < hi.0
                        if inside || all { body(p, ux, uy, inside) }
                        p += 4
                    }
                }
                return
            }
            for py in y0..<y1 {
                var p = base + (py * W + x0) * 4
                for pxx in x0..<x1 {
                    let cx = Double(pxx) + 0.5, cy = Double(py) + 0.5
                    let ux = inv.a * cx + inv.c * cy + inv.e, uy = inv.b * cx + inv.d * cy + inv.f
                    let inside = ux >= lo.0 && ux < hi.0 && uy >= lo.1 && uy < hi.1
                    if inside || all { body(p, ux, uy, inside) }
                    p += 4
                }
            }
        }
    }

    public func fillRect(_ x: Double, _ y: Double, _ w: Double, _ h: Double) {
        if st.shadowBlur > 0 { shadowRect(x, y, w, h) }
        let paint = Paint(st.fillStyle), op = st.op, ga = Float(max(0, min(1, st.globalAlpha)))
        if paint.k == .flat {
            let c = paint.c, s: RGBA = (c.0 * ga, c.1 * ga, c.2 * ga, c.3 * ga)
            let z: RGBA = (0, 0, 0, 0)
            if s.3 == 0 && op == .over { return }
            cover(x, y, w, h) { p, _, _, inside in CanvasBitmap.blend(p, inside ? s : z, op) }
            return
        }
        cover(x, y, w, h) { p, ux, uy, inside in
            var s = inside ? paint.sample(ux, uy) : (0, 0, 0, 0)
            s = (s.0 * ga, s.1 * ga, s.2 * ga, s.3 * ga)
            CanvasBitmap.blend(p, s, op)
        }
    }

    public func clearRect(_ x: Double, _ y: Double, _ w: Double, _ h: Double) {
        let saved = st.op
        st.op = .over
        cover(x, y, w, h) { p, _, _, inside in if inside { p[0] = 0; p[1] = 0; p[2] = 0; p[3] = 0 } }
        st.op = saved
    }

    /// The shadow under a rect: the rect's coverage blurred (sigma = shadowBlur / 2), in shadowColor.
    func shadowRect(_ x: Double, _ y: Double, _ w: Double, _ h: Double) {
        let col = CanvasBitmap.color(st.shadowColor)
        let ga = Float(max(0, min(1, st.globalAlpha)))
        guard col.3 > 0, ga > 0 else { return }
        let m = st.t
        let ax = m.a * x + m.c * y + m.e, ay = m.b * x + m.d * y + m.f
        let bx = m.a * (x + w) + m.c * (y + h) + m.e, by = m.b * (x + w) + m.d * (y + h) + m.f
        let (X0, X1, Y0, Y1) = (min(ax, bx), max(ax, bx), min(ay, by), max(ay, by))
        let sigma = st.shadowBlur / 2
        let reach = (sigma * 3).rounded(.up) + 1
        let (bx0, by0, bx1, by1) = bounds
        let x0 = max(bx0, Int((X0 - reach).rounded(.down))), x1 = min(bx1, Int((X1 + reach).rounded(.up)))
        let y0 = max(by0, Int((Y0 - reach).rounded(.down))), y1 = min(by1, Int((Y1 + reach).rounded(.up)))
        if x0 >= x1 || y0 >= y1 { return }
        touched?.append((x0, y0, x1, y1))
        let k = 1 / (sigma * 2.0.squareRoot())
        let gx = (x0..<x1).map { i -> Float in let c = Double(i) + 0.5; return Float(0.5 * (erf((X1 - c) * k) - erf((X0 - c) * k))) }
        let gy = (y0..<y1).map { j -> Float in let c = Double(j) + 0.5; return Float(0.5 * (erf((Y1 - c) * k) - erf((Y0 - c) * k))) }
        let op = st.op, W = width
        px.withUnsafeMutableBufferPointer { buf in
            for j in y0..<y1 {
                let fy = gy[j - y0] * ga
                if fy <= 0 { continue }
                var p = buf.baseAddress! + (j * W + x0) * 4
                for i in x0..<x1 {
                    let a = gx[i - x0] * fy
                    if a > 0 { CanvasBitmap.blend(p, (col.0 * a, col.1 * a, col.2 * a, col.3 * a), op) }
                    p += 4
                }
            }
        }
    }

    public func drawImage(_ src: Ctx2D, _ x: Double, _ y: Double) { drawImage(src, x, y, Double(src.width), Double(src.height)) }
    public func drawImage(_ src0: Ctx2D, _ x: Double, _ y: Double, _ w: Double, _ h: Double) {
        guard let src = src0 as? CanvasBitmap, src.width > 0, src.height > 0, w != 0, h != 0 else { return }
        if st.op == .over, st.filter == "none" || st.filter.isEmpty, blitWhole(src, x, y, w, h) { return }
        let data = st.filter == "none" || st.filter.isEmpty ? src.px : CanvasBitmap.filtered(src, st.filter)
        let op = st.op, ga = Float(max(0, min(1, st.globalAlpha)))
        let skipClear = !CanvasBitmap.unbounded(op)
        let sw = Double(src.width) / w, sh = Double(src.height) / h
        let SW = src.width, SH = src.height
        data.withUnsafeBufferPointer { dbuf in
            let d = dbuf.baseAddress!
            cover(x, y, w, h) { p, ux, uy, inside in
                if !inside { CanvasBitmap.blend(p, (0, 0, 0, 0), op); return }
                let sx = min(SW - 1, max(0, Int(((ux - x) * sw).rounded(.down))))
                let sy = min(SH - 1, max(0, Int(((uy - y) * sh).rounded(.down))))
                let q = d + (sy * SW + sx) * 4
                if skipClear && q[3] == 0 { return }
                CanvasBitmap.blend(p, (q[0] * ga, q[1] * ga, q[2] * ga, q[3] * ga), op)
            }
        }
    }

    /// Pixel art drawn a whole number of times larger, at a whole pixel, straight over what is there (every
    /// sprite in a room): the same pixels and the same sums `cover` gives, a run of pixels at a time instead
    /// of asking about each one. False when it is not that case (nothing drawn).
    private func blitWhole(_ src: CanvasBitmap, _ x: Double, _ y: Double, _ w: Double, _ h: Double) -> Bool {
        let m = st.t
        guard src !== self, m.a == 1, m.d == 1, m.b == 0, m.c == 0, m.e == 0, m.f == 0 else { return false }
        let SW = src.width, SH = src.height
        guard x == x.rounded(), y == y.rounded(), abs(x) < 1e6, abs(y) < 1e6, w >= 1, h >= 1, w < 1e6, h < 1e6 else { return false }
        let k = Int(w) / SW
        guard k >= 1, w == Double(SW * k), h == Double(SH * k) else { return false }
        let X = Int(x), Y = Int(y)
        let (bx0, by0, bx1, by1) = bounds
        let x0 = max(bx0, X), x1 = min(bx1, X + SW * k), y0 = max(by0, Y), y1 = min(by1, Y + SH * k)
        if x0 >= x1 || y0 >= y1 { return true }
        touched?.append((x0, y0, x1, y1))
        let ga = Float(max(0, min(1, st.globalAlpha)))
        let W = width
        src.px.withUnsafeBufferPointer { sbuf in
            px.withUnsafeMutableBufferPointer { dbuf in
                let s = sbuf.baseAddress!, d = dbuf.baseAddress!
                for py in y0..<y1 {
                    let srow = s + ((py - Y) / k) * SW * 4
                    var p = d + (py * W + x0) * 4
                    var sx = (x0 - X) / k
                    var left = k - (x0 - X) % k      // how many more pixels this source pixel covers
                    var n = x1 - x0
                    while n > 0 {
                        let run = min(left, n)
                        let q = srow + sx * 4
                        if q[3] != 0 {
                            let s0 = q[0] * ga, s1 = q[1] * ga, s2 = q[2] * ga, s3 = q[3] * ga
                            let inv = 1 - s3
                            for _ in 0..<run { p[0] = s0 + p[0] * inv; p[1] = s1 + p[1] * inv; p[2] = s2 + p[2] * inv; p[3] = s3 + p[3] * inv; p += 4 }
                        } else { p += run * 4 }
                        n -= run; sx += 1; left = k
                    }
                }
            }
        }
        return true
    }

    public func createLinearGradient(_ x0: Double, _ y0: Double, _ x1: Double, _ y1: Double) -> CanvasGradient {
        CanvasGradient(.linear(x0, y0, x1, y1), id: 0, log: nil)
    }
    public func createRadialGradient(_ x0: Double, _ y0: Double, _ r0: Double, _ x1: Double, _ y1: Double, _ r1: Double) -> CanvasGradient {
        CanvasGradient(.radial(x0, y0, r0, x1, y1, r1), id: 0, log: nil)
    }

    // ---- Paths (kept in device space) -----------------------------------------------------
    func dev(_ x: Double, _ y: Double) -> (Double, Double) { let m = st.t; return (m.a * x + m.c * y + m.e, m.b * x + m.d * y + m.f) }
    public func beginPath() { path = [] }
    public func ellipse(_ x: Double, _ y: Double, _ rx: Double, _ ry: Double, _ rot: Double, _ a0: Double, _ a1: Double) {
        let (cx, cy) = dev(x, y), m = st.t
        path.append(.ellipse(cx, cy, rx * abs(m.a), ry * abs(m.d)))
    }
    public func moveTo(_ x: Double, _ y: Double) { path.append(.poly([dev(x, y)], false)) }
    public func lineTo(_ x: Double, _ y: Double) {
        if case .poly(var pts, let closed)? = path.last, !closed { pts.append(dev(x, y)); path[path.count - 1] = .poly(pts, false) }
        else { path.append(.poly([dev(x, y)], false)) }
    }
    public func closePath() {
        if case .poly(let pts, _)? = path.last { path[path.count - 1] = .poly(pts, true) }
    }

    /// Visits device pixels in a device-space box (bounded by the clip and canvas), with their centres.
    func box(_ X0: Double, _ Y0: Double, _ X1: Double, _ Y1: Double, _ body: (UnsafeMutablePointer<Float>, Double, Double) -> Void) {
        let (bx0, by0, bx1, by1) = bounds
        guard X0.isFinite, Y0.isFinite, X1.isFinite, Y1.isFinite else { return }
        let x0 = max(bx0, Int((X0 - 1).rounded(.down))), x1 = min(bx1, Int((X1 + 1).rounded(.up)))
        let y0 = max(by0, Int((Y0 - 1).rounded(.down))), y1 = min(by1, Int((Y1 + 1).rounded(.up)))
        if x0 >= x1 || y0 >= y1 { return }
        touched?.append((x0, y0, x1, y1))
        let W = width
        px.withUnsafeMutableBufferPointer { buf in
            for j in y0..<y1 {
                var p = buf.baseAddress! + (j * W + x0) * 4
                for i in x0..<x1 { body(p, Double(i) + 0.5, Double(j) + 0.5); p += 4 }
            }
        }
    }

    func painter(_ paint: Paint) -> (UnsafeMutablePointer<Float>, Double, Double) -> Void {
        let op = st.op, ga = Float(max(0, min(1, st.globalAlpha)))
        let inv = inverse(st.t) ?? CanvasMatrix()
        return { p, cx, cy in
            let ux = inv.a * cx + inv.c * cy + inv.e, uy = inv.b * cx + inv.d * cy + inv.f
            let s = paint.sample(ux, uy)
            CanvasBitmap.blend(p, (s.0 * ga, s.1 * ga, s.2 * ga, s.3 * ga), op)
        }
    }

    public func fill() {
        let put = painter(Paint(st.fillStyle))
        for sub in path {
            switch sub {
            case .ellipse(let cx, let cy, let rx, let ry):
                guard rx > 0, ry > 0 else { continue }
                box(cx - rx, cy - ry, cx + rx, cy + ry) { p, x, y in
                    let dx = (x - cx) / rx, dy = (y - cy) / ry
                    if dx * dx + dy * dy <= 1 { put(p, x, y) }
                }
            case .poly(let pts, _):
                guard pts.count >= 3 else { continue }
                let xs = pts.map(\.0), ys = pts.map(\.1)
                box(xs.min()!, ys.min()!, xs.max()!, ys.max()!) { p, x, y in
                    // Non-zero winding.
                    var wn = 0
                    for k in 0..<pts.count {
                        let (ax, ay) = pts[k], (bx, by) = pts[(k + 1) % pts.count]
                        let cross = (bx - ax) * (y - ay) - (x - ax) * (by - ay)
                        if ay <= y { if by > y && cross > 0 { wn += 1 } } else if by <= y && cross < 0 { wn -= 1 }
                    }
                    if wn != 0 { put(p, x, y) }
                }
            }
        }
    }

    public func stroke() {
        let put = painter(Paint(st.strokeStyle))
        let half = st.lineWidth * max(abs(st.t.a), abs(st.t.d)) / 2
        for sub in path {
            switch sub {
            case .ellipse(let cx, let cy, let rx, let ry):
                guard rx > 0, ry > 0 else { continue }
                box(cx - rx - half, cy - ry - half, cx + rx + half, cy + ry + half) { p, x, y in
                    let dx = x - cx, dy = y - cy
                    let n = ((dx / rx) * (dx / rx) + (dy / ry) * (dy / ry)).squareRoot()
                    let r = n == 0 ? min(rx, ry) : (dx * dx + dy * dy).squareRoot() / n
                    if abs(n - 1) * r <= half { put(p, x, y) }
                }
            case .poly(let pts0, let closed):
                guard pts0.count >= 2 else { continue }
                let pts = closed ? pts0 + [pts0[0]] : pts0
                let xs = pts.map(\.0), ys = pts.map(\.1)
                // A dashed line: on and off along the path, in device units.
                let scale = max(abs(st.t.a), abs(st.t.d))
                let dash = st.dash.map { $0 * scale }
                let period = dash.reduce(0, +)
                var starts: [Double] = [0]
                for k in 0..<(pts.count - 1) {
                    let vx = pts[k + 1].0 - pts[k].0, vy = pts[k + 1].1 - pts[k].1
                    starts.append(starts[k] + (vx * vx + vy * vy).squareRoot())
                }
                func on(_ s: Double) -> Bool {
                    guard period > 0 else { return true }
                    var r = s.truncatingRemainder(dividingBy: period)
                    for (i, d) in dash.enumerated() { if r < d { return i % 2 == 0 }; r -= d }
                    return true
                }
                box(xs.min()! - half, ys.min()! - half, xs.max()! + half, ys.max()! + half) { p, x, y in
                    for k in 0..<(pts.count - 1) {
                        let (ax, ay) = pts[k], (bx, by) = pts[k + 1]
                        let vx = bx - ax, vy = by - ay, l2 = vx * vx + vy * vy
                        let t = l2 == 0 ? 0 : max(0, min(1, ((x - ax) * vx + (y - ay) * vy) / l2))
                        let ex = ax + t * vx - x, ey = ay + t * vy - y
                        if ex * ex + ey * ey <= half * half, on(starts[k] + t * l2.squareRoot()) { put(p, x, y); return }
                    }
                }
            }
        }
    }

    public func putImageData(_ img: CanvasImageData, _ dx: Int, _ dy: Int) {
        for y in 0..<img.height {
            for x in 0..<img.width {
                let X = x + dx, Y = y + dy
                guard X >= 0, Y >= 0, X < width, Y < height else { continue }
                let k = (y * img.width + x) * 4, i = (Y * width + X) * 4
                let a = Float(img.data[k + 3]) / 255
                px[i] = Float(img.data[k]) / 255 * a; px[i + 1] = Float(img.data[k + 1]) / 255 * a; px[i + 2] = Float(img.data[k + 2]) / 255 * a; px[i + 3] = a
            }
        }
    }
    public func getImageData(_ x: Int, _ y: Int, _ w: Int, _ h: Int) -> CanvasImageData {
        var img = CanvasImageData(w, h)
        for j in 0..<h {
            for i in 0..<w {
                let X = x + i, Y = y + j
                guard X >= 0, Y >= 0, X < width, Y < height else { continue }
                let s = (Y * width + X) * 4, k = (j * w + i) * 4
                let a = px[s + 3]
                img.data[k + 3] = UInt8(max(0, min(255, (a * 255).rounded())))
                if a > 0 { for c in 0..<3 { img.data[k + c] = UInt8(max(0, min(255, (px[s + c] / a * 255).rounded()))) } }
            }
        }
        return img
    }

    // ---- Filters ---------------------------------------------------------------------------
    /// "name(value)" functions in order.
    public static func parseFilter(_ filter: String) -> [(String, Float)] {
        filter.replacingOccurrences(of: ")", with: ")\n").split(separator: "\n").compactMap { part in
            let p = part.trimmingCharacters(in: .whitespaces)
            guard let open = p.firstIndex(of: "(") else { return nil }
            return (String(p[..<open]), Float(p[p.index(after: open)...].filter { $0.isNumber || $0 == "." || $0 == "-" }) ?? 1)
        }
    }

    /// One colour function on one premultiplied pixel.
    @inline(__always) public static func colorFn(_ name: String, _ arg: Float, _ p: UnsafeMutablePointer<Float>) {
        switch name {
        case "saturate": saturate(arg, p)
        case "contrast": contrast(arg, p)
        case "brightness": brightness(arg, p)
        default: return
        }
    }
    @inline(__always) public static func saturate(_ s: Float, _ p: UnsafeMutablePointer<Float>) {
        let a = p[3]
        if a <= 0 { return }
        let r = p[0] / a, g = p[1] / a, b = p[2] / a
        let nr = (0.213 + 0.787 * s) * r + (0.715 - 0.715 * s) * g + (0.072 - 0.072 * s) * b
        let ng = (0.213 - 0.213 * s) * r + (0.715 + 0.285 * s) * g + (0.072 - 0.072 * s) * b
        let nb = (0.213 - 0.213 * s) * r + (0.715 - 0.715 * s) * g + (0.072 + 0.928 * s) * b
        p[0] = max(0, min(1, nr)) * a; p[1] = max(0, min(1, ng)) * a; p[2] = max(0, min(1, nb)) * a
    }
    @inline(__always) public static func contrast(_ c: Float, _ p: UnsafeMutablePointer<Float>) {
        let a = p[3]
        if a <= 0 { return }
        let r = (p[0] / a - 0.5) * c + 0.5, g = (p[1] / a - 0.5) * c + 0.5, b = (p[2] / a - 0.5) * c + 0.5
        p[0] = max(0, min(1, r)) * a; p[1] = max(0, min(1, g)) * a; p[2] = max(0, min(1, b)) * a
    }
    @inline(__always) public static func brightness(_ k: Float, _ p: UnsafeMutablePointer<Float>) {
        let a = p[3]
        if a <= 0 { return }
        let r = p[0] / a * k, g = p[1] / a * k, b = p[2] / a * k
        p[0] = max(0, min(1, r)) * a; p[1] = max(0, min(1, g)) * a; p[2] = max(0, min(1, b)) * a
    }

    static func filtered(_ src: CanvasBitmap, _ filter: String) -> [Float] {
        var data = src.px
        let w = src.width, h = src.height
        for (name, arg) in parseFilter(filter) {
            if name == "blur" { blur(&data, w, h, arg, (0, 0, w, h)); continue }
            let n = data.count / 4
            let fn: (Float, UnsafeMutablePointer<Float>) -> Void
            switch name {
            case "saturate": fn = saturate
            case "contrast": fn = contrast
            case "brightness": fn = brightness
            default: continue
            }
            data.withUnsafeMutableBufferPointer { buf in
                var p = buf.baseAddress!
                for _ in 0..<n { fn(arg, p); p += 4 }
            }
        }
        return data
    }

    /// Box radii for a Gaussian of `sigma` as three box blurs (the SVG / browser recipe).
    static func boxes(_ sigma: Float) -> [Int] {
        let d = Int((Double(sigma) * 3 * (2 * Double.pi).squareRoot() / 4 + 0.5).rounded(.down))
        return d <= 1 ? [] : [d / 2, d / 2, d / 2]
    }
    /// How far a blur of `sigma` reads around each pixel.
    public static func blurReach(_ sigma: Float) -> Int { boxes(sigma).reduce(0, +) }

    /// Blurs `data` (w x h, premultiplied) in place. Only the box `out` (x0, y0, x1, y1) comes out
    /// right (pixels around it within the reach are left half-done); beyond the edges is transparent.
    public static func blur(_ data: inout [Float], _ w: Int, _ h: Int, _ sigma: Float, _ out: (Int, Int, Int, Int)) {
        let radii = boxes(sigma)
        guard !radii.isEmpty, w > 0, h > 0 else { return }
        let reach = radii.reduce(0, +)
        let ox0 = max(0, out.0), ox1 = min(w, out.2), oy0 = max(0, out.1), oy1 = min(h, out.3)
        if ox0 >= ox1 || oy0 >= oy1 { return }
        let ry0 = max(0, oy0 - reach), ry1 = min(h, oy1 + reach)
        var line = [Float](repeating: 0, count: (max(w, h) + 2) * 4)
        var tmp = [Float](repeating: 0, count: (max(w, h) + 2) * 4)
        data.withUnsafeMutableBufferPointer { dbuf in
            line.withUnsafeMutableBufferPointer { lbuf in
                tmp.withUnsafeMutableBufferPointer { tbuf in
                    let D = dbuf.baseAddress!, Lp = lbuf.baseAddress!, T = tbuf.baseAddress!
                    // One 1-D pass over n samples (stride `step` from `start`): the boxes run over what
                    // lies within reach of [a, b), and [a, b) is written back.
                    func pass(_ start: Int, _ step: Int, _ n: Int, _ a: Int, _ b: Int) {
                        let lo = max(0, a - reach), hi = min(n, b + reach)
                        let len = hi - lo
                        for i in 0..<len { let s = D + start + (lo + i) * step; Lp[i * 4] = s[0]; Lp[i * 4 + 1] = s[1]; Lp[i * 4 + 2] = s[2]; Lp[i * 4 + 3] = s[3] }
                        for r in radii {
                            let inv = 1 / Float(2 * r + 1)
                            var a0: Float = 0, a1: Float = 0, a2: Float = 0, a3: Float = 0
                            for i in 0..<min(len, r) { a0 += Lp[i * 4]; a1 += Lp[i * 4 + 1]; a2 += Lp[i * 4 + 2]; a3 += Lp[i * 4 + 3] }
                            for i in 0..<len {
                                let add = i + r, sub = i - r - 1
                                if add < len { a0 += Lp[add * 4]; a1 += Lp[add * 4 + 1]; a2 += Lp[add * 4 + 2]; a3 += Lp[add * 4 + 3] }
                                if sub >= 0 { a0 -= Lp[sub * 4]; a1 -= Lp[sub * 4 + 1]; a2 -= Lp[sub * 4 + 2]; a3 -= Lp[sub * 4 + 3] }
                                T[i * 4] = a0 * inv; T[i * 4 + 1] = a1 * inv; T[i * 4 + 2] = a2 * inv; T[i * 4 + 3] = a3 * inv
                            }
                            for i in 0..<len * 4 { Lp[i] = max(0, T[i]) }
                        }
                        for i in max(a, lo)..<min(b, hi) {
                            let s = D + start + i * step, q = Lp + (i - lo) * 4
                            s[0] = q[0]; s[1] = q[1]; s[2] = q[2]; s[3] = q[3]
                        }
                    }
                    // Rows (only the columns that will be output), then the columns of the output.
                    for y in ry0..<ry1 { pass(y * w * 4, 4, w, ox0, ox1) }
                    for x in ox0..<ox1 { pass(x * 4, w * 4, h, oy0, oy1) }
                }
            }
        }
    }

    // ---- Out ---------------------------------------------------------------------------------
    /// 8-bit premultiplied RGBA bytes of the picture.
    public func bytes() -> [UInt8] {
        let n = width * height * 4
        var out = [UInt8](repeating: 0, count: n)
        px.withUnsafeBufferPointer { s in
            out.withUnsafeMutableBufferPointer { o in
                for i in 0..<n { let v = s[i] * 255 + 0.5; o[i] = v <= 0 ? 0 : v >= 255 ? 255 : UInt8(v) }
            }
        }
        return out
    }

    /// The picture as the bytes the screen keeps (BGRA, premultiplied), `rowBytes` to a row.
    func writeBGRA(_ dst: UnsafeMutablePointer<UInt8>, _ rowBytes: Int) {
        let w = width, h = height
        guard w > 0, h > 0 else { return }
        px.withUnsafeMutableBufferPointer { s in
            var src = vImage_Buffer(data: s.baseAddress!, height: vImagePixelCount(h), width: vImagePixelCount(w), rowBytes: w * 16)
            var out = vImage_Buffer(data: dst, height: vImagePixelCount(h), width: vImagePixelCount(w), rowBytes: rowBytes)
            var hi: [Float] = [1, 1, 1, 1], lo: [Float] = [0, 0, 0, 0]
            vImageConvert_ARGBFFFFtoARGB8888_dithered(&src, &out, &hi, &lo, Int32(kvImageConvert_DitherNone), [2, 1, 0, 3], vImage_Flags(kvImageNoFlags))
        }
    }

    /// The picture as a CGImage (premultiplied RGBA, 8 bits).
    public func cgImage() -> CGImage? { CanvasBitmap.image(bytes(), width, height) }

    /// BGRA bytes (premultiplied, the order the screen keeps pictures in) as a CGImage.
    static func imageBGRA(_ data: CFData, _ width: Int, _ height: Int) -> CGImage? {
        guard width > 0, height > 0, let provider = CGDataProvider(data: data) else { return nil }
        let info = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                       space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: info,
                       provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }

    public static func image(_ bytes: [UInt8], _ width: Int, _ height: Int) -> CGImage? {
        guard width > 0, height > 0, let provider = CGDataProvider(data: Data(bytes) as CFData) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                       space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }

    @discardableResult public func writePNG(_ url: URL) -> Bool {
        guard let img = cgImage() else { return false }
        return CanvasBitmap.writePNG(img, url)
    }
    @discardableResult public static func writePNG(_ img: CGImage, _ url: URL) -> Bool {
        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil) else { return false }
        CGImageDestinationAddImage(dest, img, nil)
        return CGImageDestinationFinalize(dest)
    }
}
