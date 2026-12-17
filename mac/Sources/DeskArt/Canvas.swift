import Foundation

// The slice of the HTML canvas 2D API that iso.js uses, so the room engine can draw into either a
// recorder (a text log of every call, compared line by line with what the JavaScript does) or a real
// bitmap (CanvasBitmap.swift). A canvas and its 2D context are one object here: JS `ctx.canvas` is
// the context itself.

/// JS Number -> String, as `String(n)` / template literals print it.
public func jsNum(_ d: Double) -> String {
    if d.isNaN { return "NaN" }
    if d.isInfinite { return d < 0 ? "-Infinity" : "Infinity" }
    if d == 0 { return "0" }
    if d == d.rounded(), abs(d) < 1e15 { return String(Int64(d)) }
    // Shortest round-trip digits (Swift prints those too), laid out the way ECMAScript does.
    var s = "\(abs(d))"
    var exp = 0
    if let e = s.firstIndex(where: { $0 == "e" || $0 == "E" }) {
        exp = Int(s[s.index(after: e)...].replacingOccurrences(of: "+", with: "")) ?? 0
        s = String(s[..<e])
    }
    var intPart = s, frac = ""
    if let dot = s.firstIndex(of: ".") { intPart = String(s[..<dot]); frac = String(s[s.index(after: dot)...]) }
    var digits = intPart + frac
    var n = intPart.count + exp // value = 0.digits * 10^n
    while digits.hasPrefix("0") && digits.count > 1 { digits.removeFirst(); n -= 1 }
    while digits.hasSuffix("0") && digits.count > 1 { digits.removeLast() }
    let k = digits.count
    var out: String
    if k <= n && n <= 21 { out = digits + String(repeating: "0", count: n - k) }
    else if 0 < n && n <= 21 { out = String(digits.prefix(n)) + "." + String(digits.dropFirst(n)) }
    else if -6 < n && n <= 0 { out = "0." + String(repeating: "0", count: -n) + digits }
    else {
        let e = n - 1
        out = String(digits.prefix(1)) + (k > 1 ? "." + String(digits.dropFirst()) : "") + "e" + (e >= 0 ? "+" : "-") + String(abs(e))
    }
    return d < 0 ? "-" + out : out
}

public struct CanvasImageData {
    public let width: Int, height: Int
    public var data: [UInt8]
    public init(_ w: Int, _ h: Int) { width = w; height = h; data = [UInt8](repeating: 0, count: max(0, w * h * 4)) }
}

public final class CanvasGradient {
    public enum Kind { case linear(Double, Double, Double, Double), radial(Double, Double, Double, Double, Double, Double) }
    public let kind: Kind
    public private(set) var stops: [(Double, String)] = []
    let id: Int
    weak var log: CanvasRecorder?
    init(_ kind: Kind, id: Int, log: CanvasRecorder?) { self.kind = kind; self.id = id; self.log = log }
    public func addColorStop(_ offset: Double, _ color: String) {
        stops.append((offset, color))
        log?.line("grad#\(id) stop \(jsNum(offset)) \(color)")
    }
}

public enum CanvasPaint {
    case color(String)
    case gradient(CanvasGradient)
    var text: String {
        switch self {
        case .color(let c): return c
        case .gradient(let g): return "grad#\(g.id)"
        }
    }
}

public struct CanvasMatrix: Equatable {
    public var a = 1.0, b = 0.0, c = 0.0, d = 1.0, e = 0.0, f = 0.0
    public init() {}
    public init(_ a: Double, _ b: Double, _ c: Double, _ d: Double, _ e: Double, _ f: Double) { self.a = a; self.b = b; self.c = c; self.d = d; self.e = e; self.f = f }
    mutating func translate(_ x: Double, _ y: Double) { e += a * x + c * y; f += b * x + d * y }
    mutating func scale(_ x: Double, _ y: Double) { a *= x; b *= x; c *= y; d *= y }
}

public protocol Ctx2D: AnyObject {
    var width: Int { get }
    var height: Int { get }
    var fillStyle: CanvasPaint { get set }
    var strokeStyle: CanvasPaint { get set }
    var lineWidth: Double { get set }
    var globalAlpha: Double { get set }
    var globalCompositeOperation: String { get set }
    var filter: String { get set }
    var imageSmoothingEnabled: Bool { get set }
    var shadowColor: String { get set }
    var shadowBlur: Double { get set }
    var font: String { get set }
    var textBaseline: String { get set }
    func setLineDash(_ segments: [Double])
    /// measureText(text).width
    func measureText(_ text: String) -> Double
    func fillText(_ text: String, _ x: Double, _ y: Double)
    func save()
    func restore()
    func translate(_ x: Double, _ y: Double)
    func scale(_ x: Double, _ y: Double)
    func setTransform(_ a: Double, _ b: Double, _ c: Double, _ d: Double, _ e: Double, _ f: Double)
    func getTransform() -> CanvasMatrix
    func fillRect(_ x: Double, _ y: Double, _ w: Double, _ h: Double)
    func drawImage(_ src: Ctx2D, _ x: Double, _ y: Double)
    func drawImage(_ src: Ctx2D, _ x: Double, _ y: Double, _ w: Double, _ h: Double)
    func createLinearGradient(_ x0: Double, _ y0: Double, _ x1: Double, _ y1: Double) -> CanvasGradient
    func createRadialGradient(_ x0: Double, _ y0: Double, _ r0: Double, _ x1: Double, _ y1: Double, _ r1: Double) -> CanvasGradient
    func beginPath()
    func ellipse(_ x: Double, _ y: Double, _ rx: Double, _ ry: Double, _ rot: Double, _ a0: Double, _ a1: Double)
    func stroke()
    func fill()
    func moveTo(_ x: Double, _ y: Double)
    func lineTo(_ x: Double, _ y: Double)
    func closePath()
    func clearRect(_ x: Double, _ y: Double, _ w: Double, _ h: Double)
    func putImageData(_ img: CanvasImageData, _ dx: Int, _ dy: Int)
    func getImageData(_ x: Int, _ y: Int, _ w: Int, _ h: Int) -> CanvasImageData
}

public extension Ctx2D {
    func setTransform(_ m: CanvasMatrix) { setTransform(m.a, m.b, m.c, m.d, m.e, m.f) }
}

/// Makes new canvases (JS makeCanvas / OffscreenCanvas).
public protocol CanvasMaker: AnyObject {
    func make(_ w: Int, _ h: Int) -> Ctx2D
}

// ---- Recorder ---------------------------------------------------------------------------------
// Every call on every canvas, in order, one line each: "#<canvas id> <op> <args>". Image data is
// logged as a hash of its bytes (FNV-1a), so whole sprites compare in one line.

public final class CanvasRecorder: CanvasMaker {
    public private(set) var lines: [String] = []
    var nextCanvas = 0
    var nextGrad = 0
    public init() {}
    func line(_ s: String) { lines.append(s) }
    /// The lines so far, taken out of the log.
    public func drain() -> [String] { defer { lines = [] }; return lines }
    public func make(_ w: Int, _ h: Int) -> Ctx2D {
        let c = RecordingCanvas(w, h, id: nextCanvas, log: self)
        nextCanvas += 1
        line("new #\(c.id) \(w) \(h)")
        return c
    }
    public static func hash(_ bytes: [UInt8]) -> String {
        var h: UInt32 = 0x811c9dc5
        for b in bytes { h ^= UInt32(b); h = h &* 0x01000193 }
        return String(h, radix: 16)
    }
}

public final class RecordingCanvas: Ctx2D {
    public let width: Int, height: Int
    let id: Int
    unowned let log: CanvasRecorder
    var t = CanvasMatrix()
    var stack: [CanvasMatrix] = []
    var pixels: CanvasImageData
    init(_ w: Int, _ h: Int, id: Int, log: CanvasRecorder) { width = w; height = h; self.id = id; self.log = log; pixels = CanvasImageData(w, h) }
    /// The id this canvas has in the log.
    public var canvasId: Int { id }
    func L(_ s: String) { log.line("#\(id) \(s)") }
    func n(_ v: Double...) -> String { v.map(jsNum).joined(separator: " ") }

    public var fillStyle: CanvasPaint = .color("#000000") { didSet { L("set fillStyle \(fillStyle.text)") } }
    public var strokeStyle: CanvasPaint = .color("#000000") { didSet { L("set strokeStyle \(strokeStyle.text)") } }
    public var lineWidth: Double = 1 { didSet { L("set lineWidth \(jsNum(lineWidth))") } }
    public var globalAlpha: Double = 1 { didSet { L("set globalAlpha \(jsNum(globalAlpha))") } }
    public var globalCompositeOperation = "source-over" { didSet { L("set globalCompositeOperation \(globalCompositeOperation)") } }
    public var filter = "none" { didSet { L("set filter \(filter)") } }
    public var imageSmoothingEnabled = true { didSet { L("set imageSmoothingEnabled \(imageSmoothingEnabled)") } }
    public var shadowColor = "rgba(0, 0, 0, 0)" { didSet { L("set shadowColor \(shadowColor)") } }
    public var shadowBlur: Double = 0 { didSet { L("set shadowBlur \(jsNum(shadowBlur))") } }
    public var font = "10px sans-serif" { didSet { L("set font \(font)") } }
    public var textBaseline = "alphabetic" { didSet { L("set textBaseline \(textBaseline)") } }
    public func setLineDash(_ segments: [Double]) { L("setLineDash \(segments.map(jsNum).joined(separator: " "))") }
    /// Text has no real metrics here: 0.6 of the font's px size per UTF-16 unit (the JS recorder does the same).
    public func measureText(_ text: String) -> Double {
        L("measureText \(text)")
        return D(text.utf16.count) * RecordingCanvas.fontPx(font) * 0.6
    }
    public func fillText(_ text: String, _ x: Double, _ y: Double) { L("fillText \(text) \(n(x, y))") }
    static func fontPx(_ font: String) -> Double {
        guard let r = font.range(of: #"[0-9.]+(?=px)"#, options: .regularExpression) else { return 10 }
        return Double(font[r]) ?? 10
    }

    public func save() { stack.append(t); L("save") }
    public func restore() { if let s = stack.popLast() { t = s }; L("restore") }
    public func translate(_ x: Double, _ y: Double) { t.translate(x, y); L("translate \(n(x, y))") }
    public func scale(_ x: Double, _ y: Double) { t.scale(x, y); L("scale \(n(x, y))") }
    public func setTransform(_ a: Double, _ b: Double, _ c: Double, _ d: Double, _ e: Double, _ f: Double) {
        t = CanvasMatrix(a, b, c, d, e, f); L("setTransform \(n(a, b, c, d, e, f))")
    }
    public func getTransform() -> CanvasMatrix { t }
    public func fillRect(_ x: Double, _ y: Double, _ w: Double, _ h: Double) { L("fillRect \(n(x, y, w, h))") }
    public func drawImage(_ src: Ctx2D, _ x: Double, _ y: Double) { L("drawImage #\((src as! RecordingCanvas).id) \(n(x, y))") }
    public func drawImage(_ src: Ctx2D, _ x: Double, _ y: Double, _ w: Double, _ h: Double) {
        L("drawImage #\((src as! RecordingCanvas).id) \(n(x, y, w, h))")
    }
    public func createLinearGradient(_ x0: Double, _ y0: Double, _ x1: Double, _ y1: Double) -> CanvasGradient {
        let g = CanvasGradient(.linear(x0, y0, x1, y1), id: log.nextGrad, log: log)
        log.nextGrad += 1
        L("grad#\(g.id) linear \(n(x0, y0, x1, y1))")
        return g
    }
    public func createRadialGradient(_ x0: Double, _ y0: Double, _ r0: Double, _ x1: Double, _ y1: Double, _ r1: Double) -> CanvasGradient {
        let g = CanvasGradient(.radial(x0, y0, r0, x1, y1, r1), id: log.nextGrad, log: log)
        log.nextGrad += 1
        L("grad#\(g.id) radial \(n(x0, y0, r0, x1, y1, r1))")
        return g
    }
    public func beginPath() { L("beginPath") }
    public func ellipse(_ x: Double, _ y: Double, _ rx: Double, _ ry: Double, _ rot: Double, _ a0: Double, _ a1: Double) {
        L("ellipse \(n(x, y, rx, ry, rot, a0, a1))")
    }
    public func stroke() { L("stroke") }
    public func fill() { L("fill") }
    public func moveTo(_ x: Double, _ y: Double) { L("moveTo \(n(x, y))") }
    public func lineTo(_ x: Double, _ y: Double) { L("lineTo \(n(x, y))") }
    public func closePath() { L("closePath") }
    public func clearRect(_ x: Double, _ y: Double, _ w: Double, _ h: Double) { L("clearRect \(n(x, y, w, h))") }
    public func putImageData(_ img: CanvasImageData, _ dx: Int, _ dy: Int) {
        if dx == 0, dy == 0, img.width == width, img.height == height { pixels = img }
        L("put \(img.width) \(img.height) \(dx) \(dy) \(CanvasRecorder.hash(img.data))")
    }
    /// The recorder keeps only what was put, so sprite alpha can be read back (picking).
    public func getImageData(_ x: Int, _ y: Int, _ w: Int, _ h: Int) -> CanvasImageData {
        L("get \(x) \(y) \(w) \(h)")
        guard x == 0, y == 0, w == width, h == height else { return CanvasImageData(w, h) }
        return pixels
    }
}
