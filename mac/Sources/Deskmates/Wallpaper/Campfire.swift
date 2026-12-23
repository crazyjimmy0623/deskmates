import AppKit
import DeskArt
import JavaScriptCore

/// 營火的一份圖：不動的背景（RGBA）和會動的東西在哪（layout.json 那種寫法）
struct CampfireArt {
    let w: Int, h: Int
    let pixels: [UInt8]
    let layout: [String: Any]

    /// 螢幕這麼大（點）的話，背景要幾格：一格 4 點
    static func cells(_ size: CGSize) -> (w: Int, h: Int) {
        (max(64, Int((size.width / 4).rounded(.up))), max(48, Int((size.height / 4).rounded(.up))))
    }

    /// 畫圖的程式：App 裡的（build.sh 放的），或 repo 裡的
    static let script: URL = {
        let name = "renderer/wallpaper/campfire.js"
        if let u = Bundle.main.resourceURL?.appendingPathComponent(name), FileManager.default.fileExists(atPath: u.path) { return u }
        var url = URL(fileURLWithPath: #filePath)
        for _ in 0..<5 { url.deleteLastPathComponent() }
        return url.appendingPathComponent("src").appendingPathComponent(name)
    }()

    private static let lock = NSLock()
    nonisolated(unsafe) private static var made: [String: CampfireArt] = [:]

    /// 照螢幕大小畫一張，跟 Windows 同一支程式（campfire.js 的 paint），畫過的留著。約 0.1 秒，在背景叫
    static func paint(for size: CGSize) -> CampfireArt? {
        let (w, h) = cells(size), key = "\(w)x\(h)"
        lock.lock(); defer { lock.unlock() }
        if let art = made[key] { return art }
        guard let code = try? String(contentsOf: script, encoding: .utf8), let js = JSContext() else { return nil }
        js.exceptionHandler = { _, e in NSLog("Deskmates: 營火畫不出來：\(e?.toString() ?? "")") }
        // 帳篷、木頭、鍋子是一張圖（src/art/ui/camp.png）
        if let camp = DeskArt.Art.ui("camp") {
            js.setObject(["w": camp.w, "h": camp.h, "dx": camp.dx, "dy": camp.dy, "data": camp.data.map { NSNumber(value: $0) }] as [String: Any], forKeyedSubscript: "camp" as NSString)
            js.evaluateScript("var Art = { ui: () => camp };")
        }
        js.evaluateScript(code)
        guard let art = js.evaluateScript("Campfire.paint(\(w), \(h))"), art.isObject, let data = art.objectForKeyedSubscript("data"),
              let start = JSObjectGetTypedArrayBytesPtr(js.jsGlobalContextRef, data.jsValueRef, nil),
              JSObjectGetTypedArrayByteLength(js.jsGlobalContextRef, data.jsValueRef, nil) == w * h * 4,
              let layout = art.objectForKeyedSubscript("layout")?.toDictionary() as? [String: Any] else { return nil }
        let out = CampfireArt(w: w, h: h, pixels: [UInt8](UnsafeRawBufferPointer(start: start, count: w * h * 4)), layout: layout)
        made[key] = out
        return out
    }
}

/// 內建的像素營火，跟 Windows 同一張。背景用系統內建的 JavaScriptCore 跑 campfire.js 畫一次，會動的由 Wallpaper.swift 畫：
/// 不用開網頁（WebKit 要另外幾個程序一直跑）。每種螢幕大小畫一份，被蓋住的那份自己停
final class Campfire: DesktopWallpaper {
    private var parts: [Wallpaper] = []
    private var round = 0            // 畫到一半又換了螢幕、換了桌布：舊的那次不算

    func start() { buildWindows() }

    func buildWindows() {
        round += 1
        let mine = round
        var sizes: [CGSize] = []
        for scr in NSScreen.screens where !sizes.contains(scr.frame.size) { sizes.append(scr.frame.size) }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let made = sizes.compactMap { size in CampfireArt.paint(for: size).map { Wallpaper($0, on: size) } }
            DispatchQueue.main.async {
                guard let self, self.round == mine else { return }
                let old = self.parts
                self.parts = made
                made.forEach { $0.start() }
                old.forEach { $0.stop() }
            }
        }
    }

    func stop() {
        round += 1
        parts.forEach { $0.stop() }
        parts = []
    }

    var desktopWindows: [NSWindow] { parts.flatMap(\.desktopWindows) }
    var frameReady: Bool { !parts.isEmpty }

    /// 一張不動的：清單的小圖、系統桌布。screen＝那台螢幕多大（點），pixels＝要畫多大。有以前那份就畫以前那份
    static func picture(screen: CGSize, pixels: CGSize) -> CGImage? {
        (Wallpaper() ?? CampfireArt.paint(for: screen).map { Wallpaper($0) })?.picture(pixels)
    }

    /// 清單的小圖
    static func thumb(screen: CGSize) -> NSImage? {
        picture(screen: screen, pixels: CGSize(width: 960, height: 540)).map { NSImage(cgImage: $0, size: NSSize(width: $0.width, height: $0.height)) }
    }

    /// 邦邦站在營火旁（跟 Windows 的 drawBunbun 一樣）：呼吸 8 格，一格 0.16 秒。圖的一點＝背景的四分之一格
    static let bunbun: [(CGImage, Double)] = (0..<8).compactMap { i in
        let w = Sprites.MINI.W * Sprites.RES, h = Sprites.MINI.H * Sprites.RES
        guard let ctx = Painter.context(w, h) else { return nil }
        let groups = Sprites.buildMini("bunbun", "rest", i, .of("bunbun"))
        Painter.draw(Painter.fills(groups, unit: Sprites.RES, facing: 1, width: Sprites.MINI.W), in: ctx, height: h)
        return ctx.makeImage().map { ($0, 0.16) }
    }
}
