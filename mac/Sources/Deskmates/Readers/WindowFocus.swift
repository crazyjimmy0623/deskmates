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
        let pids = NSRunningApplication.runningApplications(withBundleIdentifier: bundle).map(\.processIdentifier)
        if bundle == ghostty, pids.count > 1 {       // 開著不只一份（TerminalApp.solo）：一份一份問，AppleScript 只問得到其中一份
            for pid in pids {
                if let i = GhosttyEvent.ttys(pid).firstIndex(of: safe) { return GhosttyEvent.focus(pid, terminal: i) }
            }
            return false
        }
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

/// Ghostty 開著兩份時，直接跟其中一份講話。AppleScript、JavaScript 都只認 app，就算給程序編號也會送到先開的那一份；
/// 自己組 Apple event 才指定得到程序。代碼照 Ghostty.sdef
enum GhosttyEvent {
    static func newWindow(_ pid: pid_t) -> Bool { send(pid, "Ghst", "NWin") != nil }

    /// 每個 terminal 的 tty，照順序
    static func ttys(_ pid: pid_t) -> [String] {
        var all = code("all ")
        guard let every = NSAppleEventDescriptor(descriptorType: code("abso"), data: Data(bytes: &all, count: 4)),
              let list = spec("Gtrm", "indx", every).flatMap({ spec("prop", "prop", NSAppleEventDescriptor(typeCode: code("Gtty")), of: $0) }),
              let out = send(pid, "core", "getd", list)?.paramDescriptor(forKeyword: code("----")), out.numberOfItems > 0 else { return [] }
        return (1...out.numberOfItems).map { out.atIndex($0)?.stringValue ?? "" }
    }

    static func focus(_ pid: pid_t, terminal i: Int) -> Bool {
        guard let t = spec("Gtrm", "indx", NSAppleEventDescriptor(int32: Int32(i + 1))), send(pid, "Ghst", "Fcus", t) != nil else { return false }
        NSRunningApplication(processIdentifier: pid)?.activate()
        return true
    }

    static func code(_ s: String) -> OSType { s.utf8.reduce(0) { $0 << 8 | OSType($1) } }

    /// 「誰的第幾個什麼」
    private static func spec(_ want: String, _ form: String, _ which: NSAppleEventDescriptor, of from: NSAppleEventDescriptor = .null()) -> NSAppleEventDescriptor? {
        let r = NSAppleEventDescriptor.record()
        r.setDescriptor(NSAppleEventDescriptor(typeCode: code(want)), forKeyword: code("want"))
        r.setDescriptor(NSAppleEventDescriptor(enumCode: code(form)), forKeyword: code("form"))
        r.setDescriptor(which, forKeyword: code("seld"))
        r.setDescriptor(from, forKeyword: code("from"))
        return r.coerce(toDescriptorType: code("obj "))
    }

    /// 送過去等回答；沒送到、它說有錯就是 nil
    private static func send(_ pid: pid_t, _ kind: String, _ id: String, _ direct: NSAppleEventDescriptor? = nil) -> NSAppleEventDescriptor? {
        let e = NSAppleEventDescriptor(eventClass: code(kind), eventID: code(id), targetDescriptor: NSAppleEventDescriptor(processIdentifier: pid), returnID: -1, transactionID: 0)
        if let direct { e.setParam(direct, forKeyword: code("----")) }
        guard let r = try? e.sendEvent(options: [.waitForReply], timeout: 4), (r.paramDescriptor(forKeyword: code("errn"))?.int32Value ?? 0) == 0 else { return nil }
        return r
    }
}

/// 認得的終端機，和叫它開一個新視窗的方法（它已經開著時；沒開就直接打開，用它自己開的第一個視窗）
struct TerminalApp {
    enum Way {
        case script(String)     // AppleScript 的一句，第一次系統會問要不要讓 Deskmates 控制它
        case link(String)       // 它自己的網址
        case fresh([String] = [])   // 再開一份（一個視窗一個程序的那種），帶這些參數
    }
    let id: String
    let way: Way
    /// 它現在的視窗是全螢幕、新視窗也會跟著變全螢幕（先在那個螢幕全螢幕，再退出來搬走，看起來一直閃）：
    /// 帶這些參數另外開一份，就直接是普通的視窗；那份的視窗都關掉後它自己結束
    var solo: [String]? = nil

    static let iterm = "com.googlecode.iterm2"
    /// 順序＝沒指定時先用誰：另外裝的優先，Mac 內建的一定有、放最後
    static let known = [
        TerminalApp(id: SessionFocus.ghostty, way: .script("new window"),                        // 要 1.4 以上
                    solo: ["--fullscreen=false", "--window-save-state=never", "--quit-after-last-window-closed=true"]),
        TerminalApp(id: iterm, way: .script("create window with default profile")),
        TerminalApp(id: "dev.warp.Warp-Stable", way: .link("warp://action/new_window")),
        TerminalApp(id: "com.github.wez.wezterm", way: .fresh()),                               // 它自己會交給原本那份開
        // kitty 關掉最後一個視窗也不會結束，每點一次 Dock 就多留一個：另外開的那份叫它關完就走
        TerminalApp(id: "net.kovidgoyal.kitty", way: .fresh(["-o", "macos_quit_when_last_window_closed=yes"])),
        TerminalApp(id: "org.alacritty", way: .fresh()),
        TerminalApp(id: "io.alacritty", way: .fresh()),                                           // Alacritty 以前的名字
        TerminalApp(id: SessionFocus.terminal, way: .script("do script \"\"")),
    ]
    static func find(_ id: String) -> TerminalApp? { known.first { $0.id == id } }
    static func url(_ id: String) -> URL? { NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) }
    static func installed() -> [String] { known.map(\.id).filter { url($0) != nil } }
}

// 開新終端：在指定螢幕開一個新桌面（指揮中心的「＋」）、切過去、開終端機的視窗填滿那個螢幕
// 指揮中心的畫面在 WindowManager 程序裡（macOS 15、26 還在 Dock 裡，識別碼 mc 的那一群）：每個螢幕一個群組（位置＝螢幕左上角），
// 最後一個子元件是空間列（桌面清單＋加入桌面按鈕）
enum NewTerminal {
    struct Target: Identifiable, Hashable { let id: CGDirectDisplayID; let label: String }

    /// 現在接著的螢幕，從左到右：捷徑那一格終端機的右鍵選單（Windows：src/main/shortcuts.js 的 places）
    static func targets() -> [Target] {
        let all = NSScreen.screens.sorted { ($0.frame.minX, -$0.frame.maxY) < ($1.frame.minX, -$1.frame.maxY) }
            .compactMap { s in displayID(s).map { (id: $0, name: s.localizedName, builtin: CGDisplayIsBuiltin($0) != 0) } }
        return zip(all, labels(all.map { ($0.name, $0.builtin) })).map { Target(id: $0.id, label: $1) }
    }
    /// 外接的不只一個才編號，不然兩個會長一樣
    static func labels(_ all: [(name: String, builtin: Bool)]) -> [String] {
        let several = all.filter { !$0.builtin }.count > 1
        var n = 0
        return all.map { d in
            if d.builtin { return L("開在內建螢幕", "Open on the built-in display") }
            n += 1
            let zh = several ? "螢幕 \(n)" : "外接螢幕", en = several ? "display \(n)" : "the external display"
            return L("開在\(zh)" + (d.name.isEmpty ? "" : "（\(d.name)）"), "Open on \(en)" + (d.name.isEmpty ? "" : " (\(d.name))"))
        }
    }

    // 在背景執行緒跑。中間哪一步做不到，至少把終端機叫到眼前，回傳要跟使用者說的話：
    // 開不了新桌面＝開在現在的桌面；沒允許控制它、它不聽＝切到它現在的視窗。
    // desktop 是 false：不開新桌面、不填滿，只在那個螢幕現在的桌面上多一個視窗（點拖進來的終端機捷徑）
    static func open(on display: CGDirectDisplayID, with id: String, desktop: Bool = true) -> String? {
        let name = AutomationAccess.name(id)
        guard let app = TerminalApp.find(id), let url = TerminalApp.url(id) else { return L("找不到這個終端機", "That terminal isn't installed") }
        let origin = CGDisplayBounds(display).origin
        if case .script = app.way, isRunning(id), !AutomationAccess.require(id) { bring(url); return nil }      // 怎麼允許由權限說明講
        let fresh = desktop && newDesktop(at: origin)
        if desktop { usleep(900_000) }   // 等切桌面（沒開成：關掉指揮中心）的動畫跑完
        let note = desktop && !fresh ? L("開不了新桌面，先開在現在的桌面", "Couldn't add a desktop, so it opened on this one") : nil
        // 終端機沒開：先開起來，用它自己開的第一個視窗；開著：叫它開新視窗。
        // 不先 activate：系統「切到有這個 app 視窗的空間」會把畫面拉回舊桌面
        let running = isRunning(id)
        let before = Set(windows(id).map { CFHash($0) })
        let config = NSWorkspace.OpenConfiguration()
        let mine = NSRunningApplication.runningApplications(withBundleIdentifier: id).map(\.processIdentifier)
        let calm = mine.first { !mainIsFull($0) }        // 有一份的視窗不是全螢幕：叫它開
        let pick = running && app.solo != nil && (calm == nil || mine.count > 1)      // 不能隨便叫一份開
        let asked = pick && calm.map(GhosttyEvent.newWindow) == true
        switch app.way {
        case _ where asked: break
        case _ where pick:
            config.createsNewApplicationInstance = true
            config.arguments = app.solo ?? []
            NSWorkspace.shared.openApplication(at: url, configuration: config)
        case .script(let line) where running:
            guard SessionFocus.okScript("tell application id \"\(id)\"\n\(line)\nreturn \"ok\"\nend tell") else {
                bring(url)
                return L("\(name) 沒有開新視窗，先切到它現在的視窗", "\(name) didn't open a new window, so here's the one it has")
            }
        case .link(let link) where running:
            guard let u = URL(string: link) else { return nil }
            NSWorkspace.shared.open([u], withApplicationAt: url, configuration: config)
        default:
            config.createsNewApplicationInstance = running
            if running, case .fresh(let args) = app.way { config.arguments = args }
            NSWorkspace.shared.openApplication(at: url, configuration: config)
        }
        var win: AXUIElement?
        for _ in 0..<(running && (asked || !pick) ? 30 : 60) {      // 剛打開的要久一點
            if let w = windows(id).first(where: { !before.contains(CFHash($0)) }) { win = w; break }
            usleep(100_000)
        }
        guard let win, let r = DispatchQueue.main.sync(execute: { fillRect(display) }) else {
            if fresh { return L("新桌面開好了，但沒抓到 \(name) 的視窗", "Desktop added, but the \(name) window didn't show up") }     // 這時切過去會被拉回舊桌面
            bring(url)
            return L("沒抓到 \(name) 的新視窗", "The new \(name) window didn't show up")
        }
        leaveFullScreen(win)
        // 先搬到那個螢幕再放大（跨螢幕時一次設大小會被原本的螢幕夾住）
        if let to = fresh ? r : place(rect(win), in: r) {
            set(win, kAXPositionAttribute, to.origin)
            set(win, kAXSizeAttribute, to.size)
            set(win, kAXPositionAttribute, to.origin)
        }
        AXUIElementPerformAction(win, kAXRaiseAction as CFString)
        AXUIElementSetAttributeValue(win, kAXMainAttribute as CFString, kCFBooleanTrue)
        var pid: pid_t = 0
        if AXUIElementGetPid(win, &pid) == .success { NSRunningApplication(processIdentifier: pid)?.activate() }   // 新視窗已經在最前面，不會被拉走
        return note
    }

    /// 切到它現在的視窗；一個視窗都沒有時它自己會開一個。跟在 Dock 點它一樣，不用任何權限
    private static func bring(_ url: URL) { NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration()) }

    /// 新視窗要不要搬：已經在那個螢幕上就不動（nil）；在別的螢幕就搬到中間，太大就縮到放得下
    static func place(_ w: CGRect, in r: CGRect) -> CGRect? {
        if r.contains(CGPoint(x: w.midX, y: w.midY)) { return nil }
        let size = CGSize(width: min(w.width, r.width), height: min(w.height, r.height))
        return CGRect(x: (r.midX - size.width / 2).rounded(), y: (r.midY - size.height / 2).rounded(), width: size.width, height: size.height)
    }

    /// 有的終端機（Ghostty）原本的視窗是全螢幕時，新視窗也會跟著全螢幕、自己跑到一個新桌面：先退出來才搬得動。
    /// 正在進全螢幕的動畫中叫它退沒有用，所以多試幾次
    private static func leaveFullScreen(_ w: AXUIElement) {
        var calm = 0
        for _ in 0..<30 {
            if isFull(w) { calm = 0; AXUIElementSetAttributeValue(w, "AXFullScreen" as CFString, kCFBooleanFalse) } else { calm += 1 }
            if calm >= 4 { return }      // 連續 0.4 秒都不是全螢幕：它沒有要進去，或已經退完
            usleep(100_000)
        }
    }

    private static func isFull(_ w: AXUIElement) -> Bool {
        var v: CFTypeRef?
        return AXUIElementCopyAttributeValue(w, "AXFullScreen" as CFString, &v) == .success && (v as? Bool) == true
    }

    /// 這一份的主視窗（新視窗會照它的樣子開）是不是全螢幕
    private static func mainIsFull(_ pid: pid_t) -> Bool {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.5)
        var v: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXMainWindowAttribute as CFString, &v) == .success, let v else { return false }
        return isFull(v as! AXUIElement)
    }

    private static func rect(_ w: AXUIElement) -> CGRect {
        func get(_ k: String, _ t: AXValueType, _ into: UnsafeMutableRawPointer) {
            var v: CFTypeRef?
            if AXUIElementCopyAttributeValue(w, k as CFString, &v) == .success, let v { AXValueGetValue(v as! AXValue, t, into) }
        }
        var p = CGPoint.zero, z = CGSize.zero
        get(kAXPositionAttribute, .cgPoint, &p)
        get(kAXSizeAttribute, .cgSize, &z)
        return CGRect(origin: p, size: z)
    }

    // 打開指揮中心 → 那個螢幕按「加入桌面」→ 按新出來的桌面（會切過去並關掉指揮中心）
    private static func newDesktop(at origin: CGPoint) -> Bool {
        guard let mc = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.exposelauncher") else { return false }
        NSWorkspace.shared.openApplication(at: mc, configuration: NSWorkspace.OpenConfiguration())
        var bar: AXUIElement?
        for _ in 0..<30 {   // 等指揮中心出來
            usleep(100_000)
            if let b = spaceBar(origin), addButton(b) != nil { bar = b; break }
        }
        guard let bar, let add = addButton(bar) else { escape(); return false }
        let old = Set(desktops(bar).compactMap { str($0, kAXTitleAttribute) })
        AXUIElementPerformAction(add, kAXPressAction as CFString)
        waitFresh: for _ in 0..<30 {   // 等新桌面出現在清單裡
            usleep(100_000)
            guard let b = spaceBar(origin) else { continue }
            // 新的排在最後。只有一個桌面時它就叫「桌面」，多了一個才變成「桌面 1」，所以從後面找
            if let fresh = desktops(b).last(where: { t in str(t, kAXTitleAttribute).map { !old.contains($0) } ?? false }) {
                usleep(300_000)
                if AXUIElementPerformAction(fresh, kAXPressAction as CFString) == .success { return true }
                break waitFresh
            }
        }
        escape()
        return false
    }

    private static func spaceBar(_ origin: CGPoint) -> AXUIElement? {
        func top(_ id: String) -> [AXUIElement] {
            NSRunningApplication.runningApplications(withBundleIdentifier: id).first.map { kids(AXUIElementCreateApplication($0.processIdentifier)) } ?? []
        }
        let displays = top("com.apple.WindowManager") + top("com.apple.dock").filter { str($0, kAXIdentifierAttribute) == "mc" }.flatMap(kids)
        for g in displays where point(g, kAXPositionAttribute).map({ abs($0.x - origin.x) < 2 && abs($0.y - origin.y) < 2 }) ?? false {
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

    private static func isRunning(_ id: String) -> Bool { !NSRunningApplication.runningApplications(withBundleIdentifier: id).isEmpty }

    /// 它現在所有的視窗（開了好幾份的都算）
    private static func windows(_ id: String) -> [AXUIElement] {
        NSRunningApplication.runningApplications(withBundleIdentifier: id).flatMap { app -> [AXUIElement] in
            var v: CFTypeRef?
            guard AXUIElementCopyAttributeValue(AXUIElementCreateApplication(app.processIdentifier), kAXWindowsAttribute as CFString, &v) == .success else { return [] }
            return v as? [AXUIElement] ?? []
        }
    }

    // 螢幕扣掉 Dock 的範圍，換成輔助使用座標（左上原點、往下為正，以主螢幕頂端為 0）
    private static func fillRect(_ display: CGDirectDisplayID) -> CGRect? {
        guard let s = NSScreen.screens.first(where: { displayID($0) == display }), let main = NSScreen.screens.first else { return nil }
        let v = s.visibleFrame
        return CGRect(x: v.minX, y: main.frame.maxY - v.maxY, width: v.width, height: v.height)
    }

    static func displayID(_ s: NSScreen) -> CGDirectDisplayID? {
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
