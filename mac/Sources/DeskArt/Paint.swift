import CoreGraphics
import Foundation

// Turning groups into fills, the way sprites.js paint() does: every rect of a group first gets a
// one-fine-pixel edge in its shade, then the rects, then the details. `unit` is device pixels per
// logical pixel (2 = one fine pixel per device pixel). Fills come out in device pixels, so they can
// be compared with what Deskmates draws and drawn into any bitmap.

public struct Fill: Equatable {
    public var x, y, w, h: Int
    public var color: String
    public var blur: Double      // glow (canvas shadowBlur), 0 for none
}

/// A canvas transform as far as the sprites use it: a translation and an optional mirror.
public struct Place {
    public var e: Double = 0, f: Double = 0
    public var flip = false
    public init(e: Double = 0, f: Double = 0, flip: Bool = false) { self.e = e; self.f = f; self.flip = flip }

    func device(_ x: Int, _ y: Int, _ w: Int, _ h: Int) -> (Int, Int, Int, Int) {
        let X = flip ? Int(e) - x - w : Int(e) + x
        return (X, Int(f) + y, w, h)
    }
}

public enum Painter {
    public static func fills(_ groups: [PGroup], unit: Int, facing: Int, width: Int, at place: Place = Place()) -> [Fill] {
        var p = place
        if facing < 0 { p = Place(e: Double(width * unit) + place.e, f: place.f, flip: true) }
        let f = Double(unit) / Double(Sprites.RES)
        let o = max(1, Int(jsRound(f)))
        func px(_ v: Int) -> Int { Int(jsRound(Double(v) * f)) }
        var out: [Fill] = []
        func add(_ x: Int, _ y: Int, _ w: Int, _ h: Int, _ c: String, _ blur: Double) {
            let (X, Y, W, H) = p.device(x, y, w, h)
            out.append(Fill(x: X, y: Y, w: W, h: H, color: c, blur: blur))
        }
        func fill(_ r: PRect) {
            let lit = r.c.hasPrefix("*")
            let c = lit ? String(r.c.dropFirst()) : r.c
            add(px(r.x), px(r.y), px(r.x + r.w) - px(r.x), px(r.y + r.h) - px(r.y), c, lit ? Double(unit * 2) : 0)
        }
        for g in groups {
            for r in g.rects {
                add(px(r.x) - o, px(r.y) - o, px(r.x + r.w) - px(r.x) + 2 * o, px(r.y + r.h) - px(r.y) + 2 * o, Tone.shade(r.c), 0)
            }
            for r in g.rects { fill(r) }
            for r in g.details { fill(r) }
        }
        return out
    }

    /// Fills into a bitmap context whose origin is top-left (y down), like a canvas.
    public static func draw(_ fills: [Fill], in ctx: CGContext, height: Int) {
        for f in fills {
            guard f.w > 0, f.h > 0, let (r, g, b, a) = Tone.rgbaOf(f.color) else { continue }
            let color = CGColor(srgbRed: r / 255, green: g / 255, blue: b / 255, alpha: a)
            ctx.saveGState()
            if f.blur > 0 { ctx.setShadow(offset: .zero, blur: f.blur, color: color) }
            ctx.setFillColor(color)
            ctx.fill(CGRect(x: f.x, y: height - f.y - f.h, width: f.w, height: f.h))
            ctx.restoreGState()
        }
    }

    /// A transparent RGBA bitmap context, w x h device pixels.
    public static func context(_ w: Int, _ h: Int) -> CGContext? {
        CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    }

    public static func accessoryIcon(_ key: String) -> CGImage? {
        let parts = Sprites.accessoryParts(key)
        let bag = Sprites.bag(nil, .hue(210))
        let groups = parts.map { Sprites.part($0.key, 0, 0, bag) }
        // Where the extra's own pixels reach (without the edge round its shapes).
        let boxes = parts.compactMap { Art.part($0.key)?.box }.filter { $0.count == 4 }
        guard let left = boxes.map({ $0[0] }).min(), let top = boxes.map({ $0[1] }).min(),
              let right = boxes.map({ $0[2] }).max(), let bottom = boxes.map({ $0[3] }).max(),
              let ctx = context(64, 56) else { return nil }
        let scale = min(2, 60 / (right - left + 2), 52 / (bottom - top + 2))
        let origin = Place(e: Double(32 - (left + right) * scale / 2), f: Double(28 - (top + bottom) * scale / 2))
        draw(fills(groups, unit: scale * 2, facing: 1, width: 32, at: origin), in: ctx, height: 56)
        return ctx.makeImage()
    }

    /// A bug or a parcel (Sprites.fx), `unit` device pixels per logical pixel; facing -1 drawn turned round
    public static func fx(_ kind: String, frame: Int, unit: Int = 2, facing: Int = 1) -> CGImage? {
        guard let f = Sprites.fx(kind, frame) else { return nil }
        let w = f.w * unit, h = f.h * unit
        guard let ctx = context(w, h) else { return nil }
        ctx.interpolationQuality = .none
        draw(fills(f.groups, unit: unit, facing: facing, width: f.w), in: ctx, height: h)
        return ctx.makeImage()
    }

    /// One character as an image (props included unless `prop` is false), `unit` device pixels per logical pixel.
    public static func character(_ skin: String, pose: String, frame: Int, col: ActorColors, unit: Int = 2, facing: Int = 1,
                                 accessory: String? = nil, prop: Bool = true) -> CGImage? {
        let w = Sprites.W * unit, h = Sprites.H * unit
        guard let ctx = context(w, h) else { return nil }
        ctx.interpolationQuality = .none
        let groups = Sprites.buildCharacter(skin, pose, frame, col, accessory: accessory, prop: prop)
        draw(fills(groups, unit: unit, facing: facing, width: Sprites.W), in: ctx, height: h)
        return ctx.makeImage()
    }
}
