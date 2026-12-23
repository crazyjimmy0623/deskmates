import AppKit
import AVFoundation
import WebKit
import UniformTypeIdentifiers

// 桌布有三種：影片（mp4/mov 循環播放）、網頁（.html）、像素營火（Campfire.swift）；或不用我們的（OwnWallpaper.swift）
protocol DesktopWallpaper: AnyObject {
    func start()
    func buildWindows()
    func stop()
    var desktopWindows: [NSWindow] { get }
    var frameReady: Bool { get }
}

extension DesktopWallpaper {
    var frameReady: Bool { true }
}

// Keep the last ready wallpaper above the incoming one, even when the user skips several items.
enum WallpaperTransition {
    static let duration = 0.26
    private static var waiting: DesktopWallpaper?
    private static var ticket = 0

    static func run(old: DesktopWallpaper, new: DesktopWallpaper?) {
        ticket += 1
        let token = ticket
        if waiting != nil { old.stop() } else { waiting = old }
        guard let previous = waiting else { return }
        let olds = previous.desktopWindows
        let above = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) + 2)
        for w in olds { w.level = above; w.isOpaque = false; w.orderFront(nil) }
        let until = Date().addingTimeInterval(8)
        func begin() {
            guard token == ticket else { return }
            if let new, !new.frameReady, Date() < until {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { begin() }
                return
            }
            waiting = nil
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = duration
                ctx.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                olds.forEach { $0.animator().alphaValue = 0 }
            }, completionHandler: { previous.stop() })
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { begin() }
    }
}

// 每個螢幕一個視窗，放在系統桌布上面、桌面圖示下面
func makeDesktopWindow(for scr: NSScreen) -> NSWindow {
    let w = NSWindow(contentRect: scr.frame, styleMask: .borderless, backing: .buffered, defer: false)
    w.setFrame(scr.frame, display: false)
    w.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) + 1)
    w.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
    w.ignoresMouseEvents = true
    w.isOpaque = true
    w.backgroundColor = .black
    w.hasShadow = false
    w.animationBehavior = .none           // 換掉的時候直接換，不要系統那個縮小淡出
    let v = NSView(frame: NSRect(origin: .zero, size: scr.frame.size))
    v.wantsLayer = true
    w.contentView = v
    return w
}

/// 桌布看不看得到：變看得到馬上說；被蓋住要連續 2 秒才算（切空間的動畫中途會短暫被判成蓋住，不然會停一下再播）
final class OcclusionGate {
    private var hiddenAt: [ObjectIdentifier: CFTimeInterval] = [:]
    private var obs: Any?
    init(_ onChange: @escaping () -> Void) {
        obs = NotificationCenter.default.addObserver(forName: NSWindow.didChangeOcclusionStateNotification, object: nil, queue: .main) { _ in onChange() }
    }
    deinit { if let obs { NotificationCenter.default.removeObserver(obs) } }
    func visible(_ w: NSWindow) -> Bool {
        let id = ObjectIdentifier(w)
        if w.occlusionState.contains(.visible) { hiddenAt[id] = nil; return true }
        let now = CACurrentMediaTime(), since = hiddenAt[id] ?? now
        hiddenAt[id] = since
        return now - since < 2
    }
}

/// 現在用哪張桌布：影片、網頁桌布的路徑，"pixel"＝像素營火，"system"＝你自己的（存在 defaults 的 videoPath）
enum WallpaperChoice {
    static let pixel = "pixel"
    static var path: String? {
        get { UserDefaults.standard.string(forKey: "videoPath") }
        set { UserDefaults.standard.set(newValue, forKey: "videoPath") }
    }
    /// 沒選過：以前自己放了營火的圖的人本來就看得到它，照舊；其他人不動他的桌布（Windows 也是選了才有）
    static func resolve(_ saved: String?, oldCampfire: Bool) -> String { saved ?? (oldCampfire ? pixel : OwnWallpaper.id) }
    static var now: String { resolve(path, oldCampfire: oldCampfire) }
    /// 以前那份營火（Wallpaper.swift）。`defaults write com.crazyjimmy0623.deskmates wallpaper -bool false`＝不要它自己出來
    static var oldCampfire: Bool {
        let dir = Art.dir.appendingPathComponent("wallpaper")
        return UserDefaults.standard.object(forKey: "wallpaper") as? Bool ?? true
            && ["static.png", "layout.json"].allSatisfy { FileManager.default.fileExists(atPath: dir.appendingPathComponent($0).path) }
    }
}

// 影片桌布：選的影片存在 WallpaperChoice（卡片的桌布格換）。靜音循環，被視窗全部蓋住時暫停
final class VideoWallpaper: DesktopWallpaper {
    private let player = AVQueuePlayer()
    private var looper: AVPlayerLooper?
    private var windows: [NSWindow] = []
    private var timer: Timer?
    private var videoSize: CGSize?          // 影片多大（讀到才知道要不要墊糊的那層）
    private var layers: [(fill: BlurFill, video: AVPlayerLayer)] = []

    init?() {
        guard let path = WallpaperChoice.path,
              !path.lowercased().hasSuffix(".html"),
              FileManager.default.fileExists(atPath: path) else { return nil }
        let asset = AVURLAsset(url: URL(fileURLWithPath: path))
        let item = AVPlayerItem(asset: asset)
        looper = AVPlayerLooper(player: player, templateItem: item)
        Task { @MainActor [weak self] in
            guard let track = try? await asset.loadTracks(withMediaType: .video).first,
                  let (size, t) = try? await track.load(.naturalSize, .preferredTransform) else { return }
            let r = CGRect(origin: .zero, size: size).applying(t)
            self?.videoSize = CGSize(width: abs(r.width), height: abs(r.height))
            self?.fit()
        }
        player.isMuted = true
        player.preventsDisplaySleepDuringVideoPlayback = false
    }

    func start() {
        buildWindows()
        player.play()
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.checkVisible() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func buildWindows() {
        windows.forEach { $0.orderOut(nil) }
        layers = []
        windows = NSScreen.screens.map { scr in
            let w = makeDesktopWindow(for: scr)
            let v = w.contentView!
            v.layerUsesCoreImageFilters = true
            let fill = BlurFill(player: player, size: v.bounds.size)
            v.layer!.addSublayer(fill)
            // 影片整張放進螢幕（不裁）；比例跟螢幕不一樣時，空出來的邊是後面那層糊開的同一支影片
            let layer = AVPlayerLayer(player: player)
            layer.videoGravity = .resizeAspect
            layer.frame = v.bounds
            v.layer!.addSublayer(layer)
            layers.append((fill, layer))
            w.orderFront(nil)
            return w
        }
        fit()
    }

    func stop() {
        timer?.invalidate()
        player.pause()
        windows.forEach { $0.orderOut(nil) }
        windows = []
    }

    var desktopWindows: [NSWindow] { windows }
    var frameReady: Bool { !layers.isEmpty && layers.allSatisfy { $0.video.isReadyForDisplay } }

    /// 比例跟螢幕一樣：不墊糊的那層（省電）。不一樣：影片的邊淡掉，跟後面糊開的那層順順接起來
    private func fit() {
        for (fill, video) in layers {
            let b = video.bounds
            guard let vs = videoSize, vs.width > 0, vs.height > 0, b.width > 0, b.height > 0 else {
                fill.isHidden = true; video.mask = nil; continue
            }
            let r = AVMakeRect(aspectRatio: vs, insideRect: b)
            let wide = r.height < b.height - 2, tall = r.width < b.width - 2
            fill.isHidden = !(wide || tall)
            guard wide || tall else { video.mask = nil; continue }
            let feather: CGFloat = min(120, (wide ? r.height : r.width) * 0.15)
            let m = CAGradientLayer()
            m.frame = b
            m.colors = [NSColor.clear.cgColor, NSColor.black.cgColor, NSColor.black.cgColor, NSColor.clear.cgColor]
            if wide {
                let lo = r.minY / b.height, hi = r.maxY / b.height, f = feather / b.height
                m.startPoint = CGPoint(x: 0.5, y: 0); m.endPoint = CGPoint(x: 0.5, y: 1)
                m.locations = [lo, lo + f, hi - f, hi].map { NSNumber(value: Double($0)) }
            } else {
                let lo = r.minX / b.width, hi = r.maxX / b.width, f = feather / b.width
                m.startPoint = CGPoint(x: 0, y: 0.5); m.endPoint = CGPoint(x: 1, y: 0.5)
                m.locations = [lo, lo + f, hi - f, hi].map { NSNumber(value: Double($0)) }
            }
            video.mask = m
        }
    }

    private lazy var gate = OcclusionGate { [weak self] in self?.checkVisible() }
    private func checkVisible() {
        let visible = windows.contains { gate.visible($0) }
        if visible && player.rate == 0 { player.play() }
        if !visible && player.rate != 0 { player.pause() }
    }
}

// 墊在影片後面的那層：同一支影片撐滿整個螢幕、糊掉，補比例不合空出來的邊。
// 先縮成 1/8 大小糊（便宜），再放大回去；多放大一點，糊開的邊緣才不會露出黑邊。前面那張的邊淡掉疊在上面，看起來順順接過去
final class BlurFill: AVPlayerLayer {
    private static let shrink: CGFloat = 8

    convenience init(player: AVPlayer, size: CGSize) {
        self.init()
        self.player = player
        videoGravity = .resizeAspectFill
        let k = Self.shrink
        bounds = CGRect(x: 0, y: 0, width: size.width / k, height: size.height / k)
        position = CGPoint(x: size.width / 2, y: size.height / 2)
        transform = CATransform3DMakeScale(k * 1.25, k * 1.25, 1)
        if let f = CIFilter(name: "CIGaussianBlur") {
            f.setValue(4, forKey: kCIInputRadiusKey)
            filters = [f]
        }
        isHidden = true      // 讀到影片多大、比例不合才打開（fit）
    }
}

// 網頁桌布：Wallpaper Engine 的網頁類桌布（index.html）也能放。每個螢幕一個 WKWebView，只能讀那個資料夾裡的檔案。
// 省電：每秒最多 30 張、用 1 倍解析度畫（Retina 2 倍要多畫 4 倍的點），被視窗全部蓋住時藏起來（網頁就停了）
final class WebWallpaper: DesktopWallpaper {
    private let url: URL
    private var windows: [NSWindow] = []
    private var schemes: [FolderScheme] = []
    private var timer: Timer?
    private static let throttle = """
    Object.defineProperty(window, 'devicePixelRatio', { get: () => 1 });
    (() => {
      const raf = window.requestAnimationFrame.bind(window);
      let last = 0;
      window.requestAnimationFrame = cb => raf(function loop(t) {
        if (t !== last && t - last < 1000 / 30 - 2) return raf(loop);
        last = t; cb(t);
      });
    })();
    """

    /// Wallpaper Engine 會在網頁載入後把設定交給它；沒有的話有些網頁桌布顏色不對或什麼都不畫。
    /// 這裡交的是作者定的預設值（project.json 的 general.properties）。Windows 的 wallpaper.js propsScript
    static func props(_ folder: URL) -> String? {
        guard let data = try? Data(contentsOf: folder.appendingPathComponent("project.json")),
              let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let all = (j["general"] as? [String: Any])?["properties"] as? [String: Any] else { return nil }
        let props = all.filter { ($0.value as? [String: Any])?["value"] != nil }
        guard !props.isEmpty, let json = try? JSONSerialization.data(withJSONObject: props),
              let text = String(data: json, encoding: .utf8)?.replacingOccurrences(of: "<", with: "\\u003c") else { return nil }
        return """
        addEventListener('load', () => setTimeout(() => {
          const l = window.wallpaperPropertyListener, P = \(text);
          try { if (l && l.applyUserProperties) l.applyUserProperties(P); } catch (e) {}
          try { if (l && l.applyGeneralProperties) l.applyGeneralProperties({ fps: 30 }); } catch (e) {}
        }, 0), { once: true });
        """
    }

    init?() {
        guard let path = WallpaperChoice.path,
              path.lowercased().hasSuffix(".html"),
              FileManager.default.fileExists(atPath: path) else { return nil }
        url = URL(fileURLWithPath: path)
    }

    func start() {
        buildWindows()
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.checkVisible() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func buildWindows() {
        windows.forEach { $0.orderOut(nil) }
        schemes = []
        windows = NSScreen.screens.map { scr in
            let w = makeDesktopWindow(for: scr)
            // 用自己的網址開：同一個來源，WebGL 才能把同資料夾的圖當貼圖；網頁也只讀得到這個資料夾（工坊的檔是別人做的）
            let cfg = WKWebViewConfiguration()
            let scheme = FolderScheme(root: url.deletingLastPathComponent())
            cfg.setURLSchemeHandler(scheme, forURLScheme: FolderScheme.scheme)
            cfg.mediaTypesRequiringUserActionForPlayback = .audio
            cfg.userContentController.addUserScript(
                WKUserScript(source: Self.throttle, injectionTime: .atDocumentStart, forMainFrameOnly: true))
            if let props = Self.props(url.deletingLastPathComponent()) {
                cfg.userContentController.addUserScript(WKUserScript(source: props, injectionTime: .atDocumentStart, forMainFrameOnly: true))
            }
            let web = WKWebView(frame: w.contentView!.bounds, configuration: cfg)
            web.autoresizingMask = [.width, .height]
            web.setValue(false, forKey: "drawsBackground")
            web.navigationDelegate = scheme
            schemes.append(scheme)                       // navigationDelegate 是 weak
            let name = url.lastPathComponent.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? "index.html"
            web.load(URLRequest(url: URL(string: "\(FolderScheme.scheme)://wallpaper/\(name)")!))
            w.contentView!.addSubview(web)
            w.orderFront(nil)
            return w
        }
    }

    func stop() {
        timer?.invalidate()
        windows.forEach { $0.orderOut(nil) }
        windows = []
    }

    var desktopWindows: [NSWindow] { windows }

    var frameReady: Bool {
        windows.allSatisfy { window in
            guard let web = window.contentView?.subviews.compactMap({ $0 as? WKWebView }).first else { return false }
            return web.url != nil && !web.isLoading
        }
    }

    // 看得到的螢幕才跑網頁
    private lazy var gate = OcclusionGate { [weak self] in self?.checkVisible() }
    private func checkVisible() {
        for w in windows {
            let hide = !gate.visible(w)
            if let web = w.contentView?.subviews.first as? WKWebView, web.isHidden != hide {
                web.isHidden = hide
                web.setAllMediaPlaybackSuspended(hide) { }   // 藏起來時聲音、影片也停
            }
        }
    }
}

// 網頁桌布的網址 knwall://wallpaper/<檔名>：只回那個資料夾裡的檔；網頁只准連這個網址（不連外、不跳走）
final class FolderScheme: NSObject, WKURLSchemeHandler, WKNavigationDelegate {
    static let scheme = "knwall"
    private static let csp = "default-src knwall: data: blob: 'unsafe-inline' 'unsafe-eval'"
    private let root: URL
    private let io = DispatchQueue(label: "com.crazyjimmy0623.deskmates.webwall", qos: .utility)
    private var stopped = Set<ObjectIdentifier>()     // 只在主執行緒動
    init(root: URL) { self.root = root.standardizedFileURL.resolvingSymlinksInPath() }

    func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
        guard let u = task.request.url else { return task.didFailWithError(URLError(.badURL)) }
        let range = task.request.value(forHTTPHeaderField: "Range")
        let id = ObjectIdentifier(task)
        stopped.remove(id)
        io.async { [self] in
            let r = Self.read(root: root, path: u.path, range: range)
            DispatchQueue.main.async { [self] in
                guard stopped.remove(id) == nil else { return }
                guard let r else { return task.didFailWithError(URLError(.fileDoesNotExist)) }
                var headers = ["Content-Type": r.mime, "Content-Length": "\(r.data.count)", "Accept-Ranges": "bytes",
                               "Content-Security-Policy": Self.csp]
                if let cr = r.contentRange { headers["Content-Range"] = cr }
                task.didReceive(HTTPURLResponse(url: u, statusCode: r.contentRange == nil ? 200 : 206, httpVersion: "HTTP/1.1", headerFields: headers)!)
                task.didReceive(r.data)
                task.didFinish()
            }
        }
    }
    func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) { stopped.insert(ObjectIdentifier(task)) }

    // 只准開自己的網址；別的（http、file、javascript 跳轉）都擋
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        let s = action.request.url?.scheme?.lowercased()
        decisionHandler(s == Self.scheme || s == "about" || s == "data" || s == "blob" ? .allow : .cancel)
    }

    /// Range: bytes=a-b（影片、聲音會一段一段要）；沒有就整個檔
    private static func read(root: URL, path: String, range: String?) -> (data: Data, mime: String, contentRange: String?)? {
        let file = root.appendingPathComponent(path).standardizedFileURL.resolvingSymlinksInPath()
        guard file.path.hasPrefix(root.path + "/"),
              let size = (try? file.resourceValues(forKeys: [.fileSizeKey]))?.fileSize,
              let h = try? FileHandle(forReadingFrom: file) else { return nil }
        defer { try? h.close() }
        let mime = UTType(filenameExtension: file.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
        if let range, range.hasPrefix("bytes="), size > 0 {
            let parts = range.dropFirst(6).split(separator: ",")[0].split(separator: "-", omittingEmptySubsequences: false)
            var lo = 0, hi = size - 1
            if parts.count == 2 {
                if parts[0].isEmpty, let n = Int(parts[1]) { lo = max(0, size - n) }             // bytes=-500
                else if let a = Int(parts[0]) { lo = a; if let b = Int(parts[1]) { hi = min(b, size - 1) } }
            }
            guard lo <= hi, lo < size else { return nil }
            try? h.seek(toOffset: UInt64(lo))
            guard let d = try? h.read(upToCount: hi - lo + 1) else { return nil }
            return (d, mime, "bytes \(lo)-\(lo + d.count - 1)/\(size)")
        }
        guard let d = try? h.readToEnd() else { return nil }
        return (d, mime, nil)
    }
}
