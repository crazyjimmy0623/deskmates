import CoreGraphics
import Foundation

// Pictures of things to build with, 1 fine pixel = 1 px (room.js __islandIcon and editor.js
// __islandThumb): a piece of furniture, a block, a floor or wall swatch, a plot, a whole blueprint.

extension RoomEngine {
    /// The icon for `id` (obj:desk, block:grass, floor:wood, wall:brick, sky:aurora, land:10, bp:shop), nil if unknown.
    public func icon(_ id: String, now: Double = Date().timeIntervalSince1970 * 1000) -> CGImage? {
        (iconCanvas(id, now: now) as? CanvasBitmap)?.cgImage()
    }

    /// The same, drawn on the renderer's kind of canvas.
    public func iconCanvas(_ id: String, now: Double = Date().timeIntervalSince1970 * 1000) -> Ctx2D? {
        guard let colon = id.firstIndex(of: ":") else { return nil }
        let type = String(id[..<colon]), key = String(id[id.index(after: colon)...])
        let R = renderer
        func copy(_ sp: IsoSprite) -> Ctx2D {
            let c = R.maker.make(sp.canvas.width, sp.canvas.height)
            c.imageSmoothingEnabled = false
            c.drawImage(sp.canvas, 0, 0)
            return c
        }
        switch type {
        case "land":
            guard let n = Int(key), LAND_SIZES.contains(n) else { return nil }
            return landThumb(n)
        case "bp":
            guard BLUEPRINTS[key] != nil else { return nil }
            let r = Iso.generateRoom(key)
            let S = Iso.size(r)
            let c = R.maker.make(Int(S.w), Int(S.h))
            c.imageSmoothingEnabled = false
            R.drawRoom(c, r, 1, { _ in IsoMoment(frame: 1, active: true, hour: 14, meeting: false, now: now) }, [])
            return c
        case "obj":
            guard OBJECTS[key] != nil else { return nil }
            return copy(R.objectSprite(key, false, IsoMoment(frame: 0, active: true, hour: 12, meeting: true, now: now)))
        case "block" where key == "stairs" || key == "spiral", "wall" where key == "rail":
            // Little pictures (src/art/ui): a flight of wooden steps, steps winding round a post, a railing.
            guard let pic = Art.ui(key) else { return nil }
            let c = R.maker.make(pic.w, pic.h)
            c.imageSmoothingEnabled = false
            var img = CanvasImageData(pic.w, pic.h)
            img.data = pic.data
            c.putImageData(img, 0, 0)
            return c
        case "block":
            guard BLOCKS[key] != nil else { return nil }
            return copy(R.blockSprite(key))
        case "sky":
            guard ["aurora", "fireflies", "fireworks", "fullmoon", "bats", "meteors", "lanterns", "milkyway", "ufo"].contains(key) else { return nil }
            let ic = R.skyIcon(key)
            let c = R.maker.make(ic.width, ic.height)
            c.imageSmoothingEnabled = false
            c.drawImage(ic, 0, 0)
            return c
        case "floor", "wall":
            let c = R.maker.make(32, 32)
            c.imageSmoothingEnabled = false
            if type == "floor" {
                c.fillStyle = .color(FLOORS[key]?.base ?? "#888")
                c.beginPath(); c.moveTo(16, 6); c.lineTo(31, 14); c.lineTo(16, 22); c.lineTo(1, 14); c.fill()
            } else {
                c.fillStyle = .color(WALLS[key]?.base ?? "#888")
                c.fillRect(4, 3, 24, 24)
                c.fillStyle = .color(WALLS[key]?.trim ?? "#444")
                c.fillRect(4, 23, 24, 4)
            }
            return c
        default:
            return nil
        }
    }

    // A plot of n x n as a small lawn diamond, bigger for bigger plots.
    func landThumb(_ n: Int) -> Ctx2D {
        let W = 60.0, H = 40.0
        let x = renderer.maker.make(Int(W * dpr), Int(H * dpr))
        x.scale(dpr, dpr)
        let s = 2.1 * D(n)
        let cx = W / 2
        let cy = H / 2 - 2
        let top = [(cx, cy - s / 2), (cx + s, cy), (cx, cy + s / 2), (cx - s, cy)]
        x.fillStyle = .color("#5e3922")
        x.beginPath()
        x.moveTo(cx - s, cy); x.lineTo(cx, cy + s / 2); x.lineTo(cx + s, cy); x.lineTo(cx + s, cy + 4); x.lineTo(cx, cy + s / 2 + 4); x.lineTo(cx - s, cy + 4)
        x.fill()
        x.fillStyle = .color("#5f9a4a")
        x.beginPath()
        for (i, p) in top.enumerated() { if i > 0 { x.lineTo(p.0, p.1) } else { x.moveTo(p.0, p.1) } }
        x.fill()
        x.strokeStyle = .color("rgba(255,255,255,0.18)")
        x.lineWidth = 0.6
        for i in 1..<max(1, n) {
            let t = D(i) / D(n)
            x.beginPath(); x.moveTo(cx - s + s * t, cy - (s / 2) * t); x.lineTo(cx + s * t, cy + s / 2 - (s / 2) * t); x.stroke()
            x.beginPath(); x.moveTo(cx + s - s * t, cy - (s / 2) * t); x.lineTo(cx - s * t, cy + s / 2 - (s / 2) * t); x.stroke()
        }
        return x
    }
}
