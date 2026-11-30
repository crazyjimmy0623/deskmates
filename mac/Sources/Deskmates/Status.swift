import AppKit
import IOKit.ps

// MARK: - Claude 狀態

// Claude Code 的 hooks 每個 session 寫一個檔：
// ~/.cache/claude-status/<session>，內容「狀態<TAB>時間<TAB>資料夾<TAB>在做什麼<TAB>來源<TAB>tty<TAB>app<TAB>在問什麼」，狀態是 working／waiting／done
// hook 在 repo 的 tools/claude-hooks/claude-status.sh
enum ClaudeState: Equatable {
    case waiting           // 等你回覆（最優先）
    case working
    case done              // 10 分鐘內做完的

    static let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".cache/claude-status")

    /// 每個 session：等你 → 做事中 → 剛做完，同狀態新的在前
    static func read(now: Date = Date()) -> [ClaudeSession] {
        let fm = FileManager.default
        guard let names = try? fm.contentsOfDirectory(atPath: dir.path) else { return [] }
        var list: [ClaudeSession] = []
        for n in names {
            guard let s = try? String(contentsOf: dir.appendingPathComponent(n), encoding: .utf8) else { continue }
            let f = s.trimmingCharacters(in: .newlines).split(separator: "\t", omittingEmptySubsequences: false)
            guard f.count >= 2, let ts = Double(f[1]), ts.isFinite else { continue }
            let age = now.timeIntervalSince1970 - ts
            if age > 12 * 3600 || age < -60 { continue }    // 當掉沒收尾的 session、時間怪的
            let state: ClaudeState
            switch f[0] {
            case "working": state = .working
            case "waiting": state = .waiting
            case "done": if age < 600 { state = .done } else { continue }
            default: continue
            }
            // 在做什麼（session 標題）；舊格式沒有就用資料夾名
            let title = [3, 2].lazy.filter { $0 < f.count && !f[$0].isEmpty }.map { String(f[$0]) }.first ?? "Claude"
            let field = { (i: Int) in i < f.count && f[i] != "-" ? String(f[i]) : "" }
            list.append(ClaudeSession(id: n, title: title, state: state, since: Date(timeIntervalSince1970: ts),
                                      tty: field(5), app: field(6), note: field(7), agent: field(8)))
        }
        list.sort { ($0.rank, $1.since, $0.id) < ($1.rank, $0.since, $1.id) }   // 同狀態新的在前，再照檔名，順序不跳
        return list
    }
}

struct ClaudeSession: Equatable, Identifiable {
    let id: String
    let title: String          // 在做什麼
    let state: ClaudeState
    let since: Date            // 進到這個狀態的時間
    var tty = ""               // 跑在哪個終端機（/dev/ttys001），點清單時跳過去
    var app = ""               // 終端機 app 的 bundle id
    var note = ""              // 等你時在問什麼（Notification hook 的那句）
    var agent = ""             // 哪個 AI（Deskmates status 回報的；Claude 的 hook 不寫＝Claude）

    var rank: Int {
        switch state {
        case .waiting: return 0
        case .working: return 1
        case .done: return 2
        }
    }

    var label: String {
        switch state {
        case .waiting: return L("等你回覆", "waiting")
        case .working: return L("做事中", "working")
        case .done: return L("做完了", "done")
        }
    }
}

// MARK: - 電池

struct Battery: Equatable {
    var percent: Int
    var charging: Bool      // 插著電（充電中或充飽）

    static func read() -> Battery? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for ps in list {
            guard let d = IOPSGetPowerSourceDescription(info, ps)?.takeUnretainedValue() as? [String: Any],
                  d[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  let cur = d[kIOPSCurrentCapacityKey] as? Int, let max = d[kIOPSMaxCapacityKey] as? Int, max > 0
            else { continue }
            let ac = d[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue
            return Battery(percent: Int((Double(cur) / Double(max) * 100).rounded()), charging: ac)
        }
        return nil
    }

    var symbol: String {
        if charging { return "battery.100percent.bolt" }
        switch percent {
        case ..<13: return "battery.0percent"
        case ..<38: return "battery.25percent"
        case ..<63: return "battery.50percent"
        case ..<88: return "battery.75percent"
        default: return "battery.100percent"
        }
    }
}

// MARK: - 所有裝置的電池（像系統的「電池」小工具）

// 這台 Mac，加上藍牙配件（AirPods 左右耳取低的那邊＋充電盒、滑鼠、鍵盤、觸控板、手把…）。
// 藍牙的從 system_profiler 讀（約 0.1 秒），放背景；沒連著的（AirPods 在盒子裡打開）只留 pmset 說現在在旁邊的，
// 充電中也看 pmset。iPhone、手錶、iPad 的電量 Mac 上讀不到（系統小工具那套 BatteryCenter 不給一般程式）
struct DeviceBattery: Equatable, Identifiable {
    var id: String
    var name: String
    var symbol: String
    var percent: Int
    var charging: Bool

    static func read() -> [DeviceBattery] {
        var out: [DeviceBattery] = []
        if let b = Battery.read() {
            out.append(DeviceBattery(id: "mac", name: "Mac", symbol: "laptopcomputer", percent: b.percent, charging: b.charging))
        }
        out += bluetooth()
        return out
    }

    /// 跑一個外部程式拿它印的字。最多等 timeout 秒：藍牙卡住時不回來的話，跟它排同一條佇列的音樂鍵、調音量也會一起卡死
    private static func run(_ path: String, _ args: [String], timeout: Double = 5) -> Data {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        // 字讀完、程式結束，兩件都等到才算好（只等其中一件的話，另一件卡住還是會卡死）
        final class Box: @unchecked Sendable { var data = Data() }
        let box = Box(), done = DispatchGroup(), exited = DispatchGroup()
        done.enter(); done.enter(); exited.enter()
        p.terminationHandler = { _ in done.leave(); exited.leave() }
        do { try p.run() } catch { done.leave(); done.leave(); exited.leave(); return Data() }    // 沒開起來：計數歸零（沒歸零就丟掉 group 會當掉）
        DispatchQueue.global(qos: .utility).async {
            box.data = pipe.fileHandleForReading.readDataToEndOfFile()
            done.leave()
        }
        if done.wait(timeout: .now() + timeout) == .timedOut {
            p.terminate()
            if exited.wait(timeout: .now() + 1) == .timedOut, p.isRunning { kill(p.processIdentifier, SIGKILL) }   // 叫不停就硬砍
            return Data()
        }
        return box.data
    }

    // pmset -g accps：「 -AirPods Pro (id=43652103)⇥100%; charging; ...」→ 名字：（幾 %、充電中？）
    private static func nearby() -> [String: (percent: Int, charging: Bool)] {
        let text = String(decoding: run("/usr/bin/pmset", ["-g", "accps"]), as: UTF8.self)
        var out: [String: (percent: Int, charging: Bool)] = [:]
        let re = try! NSRegularExpression(pattern: "^ -(.+?) \\(id=\\d+\\)\\t(\\d+)%; (\\w+)", options: .anchorsMatchLines)
        for m in re.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            guard let r1 = Range(m.range(at: 1), in: text), let r2 = Range(m.range(at: 2), in: text),
                  let r3 = Range(m.range(at: 3), in: text) else { continue }
            out[String(text[r1])] = (Int(text[r2]) ?? 0, text[r3] == "charging")
        }
        return out
    }

    private static func bluetooth() -> [DeviceBattery] {
        guard let j = try? JSONSerialization.jsonObject(with: run("/usr/sbin/system_profiler", ["SPBluetoothDataType", "-json"], timeout: 10)) as? [String: Any],
              let top = (j["SPBluetoothDataType"] as? [[String: Any]])?.first else { return [] }
        let near = nearby()
        let connected = top["device_connected"] as? [[String: Any]] ?? []
        let others = (top["device_not_connected"] as? [[String: Any]] ?? []).filter { $0.keys.contains { near[$0] != nil } }
        var out: [DeviceBattery] = []
        for (entry, isConnected) in connected.map({ ($0, true) }) + others.map({ ($0, false) }) {
            for (name, v) in entry {
                guard let d = v as? [String: Any] else { continue }
                let n = near[name]
                let charging = n?.charging ?? false
                let pct = { (k: String) -> Int? in
                    (d[k] as? NSNumber)?.intValue ?? (d[k] as? String).flatMap {
                        Int($0.replacingOccurrences(of: "%", with: "").trimmingCharacters(in: .whitespaces))
                    }
                }
                let kind = d["device_minorType"] as? String ?? ""
                let sym = symbol(name, kind)
                var main: Int?
                if let l = pct("device_batteryLevelLeft"), let r = pct("device_batteryLevelRight") {
                    main = min(l, r)
                } else {
                    main = pct("device_batteryLevelMain") ?? pct("device_batteryLevel") ?? pct("device_batteryLevelLeft") ?? pct("device_batteryLevelRight")
                }
                if !isConnected, let n { main = n.percent }      // 沒連著的 system_profiler 可能是舊的，看 pmset 現在的
                if let m = main ?? n?.percent {
                    out.append(DeviceBattery(id: name, name: name, symbol: sym, percent: m, charging: charging))
                }
                if let c = pct("device_batteryLevelCase") {
                    out.append(DeviceBattery(id: name + "-case", name: name + L(" 充電盒", " Case"), symbol: "airpods.chargingcase", percent: c, charging: false))
                }
            }
        }
        return out
    }

    private static func symbol(_ name: String, _ kind: String) -> String {
        let n = name.lowercased()
        if n.contains("airpods max") { return "airpodsmax" }
        if n.contains("airpods pro") { return "airpodspro" }
        if n.contains("airpods") { return "airpods" }
        switch kind.lowercased() {
        case "headphones", "headset": return "headphones"
        case "mouse": return "magicmouse"
        case "keyboard": return "keyboard"
        case "trackpad": return "rectangle.and.hand.point.up.left"
        case "gamepad", "joystick": return "gamecontroller"
        default: return "dot.radiowaves.left.and.right"
        }
    }
}

// MARK: - 跳到那個 Claude 的視窗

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
        guard AXIsProcessTrusted() else { return L("要先給 Deskmates 輔助使用權限", "Deskmates needs Accessibility permission first") }
        guard NSWorkspace.shared.urlForApplication(withBundleIdentifier: SessionFocus.ghostty) != nil else { return L("找不到 Ghostty", "Ghostty isn't installed") }
        let origin = CGDisplayBounds(display).origin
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
        if !title.isEmpty, tab(m.app, title) { return }
        guard !m.app.isEmpty, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: m.app) else { return }
        let cfg = NSWorkspace.OpenConfiguration()
        cfg.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: cfg)
    }

    private static func tab(_ bundle: String, _ title: String) -> Bool {
        let chromium = ["com.google.Chrome", "com.microsoft.edgemac", "com.brave.Browser", "company.thebrowser.Browser"]
        if chromium.contains(bundle) {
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
