import AppKit
import DeskCore
import SwiftUI

// 設定卡：第一次打開時島自己長出來，之後從分頁最右邊的齒輪進來。每個開關改了就存、馬上生效

final class SettingsUI: ObservableObject {
    @Published var recording = false          // 正在錄快捷鍵：下一個按鍵組合就是新的
    @Published var hookOn: Bool = { ClaudeHook.upgrade(); return ClaudeHook.installed() }()
    @Published var hookError: String?
    var editLayout: () -> Void = {}           // 「編輯版面」：回到某一頁進編輯
    var done: () -> Void = {}                 // 「完成」：收起卡片

    // 跨電腦同步（DeskCore/Sync）：同一個同步碼的電腦，金幣、收藏、房子、角色都一樣。
    // 島的卡片不能打字，所以同步碼走剪貼簿：產生的時候幫你複製好，另一台按「貼上同步碼」
    @Published var sync = Sync.State()
    @Published var syncNote: String?          // 剛剛那一下的結果（做不到的原因、已複製）
    @Published var syncBusy = false
    private var syncer: Sync? { DeskmatesLink.engine?.sync }

    /// 設定卡打開時叫：接上引擎的同步狀態
    func readSync() {
        guard let s = syncer else { return }
        // 同步自己變了樣（連不上了、對方比較新）：上一下按的結果讓位給現在的狀態
        s.onState = { [weak self, weak s] in
            guard let self, let s else { return }
            let now = s.state
            if !self.syncBusy, now.status != self.sync.status || now.on != self.sync.on { self.syncNote = nil }
            self.sync = now
        }
        sync = s.state
    }

    /// 同步碼是存檔的鑰匙：標成機密，剪貼簿紀錄（島自己的、別的管理員）不會記下來
    private func copy(_ text: String) -> Bool {
        let pb = NSPasteboard.general, secret = NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")
        pb.declareTypes([.string, secret], owner: nil)
        pb.setString("", forType: secret)
        return pb.setString(text, forType: .string)
    }

    private func ask(_ work: (Sync, @escaping (String?) -> Void) -> Void, done: @escaping () -> String?) {
        guard let s = syncer, !syncBusy else { return }
        syncBusy = true
        syncNote = nil
        work(s) { [weak self] err in
            guard let self else { return }
            self.syncBusy = false
            self.sync = s.state
            self.syncNote = err ?? done()
        }
    }

    func syncCreate() {
        ask({ $0.create($1) }) { [weak self] in
            guard let self, let code = self.sync.code else { return nil }
            return self.copy(code) ? L("同步碼複製好了：到另一台電腦貼上", "Sync code copied: paste it on your other computer")
                : L("同步開始了：按「複製同步碼」拿同步碼", "Syncing now: press Copy code to get the code")
        }
    }

    func syncPaste() {
        let text = NSPasteboard.general.string(forType: .string) ?? ""
        ask({ $0.join(text, $1) }) { L("連上了，進度換成同步碼那一份", "Connected: this Mac now has that save") }
    }

    func syncCopy() {
        guard let code = sync.code else { return }
        syncNote = copy(code) ? L("同步碼複製好了。它是存檔的鑰匙，不要給別人", "Sync code copied. It is the key to your save: keep it to yourself")
            : L("複製不了，再按一次", "Couldn't copy. Press it again")
    }

    func syncLeave() {
        syncer?.leave()
        sync = syncer?.state ?? sync
        syncNote = L("停止同步了，這台的進度留著", "Stopped syncing. This Mac keeps what it has")
    }

    var syncLine: String {
        if let syncNote { return syncNote }
        if syncBusy { return L("連線中…", "Connecting…") }
        guard sync.on else { return L("另一台有同步碼了？複製它，再按「貼上」（這台會換成那份進度）", "Have a code already? Copy it, then press Paste (this Mac takes that save)") }
        switch sync.status {
        case .offline: return L("連不上同步伺服器，等一下會再試", "Can't reach the sync server. Trying again later")
        case .newer: return L("另一台電腦的 Deskmates 比較新，先更新這一台", "Your other computer runs a newer Deskmates. Update this one")
        case .full: return L("存檔太大，同步不了", "The save is too big to sync")
        default: return L("同步中：每台的金幣、收藏、房子、角色都一樣", "Syncing: coins, collection, room and characters match everywhere")
        }
    }
}

struct SettingsPage: View {
    @ObservedObject var store: ConfigStore
    @ObservedObject var ui: SettingsUI

    var body: some View {
        HStack(alignment: .top, spacing: 22) {
            VStack(alignment: .leading, spacing: 8) {
                title("square.grid.2x2", L("要哪些功能", "Features"))
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible())], alignment: .leading, spacing: 6) {
                    toggle(L("截圖進托盤", "Screenshots to tray"), "camera.viewfinder", store.c.screenshotsToTray ?? true) { v in store.update { $0.screenshotsToTray = v } }
                    toggle(L("剪貼簿紀錄", "Clipboard history"), "doc.on.clipboard", (store.c.clipboardHistory ?? 8) > 0) { v in store.update { $0.clipboardHistory = v ? 8 : 0 } }
                    toggle(L("專注時小人安靜", "Quiet while focusing"), "moon.zzz.fill", store.c.pomodoroQuiet ?? true) { v in store.update { $0.pomodoroQuiet = v } }
                    toggle(L("Claude 狀態", "Claude status"), "sparkle", ui.hookOn) { v in
                        if let err = ClaudeHook.set(v) { ui.hookError = err } else { ui.hookError = nil; ui.hookOn = v }
                    }
                }
                if ui.sync.available {
                    HStack(spacing: 6) {
                        title("arrow.triangle.2.circlepath", L("跨電腦同步", "Sync"))
                        if ui.sync.on {
                            pill(L("複製同步碼", "Copy code"), false) { ui.syncCopy() }
                            pill(L("停止同步", "Stop"), false) { ui.syncLeave() }
                        } else {
                            pill(L("產生同步碼", "Make a code"), false) { ui.syncCreate() }
                            pill(L("貼上", "Paste"), false) { ui.syncPaste() }
                        }
                    }
                    .padding(.top, 4)
                    Text(ui.syncLine)
                        .font(.system(size: 11, design: .rounded))
                        .foregroundStyle(Palette.dim)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                // 版面跟功能分開：哪幾頁、每頁放什麼直接在卡片上排（Layout.swift）
                title("rectangle.3.group", L("版面", "Layout"))
                HStack(spacing: 8) {
                    pill(L("編輯版面", "Edit layout"), false) { ui.recording = false; ui.editLayout() }
                    Text(L("也可以長按卡片上任何一塊", "Or long-press anything on the card"))
                        .font(.system(size: 11, design: .rounded)).foregroundStyle(Palette.dim).lineLimit(1)
                }
                title("paintpalette.fill", L("主題色", "Theme colour"))
                HStack(spacing: 10) {
                    ForEach(Theme.all) { t in
                        let on = t.id == Theme.current.id
                        Button { store.update { $0.theme = t.id == Theme.all[0].id ? nil : t.id } } label: {
                            Circle().fill(t.light)
                                .frame(width: 20, height: 20)
                                .overlay(Circle().strokeBorder(Color.white, lineWidth: on ? 2 : 0).padding(-4))
                                .frame(width: 30, height: 28)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(PressScale(to: 0.88))
                        .help(t.name)
                    }
                }
                .animation(Motion.snap, value: store.c.theme)
                if store.broken {
                    Text(L("config.json 讀不懂：在這裡改的不會存（先修好那個檔）", "config.json has an error: changes here won't be saved until it's fixed"))
                        .font(.system(size: 11, design: .rounded)).foregroundStyle(Palette.red).lineLimit(2)
                }
                if let e = ui.hookError {
                    Text(e).font(.system(size: 11, design: .rounded)).foregroundStyle(Palette.red).lineLimit(2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            VStack(alignment: .leading, spacing: 10) {
                title("globe", L("語言", "Language"))
                HStack(spacing: 6) {
                    pill(L("跟系統", "System"), store.c.language == nil) { store.update { $0.language = nil } }
                    pill("中文", store.c.language == "zh") { store.update { $0.language = "zh" } }
                    pill("English", store.c.language == "en") { store.update { $0.language = "en" } }
                }
                title("capsule.fill", L("沒有瀏海的螢幕", "Screens without a notch"))
                HStack(spacing: 6) {
                    pill(L("島", "Island"), store.c.islandStyle != "notch") { store.update { $0.islandStyle = nil } }
                    pill(L("瀏海", "Notch"), store.c.islandStyle == "notch") { store.update { $0.islandStyle = "notch" } }
                }
                title("command", L("打開卡片的快捷鍵", "Shortcut to open the card"))
                HStack(spacing: 6) {
                    pill(ui.recording ? L("按下新的組合鍵…", "Press a new shortcut…") : HotKey.pretty(store.c.hotkey ?? "ctrl+option+space"), ui.recording) {
                        ui.recording.toggle()
                    }
                    if !(store.c.hotkey ?? "x").isEmpty {
                        pill(L("關掉", "Off"), false) { ui.recording = false; store.update { $0.hotkey = "" } }
                    }
                }
                Spacer(minLength: 0)
                HStack {
                    Text(L("細的設定在 ~/.deskmates/config.json", "More options in ~/.deskmates/config.json"))
                        .font(.system(size: 11, design: .rounded))
                        .foregroundStyle(Palette.dim)
                        .onTapGesture { NSWorkspace.shared.activateFileViewerSelecting([Config.file]) }
                    Spacer()
                    Button {
                        ui.recording = false
                        store.save()
                        ui.done()
                    } label: {
                        Text(L("完成", "Done"))
                            .font(.system(size: 14, weight: .bold, design: .rounded))
                            .foregroundStyle(.black)
                            .padding(.horizontal, 18)
                            .frame(height: 30)
                            .background(Capsule().fill(Palette.accentDeep))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .frame(width: 330, alignment: .leading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onAppear { ui.readSync() }
    }

    private func title(_ icon: String, _ t: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon).foregroundStyle(Palette.accentDeep)
            Text(t).foregroundStyle(Palette.dim)
        }
        .font(.system(size: 13, weight: .semibold, design: .rounded))
    }

    private func toggle(_ t: String, _ icon: String, _ on: Bool, _ set: @escaping (Bool) -> Void) -> some View {
        Button { set(!on) } label: {
            HStack(spacing: 8) {
                Image(systemName: on ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(on ? Palette.green : .white.opacity(0.5))
                Image(systemName: icon).foregroundStyle(.white.opacity(on ? 0.9 : 0.4)).frame(width: 18)
                Text(t).foregroundStyle(.white.opacity(on ? 0.95 : 0.5)).lineLimit(1)
                Spacer(minLength: 0)
            }
            .font(.system(size: 13, weight: .medium, design: .rounded))
            .padding(.horizontal, 10)
            .frame(height: 28)
            .background(Plate(radius: 9, lit: on))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func pill(_ t: String, _ on: Bool, _ tap: @escaping () -> Void) -> some View {
        Button(action: tap) {
            Text(t)
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .foregroundStyle(on ? Color.black : .white)
                .padding(.horizontal, 12)
                .frame(height: 26)
                .background(Capsule().fill(on ? Color.white.opacity(0.9) : Palette.chip))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 幫 Claude Code 裝 hook

// 改 ~/.claude/settings.json 的 hooks：打開＝加五個事件指到 app 裡的 claude-status.sh；關掉＝拿掉所有指到 claude-status.sh 的。
// 寫之前備份一份 settings.json.deskmates.bak
enum ClaudeHook {
    static let settings = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/settings.json")
    static let events: [(name: String, state: String, matcher: String)] = [
        ("UserPromptSubmit", "working", ""), ("PostToolUse", "working", ""),
        ("Notification", "waiting", "permission_prompt|elicitation_dialog"), ("Stop", "done", ""), ("SessionEnd", "end", ""),
    ]

    static var script: String? { Bundle.main.url(forResource: "claude-status", withExtension: "sh")?.path }

    // 島裡的引擎（DeskCore，聽 47321）也要收 Claude 的事件（hook 的 JSON 原樣轉過去）：島邊的 AI 小人、頭上說在做什麼都靠這個
    static let engineURL = "http://127.0.0.1:47321/event"
    static let engineEvents = ["SessionStart", "SessionEnd", "UserPromptSubmit", "PreToolUse", "PostToolUse", "PostToolUseFailure",
                               "PermissionRequest", "Notification", "Stop", "StopFailure", "SubagentStart", "SubagentStop", "PreCompact"]
    // 用 curl 送、送不到（島沒開、正在重開）就安靜跳過：http hook 連不上時 Claude Code 每次用工具都會印一行紅字
    static let engineCommand = "curl -s --connect-timeout 0.3 -m 1 -H 'Content-Type: application/json' --data-binary @- \(engineURL) >/dev/null 2>&1; exit 0"
    private static func oursHTTP(_ h: [String: Any]) -> Bool {
        ((h["type"] as? String) == "http" && (h["url"] as? String) == engineURL) || (h["command"] as? String) == engineCommand
    }

    /// 裝過舊版（只有 claude-status.sh、或舊的 http 寫法）的：補上送給引擎的那些。只補一次，之後使用者自己拿掉的不再寫回去
    private static let upgradeKey = "claudeHookEngineV2"
    /// 也補：指到的不是現在這個 app 裡的那支（app 搬過位置、改過名字，舊路徑的那支會不見）——重寫成現在的路徑
    static func upgrade() {
        guard installed(), !UserDefaults.standard.bool(forKey: upgradeKey) || pointsElsewhere() else { return }
        _ = set(true)
    }

    private static func pointsElsewhere() -> Bool {
        guard let path = script, let d = try? Data(contentsOf: settings),
              let root = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any], let hooks = root["hooks"] as? [String: Any] else { return false }
        let commands = hooks.values.compactMap { $0 as? [[String: Any]] }.joined()
            .compactMap { $0["hooks"] as? [[String: Any]] }.joined().compactMap { $0["command"] as? String }.filter(ours)
        return !commands.isEmpty && !commands.contains { $0.contains(path) }
    }

    static func installed() -> Bool {
        guard let d = try? Data(contentsOf: settings), let s = String(data: d, encoding: .utf8) else { return false }
        return ours(s)
    }

    /// 指到我們的 claude-status.sh（路徑最後一段剛好是這個名字；my-claude-status.sh 不算）
    private static func ours(_ cmd: String) -> Bool { cmd.range(of: #"(^|[/'"\s])claude-status\.sh"#, options: .regularExpression) != nil }

    /// 回錯誤原因；成功回 nil
    static func set(_ on: Bool) -> String? {
        if on && !hasJQ() { return L("要先裝 jq（brew install jq）", "Install jq first (brew install jq)") }
        guard on == false || script != nil else { return L("app 裡找不到 claude-status.sh（重編一次）", "claude-status.sh is missing from the app (rebuild)") }
        let fm = FileManager.default
        let target = settings.resolvingSymlinksInPath()   // dotfiles 連過來的：改真正那份，不把連結蓋成檔案
        let bad = L("~/.claude/settings.json 讀不懂，沒有改", "Couldn't read ~/.claude/settings.json; left it alone")
        var root: [String: Any] = [:]
        if fm.fileExists(atPath: target.path) {
            guard let d = try? Data(contentsOf: target), let j = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] else { return bad }
            root = j
            // 備份：先寫新的備份成功才換掉舊的
            let bak = settings.appendingPathExtension("deskmates.bak"), tmp = settings.appendingPathExtension("deskmates.bak.tmp")
            try? fm.removeItem(at: tmp)
            guard (try? fm.copyItem(at: target, to: tmp)) != nil else { return L("備份不了 settings.json，沒有改", "Couldn't back up settings.json; left it alone") }
            _ = try? fm.replaceItemAt(bak, withItemAt: tmp)
            if fm.fileExists(atPath: tmp.path) { try? fm.removeItem(at: bak); try? fm.moveItem(at: tmp, to: bak) }
        }
        if root["hooks"] != nil && !(root["hooks"] is [String: Any]) { return bad }
        var hooks = root["hooks"] as? [String: Any] ?? [:]
        // 先拿掉舊的（不管指到哪裡）；長得不一樣的整組原樣留著
        for (event, value) in hooks {
            guard var groups = value as? [[String: Any]] else { continue }
            groups = groups.compactMap { g in
                guard let list0 = g["hooks"] as? [[String: Any]] else { return g }
                var g = g
                let list = list0.filter { !ours(($0["command"] as? String) ?? "") && !oursHTTP($0) }
                if list.isEmpty && !list0.isEmpty { return nil }
                g["hooks"] = list
                return g
            }
            hooks[event] = groups.isEmpty ? nil : groups
        }
        if on, let path = script {
            let quoted = "'" + path.replacingOccurrences(of: "'", with: "'\\''") + "'"
            for e in events {
                var groups = hooks[e.name] as? [[String: Any]] ?? []
                groups.append(["matcher": e.matcher, "hooks": [["type": "command", "command": "bash \(quoted) \(e.state)"]]])
                hooks[e.name] = groups
            }
            for e in engineEvents {
                var groups = hooks[e] as? [[String: Any]] ?? []
                groups.append(["matcher": "", "hooks": [["type": "command", "command": engineCommand, "timeout": 2]]])
                hooks[e] = groups
            }
        }
        root["hooks"] = hooks.isEmpty ? nil : hooks
        do {
            let out = try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
            try fm.createDirectory(at: settings.deletingLastPathComponent(), withIntermediateDirectories: true)
            try out.write(to: target, options: .atomic)
        } catch {
            return L("寫不進 ~/.claude/settings.json", "Couldn't write ~/.claude/settings.json")
        }
        if on { UserDefaults.standard.set(true, forKey: upgradeKey) }   // 裝的就是新的，不用再補
        return nil
    }

    private static func hasJQ() -> Bool {
        ["/usr/bin/jq", "/opt/homebrew/bin/jq", "/usr/local/bin/jq"].contains { FileManager.default.isExecutableFile(atPath: $0) }
    }
}
