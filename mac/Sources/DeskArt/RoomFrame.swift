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
// whole picture, and only on frames where something in it changed (the scene, a light, weather falling);
// the scene stays here, drawn again where it changed, and so does the falling weather, handed over
// where it is. The orbs go on last, onto the finished bytes, where they are.
// The picture goes out as bytes the screen takes as they are (BGRA): onto a surface when the caller
// has them (RoomSurfaces, straight to the window), into an image otherwise.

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
    private var orbBoxes: [Box] = []
    private var X = CanvasBitmap(0, 0)     // GPU: the falling weather this frame
    private var fell: [Box] = []           // where it is in X

    /// Where the time goes, by stage (seconds; deskart-check bench turns it on by setting it to [:]).
    public static var spent: [String: Double]? = nil
    @inline(__always) static func timed<T>(_ k: String, _ f: () -> T) -> T {
        guard spent != nil else { return f() }
        let t = DispatchTime.now().uptimeNanoseconds
        defer { spent![k, default: 0] += Double(DispatchTime.now().uptimeNanoseconds - t) / 1e9 }
        return f()
    }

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

    func render(_ e: RoomEngine, _ now: Double, to pool: RoomSurfaces? = nil) -> RoomPicture? {
        let R = e.renderer, room = e.room
        return R.holding(room) { renderHeld(e, R, room, now, pool) }
    }

    /// The finished picture out: `fill` writes its bytes (BGRA, premultiplied; the second argument is the bytes to a row).
    private func emit(_ pool: RoomSurfaces?, _ w: Int, _ h: Int, _ fill: (UnsafeMutablePointer<UInt8>, Int) -> Void) -> RoomPicture? {
        FastFrame.timed("out") {
            if let pool, let s = pool.next(w, h) {
                pool.fill(s, fill)
                return RoomPicture(image: nil, surface: s)
            }
            let n = w * h * 4
            guard let data = CFDataCreateMutable(nil, n) else { return nil }
            CFDataSetLength(data, n)
            fill(CFDataGetMutableBytePtr(data)!, w * 4)
            return CanvasBitmap.imageBGRA(data, w, h).map { RoomPicture(image: $0, surface: nil) }
        }
    }

    /// Canvas blooms as the card takes them (those that draw nothing left out).
    private static func blobs(_ list: [IsoRenderer.Bloom]) -> [RoomGPU.Blob] {
        list.compactMap { b in
            guard b.x.isFinite, b.y.isFinite, b.r.isFinite, b.r > 0 else { return nil }
            let c = CanvasBitmap.color(b.c), a = Float(max(0, min(1, b.alpha)))
            return RoomGPU.Blob(geo: SIMD4(Float(b.x), Float(b.y), Float(b.r), b.pool ? 2 : 1), c: SIMD4(c.0 * a, c.1 * a, c.2 * a, c.3 * a))
        }
    }

    func renderHeld(_ e: RoomEngine, _ R: IsoRenderer, _ room: IsoRoom, _ now: Double, _ pool: RoomSurfaces?) -> RoomPicture? {
        let t0 = FastFrame.spent != nil ? DispatchTime.now().uptimeNanoseconds : 0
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
        var sorted = R.sortScene(items, ex.map(\.0) + e.bugItems(now), key: okey)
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
            // The same buffers when the picture is the same size (the hour, the weather or the room changed).
            if wantGPU, let g = gpu, g.W == w, g.H == h { g.reset() } else { gpu = wantGPU ? RoomGPU(w, h) : nil }
            if wantGPU && gpu == nil { FastFrame.gpuFailed = true }
            onGPU = gpu != nil
            if onGPU {
                // (O only for the editor's ghost, the sparks and a UFO: made when they come, renderGPU.)
                O = CanvasBitmap(0, 0); C = CanvasBitmap(0, 0); P = []; Q = []; F = []; S = []
                T = CanvasBitmap(w, h); orbBoxes = []
            } else {
                C = CanvasBitmap(w, h)
                P = [Float](repeating: 0, count: w * h * 4); Q = P; F = P; S = P
                T = CanvasBitmap(0, 0)
            }
            X = CanvasBitmap(0, 0); fell = []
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
        if FastFrame.spent != nil { FastFrame.spent!["setup", default: 0] += Double(DispatchTime.now().uptimeNanoseconds - t0) / 1e9 }

        // The scene, again where it changed.
        FastFrame.timed("scene") {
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
        }

        // The lights: the light map and the glows, again when any light changed.
        let sig = lights.map { "\(UInt(bitPattern: ObjectIdentifier($0.0.canvas).hashValue))@\($0.1.wx),\($0.1.wy),\($0.1.wz)" }.joined(separator: ";")
        var postAll = full
        let newLights = sig != lightSig
        if newLights {
            lightSig = sig
            postAll = true
            FastFrame.timed("lights") {
                if let g = gpu {
                    // The card sums them itself, from the list of blooms.
                    let ambient = light.ambient.map { (top: CanvasBitmap.color(IsoRenderer.mix($0, 1.12)), bottom: CanvasBitmap.color(IsoRenderer.mix($0, 0.86))) }
                    let vig = light.vignette.flatMap { $0 != 0 && !$0.isNaN ? CanvasBitmap.color("rgba(0,0,0,\(jsNum($0)))").3 : nil }
                    let ok = g.setLights(ambient: ambient, vignette: vig,
                                         light: ambient != nil ? FastFrame.blobs(R.lightBlooms(room, z, lights, light)) : [],
                                         glow: FastFrame.blobs(R.glowBlooms(room, z, lights, light)))
                    if !ok { FastFrame.gpuFailed = true }
                    lightMap = nil; glowMap = nil
                    return
                }
                if light.ambient != nil {
                    let g = CanvasBitmap(w, h)
                    R.paintLight(g, CanvasMatrix(), room, z, lights, light)
                    lightMap = g.px
                } else { lightMap = nil }
                let gl = CanvasBitmap(w, h)
                R.glowPasses(gl, room, z, lights, light)
                glowMap = gl.px.contains { $0 != 0 } ? gl.px : nil
            }
        }
        // Falling weather is everywhere (and the aurora, behind the house, all over the top).
        let falling = st.weather.map { SKY_BEHIND.contains($0) || (SKY_DRAWN.contains($0) && !R.skyTiles(room).isEmpty) } ?? false
        if FastFrame.gpuFailed, onGPU {
            // The card let us down: this frame and every one after on the CPU, from scratch.
            key = ""
            return renderHeld(e, R, room, now, pool)
        }
        if let g = gpu {
            return renderGPU(g, e, R, room, now, z, light, st, pool, dirty: full ? [(0, 0, w, h)] : dirty, newLights: newLights, falling: falling)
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
        e.drawUfos(O, z, now)
        e.drawTop(O, z, now)
        return emit(pool, w, h) { O.writeBGRA($0, $1) }
    }

    /// Zeroes the boxes of a canvas (what was drawn there last frame).
    private static func wipe(_ c: CanvasBitmap, _ boxes: [Box]) {
        let w = c.width
        c.px.withUnsafeMutableBufferPointer { p in
            for b in boxes where b.0 < b.2 && b.1 < b.3 {
                for y in b.1..<b.3 { (p.baseAddress! + (y * w + b.0) * 4).update(repeating: 0, count: (b.2 - b.0) * 4) }
            }
        }
    }

    /// The same picture with the light, grade and bloom on the graphics card.
    private func renderGPU(_ g: RoomGPU, _ e: RoomEngine, _ R: IsoRenderer, _ room: IsoRoom, _ now: Double, _ z: Double,
                           _ light: IsoLight, _ st: IsoMoment, _ pool: RoomSurfaces?, dirty: [Box], newLights: Bool, falling: Bool) -> RoomPicture? {
        let w = W, h = H
        g.upload(scene: B.px, dirty)
        // The weather: drawn here where it is this frame, and only those boxes (and last frame's, now empty) handed over.
        // The aurora is drawn here on its own (destination-over onto nothing is plain drawing) and goes under the lit scene on the card.
        if falling {
            FastFrame.timed("weather") {
                if X.width != w || X.height != h { X = CanvasBitmap(w, h); fell = [] }
                let was = fell
                FastFrame.wipe(X, was)
                X.touched = []
                X.setTransform(1, 0, 0, 1, 0, 0)
                R.drawWeather(X, room, z, st.now ?? now, st.weather)
                fell = (X.touched ?? []).map(clampBox)
                X.touched = nil
                g.upload(weather: X.px, was + fell)
            }
        }
        // The card works the picture out again only when something in it changed; otherwise the last one still stands.
        if !dirty.isEmpty || newLights || falling {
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
            let ambient = light.ambient != nil
            let (s1, c1): (Float, Float) = ambient ? (1.15, 1.06) : (1.12, 1.05)
            let sigma = Float(max(2, jsRound(D(w) / 160)))
            let strength = Float(ambient ? ((light.indoor ?? .nan) >= 1 ? 0.55 : 0.4) : 0.18)
            // Only where it changed, as on the CPU: lit again in the dirty boxes, the bloom again within its reach
            // of them. New lights or falling weather (everywhere) are the whole picture; so is more than half of it.
            let reach = CanvasBitmap.blurReach(sigma)
            var posts: [Box]? = nil, blooms: [Box]? = nil
            if !newLights && !falling {
                let b = FastFrame.merge(dirty.map { clampBox(FastFrame.grow($0, reach)) })
                let area = b.reduce(0) { $0 + ($1.2 - $1.0 + 2 * reach) * ($1.3 - $1.1 + 2 * reach) }
                if area < w * h / 2 { posts = dirty; blooms = b }
            }
            let ok = FastFrame.timed("card") {
                g.run(sun: sun, sky: rows(light.sky), warm: rows(light.warm.map { [$0] }), falling: falling,
                      behind: st.weather.map { SKY_BEHIND.contains($0) } ?? false,
                      s1: s1, c1: c1, radii: CanvasBitmap.boxes(sigma), strength: strength, post: posts, bloom: blooms)
            }
            guard ok else {
                // The card let us down: this frame and every one after on the CPU, from scratch.
                FastFrame.gpuFailed = true
                key = ""
                return renderHeld(e, R, room, now, pool)
            }
        }
        FastFrame.gpuFrames += 1

        // The editor's ghost (and the sparks, and a UFO) can be anywhere: draw over the whole picture here, like the CPU way.
        if e.editing || e.sparking || e.flying {
            if O.width != w || O.height != h { O = CanvasBitmap(w, h) }
            O.px.withUnsafeMutableBufferPointer { $0.baseAddress!.update(from: g.finished, count: w * h * 4) }
            O.setTransform(1, 0, 0, 1, 0, 0)
            e.drawOrbs(O, now, z)
            e.drawUfos(O, z, now)
            e.drawTop(O, z, now)
            return emit(pool, w, h) { O.writeBGRA($0, $1) }
        }
        // The orbs are added ("lighter"), so drawing them alone and adding them on is the same picture.
        FastFrame.timed("orbs") {
            FastFrame.wipe(T, orbBoxes)
            T.touched = []
            T.setTransform(1, 0, 0, 1, 0, 0)
            e.drawOrbs(T, now, z)
            orbBoxes = FastFrame.merge((T.touched ?? []).map(clampBox))
            T.touched = nil
        }
        let f = g.finished
        return emit(pool, w, h) { u, row in
            g.copyOut(u, row)
            T.px.withUnsafeBufferPointer { t in
                @inline(__always) func byte(_ v: Float) -> UInt8 { let v = min(1, v) * 255 + 0.5; return v <= 0 ? 0 : v >= 255 ? 255 : UInt8(v) }
                for b in orbBoxes {
                    for y in b.1..<b.3 {
                        var i = (y * w + b.0) * 4
                        var o = u + y * row + b.0 * 4
                        for _ in b.0..<b.2 {
                            if t[i + 3] != 0 || t[i] != 0 || t[i + 1] != 0 || t[i + 2] != 0 {
                                o[0] = byte(f[i + 2] + t[i + 2]); o[1] = byte(f[i + 1] + t[i + 1])
                                o[2] = byte(f[i] + t[i]); o[3] = byte(f[i + 3] + t[i + 3])
                            }
                            i += 4; o += 4
                        }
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
