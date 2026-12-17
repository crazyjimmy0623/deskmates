import AppKit
import IOKit.ps

// Ghostty 1.4 的 AppleScript 每個 terminal 有 tty、可以 focus（連分頁一起切過去）；Terminal 的分頁也有 tty；
// 別的 app 只能叫到前面。第一次系統會問要不要讓 Deskmates 控制那個 app。背景佇列上叫
enum SessionFocus {
    static let ghostty = "com.mitchellh.ghostty", terminal = "com.apple.Terminal"

    static func run(tty: String, app: String) {
        let safe = tty.hasPrefix("/dev/") && !tty.contains("\"") ? tty : ""
        // 不知道是哪個 app：開著的 Ghostty、Terminal 都用 tty 找找看
        let tries = app.isEmpty ? [ghostty, terminal].filter { !NSRunningApplication.runningApplications(withBundleIdentifier: $0).isEmpty } : [app]
        if !safe.isEmpty {
            for b in tries where tab(b, safe) { return }
        }
        guard let b = tries.first, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: b) else { return }
        let cfg = NSWorkspace.OpenConfiguration()      // 找不到那個分頁：至少把那個 app 叫到前面
        cfg.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: cfg)
    }

    // 用 tty 找到那個分頁切過去；找到回 true
    private static func tab(_ bundle: String, _ safe: String) -> Bool {
        guard bundle == ghostty || bundle == terminal, AutomationAccess.require(bundle) else { return false }
        if bundle == ghostty {
            let src = """
            tell application id "com.mitchellh.ghostty"
                repeat with t in terminals
                    if tty of t is "\(safe)" then
                        focus t
                        activate
                        return "ok"
                    end if
                end repeat
            end tell
            """
            return ok(src)
        }
        if bundle == terminal {
            let src = """
            tell application "Terminal"
                repeat with w in windows
                    repeat with t in tabs of w
                        if tty of t is "\(safe)" then
                            set selected tab of w to t
                            set index of w to 1
                            activate
                            return "ok"
                        end if
                    end repeat
                end repeat
            end tell
            """
            return ok(src)
        }
        return false
    }

    static func okScript(_ src: String) -> Bool { ok(src) }

    private static func ok(_ src: String) -> Bool {
        guard let out = MediaControl.osascript(["-e", src], timeout: 4) else { return false }
        return String(decoding: out, as: UTF8.self).hasPrefix("ok")
    }
}

// 開新終端：在指定螢幕開一個新桌面（指揮中心的「＋」）、切過去、開 Ghostty 視窗填滿那個螢幕
// 指揮中心的畫面在 WindowManager 程序裡：每個螢幕一個群組（位置＝螢幕左上角），最後一個子元件是空間列（桌面清單＋加入桌面按鈕）
enum NewTerminal {
    struct Target: Identifiable, Hashable { let id: CGDirectDisplayID; let label: String; let icon: String }

    // 現在接著的螢幕，一個一顆按鈕
    static func targets() -> [Target] {
        NSScreen.screens.compactMap { s in
            guard let id = displayID(s) else { return nil }
            let name = s.localizedName
            if CGDisplayIsBuiltin(id) != 0 { return Target(id: id, label: L("內建", "built-in"), icon: "laptopcomputer") }
            if name.localizedCaseInsensitiveContains("sidecar") || name.localizedCaseInsensitiveContains("ipad") {
                return Target(id: id, label: "iPad", icon: "ipad.landscape")
            }
            return Target(id: id, label: L("外接", "external"), icon: "display")
        }
    }

    // 在背景執行緒跑；開不了新桌面就不開終端，回傳原因
    static func open(on display: CGDirectDisplayID) -> String? {
        guard NSWorkspace.shared.urlForApplication(withBundleIdentifier: SessionFocus.ghostty) != nil else { return L("找不到 Ghostty", "Ghostty isn't installed") }
        let origin = CGDisplayBounds(display).origin
        if !NSRunningApplication.runningApplications(withBundleIdentifier: SessionFocus.ghostty).isEmpty,
           !AutomationAccess.require(SessionFocus.ghostty) { return nil }
        guard newDesktop(at: origin) else { return L("開不了新桌面（指揮中心沒找到那個螢幕的「＋」）", "Couldn't add a desktop (no + button for that display in Mission Control)") }
        usleep(900_000)   // 等切桌面的動畫跑完
        // Ghostty 沒開：先開起來，用它自己開的第一個視窗；開著：叫它開新視窗。
        // 不先 activate：系統「切到有這個 app 視窗的空間」會把畫面拉回舊桌面
        let running = !NSRunningApplication.runningApplications(withBundleIdentifier: SessionFocus.ghostty).isEmpty
        let before = Set(windows().map { CFHash($0) })
        if running {
            guard SessionFocus.okScript("""
            tell application id "com.mitchellh.ghostty"
                new window
                return "ok"
            end tell
            """) else { return L("Ghostty 沒有開新視窗", "Ghostty didn't open a window") }
        } else {
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: SessionFocus.ghostty) else { return L("找不到 Ghostty", "Ghostty isn't installed") }
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        }
        var win: AXUIElement?
        for _ in 0..<30 {
            if let w = windows().first(where: { !before.contains(CFHash($0)) }) { win = w; break }
            usleep(100_000)
        }
        guard let win, let r = DispatchQueue.main.sync(execute: { fillRect(display) }) else { return L("新桌面開好了，但沒抓到 Ghostty 的視窗", "Desktop added, but the Ghostty window didn't show up") }
        // 先搬到那個螢幕再放大（跨螢幕時一次設大小會被原本的螢幕夾住）
        set(win, kAXPositionAttribute, CGPoint(x: r.minX, y: r.minY))
        set(win, kAXSizeAttribute, r.size)
        set(win, kAXPositionAttribute, CGPoint(x: r.minX, y: r.minY))
        AXUIElementPerformAction(win, kAXRaiseAction as CFString)
        AXUIElementSetAttributeValue(win, kAXMainAttribute as CFString, kCFBooleanTrue)
        NSRunningApplication.runningApplications(withBundleIdentifier: SessionFocus.ghostty).first?.activate()   // 新視窗已經在最前面，不會被拉走
        return nil
    }

    // 打開指揮中心 → 那個螢幕按「加入桌面」→ 按新出來的桌面（會切過去並關掉指揮中心）
    private static func newDesktop(at origin: CGPoint) -> Bool {
        guard let wm = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.WindowManager").first,
              let mc = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.exposelauncher") else { return false }
        let app = AXUIElementCreateApplication(wm.processIdentifier)
        NSWorkspace.shared.openApplication(at: mc, configuration: NSWorkspace.OpenConfiguration())
        var bar: AXUIElement?
        for _ in 0..<30 {   // 等指揮中心出來
            usleep(100_000)
            if let b = spaceBar(app, origin), addButton(b) != nil { bar = b; break }
        }
        guard let bar, let add = addButton(bar) else { escape(); return false }
        let old = Set(desktops(bar).compactMap { str($0, kAXTitleAttribute) })
        AXUIElementPerformAction(add, kAXPressAction as CFString)
        waitFresh: for _ in 0..<30 {   // 等新桌面出現在清單裡
            usleep(100_000)
            guard let b = spaceBar(app, origin) else { continue }
            if let fresh = desktops(b).first(where: { t in str(t, kAXTitleAttribute).map { !old.contains($0) } ?? false }) {
                usleep(300_000)
                if AXUIElementPerformAction(fresh, kAXPressAction as CFString) == .success { return true }
                break waitFresh
            }
        }
        escape()
        return false
    }

    private static func spaceBar(_ app: AXUIElement, _ origin: CGPoint) -> AXUIElement? {
        for g in kids(app) where point(g, kAXPositionAttribute).map({ abs($0.x - origin.x) < 2 && abs($0.y - origin.y) < 2 }) ?? false {
            if let bar = kids(g).last, kids(bar).contains(where: { str($0, kAXRoleAttribute) == "AXList" }) { return bar }
        }
        return nil
    }
    private static func addButton(_ bar: AXUIElement) -> AXUIElement? { kids(bar).first { str($0, kAXRoleAttribute) == "AXButton" } }
    private static func desktops(_ bar: AXUIElement) -> [AXUIElement] {
        guard let list = kids(bar).first(where: { str($0, kAXRoleAttribute) == "AXList" }) else { return [] }
        return kids(list)
    }
    private static func escape() {
        for down in [true, false] { CGEvent(keyboardEventSource: nil, virtualKey: 53, keyDown: down)?.post(tap: .cghidEventTap) }
    }

    private static func windows() -> [AXUIElement] {
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: SessionFocus.ghostty).first else { return [] }
        var v: CFTypeRef?
        guard AXUIElementCopyAttributeValue(AXUIElementCreateApplication(app.processIdentifier), kAXWindowsAttribute as CFString, &v) == .success else { return [] }
        return v as? [AXUIElement] ?? []
    }

    // 螢幕扣掉 Dock 的範圍，換成輔助使用座標（左上原點、往下為正，以主螢幕頂端為 0）
    private static func fillRect(_ display: CGDirectDisplayID) -> CGRect? {
        guard let s = NSScreen.screens.first(where: { displayID($0) == display }), let main = NSScreen.screens.first else { return nil }
        let v = s.visibleFrame
        return CGRect(x: v.minX, y: main.frame.maxY - v.maxY, width: v.width, height: v.height)
    }

    private static func displayID(_ s: NSScreen) -> CGDirectDisplayID? {
        (s.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber).map { CGDirectDisplayID($0.uint32Value) }
    }
    private static func kids(_ e: AXUIElement) -> [AXUIElement] {
        var v: CFTypeRef?
        AXUIElementSetMessagingTimeout(e, 0.5)
        return AXUIElementCopyAttributeValue(e, kAXChildrenAttribute as CFString, &v) == .success ? (v as? [AXUIElement] ?? []) : []
    }
    private static func str(_ e: AXUIElement, _ a: String) -> String? {
        var v: CFTypeRef?
        return AXUIElementCopyAttributeValue(e, a as CFString, &v) == .success ? v as? String : nil
    }
    private static func point(_ e: AXUIElement, _ a: String) -> CGPoint? {
        var v: CFTypeRef?, p = CGPoint.zero
        guard AXUIElementCopyAttributeValue(e, a as CFString, &v) == .success, let v, CFGetTypeID(v) == AXValueGetTypeID() else { return nil }
        return AXValueGetValue(v as! AXValue, .cgPoint, &p) ? p : nil
    }
    private static func set(_ e: AXUIElement, _ a: String, _ p: CGPoint) {
        var p = p
        if let v = AXValueCreate(.cgPoint, &p) { AXUIElementSetAttributeValue(e, a as CFString, v) }
    }
    private static func set(_ e: AXUIElement, _ a: String, _ z: CGSize) {
        var z = z
        if let v = AXValueCreate(.cgSize, &z) { AXUIElementSetAttributeValue(e, a as CFString, v) }
    }
}

// 點音樂小卡：叫出在播的 app；瀏覽器（YouTube 之類）照歌名找到那個分頁切過去
enum PlayerFocus {
    static func run(_ m: NowPlaying) {
        let title = m.title.replacingOccurrences(of: "\\", with: "").replacingOccurrences(of: "\"", with: "")
        if webApp(m.app, m.title) { return }
        if !title.isEmpty, tab(m.app, title) { return }
        guard !m.app.isEmpty, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: m.app) else { return }
        let cfg = NSWorkspace.OpenConfiguration()
        cfg.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: cfg)
    }

    /// 從瀏覽器安裝的網頁 App（YouTube Music 這種）：歌是瀏覽器在播，但它有自己的 app（bundle id 是「瀏覽器.app.一串」）。
    /// 視窗標題有這首歌的那個優先；沒有的話，開著的網頁 App 只有一個就是它
    private static func webApp(_ bundle: String, _ title: String) -> Bool {
        guard !bundle.isEmpty, !bundle.contains(".app.") else { return false }
        let shims = NSWorkspace.shared.runningApplications.filter { ($0.bundleIdentifier ?? "").hasPrefix(bundle + ".app.") }
        guard !shims.isEmpty else { return false }
        let titled = title.isEmpty ? nil : shims.first { app in
            let ax = AXUIElementCreateApplication(app.processIdentifier)
            var v: CFTypeRef?
            guard AXUIElementCopyAttributeValue(ax, kAXWindowsAttribute as CFString, &v) == .success, let wins = v as? [AXUIElement] else { return false }
            return wins.contains { w in
                var t: CFTypeRef?
                return AXUIElementCopyAttributeValue(w, kAXTitleAttribute as CFString, &t) == .success && (t as? String)?.contains(title) == true
            }
        }
        guard let app = titled ?? (shims.count == 1 ? shims[0] : nil) else { return false }
        return app.activate()
    }

    private static func tab(_ bundle: String, _ title: String) -> Bool {
        guard AutomationAccess.browsers.contains(bundle), AutomationAccess.require(bundle) else { return false }
        if bundle != "com.apple.Safari" {
            return SessionFocus.okScript("""
            tell application id "\(bundle)"
                repeat with w in windows
                    set i to 0
                    repeat with t in tabs of w
                        set i to i + 1
                        if title of t contains "\(title)" then
                            set active tab index of w to i
                            set index of w to 1
                            activate
                            return "ok"
                        end if
                    end repeat
                end repeat
            end tell
            """)
        }
        if bundle == "com.apple.Safari" {
            return SessionFocus.okScript("""
            tell application "Safari"
                repeat with w in windows
                    repeat with t in tabs of w
                        if name of t contains "\(title)" then
                            set current tab of w to t
                            set index of w to 1
                            activate
                            return "ok"
                        end if
                    end repeat
                end repeat
            end tell
            """)
        }
        return false
    }
}
