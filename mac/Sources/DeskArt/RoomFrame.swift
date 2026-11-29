import CoreGraphics
import Foundation

// The room's picture, kept between frames. Drawing the whole room every time is what iso.js does;
// here only what changed is drawn again:
//  - the scene (blocks, walls, furniture, characters) is kept as it was last frame, and a box is
//    drawn again only where something moved or changed its picture (a character walking, a screen
//    flickering, the water), with everything that overlaps the box redrawn in the same order;
//  - the light (light map, sun, washes, glows) and the grading and bloom are kept too, and worked
//    out again only inside those boxes (the bloom a blur's reach further). When a light itself
//    changes, or weather is falling, they are worked out over the whole picture;
//  - the room, zoom, hour or weather changing starts over from scratch.
// The result is the same picture IsoRenderer.drawRoom + room.js draw() make on a bitmap (checked by
// deskart-check room against the plain drawing), just not drawn from scratch.
// With useGPU the light, grade and bloom are done on the graphics card instead (RoomGPU), over the
// whole picture every frame; only the scene stays here, drawn again where it changed.

public final class FastFrame {
    typealias Box = (Int, Int, Int, Int) // x0, y0, x1, y1 in canvas pixels

    /// Light, grade and bloom on the graphics card (the app turns it on; the checker only with DESKART_GPU=1).
    public static var useGPU = false
    /// The card failed once (could not make the buffers, or a frame did not finish): the CPU from then on.
    public private(set) static var gpuFailed = false
    /// Frames the card has done (the checker makes sure it really was the card).
    public private(set) static var gpuFrames = 0
    private var gpu: RoomGPU?
    private var onGPU = false
    private var T = CanvasBitmap(0, 0)     // GPU: the orbs, drawn here and added onto the picture where they are
    private var orbBox: Box?
    private var X = CanvasBitmap(0, 0)     // GPU: the falling weather this frame

    var key = ""
    var W = 0, H = 0
    var B = CanvasBitmap(0, 0)      // the scene, unlit
    var C = CanvasBitmap(0, 0)      // lit, weather on top
    var P: [Float] = []             // graded
    var Q: [Float] = []             // what blooms (graded, then bright parts only), before the blur
    var F: [Float] = []             // finished
    var S: [Float] = []             // scratch for the blur
    var O = CanvasBitmap(0, 0)      // what goes out: finished, orbs and the editor's ghost on top
    var lightMap: [Float]? = nil
    var glowMap: [Float]? = nil
    var lightSig = ""
    var prev: [String: (Box, String)] = [:]

    static func meets(_ a: Box, _ b: Box) -> Bool { a.0 < b.2 && b.0 < a.2 && a.1 < b.3 && b.1 < a.3 }
    func clampBox(_ b: Box) -> Box { (max(0, b.0), max(0, b.1), min(W, b.2), min(H, b.3)) }
    static func grow(_ b: Box, _ n: Int) -> Box { (b.0 - n, b.1 - n, b.2 + n, b.3 + n) }

    /// Overlapping (or nearly touching) boxes joined into one.
    static func merge(_ boxes0: [Box]) -> [Box] {
        var boxes = boxes0.filter { $0.0 < $0.2 && $0.1 < $0.3 }
        var changed = true
        while changed {
            changed = false
            outer: for i in 0..<boxes.count {
                for j in (i + 1)..<max(i + 1, boxes.count) where meets(grow(boxes[i], 4), boxes[j]) {
                    let a = boxes[i], b = boxes[j]
                    boxes[i] = (min(a.0, b.0), min(a.1, b.1), max(a.2, b.2), max(a.3, b.3))
                    boxes.remove(at: j)
                    changed = true
                    break outer
                }
            }
        }
        return boxes
    }

    func render(_ e: RoomEngine, _ now: Double) -> CGImage? {
        let R = e.renderer, room = e.room
        return R.holding(room) { renderHeld(e, R, room, now) }
    }

    func renderHeld(_ e: RoomEngine, _ R: IsoRenderer, _ room: IsoRoom, _ now: Double) -> CGImage? {
        let z = D(e.zoom)
        let w = e.width, h = e.height
        if w <= 0 || h <= 0 { return nil }
        let objState = e.moment(now)
        let st = objState(-1)
        let light = IsoRenderer.lightFor(st.hour.isNaN ? 12 : st.hour, st.weather)
        var items = R.sceneItems(room, objState)
        for i in items.indices { items[i].key = "i\(i)" }
        let ex = e.extras(now)
        var looks: [String: RoomEngine.Look] = [:]
        for (it, _, L) in ex { looks[it.key] = L }
        let okey = "\(Iso.layoutOf(room).id)|\(JSONV.arr(room.objects.map(\.json)).stringify())"
        var sorted = R.sortScene(items, ex.map(\.0), key: okey)
        // A character held by the pointer (or falling from it) is drawn over everything (room.js draws them last).
        let held = e.onTop
        if !held.isEmpty { sorted = sorted.filter { !held.contains($0.key) } + sorted.filter { held.contains($0.key) } }

        // Where each thing is drawn and what it looks like this frame.
        var boxes: [Box] = []
        var sprites: [IsoSprite?] = []
        var now_: [String: (Box, String)] = [:]
        var lights: [(IsoSprite, IsoItem)] = []
        for it in sorted {
            if it.draw != nil, let L = looks[it.key] {
                let b = e.lookBox(L)
                boxes.append(b); sprites.append(nil)
                now_[it.key] = (b, L.key)
                continue
            }
            let sp = it.sprite!()
            let p = R.project(room, it.wx, it.wy, it.wz)
            let x = jsRound((p.x - sp.ax) * z), y = jsRound((p.y - sp.ay) * z)
            let b: Box = (Int(jsFloor(x)) - 1, Int(jsFloor(y)) - 1, Int(jsCeil(x + D(sp.canvas.width) * z)) + 1, Int(jsCeil(y + D(sp.canvas.height) * z)) + 1)
            boxes.append(b); sprites.append(sp)
            let id = "\(UInt(bitPattern: ObjectIdentifier(sp.canvas).hashValue))"
            now_[it.key] = (b, id)
            if !sp.glows.isEmpty { lights.append((sp, it)) }
        }

        // Start over when the room, zoom, hour or weather changed (or the sprites were all made anew).
        let skey = "\(okey)|\(z)|\(w)x\(h)|\(jsNum(st.hour))|\(st.weather ?? "")|\(R.spriteGeneration)"
        let wantGPU = FastFrame.useGPU && RoomGPU.available && !FastFrame.gpuFailed
        let full = skey != key || W != w || H != h || wantGPU != onGPU
        if full {
            key = skey; W = w; H = h
            B = CanvasBitmap(w, h); O = CanvasBitmap(w, h)
            gpu = wantGPU ? RoomGPU(w, h) : nil
            if wantGPU && gpu == nil { FastFrame.gpuFailed = true }
            onGPU = gpu != nil
            if onGPU {
                C = CanvasBitmap(0, 0); P = []; Q = []; F = []; S = []
                T = CanvasBitmap(w, h); orbBox = nil
            } else {
                C = CanvasBitmap(w, h)
                P = [Float](repeating: 0, count: w * h * 4); Q = P; F = P; S = P
                T = CanvasBitmap(0, 0)
            }
            X = CanvasBitmap(0, 0)
            prev = [:]
            lightSig = "-"   // (no lights at all is "")
        }
        var dirty: [Box] = []
        if full { dirty = [(0, 0, w, h)] } else {
            for (k, cur) in now_ {
                if let old = prev[k] {
                    if old.1 != cur.1 || old.0 != cur.0 { dirty.append(old.0); dirty.append(cur.0) }
                } else { dirty.append(cur.0) }
            }
            for (k, old) in prev where now_[k] == nil { dirty.append(old.0) }
        }
        prev = now_
        dirty = FastFrame.merge(dirty.map(clampBox))

        // The scene, again where it changed.
        for r in dirty {
            B.clip = (r.0, r.1, r.2, r.3)
            B.setTransform(1, 0, 0, 1, 0, 0)
            B.clearRect(D(r.0), D(r.1), D(r.2 - r.0), D(r.3 - r.1))
            for (k, it) in sorted.enumerated() where FastFrame.meets(boxes[k], r) {
                if let d = it.draw { d(B); continue }
                R.blit(B, room, sprites[k]!, it.wx, it.wy, it.wz, z)
            }
            B.clip = nil
        }

        // The lights: the light map and the glows, again when any light changed.
        let sig = lights.map { "\(UInt(bitPattern: ObjectIdentifier($0.0.canvas).hashValue))@\($0.1.wx),\($0.1.wy),\($0.1.wz)" }.joined(separator: ";")
        var postAll = full
        let newLights = sig != lightSig
        if sig != lightSig {
            lightSig = sig
            postAll = true
            if light.ambient != nil {
                let g = CanvasBitmap(w, h)
                R.paintLight(g, CanvasMatrix(), room, z, lights, light)
                lightMap = g.px
            } else { lightMap = nil }
            let gl = CanvasBitmap(w, h)
            R.glowPasses(gl, room, z, lights, light)
            glowMap = gl.px.contains { $0 != 0 } ? gl.px : nil
        }
        // Falling weather is everywhere.
        let falling = st.weather.flatMap { FALL[$0] } != nil && !R.skyTiles(room).isEmpty
        if let g = gpu {
            return renderGPU(g, e, R, room, now, z, light, st, dirty: full ? [(0, 0, w, h)] : dirty, newLights: newLights, falling: falling)
        }
        if falling { postAll = true }
        let post = postAll ? [(0, 0, w, h)] : dirty

        for r in post { lit(r, light) }
        if falling {
            C.setTransform(1, 0, 0, 1, 0, 0)
            R.drawWeather(C, room, z, st.now ?? now, st.weather)
        }
        let ambient = light.ambient != nil
        for r in post { grade(r, ambient) }
        let reach = CanvasBitmap.blurReach(Float(max(2, jsRound(D(w) / 160))))
        let strength = Float(ambient ? ((light.indoor ?? .nan) >= 1 ? 0.55 : 0.4) : 0.18)
        for r in FastFrame.merge(post.map { clampBox(FastFrame.grow($0, reach)) }) { bloom(r, Float(max(2, jsRound(D(w) / 160))), reach, strength) }

        // Out: the finished picture, with the orbs and the editor's ghost over it.
        O.px.withUnsafeMutableBufferPointer { o in F.withUnsafeBufferPointer { f in o.baseAddress!.update(from: f.baseAddress!, count: f.count) } }
        O.setTransform(1, 0, 0, 1, 0, 0)
        e.drawOrbs(O, now, z)
        e.drawTop(O, z, now)
        return O.cgImage()
    }

    /// The same picture with the light, grade and bloom on the graphics card.
    private func renderGPU(_ g: RoomGPU, _ e: RoomEngine, _ R: IsoRenderer, _ room: IsoRoom, _ now: Double, _ z: Double,
                           _ light: IsoLight, _ st: IsoMoment, dirty: [Box], newLights: Bool, falling: Bool) -> CGImage? {
        let w = W, h = H
        g.upload(scene: B.px, dirty)
        if newLights {
            g.setLight(lightMap)
            g.setGlow(glowMap)
            lightMap = nil; glowMap = nil          // kept on the card now
        }
        // The washes: one colour a row (the gradients run top to bottom).
        func rows(_ cols: [String]?) -> [CanvasBitmap.RGBA]? {
            guard let cols, !cols.isEmpty else { return nil }
            let gr = CanvasGradient(.linear(0, 0, 0, D(h)), id: 0, log: nil)
            gr.addColorStop(0, cols[0])
            gr.addColorStop(1, cols.count > 1 ? cols[1] : cols[0])
            let p = CanvasBitmap.Paint(.gradient(gr))
            return (0..<h).map { p.sample(0.5, D($0) + 0.5) }
        }
        let sun: CanvasBitmap.RGBA? = light.sun.flatMap { $0.isEmpty ? nil : CanvasBitmap.color($0) }
        var fell: [Float]? = nil
        if falling {
            if X.width != w || X.height != h { X = CanvasBitmap(w, h) } else { X.px.withUnsafeMutableBufferPointer { $0.update(repeating: 0) } }
            X.setTransform(1, 0, 0, 1, 0, 0)
            R.drawWeather(X, room, z, st.now ?? now, st.weather)
            fell = X.px
        } else if X.width != 0 { X = CanvasBitmap(0, 0) }
        let ambient = light.ambient != nil
        let (s1, c1): (Float, Float) = ambient ? (1.15, 1.06) : (1.12, 1.05)
        let sigma = Float(max(2, jsRound(D(w) / 160)))
        let strength = Float(ambient ? ((light.indoor ?? .nan) >= 1 ? 0.55 : 0.4) : 0.18)
        guard g.run(sun: sun, sky: rows(light.sky), warm: rows(light.warm.map { [$0] }), weather: fell,
                    s1: s1, c1: c1, radii: CanvasBitmap.boxes(sigma), strength: strength) else {
            // The card let us down: this frame and every one after on the CPU, from scratch.
            FastFrame.gpuFailed = true
            key = ""
            return renderHeld(e, R, room, now)
        }
        FastFrame.gpuFrames += 1

        // The editor's ghost can be anywhere: draw over the whole picture here, like the CPU way.
        if e.editing {
            O.px.withUnsafeMutableBufferPointer { $0.baseAddress!.update(from: g.finished, count: w * h * 4) }
            O.setTransform(1, 0, 0, 1, 0, 0)
            e.drawOrbs(O, now, z)
            e.drawTop(O, z, now)
            return O.cgImage()
        }
        // The orbs are added ("lighter"), so drawing them alone and adding them on is the same picture.
        if let b = orbBox {
            T.px.withUnsafeMutableBufferPointer { t in
                for y in b.1..<b.3 { (t.baseAddress! + (y * w + b.0) * 4).update(repeating: 0, count: (b.2 - b.0) * 4) }
            }
        }
        T.setTransform(1, 0, 0, 1, 0, 0)
        orbBox = e.drawOrbs(T, now, z).map(clampBox).flatMap { $0.0 < $0.2 && $0.1 < $0.3 ? $0 : nil }
        let f = g.finished
        return g.image { u in
            guard let b = self.orbBox else { return }
            self.T.px.withUnsafeBufferPointer { t in
                for y in b.1..<b.3 {
                    for x in b.0..<b.2 {
                        let i = (y * w + x) * 4
                        if t[i + 3] == 0 && t[i] == 0 && t[i + 1] == 0 && t[i + 2] == 0 { continue }
                        func byte(_ v: Float) -> UInt8 { let v = min(1, v) * 255 + 0.5; return v <= 0 ? 0 : v >= 255 ? 255 : UInt8(v) }
                        u[i] = byte(f[i + 2] + t[i + 2]); u[i + 1] = byte(f[i + 1] + t[i + 1])
                        u[i + 2] = byte(f[i] + t[i]); u[i + 3] = byte(f[i + 3] + t[i + 3])
                    }
                }
            }
        }
    }

    /// Light map, sun, washes and glows over the scene, in box r (IsoRenderer.drawRoom's order).
    func lit(_ r: Box, _ light: IsoLight) {
        let sun: CanvasBitmap.RGBA? = light.sun.flatMap { $0.isEmpty ? nil : CanvasBitmap.color($0) }
        func washPaint(_ cols: [String]?) -> CanvasBitmap.Paint? {
            guard let cols = cols, !cols.isEmpty else { return nil }
            let g = CanvasGradient(.linear(0, 0, 0, D(H)), id: 0, log: nil)
            g.addColorStop(0, cols[0])
            g.addColorStop(1, cols.count > 1 ? cols[1] : cols[0])
            return CanvasBitmap.Paint(.gradient(g))
        }
        let sky = washPaint(light.sky), warm = washPaint(light.warm.map { [$0] })
        let W = self.W
        B.px.withUnsafeBufferPointer { bb in
            C.px.withUnsafeMutableBufferPointer { cc in
                let Lm = lightMap, Gm = glowMap
                for y in r.1..<r.3 {
                    let skyC = sky?.sample(0.5, D(y) + 0.5), warmC = warm?.sample(0.5, D(y) + 0.5)
                    for x in r.0..<r.2 {
                        let i = (y * W + x) * 4
                        let p = cc.baseAddress! + i
                        p[0] = bb[i]; p[1] = bb[i + 1]; p[2] = bb[i + 2]; p[3] = bb[i + 3]
                        if let L = Lm {
                            let a = p[3]
                            CanvasBitmap.blend(p, (L[i] * a, L[i + 1] * a, L[i + 2] * a, L[i + 3] * a), .multiply)
                        }
                        if let s = sun { let a = p[3]; CanvasBitmap.blend(p, (s.0 * a, s.1 * a, s.2 * a, s.3 * a), .screen) }
                        if let c = skyC { CanvasBitmap.blend(p, c, .srcAtop) }
                        if let c = warmC { CanvasBitmap.blend(p, c, .srcAtop) }
                        if let G = Gm { CanvasBitmap.blend(p, (G[i], G[i + 1], G[i + 2], G[i + 3]), .lighter) }
                    }
                }
            }
        }
    }

    /// The grade (saturate, contrast) and what of it blooms (brightness, contrast), in box r.
    func grade(_ r: Box, _ ambient: Bool) {
        let (s1, c1): (Float, Float) = ambient ? (1.15, 1.06) : (1.12, 1.05)
        let W = self.W
        C.px.withUnsafeBufferPointer { cc in
            P.withUnsafeMutableBufferPointer { pp in
                Q.withUnsafeMutableBufferPointer { qq in
                    for y in r.1..<r.3 {
                        for x in r.0..<r.2 {
                            let i = (y * W + x) * 4
                            let p = pp.baseAddress! + i, q = qq.baseAddress! + i
                            p[0] = cc[i]; p[1] = cc[i + 1]; p[2] = cc[i + 2]; p[3] = cc[i + 3]
                            CanvasBitmap.saturate(s1, p)
                            CanvasBitmap.contrast(c1, p)
                            q[0] = p[0]; q[1] = p[1]; q[2] = p[2]; q[3] = p[3]
                            CanvasBitmap.brightness(0.7, q)
                            CanvasBitmap.contrast(2.6, q)
                        }
                    }
                }
            }
        }
    }

    /// The bloom: the bright parts blurred, cut to what is drawn, added on top, in box r.
    func bloom(_ r: Box, _ sigma: Float, _ reach: Int, _ strength: Float) {
        let W = self.W
        // The blur reads a reach around r: copy that much of Q to the scratch.
        let src = clampBox(FastFrame.grow(r, reach))
        Q.withUnsafeBufferPointer { qq in
            S.withUnsafeMutableBufferPointer { ss in
                for y in src.1..<src.3 {
                    let i = (y * W + src.0) * 4
                    (ss.baseAddress! + i).update(from: qq.baseAddress! + i, count: (src.2 - src.0) * 4)
                }
            }
        }
        CanvasBitmap.blur(&S, W, H, sigma, r)
        S.withUnsafeBufferPointer { ss in
            P.withUnsafeBufferPointer { pp in
                F.withUnsafeMutableBufferPointer { ff in
                    for y in r.1..<r.3 {
                        for x in r.0..<r.2 {
                            let i = (y * W + x) * 4
                            let a = pp[i + 3] * strength
                            ff[i] = min(1, pp[i] + ss[i] * a); ff[i + 1] = min(1, pp[i + 1] + ss[i + 1] * a)
                            ff[i + 2] = min(1, pp[i + 2] + ss[i + 2] * a); ff[i + 3] = min(1, pp[i + 3] + ss[i + 3] * a)
                        }
                    }
                }
            }
        }
    }
}
