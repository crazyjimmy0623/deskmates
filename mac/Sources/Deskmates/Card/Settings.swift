import AppKit
import DeskCore
import SwiftUI

// 設定卡：第一次打開時島自己長出來，之後從分頁最右邊的齒輪進來。每個開關改了就存、馬上生效。
// 每個功能自己的開關不在這裡，在它自己那一格上（FeatureChip）：截圖進托盤、剪貼簿紀錄在托盤，
// 專注時小人安靜在番茄鐘，Claude 狀態在 AI

final class SettingsUI: ObservableObject {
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
    var orb = false         // 拖曳模式：島是圓球，換成「圓球開啟方式」（島在哪個螢幕用不到）

    var body: some View {
        HStack(alignment: .top, spacing: 22) {
            VStack(alignment: .leading, spacing: 8) {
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
                    Text(ui.syncLine)
                        .font(.system(size: 11, design: .rounded))
                        .foregroundStyle(Palette.dim)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                // 接上哪些 AI：接上的，島才看得到它在做什麼、在不在等你
                title("sparkles", L("連接 AI", "Connect AI"))
                HStack(spacing: 8) {
                    pill("Claude Code", ui.hookOn) { ui.flipHook() }
                    ForEach(AgentHooks.Agent.allCases, id: \.self) { a in
                        pill(a.label, ui.agentsOn[a] ?? false) { ui.flipAgent(a) }
                    }
                }
                if let note = ui.hookError ?? ui.agentNote {
                    Text(note)
                        .font(.system(size: 11, design: .rounded))
                        .foregroundStyle(ui.hookError != nil ? Palette.red : Palette.dim)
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
                // 六個現成的，或在右邊那塊自己調：左右是顏色、上下是濃淡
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
                    HuePad(hex: store.c.theme.flatMap { $0.hasPrefix("#") ? $0 : nil }) { hex, done in
                        if done { store.update { $0.theme = hex } } else { store.preview { $0.theme = hex } }
                    }
                    .frame(width: 230, height: 44)
                    .padding(.leading, 4)
                    .help(L("自己調：左右選顏色，上下選濃淡", "Your own: left and right for the colour, up and down for how strong"))
                }
                .animation(Motion.snap, value: Theme.current.id)
                if store.broken {
                    Text(L("config.json 讀不懂：在這裡改的不會存（先修好那個檔）", "config.json has an error: changes here won't be saved until it's fixed"))
                        .font(.system(size: 11, design: .rounded)).foregroundStyle(Palette.red).lineLimit(2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            VStack(alignment: .leading, spacing: 10) {
              // 上面這段放不下時可以捲（跟 Windows 的右欄一樣），「完成」那一行固定在底下
              ScrollView(.vertical, showsIndicators: false) {
               VStack(alignment: .leading, spacing: 10) {
                title("globe", L("語言", "Language"))
                HStack(spacing: 6) {
                    pill(L("跟系統", "System"), store.c.language == nil) { store.update { $0.language = nil } }
                    pill("中文", store.c.language == "zh") { store.update { $0.language = "zh" } }
                    pill("English", store.c.language == "en") { store.update { $0.language = "en" } }
                }
                // 夥伴：關掉＝只用工具列（島邊、時間旁、圓球上不放小人，沒有夥伴頁和房間）。
                // 放右欄：左欄開了跨電腦同步就滿了
                title("person.2.fill", L("夥伴", "Mates"))
                HStack(spacing: 6) {
                    pill(L("顯示", "Show"), store.c.matesOn) { store.update { $0.mates = nil } }
                    pill(L("只用工具列", "Just the bar"), !store.c.matesOn) { store.update { $0.mates = false } }
                }
                .help(store.c.matesOn ? L("島邊走動的小人、夥伴頁和房間", "Mates by the island, the mates page and the room")
                      : L("島邊、時鐘旁和圓球上都不放小人，也沒有夥伴頁和房間", "No mates by the island, the clock or the ball; no mates page or room"))
                title("capsule.fill", L("沒有瀏海的螢幕", "Screens without a notch"))
                HStack(spacing: 6) {
                    pill(L("島", "Island"), store.c.islandStyle != "notch") { store.update { $0.islandStyle = nil } }
                    pill(L("瀏海", "Notch"), store.c.islandStyle == "notch") { store.update { $0.islandStyle = "notch" } }
                }
                if orb {
                    title("circle.fill", L("圓球開啟方式", "Open the ball"))
                    HStack(spacing: 6) {
                        pill(L("滑入即展開", "On hover"), store.c.orbTrigger != "click") { store.update { $0.orbTrigger = nil } }
                        pill(L("點一下", "Click"), store.c.orbTrigger == "click") { store.update { $0.orbTrigger = "click" } }
                    }
                    Text(L("按住圓球拖到別的地方；拖回螢幕頂端中間變回島。", "Drag the ball anywhere. Drop it at the top middle to make it the island again."))
                        .font(.system(size: 11)).foregroundStyle(.white.opacity(0.5))
                } else {
                    title("display", L("島在哪個螢幕", "Which screen"))
                    HStack(spacing: 6) {
                        pill(L("有瀏海的", "With notch"), store.c.islandScreen == nil) { store.update { $0.islandScreen = nil } }
                        pill(L("主螢幕", "Main"), store.c.islandScreen == "main") { store.update { $0.islandScreen = "main" } }
                        pill(L("跟著滑鼠", "Follow mouse"), store.c.islandScreen == "mouse") { store.update { $0.islandScreen = "mouse" } }
                    }
                }
                title("command", L("打開卡片的快捷鍵", "Shortcut to open the card"))
                HStack(spacing: 6) {
                    pill(ui.recording ? L("按下新的組合鍵…", "Press a new shortcut…") : HotKey.pretty(store.c.hotkeySpec), ui.recording) {
                        ui.recording.toggle()
                    }
                    if !(store.c.hotkey ?? "x").isEmpty {
                        pill(L("關掉", "Off"), false) { ui.recording = false; store.update { $0.hotkey = "" } }
                    }
                }
               }
               .frame(maxWidth: .infinity, alignment: .leading)
              }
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
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.white.opacity(hex == nil ? 0.15 : 0.9), lineWidth: hex == nil ? 1 : 1.5))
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
            .font(.system(size: 11, weight: .semibold, design: .rounded))
            .foregroundStyle(on ? Color.black : Color.white.opacity(0.6))
            .padding(.horizontal, 8)
            .frame(height: 20)
            .background(Capsule().fill(on ? Color.white.opacity(0.9) : Palette.chip))
            .contentShape(Capsule())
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
            Text(n).font(.system(size: 12, design: .rounded)).foregroundStyle(Palette.dim).lineLimit(2).fixedSize(horizontal: false, vertical: true)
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
                Text(L("現在沒有在做事", "Nothing running")).font(.system(size: 16, design: .rounded)).foregroundStyle(Palette.dim)
            } else {
                Text(L("Claude 狀態關著，島看不到 Claude 在做什麼", "Claude status is off, so the island can't see what Claude is doing"))
                    .font(.system(size: 13, design: .rounded)).foregroundStyle(Palette.dim).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                Button { ui.flipHook() } label: {
                    Text(L("打開", "Turn on"))
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 14)
                        .frame(height: 26)
                        .background(Capsule().fill(Palette.accentDeep))
                        .contentShape(Capsule())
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
            Text(e).font(.system(size: 12, design: .rounded)).foregroundStyle(Palette.red).lineLimit(2).fixedSize(horizontal: false, vertical: true)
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
