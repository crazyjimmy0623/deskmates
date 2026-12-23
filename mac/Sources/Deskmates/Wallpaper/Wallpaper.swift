import AppKit
import DeskArt

// 會動的像素桌布。背景和會動的東西在哪：內建的那張（Campfire.swift），或以前自己放在 ~/.deskmates/wallpaper/ 的 static.png 和 layout.json
// 星星眨眼、火在跳、火星往上飄、鍋子冒煙、螢火蟲飛，邦邦坐在營火旁邊。
// 背景一格＝螢幕 4 點，邦邦一格＝2 點（跟動態島下面那隻一樣細）。每秒 10 格，被視窗全部蓋住時不畫。
// 只交出原尺寸的背景，放大交給顯示卡；邦邦是另一層，換格時才更新。

typealias RGB = (UInt8, UInt8, UInt8)

final class Wallpaper: DesktopWallpaper {
    private let W: Int, H: Int
    private var base: [UInt8]
    private var buf: [UInt8]
    private var color: [String: RGB] = [:]
    private var stars: [(x: Int, y: Int, c: String, cross: Bool, phase: Double, speed: Double)] = []
    private let fx: Int, fy: Int, potTop: Int
    private let flyTop: Int, flyBottom: Int
    private var flies: [(x: Double, y: Double, vx: Double, vy: Double, phase: Double)] = []
    private var puffs: [(x: Double, y: Double, age: Int, life: Int)] = []
    private var sparks: [(x: Double, y: Double, age: Int, life: Int)] = []
    private let bunbunAt: (x: Int, y: Int)
    private let bunbunFrames: [(CGImage, Double)]
    private let drawnBunbun: Bool          // 內建的邦邦：圖比以前那些細一倍
    private let space: CGColorSpace
    private let only: CGSize?              // 只放在這麼大的螢幕（內建的照螢幕大小畫）；nil＝每個螢幕
    private var windows: [(win: NSWindow, bun: CALayer)] = []
    private var bunIndex = -1
    private var timer: Timer?
    private var frame = 0
    private var occlusion: Any?

    /// 以前那份：~/.deskmates/wallpaper/ 裡的。沒有就是 nil
    convenience init?() {
        let dir = Art.dir.appendingPathComponent("wallpaper")
        guard let data = try? Data(contentsOf: dir.appendingPathComponent("layout.json")),
              let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let size = j["size"] as? [Int], size.count == 2, (32...4096).contains(size[0]), (32...4096).contains(size[1]),
              let img = NSImage(contentsOf: dir.appendingPathComponent("static.png"))?
                .cgImage(forProposedRect: nil, context: nil, hints: nil)
        else { return nil }

        let w = size[0], h = size[1]
        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        let cs = CGColorSpaceCreateDeviceRGB()
        let info = CGImageAlphaInfo.premultipliedLast.rawValue
        pixels.withUnsafeMutableBytes { p in
            CGContext(data: p.baseAddress, width: w, height: h, bitsPerComponent: 8,
                      bytesPerRow: w * 4, space: cs, bitmapInfo: info)?
                .draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
        }
        let idle = Art.idle.map { a in
            zip(a.frames, a.durs).compactMap { img, d in img.cgImage(forProposedRect: nil, context: nil, hints: nil).map { ($0, d) } }
        }
        self.init(CampfireArt(w: w, h: h, pixels: pixels, layout: j), bunbun: idle, space: cs)
    }

    init(_ art: CampfireArt, on size: CGSize? = nil, bunbun: [(CGImage, Double)]? = nil, space cs: CGColorSpace = CGColorSpace(name: CGColorSpace.sRGB)!) {
        W = art.w
        H = art.h
        base = art.pixels
        buf = art.pixels
        space = cs
        only = size
        bunbunFrames = bunbun ?? Campfire.bunbun
        drawnBunbun = bunbun == nil
        let j = art.layout

        for (k, v) in j["colors"] as? [String: String] ?? [:] {
            let n = rgbValue(v) ?? 0
            color[k] = (UInt8(n >> 16 & 255), UInt8(n >> 8 & 255), UInt8(n & 255))
        }
        for s in j["stars"] as? [[Any]] ?? [] where s.count == 4 {
            stars.append((min(max(s[0] as? Int ?? 0, 0), W - 1), min(max(s[1] as? Int ?? 0, 0), H - 1), s[2] as? String ?? "white",
                          (s[3] as? Int ?? 0) == 1, .random(in: 0...6.28), .random(in: 0.4...1.6)))
        }
        let fire = (j["fire"] as? [Int]).flatMap { $0.count >= 2 ? $0 : nil } ?? [W * 4 / 5, H - 34]
        fx = min(max(fire[0], 0), W - 1)          // 座標都夾在背景裡（亂寫的數字不會算到溢位）
        fy = min(max(fire[1], 0), H - 1)
        potTop = min(max(j["potTop"] as? Int ?? fy - 27, -H), H)
        let ff = j["fireflies"] as? [String: Int] ?? [:]
        flyTop = min(max(ff["top"] ?? H / 2, 0), H - 1)
        flyBottom = max(min(ff["bottom"] ?? H - 8, H - 1), flyTop)
        for _ in 0..<min(max(ff["count"] ?? 20, 0), 200) {
            flies.append((.random(in: 10...Double(W - 10)), .random(in: Double(flyTop)...Double(flyBottom)),
                          0, 0, .random(in: 0...6.28)))
        }
        let b = (j["bunbun"] as? [Int]).flatMap { $0.count >= 2 ? $0 : nil } ?? [fx - 27, fy + 6]
        bunbunAt = (min(max(b[0], -W), 2 * W), min(max(b[1], -H), 2 * H))
    }

    func start() {
        buildWindows()
        // 被視窗全部蓋住時計時器停掉，露出來再開
        occlusion = NotificationCenter.default.addObserver(forName: NSWindow.didChangeOcclusionStateNotification, object: nil, queue: .main) { [weak self] _ in
            self?.runWhenSeen()
        }
        runWhenSeen()
    }

    private var seen: Bool { windows.contains { $0.win.occlusionState.contains(.visible) } }

    private func runWhenSeen() {
        if !seen { timer?.invalidate(); timer = nil; return }
        guard timer == nil else { return }
        let t = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
        tick()
    }

    // 每個螢幕一個，放在系統桌布上面、桌面圖示下面。背景照比例塞滿，邦邦那層算好位置疊上去
    func buildWindows() {
        windows.forEach { $0.win.orderOut(nil) }
        bunIndex = -1
        windows = NSScreen.screens.filter { only == nil || $0.frame.size == only }.map { scr in
            let size = scr.frame.size
            let w = makeDesktopWindow(for: scr)
            let root = w.contentView!.layer!
            root.contentsGravity = .resizeAspectFill
            root.magnificationFilter = .nearest

            let s = max(size.width / CGFloat(W), size.height / CGFloat(H))      // 背景一格幾點
            let ox = (size.width - CGFloat(W) * s) / 2, oy = (size.height - CGFloat(H) * s) / 2
            let bun = CALayer()
            bun.magnificationFilter = .nearest
            bun.actions = ["contents": NSNull(), "bounds": NSNull(), "position": NSNull()]
            if let first = bunbunFrames.first?.0 {
                let k = bunbunScale(s, pixels: scr.backingScaleFactor)
                let bw = CGFloat(first.width) * k, bh = CGFloat(first.height) * k
                bun.frame = CGRect(x: ox + CGFloat(bunbunAt.x) * s - bw / 2,
                                   y: oy + CGFloat(H - bunbunAt.y) * s, width: bw, height: bh)
            }
            root.addSublayer(bun)
            w.orderFront(nil)
            return (w, bun)
        }
    }

    func stop() {
        if let occlusion { NotificationCenter.default.removeObserver(occlusion) }
        occlusion = nil
        timer?.invalidate()
        timer = nil
        windows.forEach { $0.win.orderOut(nil) }
        windows = []
    }

    var desktopWindows: [NSWindow] { windows.map(\.win) }

    private func put(_ x: Int, _ y: Int, _ name: String) {
        guard x >= 0, x < W, y >= 0, y < H, let c = color[name] else { return }
        let i = (y * W + x) * 4
        buf[i] = c.0
        buf[i + 1] = c.1
        buf[i + 2] = c.2
        buf[i + 3] = 255
    }

    private func tick() {
        guard seen else { return }
        let t = Date().timeIntervalSinceReferenceDate
        draw(t)
        present(t)
    }

    /// 畫下一格到 buf
    func draw(_ t: Double) {
        frame += 1
        buf = base
        drawStars(t)
        drawFire()
        drawSteam()
        drawFlies(t)
    }

    /// 邦邦的圖一點放大成幾點（s＝背景一格幾點）；內建的對齊螢幕的像素，才不會有粗有細
    private func bunbunScale(_ s: CGFloat, pixels: CGFloat) -> CGFloat {
        drawnBunbun ? max(1, (s / 4 * pixels).rounded()) / pixels : s / 2
    }

    /// 不動的一張，照比例塞滿 size（像素）：先畫幾格，火和煙才在（Windows：wall.js 的 still）
    func picture(_ size: CGSize) -> CGImage? {
        let w = Int(size.width), h = Int(size.height)
        for i in 0..<12 { draw(Double(i) / 10) }
        guard let ctx = Painter.context(w, h), let img = image() else { return nil }
        ctx.interpolationQuality = .none
        let s = max(CGFloat(w) / CGFloat(W), CGFloat(h) / CGFloat(H))
        let ox = (CGFloat(w) - CGFloat(W) * s) / 2, oy = (CGFloat(h) - CGFloat(H) * s) / 2
        ctx.draw(img, in: CGRect(x: ox, y: oy, width: CGFloat(W) * s, height: CGFloat(H) * s))
        if let bun = bunbunFrames.first?.0 {
            let k = drawnBunbun && s >= 4 ? (s / 4).rounded() : s / (drawnBunbun ? 4 : 2)
            let bw = CGFloat(bun.width) * k, bh = CGFloat(bun.height) * k
            if k < 1 { ctx.interpolationQuality = .high }      // 小圖：縮小要順，不然臉會缺一塊
            ctx.draw(bun, in: CGRect(x: ox + CGFloat(bunbunAt.x) * s - bw / 2, y: oy + CGFloat(H - bunbunAt.y) * s, width: bw, height: bh))
        }
        return ctx.makeImage()
    }

    // 星星：大部分時間是自己的顏色，偶爾亮一下（十字星亮的時候伸出四條光）、偶爾暗掉
    private func drawStars(_ t: Double) {
        for s in stars {
            let v = sin(t * s.speed + s.phase)
            if v < -0.92 { continue }
            put(s.x, s.y, v > 0.85 ? "white" : s.c)
            if s.cross && v > 0.2 {
                for (dx, dy) in [(1, 0), (-1, 0), (0, 1), (0, -1)] { put(s.x + dx, s.y + dy, "cream") }
            }
        }
    }

    // 火焰：每一格重算寬度（越上面越窄越亮、邊緣抖），火星往上飄
    private func drawFire() {
        for dy in 0..<14 {
            let half = Int(6 * pow(1 - Double(dy) / 14, 0.8) + .random(in: 0...1.6))
            for dx in -half...half {
                let edge = Double(abs(dx)) / Double(max(half, 1))
                let n: String
                if dy > 9 || (edge < 0.3 && dy > 5) { n = "pale" }
                else if edge < 0.5 && dy > 2 { n = "sun" }
                else if edge < 0.8 { n = "fire_org" }
                else { n = "fire_red" }
                put(fx + dx, fy + 3 - dy, n)
            }
        }
        if Int.random(in: 0..<4) == 0 {
            sparks.append((Double(fx + .random(in: -3...3)), Double(fy - 9), 0, .random(in: 6...12)))
        }
        sparks = sparks.compactMap { s in
            guard s.age < s.life else { return nil }
            let n = (x: s.x + .random(in: -0.6...0.6), y: s.y - 1, age: s.age + 1, life: s.life)
            if Int(n.y) <= potTop + 12 && abs(Int(n.x.rounded()) - fx) <= 11 { return nil }   // 碰到鍋底就熄
            put(Int(n.x.rounded()), Int(n.y), n.age < s.life / 2 ? "sun" : "fire_org")
            return n
        }
    }

    // 白煙：從鍋子冒出來，慢慢往上飄、往左歪，越高越淡
    private func drawSteam() {
        if frame % 2 == 0 {
            puffs.append((Double(fx + .random(in: -3...2)), Double(potTop - 2), 0, .random(in: 40...60)))
        }
        puffs = puffs.compactMap { p in
            guard p.age < p.life else { return nil }
            let n = (x: p.x + sin(Double(p.age) * 0.25 + p.y) * 0.25 - 0.12, y: p.y - 0.5, age: p.age + 1, life: p.life)
            if Double.random(in: 0...1) < 1 - Double(n.age) / Double(n.life) * 0.75 {
                let x = Int(n.x.rounded()), y = Int(n.y.rounded())
                put(x, y, n.age < 22 ? "mist" : "cream")
                if n.age < 14 { put(x + 1, y, "mist") }
            }
            return n
        }
    }

    // 螢火蟲：慢慢亂飛，一亮一暗，最亮時旁邊多一格光
    private func drawFlies(_ t: Double) {
        for i in flies.indices {
            var f = flies[i]
            f.vx = max(-0.3, min(0.3, f.vx + .random(in: -0.05...0.05)))
            f.vy = max(-0.2, min(0.2, f.vy + .random(in: -0.04...0.04)))
            f.x += f.vx
            f.y += f.vy
            if f.x < 10 || f.x > Double(W - 10) { f.vx = -f.vx; f.x = max(10, min(Double(W - 10), f.x)) }
            if f.y < Double(flyTop) || f.y > Double(flyBottom) {
                f.vy = -f.vy
                f.y = max(Double(flyTop), min(Double(flyBottom), f.y))
            }
            flies[i] = f
            let glow = sin(t * 1.3 + f.phase)
            if glow > -0.2 {
                put(Int(f.x), Int(f.y), "pale")
                if glow > 0.7 { put(Int(f.x) + 1, Int(f.y), "sun") }
            }
        }
    }

    func image() -> CGImage? {
        guard let provider = CGDataProvider(data: Data(buf) as CFData) else { return nil }
        return CGImage(width: W, height: H, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: W * 4,
                       space: space, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }

    private func present(_ t: Double) {
        guard let img = image() else { return }

        var idx = 0
        if !bunbunFrames.isEmpty {
            var r = t.truncatingRemainder(dividingBy: bunbunFrames.reduce(0) { $0 + $1.1 })
            for (i, f) in bunbunFrames.enumerated() {
                if r < f.1 { idx = i; break }
                r -= f.1
            }
        }

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for w in windows {
            w.win.contentView?.layer?.contents = img
            if idx != bunIndex, !bunbunFrames.isEmpty { w.bun.contents = bunbunFrames[idx].0 }
        }
        CATransaction.commit()
        bunIndex = idx
    }
}
