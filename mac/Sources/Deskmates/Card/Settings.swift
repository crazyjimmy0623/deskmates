import AppKit
import DeskCore
import SwiftUI

// 設定卡從分頁最右邊的齒輪進來。變更會立即儲存。
// 每個功能自己的開關不在這裡，在它自己那一格上（FeatureChip）：截圖進托盤、剪貼簿紀錄在托盤，
// 專注時小人安靜在番茄鐘，Claude 狀態在 AI

final class SettingsUI: ObservableObject {
    @Published var section = SettingsSection.general
    @Published var recording = false          // 正在錄快捷鍵：下一個按鍵組合就是新的
    @Published var hookOn: Bool = { ClaudeHook.upgrade(); return ClaudeHook.installed() }()
    @Published var hookError: String?
    /// Claude 狀態開或關（AI 那一格上的開關）：改 ~/.claude/settings.json 的 hook，改不了就留著原因
    func flipHook() {
        let v = !hookOn
        if let err = ClaudeHook.set(v) { hookError = err } else { hookError = nil; hookOn = v }
    }
    /// Codex、Antigravity 接上了沒（AgentHooks.swift）。裝過舊的 Python 那支、或 app 搬過位置的，先換成現在這個
    @Published var agentsOn: [AgentHooks.Agent: Bool] = {
        AgentHooks.upgrade()
        return Dictionary(uniqueKeysWithValues: AgentHooks.Agent.allCases.map { ($0, AgentHooks.installed($0)) })
    }()
    @Published var agentNote: String?
    func flipAgent(_ a: AgentHooks.Agent) {
        let v = !(agentsOn[a] ?? false)
        if let err = AgentHooks.set(a, v) { agentNote = err; return }
        agentsOn[a] = v
        agentNote = !v ? nil : a == .codex
            ? L("下次打開 Codex 時，它會問要不要信任新的 hook：在 /hooks 裡按信任", "Next time you open Codex it asks about the new hooks: trust them in /hooks")
            : L("重開 Antigravity 之後生效", "Takes effect after restarting Antigravity")
    }
    /// 開機時啟動（Core/LoginItem.swift）。讀到才畫；在系統設定也改得到，所以每次打開設定卡都重讀
    @Published var login: Bool?
    @Published var loginNote: String?
    func readLogin() {
        loginNote = nil
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let on = LoginItem.read().on
            DispatchQueue.main.async { if let self, self.login != on { self.login = on } }
        }
    }
    func setLogin(_ on: Bool) {
        guard login != on else { return }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let why = LoginItem.set(on), now = LoginItem.read().on
            DispatchQueue.main.async { self?.login = now; self?.loginNote = why }
        }
    }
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

enum SettingsSection: CaseIterable {
    case general, appearance, performance, connections, privacy, data

    var title: String {
        switch self {
        case .general: return L("一般", "General")
        case .appearance: return L("外觀與版面", "Appearance")
        case .performance: return L("效能", "Performance")
        case .connections: return L("連接與同步", "Connections")
        case .privacy: return L("系統權限", "Permissions")
        case .data: return L("資料管理", "Data")
        }
    }

    var icon: String {
        switch self {
        case .general: return "slider.horizontal.3"
        case .appearance: return "paintpalette.fill"
        case .performance: return "gauge.with.needle"
        case .connections: return "link"
        case .privacy: return "hand.raised.fill"
        case .data: return "externaldrive.fill"
        }
    }
}

struct SettingsPage: View {
    @ObservedObject var store: ConfigStore
    @ObservedObject var ui: SettingsUI
    @ObservedObject private var updates = UpdateCheck.shared   // 有新版本（App/UpdateCheck.swift）
    var orb = false

    var body: some View {
        HStack(spacing: 18) {
            VStack(spacing: 4) {
                ForEach(SettingsSection.allCases, id: \.self) { section in
                    let selected = section == ui.section
                    Button {
                        ui.recording = false
                        withAnimation(Motion.snap) { ui.section = section }
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: section.icon).frame(width: 20)
                            Text(section.title)
                            Spacer()
                            if section == .data, updates.newer != nil {
                                Circle().fill(Palette.accent).frame(width: 7, height: 7)   // 有新版本
                            }
                        }
                        .foregroundStyle(selected ? Palette.accent : Palette.label2)
                        .padding(.horizontal, 12).frame(height: 34)
                        .background(RoundedRectangle(cornerRadius: Radius.tile, style: .continuous).fill(selected ? Palette.accent.opacity(0.16) : .clear))
                        .contentShape(Rectangle())
                    }
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
                Spacer(minLength: 4)
                Button { NSApp.terminate(nil) } label: {
                    Label(L("結束 Deskmates", "Quit Deskmates"), systemImage: "power")
                        .foregroundStyle(Palette.label2).padding(.leading, 12)
                        .frame(maxWidth: .infinity, minHeight: 30, alignment: .leading)
                        .contentShape(Rectangle())
                }
            }
            .frame(width: 158)
            Divider()
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(ui.section.title).font(.ui(.head, true))
                    if ui.section == .data, let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String {
                        Text("Deskmates \(version)").foregroundStyle(Palette.label2)
                    }
                    Spacer()
                    Button {
                        ui.recording = false
                        store.save()
                        ui.done()
                    } label: {
                        Text(L("完成", "Done")).pill(.primary)
                    }
                }
                ScrollView(.vertical) {
                    VStack(alignment: .leading, spacing: 0) {
                        switch ui.section {
                        case .general: general
                        case .appearance: appearance
                        case .performance: performance
                        case .connections: connections
                        case .privacy: permissions
                        case .data: data
                        }
                        if store.broken {
                            note(L("無法讀取 config.json，修好前不會儲存變更。", "Fix config.json to save changes."), error: true)
                        }
                    }
                    .padding(.horizontal, 14).padding(.vertical, 4)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Plate(radius: 16))
                }
                .defaultScrollAnchor(ui.loginNote == nil ? nil : .bottom)      // 最下面那排多了一行說明：捲到看得見
                .id(ui.section)
                .transition(.opacity)
            }
        }
        .font(.ui(.body, true))
        .foregroundStyle(.white)
        .buttonStyle(.plain)
        .onAppear { ui.readSync(); ui.readLogin() }
    }

    private func row<Content: View>(_ icon: String, _ title: String, @ViewBuilder controls: () -> Content) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                label(icon, title).fixedSize()
                Spacer(minLength: 0)
                HStack(spacing: 6, content: controls).fixedSize()
            }
            VStack(alignment: .leading, spacing: 8) {
                label(icon, title)
                ScrollView(.horizontal, showsIndicators: false) { HStack(spacing: 6, content: controls) }
            }.padding(.vertical, 8)
        }
        .frame(minHeight: 46)
    }

    private func label(_ icon: String, _ title: String) -> some View {
        HStack(spacing: 9) {
            Image(systemName: icon).foregroundStyle(Palette.label2).frame(width: 20)
            Text(title)
        }
    }

    private func note(_ text: String, error: Bool = false) -> some View {
        Text(text).font(.ui(.small))
            .foregroundStyle(error ? Palette.red : Palette.label2)
            .fixedSize(horizontal: false, vertical: true).padding(.leading, 29).padding(.bottom, 9)
    }

    @ViewBuilder private var general: some View {
        row("globe", L("語言", "Language")) {
            pill(L("跟隨系統", "System"), store.c.language == nil) { store.update { $0.language = nil } }
            pill("中文", store.c.language == "zh") { store.update { $0.language = "zh" } }
            pill("English", store.c.language == "en") { store.update { $0.language = "en" } }
        }
        Divider()
        row("person.2.fill", L("夥伴與房間", "Mates and room")) {
            pill(L("顯示夥伴", "Show mates"), store.c.matesOn) { store.update { $0.mates = nil } }
            pill(L("只用工具列", "Bar only"), !store.c.matesOn) { store.update { $0.mates = false } }
        }
        Divider()
        if orb {
            row("circle.fill", L("展開圓球", "Open the ball")) {
                pill(L("滑入", "Hover"), store.c.orbTrigger != "click") { store.update { $0.orbTrigger = nil } }
                pill(L("點一下", "Click"), store.c.orbTrigger == "click") { store.update { $0.orbTrigger = "click" } }
            }.help(L("把圓球拖回螢幕頂端中央就能切回動態島。", "Drag to the top center to restore the island."))
        } else {
            row("display", L("動態島位置", "Island display")) {
                pill(L("有瀏海的螢幕", "With notch"), store.c.islandScreen == nil) { store.update { $0.islandScreen = nil } }
                pill(L("主螢幕", "Main"), store.c.islandScreen == "main") { store.update { $0.islandScreen = "main" } }
                pill(L("跟著滑鼠", "Follow pointer"), store.c.islandScreen == "mouse") { store.update { $0.islandScreen = "mouse" } }
            }
        }
        Divider()
        row("command", L("展開卡片", "Open the card")) {
            pill(ui.recording ? L("按下新的組合鍵…", "Press a shortcut…") :
                    store.c.hotkeySpec.isEmpty ? L("設定快捷鍵", "Set shortcut") : HotKey.pretty(store.c.hotkeySpec), ui.recording) {
                ui.recording.toggle()
            }
            if !store.c.hotkeySpec.isEmpty {
                pill(L("關閉快捷鍵", "Disable"), false) { ui.recording = false; store.update { $0.hotkey = "" } }
            }
        }
        if let on = ui.login {
            Divider()
            row("laptopcomputer", L("開機時啟動", "Open at login")) {
                pill(L("開啟", "On"), on) { ui.setLogin(true) }
                pill(L("關閉", "Off"), !on) { ui.setLogin(false) }
            }
            if let why = ui.loginNote { note(why) }
        }
    }

    // 房間一秒畫幾張：平常一個，用電池、有 App 全螢幕、離開電腦時各一個（RoomPlayer.rate；Windows：isle.js sections.performance）。
    // 放在副螢幕上看的人想要順，用筆電、邊玩遊戲的人想要省
    @ViewBuilder private var performance: some View {
        if store.c.matesOn {
            fpsRow("gauge.with.needle", L("房間流暢度", "Room frame rate"), \.roomFps, "60", ["30", "60", "max"])
            note(L("平常用這個；抓角色、蓋房子時一律跟螢幕一樣快。", "Used most of the time. Carrying a mate or building always runs as fast as the display."))
            Divider()
            fpsRow("battery.50percent", L("用電池時", "On battery"), \.roomFpsBattery, "30", Self.fpsAll)
            note(L("開著低電量模式也算。", "Low Power Mode counts too."))
            Divider()
            fpsRow("arrow.up.left.and.arrow.down.right", L("有 App 全螢幕時", "An app is full screen"), \.roomFpsFull, "60", Self.fpsAll)
            note(L("例如在另一個螢幕玩遊戲、看影片，或終端機開全螢幕。", "Like a game, a video or a full-screen terminal on another display."))
            Divider()
            fpsRow("zzz", L("離開電腦 5 分鐘", "Away for 5 minutes"), \.roomFpsAway, "30", Self.fpsAll)
            note(L("同時符合好幾種情況時用最低的那個。選暫停時，滑鼠移到房間上會先用 30 動。",
                   "When more than one applies, the lowest wins. Paused, the room still moves at 30 with the pointer on it."))
        } else {
            note(L("只用工具列時沒有房間。", "There is no room with the bar only."))
        }
    }

    private static let fpsAll = ["0", "30", "60", "max"]

    private func fpsRow(_ icon: String, _ title: String, _ key: WritableKeyPath<Config, String?>, _ usual: String, _ picks: [String]) -> some View {
        row(icon, title) {
            ForEach(picks, id: \.self) { p in
                pill(p == "0" ? L("暫停", "Pause") : p == "max" ? L("最高", "Max") : "\(p) FPS", (store.c[keyPath: key] ?? usual) == p) {
                    store.update { $0[keyPath: key] = p == usual ? nil : p }
                }
            }
        }
    }

    @ViewBuilder private var appearance: some View {
        row("rectangle.3.group", L("卡片與分頁", "Cards and tabs")) {
            pill(L("編輯版面", "Edit layout"), false) { ui.editLayout() }
        }
        Divider()
        row("capsule.fill", L("沒有瀏海的螢幕", "Displays without a notch")) {
            pill(L("動態島", "Island"), store.c.islandStyle != "notch") { store.update { $0.islandStyle = nil } }
            pill(L("瀏海", "Notch"), store.c.islandStyle == "notch") { store.update { $0.islandStyle = "notch" } }
        }
        Divider()
        // 桌布很亂時：玻璃上壓暗一點，字比較清楚
        row("circle.lefthalf.filled", L("卡片背景", "Card background")) {
            pill(L("清透", "Clear"), store.c.cardBack == nil) { store.update { $0.cardBack = nil } }
            pill(L("霧面", "Frosted"), store.c.cardBack == "frost") { store.update { $0.cardBack = "frost" } }
            pill(L("深色", "Dark"), store.c.cardBack == "dark") { store.update { $0.cardBack = "dark" } }
        }
        Divider()

        row("paintpalette.fill", L("主題色", "Theme color")) {
            ForEach(Theme.all) { t in
                let selected = t.id == Theme.current.id
                Button { store.update { $0.theme = t.id == Theme.all[0].id ? nil : t.id } } label: {
                    Circle().fill(t.light).frame(width: 20, height: 20)
                        .overlay(Circle().strokeBorder(Color.white, lineWidth: selected ? 2 : 0).padding(-4))
                        .frame(width: 32, height: 32).contentShape(Rectangle())
                }.help(t.name).accessibilityLabel(t.name)
            }
        }
        row("eyedropper", L("自訂顏色", "Custom color")) {
            HuePad(hex: store.c.theme.flatMap { $0.hasPrefix("#") ? $0 : nil }) { hex, done in
                if done { store.update { $0.theme = hex } } else { store.preview { $0.theme = hex } }
            }.frame(width: 224, height: 36)
        }
    }

    @ViewBuilder private var connections: some View {
        row("sparkles", L("顯示 AI 工作狀態", "AI activity")) {
            pill("Claude Code", ui.hookOn) { ui.flipHook() }
            ForEach(AgentHooks.Agent.allCases, id: \.self) { agent in
                pill(agent.label, ui.agentsOn[agent] ?? false) { ui.flipAgent(agent) }
            }
        }
        note(ui.hookError ?? ui.agentNote ?? L("點選要連接的工具，再點一次就能中斷連接。", "Click a tool to connect or disconnect it."), error: ui.hookError != nil)
        if ui.sync.available {
            Divider()
            row("arrow.triangle.2.circlepath", L("跨電腦同步", "Sync across computers")) {
                Group {
                    if ui.sync.on {
                        pill(L("複製同步碼", "Copy code"), false) { ui.syncCopy() }
                        pill(L("停止同步", "Stop syncing"), false) { ui.syncLeave() }
                    } else {
                        pill(L("產生同步碼", "Create code"), false) { ui.syncCreate() }
                        pill(L("貼上同步碼", "Paste code"), false) { ui.syncPaste() }
                    }
                }.disabled(ui.syncBusy)
            }
            note(ui.syncLine)
        }
    }

    @ViewBuilder private var permissions: some View {
        TimelineView(.periodic(from: .now, by: 2)) { _ in
            VStack(spacing: 0) {
                permission("accessibility", L("輔助使用", "Accessibility"), .accessibility, AXIsProcessTrusted())
                Divider()
                permission("slider.horizontal.3", L("自動化", "Automation"), .automation, nil)
                Divider()
                permission("viewfinder", L("螢幕錄製", "Screen Recording"), .screenRecording, CGPreflightScreenCaptureAccess())
            }
        }
        Divider()
        row("list.number", L("權限設定精靈", "Permission setup")) {
            pill(L("重新執行", "Run again"), false) { ui.done(); PermissionGuide.shared.begin() }
        }
        Divider()
        row("arrow.counterclockwise", L("重設所有權限", "Reset all permissions")) {
            pill(L("重設…", "Reset…"), false) { ui.done(); PermissionReset.all.confirmAndRestart() }
        }
    }

    private func permission(_ icon: String, _ name: String, _ pane: PrivacySettings.Pane, _ granted: Bool?) -> some View {
        row(icon, name) {
            Text(granted.map { $0 ? L("已允許", "Allowed") : L("未允許", "Not allowed") } ?? L("依 App 設定", "Per app"))
                .foregroundStyle(granted == true ? Palette.green : Palette.label2).padding(.trailing, 6)
            pill(L("管理", "Manage"), false) { ui.done(); PrivacySettings.open(pane) }
        }
    }

    @ViewBuilder private var data: some View {
        if let r = updates.newer {
            row("arrow.down.circle", L("有新版本 \(r.version)", "Version \(r.version) is out")) {
                if case .working = updates.stage {
                    Text(UpdateSay.now(updates)?.text ?? "").monospacedDigit().foregroundStyle(Palette.label2)
                } else {
                    pill(updates.byHand ? L("下載", "Download") : L("更新並重新啟動", "Update & Restart"), true) { updates.go() }
                }
                pill(L("更新內容", "What’s New"), false) { NSWorkspace.shared.open(r.page) }
            }
            if updates.byHand { note(L("打開下載好的 dmg，先結束 Deskmates，再把新的拖進「應用程式」取代舊的。新版第一次打開時，可能要再允許一次權限。",
                   "Open the downloaded dmg, quit Deskmates, then drag the new one into Applications to replace the old one. The first time it opens, it may ask for its permissions again.")) }
            Divider()
        }
        // 開發者測試：`defaults write com.crazyjimmy0623.deskmates devTools -bool true` 才出現（Windows：設定檔的 devTools）
        if UserDefaults.standard.bool(forKey: "devTools") {
            row("ladybug", L("開發者測試", "Developer test")) {
                pill(L("來一隻蟲", "Send a bug"), false) { DeskmatesLink.engine?.fx.test("bug") }
                pill(L("送個包裹", "Send a parcel"), false) { DeskmatesLink.engine?.fx.test("chest") }
            }
            Divider()
        }
        row("folder", L("在 Finder 顯示", "Reveal in Finder")) {
            pill("Deskmates.app", false) { NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL]) }
            pill("config.json", false) {
                store.save()
                NSWorkspace.shared.activateFileViewerSelecting([Config.file])
            }
        }
        Divider()
        row("arrow.counterclockwise", L("恢復初始設定", "Reset Deskmates")) {
            pill(L("選擇保留項目", "Choose what to keep"), false) { manage(.reset) }
        }
        Divider()
        row("trash", L("解除安裝", "Uninstall")) {
            pill(L("解除安裝 Deskmates…", "Uninstall Deskmates…"), false) { manage(.uninstall) }
        }
        note(L("下一步可選擇保留存檔和桌布。雲端存檔不受影響。", "Choose what to keep before confirming. Cloud saves are unaffected."))
    }

    private func manage(_ mode: MaintenanceMode) {
        ui.done()
        MaintenanceGuide.shared.show(mode)
    }

    private func pill(_ title: String, _ on: Bool, _ tap: @escaping () -> Void) -> some View {
        Button(action: tap) {
            Text(title).pill(on: on)
        }
    }
}

/// 自己調主題色的那一塊：左右是顏色（彩虹），上下是濃淡（上面淡、下面濃），亮度固定最亮（上面放黑字看得清楚）。
/// 按著拖，畫面馬上跟著換；放開（done）才存檔
struct HuePad: View {
    let hex: String?                            // 現在的主題色是自己調的才有：畫出那顆圓點
    let pick: (_ hex: String, _ done: Bool) -> Void
    static let strength = 0.2...0.85            // 濃淡的範圍：太淡看不出顏色，太濃放黑字不好讀
    /// 上次按在哪（0…1）、按出哪個顏色：圓點留在那裡。顏色存成 #rrggbb 再算回位置會差一點，最右邊的紅還會跳回最左邊
    private static var pressed: (hex: String, at: CGPoint)?

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .topLeading) {
                LinearGradient(colors: (0...6).map { Color(hue: Double($0) / 6, saturation: 1, brightness: 1) }, startPoint: .leading, endPoint: .trailing)
                // 亮度最亮時，淡＝往白色靠：蓋一層上面比較白的
                LinearGradient(colors: [Color.white.opacity(1 - Self.strength.lowerBound), Color.white.opacity(1 - Self.strength.upperBound)], startPoint: .top, endPoint: .bottom)
                if let hex {
                    let at = Self.pressed.flatMap { $0.hex == hex ? $0.at : nil } ?? Self.place(of: hex)
                    Circle().fill(Theme.custom(hex).light)
                        .frame(width: 14, height: 14)
                        .overlay(Circle().strokeBorder(Color.white, lineWidth: 2))
                        .shadow(color: .black.opacity(0.5), radius: 2)
                        .position(x: min(max(7, at.x * g.size.width), g.size.width - 7), y: min(max(7, at.y * g.size.height), g.size.height - 7))
                        .allowsHitTesting(false)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: Radius.thumb, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Radius.thumb, style: .continuous).strokeBorder(Color.white.opacity(hex == nil ? 0.15 : 0.9), lineWidth: hex == nil ? 1 : 1.5))
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { pick(Self.press($0.location, in: g.size), false) }
                .onEnded { pick(Self.press($0.location, in: g.size), true) })
        }
    }

    private static func press(_ p: CGPoint, in size: CGSize) -> String {
        let at = CGPoint(x: min(max(0, p.x / max(1, size.width)), 1), y: min(max(0, p.y / max(1, size.height)), 1))
        let hex = color(at: at)
        pressed = (hex, at)
        return hex
    }

    /// 那個位置（0…1）是什麼顏色
    static func color(at p: CGPoint) -> String {
        Theme.hex(hue: min(p.x, 0.999), saturation: strength.lowerBound + (strength.upperBound - strength.lowerBound) * p.y)
    }

    /// 那個顏色在哪（0…1）：重開之後、設定檔自己寫的顏色
    static func place(of hex: String) -> CGPoint {
        let c = Theme.hsb(hex)
        return CGPoint(x: c.h, y: (min(max(c.s, strength.lowerBound), strength.upperBound) - strength.lowerBound) / (strength.upperBound - strength.lowerBound))
    }
}

/// 一個功能自己的小開關，放在它自己那一格上：亮著＝開，按一下換
struct FeatureChip: View {
    let icon: String
    var title: String? = nil
    let on: Bool
    let tip: String
    let flip: () -> Void

    var body: some View {
        Button(action: flip) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                if let title { Text(title).lineLimit(1) }
            }
            .fixedSize()
            .pill(on: on, small: true)
        }
        .buttonStyle(PressScale())
        .animation(Motion.snap, value: on)
        .help(tip)
    }
}

/// AI 那一格上的「Claude 狀態」開關（開＝幫 Claude Code 裝 hook，島才知道每個 Claude 在做什麼）
struct ClaudeHookChip: View {
    @ObservedObject var ui: SettingsUI
    var compact = false
    var short = false        // 旁邊還有 Codex、Antigravity 時寫短一點

    var body: some View {
        FeatureChip(icon: "dot.radiowaves.left.and.right", title: compact ? nil : short ? "Claude" : L("Claude 狀態", "Claude status"), on: ui.hookOn,
                    tip: ui.hookOn ? L("島看得到每個 Claude 在做什麼。按一下關掉", "The island shows what each Claude is doing. Click to turn off")
                        : L("關著：島看不到 Claude 在做什麼。按一下打開", "Off: the island can't see what Claude is doing. Click to turn on")) { ui.flipHook() }
    }
}

/// AI 那一格上的 Codex、Antigravity 開關（開＝幫它裝 hook）
struct AgentHookChip: View {
    @ObservedObject var ui: SettingsUI
    let agent: AgentHooks.Agent
    var short = false

    var body: some View {
        let on = ui.agentsOn[agent] ?? false
        FeatureChip(icon: "dot.radiowaves.left.and.right", title: short ? (agent == .codex ? "Codex" : "Agy") : L("\(agent.label) 狀態", "\(agent.label) status"), on: on,
                    tip: on ? L("島看得到 \(agent.label) 在做什麼。按一下關掉", "The island shows what \(agent.label) is doing. Click to turn off")
                        : L("關著：島看不到 \(agent.label) 在做什麼。按一下打開", "Off: the island can't see what \(agent.label) is doing. Click to turn on")) { ui.flipAgent(agent) }
    }
}

/// 剛接上 Codex、Antigravity 時的提醒（Codex 要在 /hooks 信任），或改不了的原因
struct AgentNoteLine: View {
    @ObservedObject var ui: SettingsUI
    var body: some View {
        if let n = ui.agentNote {
            Text(n).font(.ui(.small)).foregroundStyle(Palette.label2).lineLimit(2).fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// AI 那一格標題上按右鍵：窄的時候標題那排放不下開關，從這裡關
struct ClaudeHookMenu: View {
    @ObservedObject var ui: SettingsUI
    var body: some View {
        Button(ui.hookOn ? L("關掉 Claude 狀態", "Turn Claude status off") : L("打開 Claude 狀態", "Turn Claude status on")) { ui.flipHook() }
        ForEach(AgentHooks.Agent.allCases, id: \.self) { a in
            Button((ui.agentsOn[a] ?? false) ? L("關掉 \(a.label) 狀態", "Turn \(a.label) status off") : L("打開 \(a.label) 狀態", "Turn \(a.label) status on")) { ui.flipAgent(a) }
        }
    }
}

/// AI 那一格沒有人在做事時的那句話。Claude 狀態關著：說關著，旁邊一顆「打開」；開不起來：說原因
struct ClaudeIdleLine: View {
    @ObservedObject var ui: SettingsUI

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if ui.hookOn {
                Text(L("現在沒有在做事", "Nothing running")).font(.ui(.sub)).foregroundStyle(Palette.label2)
            } else {
                Text(L("Claude 狀態關著，島看不到 Claude 在做什麼", "Claude status is off, so the island can't see what Claude is doing"))
                    .font(.ui(.body)).foregroundStyle(Palette.label2).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                Button { ui.flipHook() } label: {
                    Text(L("打開", "Turn on")).pill(.primary)
                }
                .buttonStyle(PressScale())
            }
        }
    }
}

/// Claude 狀態開不起來、關不掉的原因。放在 AI 那一格標題下面：有人在做事的時候也看得到
struct ClaudeHookError: View {
    @ObservedObject var ui: SettingsUI
    var body: some View {
        if let e = ui.hookError {
            Text(e).font(.ui(.body)).foregroundStyle(Palette.red).lineLimit(2).fixedSize(horizontal: false, vertical: true)
        }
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
    static let engineURL = "http://127.0.0.1:\(EventServer.port)/event"
    static let engineEvents = ["SessionStart", "SessionEnd", "UserPromptSubmit", "PreToolUse", "PostToolUse", "PostToolUseFailure",
                               "PermissionRequest", "Notification", "Stop", "StopFailure", "SubagentStart", "SubagentStop", "PreCompact"]
    // 用 curl 送、送不到（島沒開、正在重開）就安靜跳過：http hook 連不上時 Claude Code 每次用工具都會印一行紅字
    static let engineCommand = "curl -s --connect-timeout 0.3 -m 1 -H 'Content-Type: application/json' --data-binary @- \(engineURL) >/dev/null 2>&1; exit 0"
    private static func oursHTTP(_ h: [String: Any]) -> Bool {
        ((h["type"] as? String) == "http" && (h["url"] as? String) == engineURL) || (h["command"] as? String) == engineCommand
    }

    /// 裝過舊版（只有 claude-status.sh、或舊的 http 寫法）的：補上送給引擎的那些。只補一次，之後使用者自己拿掉的不再寫回去
    private static let upgradeKey = "claudeHookEngineV2"
    /// 也補：舊的、app 不在時會報錯的寫法（loud）。也補：指到的不是現在這個 app 裡的那支（app 搬過位置、改過名字，舊路徑的那支會不見）——重寫成現在的路徑
    static func upgrade() {
        guard installed(), !UserDefaults.standard.bool(forKey: upgradeKey) || pointsElsewhere() || loud() else { return }
        _ = set(true)
    }

    private static func pointsElsewhere() -> Bool {
        guard let path = script, let d = try? Data(contentsOf: settings),
              let root = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any], let hooks = root["hooks"] as? [String: Any] else { return false }
        let commands = hooks.values.compactMap { $0 as? [[String: Any]] }.joined()
            .compactMap { $0["hooks"] as? [[String: Any]] }.joined().compactMap { $0["command"] as? String }.filter(ours)
        return !commands.isEmpty && !commands.contains { $0.contains(path) }
    }

    /// 舊的寫法（直接 bash 那支，沒有 exit 0）：app 不在時每次用工具都報錯，重寫成安靜的
    private static func loud() -> Bool {
        guard let d = try? Data(contentsOf: settings), let root = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any],
              let hooks = root["hooks"] as? [String: Any] else { return false }
        return hooks.values.compactMap { $0 as? [[String: Any]] }.joined()
            .compactMap { $0["hooks"] as? [[String: Any]] }.joined().compactMap { $0["command"] as? String }
            .contains { ours($0) && !$0.hasSuffix("exit 0") }
    }

    static func installed() -> Bool {
        guard let d = try? Data(contentsOf: settings), let s = String(data: d, encoding: .utf8) else { return false }
        return ours(s)
    }

    static func disconnectForRemoval() -> String? {
        guard FileManager.default.fileExists(atPath: settings.path) else { return nil }
        guard let data = try? Data(contentsOf: settings),
              let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            return L("無法讀取 Claude 的設定。", "Could not read Claude settings.")
        }
        let events = root["hooks"] as? [String: Any] ?? [:]
        let handlers = events.values.compactMap { $0 as? [[String: Any]] }.joined()
            .compactMap { $0["hooks"] as? [[String: Any]] }.joined()
        guard handlers.contains(where: isDeskmatesHook) else { return nil }
        return set(false, removingApp: true)
    }

    static func isDeskmatesHook(_ hook: [String: Any]) -> Bool {
        if oursHTTP(hook) { return true }
        guard let command = hook["command"] as? String else { return false }
        return ["Deskmates", "KnightNotch", "BunbunNotch"].contains {
            command.contains("/" + $0 + ".app/Contents/Resources/claude-status.sh")
        }
    }

    /// 指到我們的 claude-status.sh（路徑最後一段剛好是這個名字；my-claude-status.sh 不算）
    private static func ours(_ cmd: String) -> Bool { cmd.range(of: #"(^|[/'"\s])claude-status\.sh"#, options: .regularExpression) != nil }

    /// 回錯誤原因；成功回 nil
    static func set(_ on: Bool, removingApp: Bool = false) -> String? {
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
                let list = list0.filter {
                    if removingApp { return !isDeskmatesHook($0) }
                    return !ours(($0["command"] as? String) ?? "") && !oursHTTP($0)
                }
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
                groups.append(["matcher": e.matcher, "hooks": [["type": "command", "command": statusCommand(quoted, e.state)]]])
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

    /// 叫 app 裡的 claude-status.sh。那支不在（app 正在換新版、被丟進垃圾桶、搬走了）或出錯也安靜結束：
    /// hook 回非 0 時 Claude Code 每用一次工具都會印「hook failed」
    static func statusCommand(_ quoted: String, _ state: String) -> String {
        "[ -f \(quoted) ] && bash \(quoted) \(state) 2>/dev/null; exit 0"
    }

    private static func hasJQ() -> Bool {
        ["/usr/bin/jq", "/opt/homebrew/bin/jq", "/usr/local/bin/jq"].contains { FileManager.default.isExecutableFile(atPath: $0) }
    }
}
