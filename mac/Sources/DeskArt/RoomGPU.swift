import CoreGraphics
import Foundation
import Metal

// The room picture's light, grade and bloom on the graphics card: FastFrame's lit, grade and bloom
// (the same sums, over the whole picture every frame), then the finished picture as 8-bit BGRA,
// the order the screen wants. The scene itself (blocks, furniture, characters) is still drawn on the
// CPU where it changed, and handed over a box at a time. Buffers are shared memory (no copies).
// deskart-check room checks it against drawing from scratch (DESKART_GPU=1).

public final class RoomGPU {
    typealias Box = FastFrame.Box

    private struct Kit {
        let device: MTLDevice
        let queue: MTLCommandQueue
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
        guard let post = pipe("post"), let box = pipe("box"), let finish = pipe("finish") else { return nil }
        return Kit(device: device, queue: queue, post: post, box: box, finish: finish)
    }()

    public static var available: Bool { kit != nil }

    let W: Int, H: Int
    private let kit: Kit
    private let scene, light, glow, weather, rows, P, Q, S0, S1, F, U: MTLBuffer
    private(set) var hasLight = false, hasGlow = false

    init?(_ w: Int, _ h: Int) {
        guard let kit = RoomGPU.kit, w > 0, h > 0 else { return nil }
        let px = w * h * 16, d = kit.device
        func make(_ n: Int) -> MTLBuffer? { d.makeBuffer(length: max(16, n), options: .storageModeShared) }
        guard let scene = make(px), let light = make(px), let glow = make(px), let weather = make(px), let rows = make(h * 2 * 16),
              let P = make(px), let Q = make(px), let S0 = make(px), let S1 = make(px), let F = make(px), let U = make(w * h * 4)
        else { return nil }
        self.kit = kit
        W = w; H = h
        self.scene = scene; self.light = light; self.glow = glow; self.weather = weather; self.rows = rows
        self.P = P; self.Q = Q; self.S0 = S0; self.S1 = S1; self.F = F; self.U = U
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

    func setLight(_ px: [Float]?) { hasLight = copy(px, light) }
    func setGlow(_ px: [Float]?) { hasGlow = copy(px, glow) }
    private func copy(_ px: [Float]?, _ b: MTLBuffer) -> Bool {
        guard let px, px.count == W * H * 4 else { return false }
        px.withUnsafeBufferPointer { b.contents().assumingMemoryBound(to: Float.self).update(from: $0.baseAddress!, count: px.count) }
        return true
    }

    struct Post {
        var w: UInt32, h: UInt32, flags: UInt32
        var s1: Float, c1: Float, strength: Float
        var pad: (Float, Float) = (0, 0)
        var sun: SIMD4<Float>
    }
    struct Blur { var w: UInt32, h: UInt32, r: Int32, vertical: UInt32 }

    /// Light, grade, bloom: F (floats) and U (BGRA bytes) hold the finished picture after this.
    /// sky / warm: one colour a row (premultiplied); weather: what fell this frame, drawn over the lit scene.
    /// False when the card could not do it (nothing new in F and U).
    func run(sun: CanvasBitmap.RGBA?, sky: [CanvasBitmap.RGBA]?, warm: [CanvasBitmap.RGBA]?, weather wx: [Float]?,
             s1: Float, c1: Float, radii: [Int], strength: Float) -> Bool {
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
        if copy(wx, weather) { flags |= 32 }
        let s = sun ?? (0, 0, 0, 0)
        var u = Post(w: UInt32(W), h: UInt32(H), flags: flags, s1: s1, c1: c1, strength: strength, sun: SIMD4(s.0, s.1, s.2, s.3))

        guard let cb = kit.queue.makeCommandBuffer(), let enc = cb.makeComputeCommandEncoder() else { return false }
        let grid = MTLSize(width: W, height: H, depth: 1)
        func go(_ p: MTLComputePipelineState) {
            enc.setComputePipelineState(p)
            let tw = p.threadExecutionWidth, th = max(1, p.maxTotalThreadsPerThreadgroup / tw)
            enc.dispatchThreads(grid, threadsPerThreadgroup: MTLSize(width: tw, height: th, depth: 1))
        }
        enc.setBuffers([scene, light, glow, weather, rows, P, Q], offsets: Array(repeating: 0, count: 7), range: 0..<7)
        enc.setBytes(&u, length: MemoryLayout<Post>.stride, index: 7)
        go(kit.post)
        // Three box blurs along the rows, then three down the columns (CanvasBitmap.blur).
        var src = Q, dst = S0
        for vertical in [false, true] {
            for rad in radii {
                var b = Blur(w: UInt32(W), h: UInt32(H), r: Int32(rad), vertical: vertical ? 1 : 0)
                enc.setBuffer(src, offset: 0, index: 0)
                enc.setBuffer(dst, offset: 0, index: 1)
                enc.setBytes(&b, length: MemoryLayout<Blur>.stride, index: 2)
                go(kit.box)
                src = dst
                dst = dst === S0 ? S1 : S0
            }
        }
        enc.setBuffers([P, src, F, U], offsets: [0, 0, 0, 0], range: 0..<4)
        enc.setBytes(&u, length: MemoryLayout<Post>.stride, index: 4)
        go(kit.finish)
        enc.endEncoding()
        cb.commit()
        cb.waitUntilCompleted()
        return cb.status == .completed
    }

    /// The finished picture (floats), for drawing over on the CPU.
    var finished: UnsafePointer<Float> { UnsafePointer(F.contents().assumingMemoryBound(to: Float.self)) }

    /// The finished picture as bytes; `patch` may change them (BGRA, premultiplied) before the image is made.
    func image(_ patch: (UnsafeMutablePointer<UInt8>) -> Void = { _ in }) -> CGImage? {
        let n = W * H * 4
        guard let data = CFDataCreateMutable(nil, n) else { return nil }
        CFDataSetLength(data, n)
        let p = CFDataGetMutableBytePtr(data)!
        p.update(from: U.contents().assumingMemoryBound(to: UInt8.self), count: n)
        patch(p)
        return CanvasBitmap.imageBGRA(data, W, H)
    }

    private static let source = """
    #include <metal_stdlib>
    using namespace metal;

    struct Post { uint w; uint h; uint flags; float s1; float c1; float strength; float2 pad; float4 sun; };
    struct Blur { uint w; uint h; int r; uint vertical; };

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
                     device float4* Q [[buffer(6)]], constant Post& u [[buffer(7)]], uint2 id [[thread_position_in_grid]]) {
        if (id.x >= u.w || id.y >= u.h) return;
        uint i = id.y * u.w + id.x;
        float4 d = B[i];
        if (u.flags & 1) d = multiplyOp(d, L[i] * d.a);
        if (u.flags & 2) d = screenOp(d, u.sun * d.a);
        if (u.flags & 4) d = atopOp(d, rows[id.y]);
        if (u.flags & 8) d = atopOp(d, rows[u.h + id.y]);
        if (u.flags & 16) d = lighterOp(d, G[i]);
        if (u.flags & 32) d = overOp(d, X[i]);
        float4 p = contrastF(u.c1, saturateF(u.s1, d));
        P[i] = p;
        Q[i] = contrastF(2.6, brightnessF(0.7, p));
    }

    // One box blur along a row or a column; beyond the edges is transparent
    kernel void box(device const float4* src [[buffer(0)]], device float4* dst [[buffer(1)]],
                    constant Blur& u [[buffer(2)]], uint2 id [[thread_position_in_grid]]) {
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
                       constant Post& u [[buffer(4)]], uint2 id [[thread_position_in_grid]]) {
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
