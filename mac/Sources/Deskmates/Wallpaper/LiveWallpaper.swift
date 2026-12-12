import AppKit
import AVFoundation
import Metal
import MetalKit

// 會跟滑鼠互動的影片桌布：影片旁邊有「同名.depth.png」（深度圖，近白遠黑，tools/make_depth.py 產）就用這個，沒有就退回 VideoWallpaper。
// 每個螢幕一個 MTKView，每秒 30 張，顯示卡算：
// - 視差：滑鼠往哪邊，近的東西往反方向多移一點、遠的少移；滑鼠不動時自己慢慢晃
// - 鏡頭慢慢飄、慢慢推近拉遠（影片裡就不用錄鏡頭的動）
// - 點桌面：從點的地方起一圈漣漪
// - 滑鼠旁邊一團淡淡的暖光（暗的畫面才看得出來）
// 被視窗全部蓋住時影片和繪製都停。每張可以放「同名.live.json」調：{"parallax":0.025,"focus":0.5,"glow":0.1,"ripple":1,"drift":1}
// 關掉：defaults write com.crazyjimmy0623.deskmates live -bool false
final class LiveWallpaper: DesktopWallpaper {
    struct Config: Decodable {
        var parallax: Float = 0.025  // 滑鼠到螢幕邊時，最近和最遠的東西差幾個畫面寬
        var focus: Float = 0.5       // 這個深度的東西不動（0 遠、1 近）
        var glow: Float = 0.1
        var ripple: Float = 1
        var drift: Float = 1

        init() {}
        init(from d: Decoder) throws {
            let c = try d.container(keyedBy: Keys.self)
            parallax = try c.decodeIfPresent(Float.self, forKey: .parallax) ?? parallax
            focus = try c.decodeIfPresent(Float.self, forKey: .focus) ?? focus
            glow = try c.decodeIfPresent(Float.self, forKey: .glow) ?? glow
            ripple = try c.decodeIfPresent(Float.self, forKey: .ripple) ?? ripple
            drift = try c.decodeIfPresent(Float.self, forKey: .drift) ?? drift
            parallax = min(max(parallax, 0), 0.1)
            focus = min(max(focus, 0), 1)
            glow = min(max(glow, 0), 1)
            ripple = min(max(ripple, 0), 3)
            drift = min(max(drift, 0), 3)
        }
        enum Keys: String, CodingKey { case parallax, focus, glow, ripple, drift }
    }

    let cfg: Config
    let device: MTLDevice
    let queue: MTLCommandQueue
    let pipeline: MTLRenderPipelineState
    let depth: MTLTexture
    let born = CACurrentMediaTime()
    static let debug = ProcessInfo.processInfo.environment["DESKMATES_DEBUG"] != nil   // 印狀態、不管有沒有被蓋住
    private(set) var ripples: [(p: NSPoint, t: CFTimeInterval)] = []

    private let player = AVQueuePlayer()
    private let looper: AVPlayerLooper
    private var cache: CVMetalTextureCache?
    private var current: LiveFrame?
    private var fetchedAt: CFTimeInterval = 0
    private var windows: [(win: NSWindow, view: MTKView, r: LiveRenderer)] = []
    private var timer: Timer?
    private var clickMonitor: Any?

    init?() {
        guard UserDefaults.standard.object(forKey: "live") as? Bool ?? true,
              let path = WallpaperChoice.path,
              !path.lowercased().hasSuffix(".html"), FileManager.default.fileExists(atPath: path)
        else { return nil }
        let base = URL(fileURLWithPath: path).deletingPathExtension()
        let depthURL = base.appendingPathExtension("depth.png")
        guard FileManager.default.fileExists(atPath: depthURL.path),
              let dev = MTLCreateSystemDefaultDevice(), let q = dev.makeCommandQueue(),
              let tex = Self.loadDepth(depthURL, dev),
              let lib = try? dev.makeLibrary(source: Self.shader, options: nil)
        else { return nil }
        let desc = MTLRenderPipelineDescriptor()
        desc.vertexFunction = lib.makeFunction(name: "vtx")
        desc.fragmentFunction = lib.makeFunction(name: "frag")
        desc.colorAttachments[0].pixelFormat = .bgra8Unorm
        guard let pipe = try? dev.makeRenderPipelineState(descriptor: desc) else { return nil }
        device = dev
        queue = q
        pipeline = pipe
        depth = tex
        cfg = (try? Data(contentsOf: base.appendingPathExtension("live.json")))
            .flatMap { try? JSONDecoder().decode(Config.self, from: $0) } ?? Config()
        CVMetalTextureCacheCreate(nil, nil, dev, nil, &cache)

        looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: URL(fileURLWithPath: path)))
        player.isMuted = true
        player.preventsDisplaySleepDuringVideoPlayback = false
    }

    /// 深度圖自己解碼成貼圖（MTKTextureLoader 在螢幕睡著時會卡住主執行緒等 GPU）
    private static func loadDepth(_ url: URL, _ dev: MTLDevice) -> MTLTexture? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let img = CGImageSourceCreateImageAtIndex(src, 0, nil) else { return nil }
        let w = img.width, h = img.height
        var px = [UInt8](repeating: 0, count: w * h * 4)
        let ok = px.withUnsafeMutableBytes { buf -> Bool in
            guard let ctx = CGContext(data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return false }
            ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard ok else { return nil }
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: w, height: h, mipmapped: false)
        d.usage = .shaderRead
        guard let tex = dev.makeTexture(descriptor: d) else { return nil }
        tex.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: px, bytesPerRow: w * 4)
        return tex
    }

    func start() {
        guard timer == nil else { return }
        buildWindows()
        player.play()
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.checkVisible() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
        clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown) { [weak self] e in
            let p = e.window == nil ? e.locationInWindow : NSEvent.mouseLocation   // 全域事件的座標就是螢幕座標
            guard let self, self.cfg.ripple > 0, Self.onDesktop(p) else { return }
            let now = CACurrentMediaTime()
            self.ripples = Array((self.ripples.filter { now - $0.t < 2.5 } + [(p, now)]).suffix(4))
        }
    }

    func buildWindows() {
        windows.forEach { $0.view.isPaused = true; $0.win.orderOut(nil) }
        windows = NSScreen.screens.map { scr in
            let w = makeDesktopWindow(for: scr)
            let v = MTKView(frame: w.contentView!.bounds, device: device)
            v.colorPixelFormat = .bgra8Unorm
            v.framebufferOnly = true
            v.preferredFramesPerSecond = 30
            v.autoresizingMask = [.width, .height]
            let r = LiveRenderer(owner: self, screen: scr.frame)
            v.delegate = r
            w.contentView!.addSubview(v)
            w.orderFront(nil)
            return (w, v, r)
        }
    }

    deinit { stop() }

    func stop() {
        timer?.invalidate()
        timer = nil
        if let m = clickMonitor { NSEvent.removeMonitor(m) }
        clickMonitor = nil
        player.pause()
        windows.forEach { $0.view.isPaused = true; $0.win.orderOut(nil) }
        windows = []
    }

    var desktopWindows: [NSWindow] { windows.map(\.win) }
    var frameReady: Bool { !windows.isEmpty && windows.allSatisfy { $0.r.hasDrawn } }

    private lazy var gate = OcclusionGate { [weak self] in self?.checkVisible() }
    private func checkVisible() {
        if Self.debug { return }
        var any = false
        for w in windows {
            let vis = gate.visible(w.win)
            if w.view.isPaused == vis { w.view.isPaused = !vis }
            any = any || vis
        }
        if any && player.rate == 0 { player.play() }
        if !any && player.rate != 0 { player.pause() }
    }

    private static func videoOutput(_ item: AVPlayerItem) -> AVPlayerItemVideoOutput? {
        item.outputs.lazy.compactMap { $0 as? AVPlayerItemVideoOutput }.first
    }

    /// 現在這一格影片（同一次刷新裡好幾個螢幕共用一張）
    func frame() -> LiveFrame? {
        let now = CACurrentMediaTime()
        // 循環播放是好幾份同一支影片輪流排在佇列裡（開始播了才建出來），沒接輸出的接一個
        for item in player.items() where Self.videoOutput(item) == nil {
            item.add(AVPlayerItemVideoOutput(pixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferMetalCompatibilityKey as String: true]))
        }
        if now - fetchedAt > 0.008, let cache, let item = player.currentItem, let out = Self.videoOutput(item) {
            fetchedAt = now
            let t = out.itemTime(forHostTime: now)
            if out.hasNewPixelBuffer(forItemTime: t), let pb = out.copyPixelBuffer(forItemTime: t, itemTimeForDisplay: nil) {
                var cv: CVMetalTexture?
                if CVMetalTextureCacheCreateTextureFromImage(nil, cache, pb, nil, .bgra8Unorm, CVPixelBufferGetWidth(pb),
                                                             CVPixelBufferGetHeight(pb), 0, &cv) == kCVReturnSuccess,
                   let cv, let tex = CVMetalTextureGetTexture(cv) {
                    current = LiveFrame(cv: cv, tex: tex)
                }
                CVMetalTextureCacheFlush(cache, 0)
            }
        }
        return current
    }

    // 點的地方上面沒有一般視窗＝點在桌面上
    private static func onDesktop(_ p: NSPoint) -> Bool {
        guard NSScreen.screens.contains(where: { $0.visibleFrame.contains(p) }) else { return false }   // 選單列、Dock
        let primaryH = NSScreen.screens.first?.frame.maxY ?? 0
        let cg = CGPoint(x: p.x, y: primaryH - p.y)
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]] else { return false }
        for w in list {
            guard (w[kCGWindowLayer as String] as? Int) == 0, (w[kCGWindowAlpha as String] as? Double ?? 1) > 0,
                  let b = w[kCGWindowBounds as String] as? NSDictionary,
                  let r = CGRect(dictionaryRepresentation: b) else { continue }
            if r.contains(cg) { return false }
        }
        return true
    }

    static let shader = """
    #include <metal_stdlib>
    using namespace metal;
    struct V { float4 pos [[position]]; float2 uv; };
    vertex V vtx(uint vid [[vertex_id]]) {
        float2 p = float2((vid << 1) & 2, vid & 2);
        V o; o.pos = float4(p * 2 - 1, 0, 1); o.uv = float2(p.x, 1 - p.y); return o;
    }
    // a: fill.xy cam.xy   b: zoom focus glow aspect   c: par.xy mouse.xy   d: ripples 數量
    struct U { float4 a, b, c, d; float4 rip[4]; };
    fragment float4 frag(V in [[stage_in]], constant U& u [[buffer(0)]],
                         texture2d<float> vid [[texture(0)]], texture2d<float> dep [[texture(1)]]) {
        constexpr sampler s(filter::linear, address::mirrored_repeat);
        float aspect = u.b.w;
        float2 uv = (in.uv - 0.5) * u.a.xy / u.b.x + 0.5 + u.a.zw;
        float2 look = uv;
        // 漣漪：一圈往外擴，越來越淡
        for (int i = 0; i < int(u.d.x); i++) {
            float2 d = uv - u.rip[i].xy; d.x *= aspect;
            float r = length(d), t = u.rip[i].z, front = 0.06 + t * 0.32;
            float k = (r - front) / 0.035;
            float w = exp(-k * k) * u.rip[i].w * exp(-t * 1.5);
            if (r > 1e-4) look += (d / r) * float2(1.0 / aspect, 1.0) * sin((r - front) * 140.0) * 0.006 * w;
        }
        // 視差：近的移多、遠的少。從最近的高度一階一階往遠的找，第一個「那裡的東西比這一階近」的就是看到的那一點，
        // 再對半切幾次找準。（以前是來回代幾次：近的東西邊上會在「人」和「背景」之間跳，多畫出一個殘影）
        // 幾階看這一刻移多遠：一階大約深度圖 4 格（移得少就少算幾次；live.json 把視差調很大時多算幾次，細的東西才不會被跨過去）
        float n = clamp(ceil(length(u.c.xy) * 480.0), 4.0, 32.0);
        float lo = 0.0, hi = 1.0 / n, prev = 1.0;
        for (int i = 0; i <= int(n); i++) {
            float h = 1.0 - float(i) / n;
            if (dep.sample(s, look - u.c.xy * (h - u.b.y), level(0)).r >= h) { lo = h; hi = prev; break; }
            prev = h;
        }
        for (int i = 0; i < 4; i++) {
            float mid = (lo + hi) * 0.5;
            if (dep.sample(s, look - u.c.xy * (mid - u.b.y), level(0)).r >= mid) lo = mid; else hi = mid;
        }
        float2 q = look - u.c.xy * (lo - u.b.y);
        float3 c = vid.sample(s, q).rgb;
        float2 md = (uv - u.c.zw) * float2(aspect, 1.0);
        c += exp(-dot(md, md) / 0.012) * u.b.z * float3(1.0, 0.82, 0.55) * (0.5 + 0.5 * dep.sample(s, q, level(0)).r);
        return float4(c, 1.0);
    }
    """
}

// 一格影片：CVMetalTexture 放掉，底下的 buffer 就可能被拿去裝下一格，所以整份一起傳、一起留
final class LiveFrame {
    let cv: CVMetalTexture
    let tex: MTLTexture
    init(cv: CVMetalTexture, tex: MTLTexture) { self.cv = cv; self.tex = tex }
}

// 一個螢幕一個：算滑鼠、鏡頭、漣漪，叫顯示卡畫（MTKView 在主執行緒叫 draw）
final class LiveRenderer: NSObject, MTKViewDelegate {
    weak var owner: LiveWallpaper?
    let screen: CGRect
    private var smooth = SIMD2<Float>(0, 0)
    private var last = CACurrentMediaTime()

    init(owner: LiveWallpaper, screen: CGRect) {
        self.owner = owner
        self.screen = screen
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    private(set) var hasDrawn = false
    func draw(in view: MTKView) {
        if LiveWallpaper.debug, Int(CACurrentMediaTime() * 30) % 60 == 0 {
            FileHandle.standardError.write("draw tex=\(owner?.frame() != nil) drawable=\(view.drawableSize)\n".data(using: .utf8)!)
        }
        guard let o = owner, let fr = o.frame(), let pass = view.currentRenderPassDescriptor,
              let drawable = view.currentDrawable, let cmd = o.queue.makeCommandBuffer(),
              let enc = cmd.makeRenderCommandEncoder(descriptor: pass) else { return }
        let vtex = fr.tex
        let now = CACurrentMediaTime(), dt = Float(min(0.1, now - last)), t = Float(now - o.born)
        last = now
        let cfg = o.cfg, tau = Float.pi * 2

        let sa = Float(view.drawableSize.width / max(1, view.drawableSize.height))
        let va = Float(vtex.width) / Float(max(1, vtex.height))
        let fill = SIMD2<Float>(min(1, sa / va), min(1, va / sa))
        let zoom = max(1.0, 1.05 + 0.012 * cfg.drift * sin(tau * t / 37))
        let cam = SIMD2<Float>(0.006 * sin(tau * t / 23), 0.004 * sin(tau * t / 29 + 1)) * cfg.drift

        // 滑鼠：-1…1（螢幕中間是 0），慢慢跟上
        let m = NSEvent.mouseLocation
        let target = SIMD2<Float>(Float((m.x - screen.midX) / (screen.width / 2)),
                                  Float(-(m.y - screen.midY) / (screen.height / 2)))
        smooth += (simd_clamp(target, SIMD2(-1, -1), SIMD2(1, 1)) - smooth) * (1 - exp(-dt * 3))
        let sway = SIMD2<Float>(sin(tau * t / 17), sin(tau * t / 13)) * 0.3 * cfg.drift
        let par = -(smooth + sway) * cfg.parallax * SIMD2<Float>(1, 0.6)

        let toUV = { (p: NSPoint) -> SIMD2<Float> in
            let s = SIMD2<Float>(Float((p.x - self.screen.minX) / self.screen.width),
                                 Float(1 - (p.y - self.screen.minY) / self.screen.height))
            return (s - 0.5) * fill / zoom + 0.5 + cam
        }
        let inside = screen.contains(m)
        var u = [SIMD4<Float>](repeating: .zero, count: 8)
        u[0] = SIMD4(fill.x, fill.y, cam.x, cam.y)
        u[1] = SIMD4(zoom, cfg.focus, inside ? cfg.glow : 0, va)
        let mu = toUV(m)
        u[2] = SIMD4(par.x, par.y, mu.x, mu.y)
        var n = 0
        for r in o.ripples where screen.contains(r.p) && now - r.t < 2.5 && n < 4 {
            let p = toUV(r.p)
            u[4 + n] = SIMD4(p.x, p.y, Float(now - r.t), cfg.ripple)
            n += 1
        }
        u[3] = SIMD4(Float(n), 0, 0, 0)

        enc.setRenderPipelineState(o.pipeline)
        u.withUnsafeBytes { enc.setFragmentBytes($0.baseAddress!, length: $0.count, index: 0) }
        enc.setFragmentTexture(vtex, index: 0)
        enc.setFragmentTexture(o.depth, index: 1)
        enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        enc.endEncoding()
        cmd.present(drawable)
        cmd.addCompletedHandler { _ in withExtendedLifetime(fr) {} }   // 顯示卡畫完才放掉這格影片
        cmd.commit()
        hasDrawn = true
    }
}
