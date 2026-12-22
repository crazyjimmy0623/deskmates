import CoreGraphics
import Foundation
import Metal

// The room picture's light, grade and bloom on the graphics card: FastFrame's lit, grade and bloom
// (the same sums, over the whole picture), then the finished picture as 8-bit BGRA, the order the
// screen wants. The light map and the glows are summed here too (IsoRenderer.paintLight and glowPasses:
// a list of round gradients), whenever a light changes. The scene itself (blocks, furniture, characters)
// and the falling weather are still drawn on the CPU, and handed over a box at a time where they
// changed. Buffers are shared memory (no copies). When only a few boxes changed (people walking), only
// those boxes are lit again and only the bloom around them is blurred and summed again (FastFrame's own
// way on the CPU); the light map, the glows and the weather have buffers only while there are any.
// deskart-check room checks it against drawing from scratch (DESKART_GPU=1).

public final class RoomGPU {
    typealias Box = FastFrame.Box

    private struct Kit {
        let device: MTLDevice
        let queue: MTLCommandQueue
        let lights: MTLComputePipelineState
        let post: MTLComputePipelineState
        let box: MTLComputePipelineState
        let finish: MTLComputePipelineState
    }

    private static let kit: Kit? = {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else { return nil }
        let o = MTLCompileOptions()
        if #available(macOS 15.0, *) { o.mathMode = .safe } else { o.fastMathEnabled = false }   // the CPU's sums, not reordered
        guard let lib = try? device.makeLibrary(source: source, options: o) else { return nil }
        func pipe(_ n: String) -> MTLComputePipelineState? {
            lib.makeFunction(name: n).flatMap { try? device.makeComputePipelineState(function: $0) }
        }
        guard let lights = pipe("lights"), let post = pipe("post"), let box = pipe("box"), let finish = pipe("finish") else { return nil }
        return Kit(device: device, queue: queue, lights: lights, post: post, box: box, finish: finish)
    }()

    public static var available: Bool { kit != nil }

    let W: Int, H: Int
    private let kit: Kit
    private let scene, rows, P, Q, S0, S1, F, U, none: MTLBuffer
    private var light, glow, weather: MTLBuffer?   // a whole picture each: only made while needed
    private(set) var hasLight = false, hasGlow = false
    private var blobs: MTLBuffer?          // the blooms the light map and the glows are summed from
    private var blobRoom = 0
    private var relight: Lights?           // lights that changed, summed at the start of the next run

    init?(_ w: Int, _ h: Int) {
        guard let kit = RoomGPU.kit, w > 0, h > 0 else { return nil }
        let px = w * h * 16, d = kit.device
        func make(_ n: Int) -> MTLBuffer? { d.makeBuffer(length: max(16, n), options: .storageModeShared) }
        guard let scene = make(px), let rows = make(h * 2 * 16), let none = make(16),
              let P = make(px), let Q = make(px), let S0 = make(px), let S1 = make(px), let F = make(px), let U = make(w * h * 4)
        else { return nil }
        self.kit = kit
        W = w; H = h
        self.scene = scene; self.rows = rows; self.none = none
        self.P = P; self.Q = Q; self.S0 = S0; self.S1 = S1; self.F = F; self.U = U
    }

    /// A whole picture of floats, cleared.
    private func picture() -> MTLBuffer? {
        guard let b = kit.device.makeBuffer(length: W * H * 16, options: .storageModeShared) else { return nil }
        b.contents().initializeMemory(as: UInt8.self, repeating: 0, count: b.length)
        return b
    }

    /// The scene where it changed (premultiplied floats, W x H x 4, like CanvasBitmap.px).
    func upload(scene px: [Float], _ boxes: [Box]) {
        let dst = scene.contents().assumingMemoryBound(to: Float.self)
        px.withUnsafeBufferPointer { s in
            for b in boxes where b.0 < b.2 && b.1 < b.3 {
                for y in b.1..<b.3 {
                    let i = (y * W + b.0) * 4
                    (dst + i).update(from: s.baseAddress! + i, count: (b.2 - b.0) * 4)
                }
            }
        }
    }

    /// The falling weather where it changed (the boxes it was in last frame and the ones it is in now).
    func upload(weather px: [Float], _ boxes: [Box]) {
        if weather == nil { weather = picture() }
        guard let weather else { return }
        let dst = weather.contents().assumingMemoryBound(to: Float.self)
        px.withUnsafeBufferPointer { s in
            for b in boxes where b.0 < b.2 && b.1 < b.3 {
                for y in b.1..<b.3 {
                    let i = (y * W + b.0) * 4
                    (dst + i).update(from: s.baseAddress! + i, count: (b.2 - b.0) * 4)
                }
            }
        }
    }

    /// As new: nothing fell, no lights (the same buffers for the next room, hour or weather).
    func reset() {
        weather = nil; light = nil; glow = nil
        hasLight = false; hasGlow = false
        relight = nil
    }

    /// One bloom: a round gradient from `c` (premultiplied) at (x, y) to nothing at r; ky stretches y (2 for a pool, half as tall).
    struct Blob { var geo: SIMD4<Float>; var c: SIMD4<Float> }
    struct Lights {
        var w: UInt32, h: UInt32, nLight: UInt32, nGlow: UInt32
        var top: SIMD4<Float>, bottom: SIMD4<Float>       // the ambient light at the top row and the bottom row
        var vig: SIMD4<Float>                             // the vignette: centre x, y, where it starts, where it ends
        var vigA: Float                                   // and how dark it gets
        var flags: UInt32                                 // 1: there is a light map, 2: with a vignette
        var pad: (UInt32, UInt32) = (0, 0)
    }

    /// The lights changed: the light map (IsoRenderer.paintLight: ambient top to bottom, the blooms added, the
    /// vignette over them; nil by day) and the glows (glowPasses), summed on the card at the start of the next run.
    func setLights(ambient: (top: CanvasBitmap.RGBA, bottom: CanvasBitmap.RGBA)?, vignette: Float?, light: [Blob], glow: [Blob]) -> Bool {
        let all = light + glow
        if blobs == nil || blobRoom < all.count {
            blobRoom = max(64, all.count * 2)
            blobs = kit.device.makeBuffer(length: blobRoom * MemoryLayout<Blob>.stride, options: .storageModeShared)
        }
        guard let blobs else { return false }
        // The light map only at night (ambient), the glows only once something glows: no buffer before. Kept
        // once made, till reset() (a screen's glow comes and goes with its frames: not a new buffer each time).
        if ambient != nil && self.light == nil { self.light = picture() }
        if !glow.isEmpty && self.glow == nil { self.glow = picture() }
        if (ambient != nil && self.light == nil) || (!glow.isEmpty && self.glow == nil) { return false }
        all.withUnsafeBufferPointer { if let p = $0.baseAddress { blobs.contents().assumingMemoryBound(to: Blob.self).update(from: p, count: all.count) } }
        func v(_ c: CanvasBitmap.RGBA) -> SIMD4<Float> { SIMD4(c.0, c.1, c.2, c.3) }
        let Wf = Float(W), Hf = Float(H)
        relight = Lights(w: UInt32(W), h: UInt32(H), nLight: UInt32(light.count), nGlow: UInt32(glow.count),
                         top: ambient.map { v($0.top) } ?? .zero, bottom: ambient.map { v($0.bottom) } ?? .zero,
                         vig: SIMD4(Wf / 2, Hf * 0.55, min(Wf, Hf) * 0.22, max(Wf, Hf) * 0.72), vigA: vignette ?? 0,
                         flags: (ambient != nil ? 1 : 0) | (ambient != nil && vignette != nil ? 2 : 0))
        hasLight = ambient != nil
        hasGlow = !glow.isEmpty
        return true
    }

    struct Post {
        var w: UInt32, h: UInt32, flags: UInt32
        var s1: Float, c1: Float, strength: Float
        var ox: UInt32 = 0, oy: UInt32 = 0              // the corner of the box being worked
        var sun: SIMD4<Float>
    }
    struct Blur { var w: UInt32, h: UInt32, r: Int32, vertical: UInt32, ox: UInt32 = 0, oy: UInt32 = 0 }

    /// Light, grade, bloom: F (floats) and U (BGRA bytes) hold the finished picture after this.
    /// sky / warm: one colour a row (premultiplied); falling: weather is drawn over the lit scene (upload(weather:)),
    /// or under it when it is behind the house (the aurora).
    /// post / bloom: only these boxes (FastFrame's dirty boxes, and those grown by the blur's reach); nil: all of it.
    /// False when the card could not do it (nothing new in F and U).
    func run(sun: CanvasBitmap.RGBA?, sky: [CanvasBitmap.RGBA]?, warm: [CanvasBitmap.RGBA]?, falling: Bool, behind: Bool = false,
             s1: Float, c1: Float, radii: [Int], strength: Float, post posts: [Box]? = nil, bloom blooms: [Box]? = nil) -> Bool {
        var flags: UInt32 = 0
        if hasLight { flags |= 1 }
        if sun != nil { flags |= 2 }
        let r = rows.contents().assumingMemoryBound(to: Float.self)
        func put(_ cols: [CanvasBitmap.RGBA]?, _ at: Int, _ bit: UInt32) {
            guard let cols, cols.count == H else { return }
            for (y, c) in cols.enumerated() { let i = (at + y) * 4; r[i] = c.0; r[i + 1] = c.1; r[i + 2] = c.2; r[i + 3] = c.3 }
            flags |= bit
        }
        put(sky, 0, 4)
        put(warm, H, 8)
        if hasGlow { flags |= 16 }
        if falling { flags |= behind ? 64 : 32 }
        let s = sun ?? (0, 0, 0, 0)
        var u = Post(w: UInt32(W), h: UInt32(H), flags: flags, s1: s1, c1: c1, strength: strength, sun: SIMD4(s.0, s.1, s.2, s.3))

        if falling && weather == nil { weather = picture() }
        // (Its own pool: the command buffer, and what it holds on to, go as soon as it is done, on a thread
        // with no pool of its own too.)
        return autoreleasepool { encode(&u, radii: radii, posts: posts, blooms: blooms) }
    }

    private func encode(_ u: inout Post, radii: [Int], posts: [Box]?, blooms: [Box]?) -> Bool {
        guard let cb = kit.queue.makeCommandBuffer(), let enc = cb.makeComputeCommandEncoder() else { return false }
        // (Dispatches in one encoder run one after another, each seeing what the last one wrote.)
        let whole: Box = (0, 0, W, H)
        func clip(_ b: Box) -> Box { (max(0, b.0), max(0, b.1), min(W, b.2), min(H, b.3)) }
        func go(_ p: MTLComputePipelineState, _ b: Box) {
            enc.setComputePipelineState(p)
            let tw = p.threadExecutionWidth, th = max(1, p.maxTotalThreadsPerThreadgroup / tw)
            enc.dispatchThreads(MTLSize(width: b.2 - b.0, height: b.3 - b.1, depth: 1), threadsPerThreadgroup: MTLSize(width: tw, height: th, depth: 1))
        }
        if var l = relight, let blobs {
            enc.setBuffers([light ?? none, glow ?? none, blobs], offsets: [0, 0, 0], range: 0..<3)
            enc.setBytes(&l, length: MemoryLayout<Lights>.stride, index: 3)
            go(kit.lights, whole)
        }
        enc.setBuffers([scene, light ?? none, glow ?? none, weather ?? none, rows, P, Q], offsets: Array(repeating: 0, count: 7), range: 0..<7)
        for b in (posts ?? [whole]).map(clip) where b.0 < b.2 && b.1 < b.3 {
            u.ox = UInt32(b.0); u.oy = UInt32(b.1)
            enc.setBytes(&u, length: MemoryLayout<Post>.stride, index: 7)
            go(kit.post, b)
        }
        // Each bloom box: three box blurs along the rows, then three down the columns (CanvasBitmap.blur), then
        // the sum. The rows are blurred out to the reach on every side of the box, the columns over the box's
        // own columns: what lies beyond is last frame's, and only reaches the pixels within the reach of the
        // edge, which aren't kept (they are within the box only where the box is the picture's edge, and past
        // that edge is transparent, as for the whole picture).
        let reach = radii.reduce(0, +)
        for r in (blooms ?? [whole]).map(clip) where r.0 < r.2 && r.1 < r.3 {
            var src = Q, dst = S0
            for vertical in [false, true] {
                let area = vertical ? clip((r.0, r.1 - reach, r.2, r.3 + reach)) : clip((r.0 - reach, r.1 - reach, r.2 + reach, r.3 + reach))
                for rad in radii {
                    var b = Blur(w: UInt32(W), h: UInt32(H), r: Int32(rad), vertical: vertical ? 1 : 0, ox: UInt32(area.0), oy: UInt32(area.1))
                    enc.setBuffer(src, offset: 0, index: 0)
                    enc.setBuffer(dst, offset: 0, index: 1)
                    enc.setBytes(&b, length: MemoryLayout<Blur>.stride, index: 2)
                    go(kit.box, area)
                    src = dst
                    dst = dst === S0 ? S1 : S0
                }
            }
            enc.setBuffers([P, src, F, U], offsets: [0, 0, 0, 0], range: 0..<4)
            u.ox = UInt32(r.0); u.oy = UInt32(r.1)
            enc.setBytes(&u, length: MemoryLayout<Post>.stride, index: 4)
            go(kit.finish, r)
        }
        enc.endEncoding()
        cb.commit()
        cb.waitUntilCompleted()
        guard cb.status == .completed else { return false }
        relight = nil
        return true
    }

    /// The finished picture (floats), for drawing over on the CPU.
    var finished: UnsafePointer<Float> { UnsafePointer(F.contents().assumingMemoryBound(to: Float.self)) }

    /// The finished picture's bytes (BGRA, premultiplied) copied out, `rowBytes` to a row.
    func copyOut(_ dst: UnsafeMutablePointer<UInt8>, _ rowBytes: Int) {
        let src = U.contents().assumingMemoryBound(to: UInt8.self)
        if rowBytes == W * 4 { dst.update(from: src, count: W * H * 4); return }
        for y in 0..<H { (dst + y * rowBytes).update(from: src + y * W * 4, count: W * 4) }
    }

    private static let source = """
    #include <metal_stdlib>
    using namespace metal;

    struct Post { uint w; uint h; uint flags; float s1; float c1; float strength; uint ox; uint oy; float4 sun; };
    struct Blur { uint w; uint h; int r; uint vertical; uint ox; uint oy; };
    struct Blob { float4 geo; float4 c; };
    struct Lights { uint w; uint h; uint nLight; uint nGlow; float4 top; float4 bottom; float4 vig; float vigA; uint flags; uint2 pad; };

    // IsoRenderer.bloom at one pixel: colour c at the centre down to nothing at r (CanvasBitmap's gradient: c + (0 - c) * t)
    static float4 bloomAt(Blob b, float2 at) {
        float2 d = at - b.geo.xy;
        d.y *= b.geo.w;
        float t = length(d) / b.geo.z;
        return t < 1 ? b.c - b.c * t : float4(0);
    }

    // IsoRenderer.paintLight (L) and glowPasses (G): adding ("lighter") never goes over 1, so the sum is cut once
    kernel void lights(device float4* L [[buffer(0)]], device float4* G [[buffer(1)]], device const Blob* blobs [[buffer(2)]],
                       constant Lights& u [[buffer(3)]], uint2 id [[thread_position_in_grid]]) {
        if (id.x >= u.w || id.y >= u.h) return;
        uint i = id.y * u.w + id.x;
        float2 at = float2(id) + 0.5;
        if (u.flags & 1) {
            float4 l = u.top + (u.bottom - u.top) * clamp(at.y / float(u.h), 0.0, 1.0);
            for (uint k = 0; k < u.nLight; k++) l += bloomAt(blobs[k], at);
            l = min(float4(1), l);
            if (u.flags & 2) {
                float a = u.vigA * clamp((distance(at, u.vig.xy) - u.vig.z) / (u.vig.w - u.vig.z), 0.0, 1.0);
                l = float4(l.rgb * (1 - a), a + l.a * (1 - a));
            }
            L[i] = l;
        }
        if (u.nGlow == 0) return;   // (no glow buffer then)
        float4 g = float4(0);
        for (uint k = u.nLight; k < u.nLight + u.nGlow; k++) g += bloomAt(blobs[k], at);
        G[i] = min(float4(1), g);
    }

    // CanvasBitmap.blend (premultiplied), the modes the light uses
    static float4 multiplyOp(float4 d, float4 s) { return float4(s.rgb * (1 - d.a) + d.rgb * (1 - s.a) + s.rgb * d.rgb, s.a + d.a - s.a * d.a); }
    static float4 screenOp(float4 d, float4 s) { return s + d - s * d; }
    static float4 atopOp(float4 d, float4 s) { return float4(s.rgb * d.a + d.rgb * (1 - s.a), d.a); }
    static float4 lighterOp(float4 d, float4 s) { return min(float4(1), s + d); }
    static float4 overOp(float4 d, float4 s) { return s + d * (1 - s.a); }

    // CanvasBitmap.saturate / contrast / brightness
    static float4 saturateF(float s, float4 p) {
        float a = p.a;
        if (a <= 0) return p;
        float r = p.r / a, g = p.g / a, b = p.b / a;
        float nr = (0.213 + 0.787 * s) * r + (0.715 - 0.715 * s) * g + (0.072 - 0.072 * s) * b;
        float ng = (0.213 - 0.213 * s) * r + (0.715 + 0.285 * s) * g + (0.072 - 0.072 * s) * b;
        float nb = (0.213 - 0.213 * s) * r + (0.715 - 0.715 * s) * g + (0.072 + 0.928 * s) * b;
        return float4(clamp(float3(nr, ng, nb), 0.0, 1.0) * a, a);
    }
    static float4 contrastF(float c, float4 p) {
        float a = p.a;
        if (a <= 0) return p;
        return float4(clamp((p.rgb / a - 0.5) * c + 0.5, 0.0, 1.0) * a, a);
    }
    static float4 brightnessF(float k, float4 p) {
        float a = p.a;
        if (a <= 0) return p;
        return float4(clamp(p.rgb / a * k, 0.0, 1.0) * a, a);
    }

    // FastFrame.lit then grade: the lit scene graded (P) and what of it blooms (Q)
    kernel void post(device const float4* B [[buffer(0)]], device const float4* L [[buffer(1)]],
                     device const float4* G [[buffer(2)]], device const float4* X [[buffer(3)]],
                     device const float4* rows [[buffer(4)]], device float4* P [[buffer(5)]],
                     device float4* Q [[buffer(6)]], constant Post& u [[buffer(7)]], uint2 at [[thread_position_in_grid]]) {
        uint2 id = at + uint2(u.ox, u.oy);
        if (id.x >= u.w || id.y >= u.h) return;
        uint i = id.y * u.w + id.x;
        float4 d = B[i];
        if (u.flags & 1) d = multiplyOp(d, L[i] * d.a);
        if (u.flags & 2) d = screenOp(d, u.sun * d.a);
        if (u.flags & 4) d = atopOp(d, rows[id.y]);
        if (u.flags & 8) d = atopOp(d, rows[u.h + id.y]);
        if (u.flags & 16) d = lighterOp(d, G[i]);
        if (u.flags & 32) d = overOp(d, X[i]);
        if (u.flags & 64) d = overOp(X[i], d);
        float4 p = contrastF(u.c1, saturateF(u.s1, d));
        P[i] = p;
        Q[i] = contrastF(2.6, brightnessF(0.7, p));
    }

    // One box blur along a row or a column; beyond the edges is transparent
    kernel void box(device const float4* src [[buffer(0)]], device float4* dst [[buffer(1)]],
                    constant Blur& u [[buffer(2)]], uint2 at0 [[thread_position_in_grid]]) {
        uint2 id = at0 + uint2(u.ox, u.oy);
        if (id.x >= u.w || id.y >= u.h) return;
        int n = u.vertical ? int(u.h) : int(u.w), at = u.vertical ? int(id.y) : int(id.x);
        float4 s = float4(0);
        for (int k = -u.r; k <= u.r; k++) {
            int q = at + k;
            if (q < 0 || q >= n) continue;
            s += src[u.vertical ? uint(q) * u.w + id.x : id.y * u.w + uint(q)];
        }
        dst[id.y * u.w + id.x] = max(float4(0), s * (1.0 / float(2 * u.r + 1)));
    }

    // FastFrame.bloom's sum, then the bytes (CanvasBitmap.bytes, in BGRA order)
    kernel void finish(device const float4* P [[buffer(0)]], device const float4* S [[buffer(1)]],
                       device float4* F [[buffer(2)]], device uchar4* U [[buffer(3)]],
                       constant Post& u [[buffer(4)]], uint2 at [[thread_position_in_grid]]) {
        uint2 id = at + uint2(u.ox, u.oy);
        if (id.x >= u.w || id.y >= u.h) return;
        uint i = id.y * u.w + id.x;
        float4 p = P[i];
        float4 f = min(float4(1), p + S[i] * (p.a * u.strength));
        F[i] = f;
        float4 v = clamp(f * 255 + 0.5, 0.0, 255.0);
        U[i] = uchar4(uchar(v.b), uchar(v.g), uchar(v.r), uchar(v.a));
    }
    """
}
