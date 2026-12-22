import AppKit
import DeskArt
import DeskCore
import WebKit
import UniformTypeIdentifiers

@MainActor
final class CharacterCreator: NSObject, WKScriptMessageHandlerWithReply, WKUIDelegate, WKNavigationDelegate, NSWindowDelegate {
    static let shared = CharacterCreator()
    private var window: NSWindow?
    private weak var desk: DeskmatesLink?
    private var target = "", skin = "", who = ""
    private var root: URL {
        if let resources = Bundle.main.resourceURL,
           FileManager.default.fileExists(atPath: resources.appendingPathComponent("creator/index.html").path) { return resources }
        var url = URL(fileURLWithPath: #filePath)
        for _ in 0..<5 { url.deleteLastPathComponent() }
        return url.appendingPathComponent("src")
    }

    @discardableResult
    func open(_ desk: DeskmatesLink, target: String, skin: String, who: String, show: Bool = true) -> WKWebView? {
        if let window {
            if show { window.makeKeyAndOrderFront(nil) }
            return window.contentView as? WKWebView
        }
        self.desk = desk
        self.target = target
        self.skin = skin
        self.who = who
        let config = WKWebViewConfiguration()
        // art.js reads the game's pictures (Resources/art) from the page with a local request.
        config.preferences.setValue(true, forKey: "allowFileAccessFromFileURLs")
        config.userContentController.addScriptMessageHandler(self, contentWorld: .page, name: "creator")
        let rect = NSRect(x: 0, y: 0, width: 940, height: 636)
        let web = WKWebView(frame: rect, configuration: config)
        web.uiDelegate = self
        web.navigationDelegate = self
        let w = NSWindow(contentRect: rect, styleMask: [.titled,.closable,.miniaturizable,.resizable], backing: .buffered, defer: false)
        w.delegate = self
        w.contentMinSize = NSSize(width: 740, height: 560)
        w.contentView = web
        w.isReleasedWhenClosed = false
        w.title = L("Deskmates · 匯入角色", "Deskmates · Character Studio")
        window = w
        web.loadFileURL(root.appendingPathComponent("creator/index.html"), allowingReadAccessTo: root)
        w.center()
        if show {
            NSApp.activate(ignoringOtherApps: true)
            w.makeKeyAndOrderFront(nil)
        }
        return web
    }

    func windowWillClose(_ notification: Notification) { window = nil }

    /// 按紅燈關掉：先照一張現在的樣子，視窗一收起來就讓那張縮回島上（Tuck），不會一下子不見
    private var tucking = false
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard sender === window, !tucking, !sender.isMiniaturized, sender.isVisible, let web = sender.contentView as? WKWebView else { return true }
        tucking = true
        web.takeSnapshot(with: nil) { [weak self] img, _ in
            if let cg = img?.cgImage(forProposedRect: nil, context: nil, hints: nil), let pic = Tuck.framed(cg, window: sender) {
                Tuck.shared.run(pic, from: sender.frame, corner: 10)
            }
            sender.close()
            self?.tucking = false
        }
        return false
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        decisionHandler(action.request.url?.standardizedFileURL == root.appendingPathComponent("creator/index.html").standardizedFileURL ? .allow : .cancel)
    }

    func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping ([URL]?) -> Void) {
        guard let window else { completionHandler(nil); return }
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = [.png, .json, UTType(filenameExtension: "deskmate") ?? .data]
        panel.beginSheetModal(for: window) { result in completionHandler(result == .OK ? panel.urls : nil) }
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage, replyHandler reply: @escaping (Any?, String?) -> Void) {
        guard let window, let desk, message.frameInfo.isMainFrame, message.webView === window.contentView,
              let body = message.body as? [String: Any], let action = body["action"] as? String else { reply(nil,"window"); return }
        let name = String((body["name"] as? String ?? "Deskmates").prefix(12))
        let motion = JSON(any: body["motion"])
        if action == "init" {
            var initData: [String: Any] = ["zh": !Lang.en, "who": who]
            if let list = desk.engine?.store.settings["characters"]["drawings"].array,
               let d = list.first(where: { "draw:" + ($0["id"].string ?? "") == skin }) {
                initData["name"] = d["name"].string
                if !d["art"].isNull { initData["art"] = d["art"].any }
            }
            reply(initData,nil)
        } else if action == "save", let bytes = try? motion.data(pretty: false), let parsed = ImportedMotion(bytes) {
            let front = parsed.front.map { $0.map { String($0.prefix(7)) } }
            desk.saveDrawing(front, id: nil, target: target, name: name, motion: motion) { id, error in
                if let error { reply(["error": error],nil) } else { reply(["id": id ?? ""],nil) }
            }
        } else if action == "export" || action == "template" {
            let ext: String, data: Data?
            if action == "template" {
                ext = "aseprite"
                data = try? Data(contentsOf: root.appendingPathComponent("creator/Deskmates.aseprite"))
            } else if let png = body["png"] as? String, png.hasPrefix("iVBORw0KGgo"), png.count <= 100000 {
                ext = "png"
                data = Data(base64Encoded: png)
            } else {
                ext = "deskmate"
                data = try? JSON.object(["version": .number(1), "name": .string(name), "motion": motion]).data(pretty: false)
            }
            guard let data else { reply(nil,"data"); return }
            let panel = NSSavePanel()
            panel.nameFieldStringValue = name.replacingOccurrences(of: "/", with: "_") + "." + ext
            if let type = UTType(filenameExtension: ext) { panel.allowedContentTypes = [type] }
            panel.beginSheetModal(for: window) { result in
                guard result == .OK, let url = panel.url else { reply(["canceled": true],nil); return }
                guard url.pathExtension.lowercased() == ext else { reply(nil,"extension"); return }
                do { try data.write(to: url, options: .atomic); reply(["ok": true],nil) }
                catch { reply(nil,error.localizedDescription) }
            }
        } else { reply(nil,"request") }
    }
}
