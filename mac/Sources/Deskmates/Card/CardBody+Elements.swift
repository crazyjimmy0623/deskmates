import AppKit
import ApplicationServices
import IOKit.ps
import SwiftUI
import UniformTypeIdentifiers
import Combine

// CardBody 的每個元素的畫面：音樂、電量、時鐘、AI 清單
extension CardBody {
    // 正在播的歌：封面、歌名、歌手，上一首／播放暫停／下一首（系統的「正在播放」，哪個 app 在播都能控制）
    func musicView(_ m: NowPlaying) -> some View {
        HStack(spacing: 14) {
            ZStack(alignment: .bottomTrailing) {
                ZStack {
                    LinearGradient(colors: [Palette.accentDeep.opacity(0.7), Palette.red.opacity(0.4)], startPoint: .topLeading, endPoint: .bottomTrailing)
                    if let a = s.artwork {
                        Image(nsImage: a).resizable().aspectRatio(contentMode: .fill)
                            .id(ObjectIdentifier(a))
                            .transition(.opacity)
                    } else {
                        Image(systemName: "music.note").font(.system(size: 36, weight: .semibold)).foregroundStyle(.white.opacity(0.85))
                    }
                }
                .frame(width: 112, height: 112)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .animation(.easeInOut(duration: 0.35), value: s.artwork)
                .contentShape(Rectangle())
                .onTapGesture { live { s.openPlayer(m) } }
                .help(L("跳到在播的地方", "Go to what's playing"))
                if let icon = appIcon(m.app) {          // 在播的 app（像系統的「正在播放」）
                    Image(nsImage: icon).resizable().frame(width: 30, height: 30).offset(x: 6, y: 6)
                        .shadow(color: .black.opacity(0.5), radius: 3)
                }
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(m.title)
                    .font(.system(size: 17, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .contentTransition(.opacity)
                    .animation(.easeInOut(duration: 0.3), value: m.title)
                    .contentShape(Rectangle())
                    .onTapGesture { live { s.openPlayer(m) } }
                Text(m.artist)
                    .font(.system(size: 14, design: .rounded))
                    .foregroundStyle(Palette.dim)
                    .lineLimit(1)
                    .contentTransition(.opacity)
                    .animation(.easeInOut(duration: 0.3), value: m.artist)
                    .contentShape(Rectangle())
                    .onTapGesture { live { s.openPlayer(m) } }
                Spacer(minLength: 0)
                if m.duration > 0 { progress(m) }
                HStack(spacing: 16) {
                    mediaButton("backward.fill", 16) { MediaControl.send(.previous) }
                    mediaButton(m.playing ? "pause.fill" : "play.fill", 24) { MediaControl.send(.toggle) }
                    mediaButton("forward.fill", 16) { MediaControl.send(.next) }
                }
            }
            .frame(maxHeight: 112)
        }
        .frame(maxHeight: .infinity)
    }

    // 進度條：播到哪、全長（每秒走一格）。點或拖到哪就跳到哪（上下多留一點好點）；
    // 按著的時候條變粗變亮、跟著手指，時間也跟著變，放開才真的跳
    func progress(_ m: NowPlaying) -> some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            let held = s.scrub != nil && m.duration > 0
            let pos = held ? s.scrub! * m.duration : m.position(at: ctx.date)
            VStack(spacing: 2) {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(held ? 0.26 : 0.18))
                        Capsule().fill(Color.white.opacity(held ? 1 : 0.9)).frame(width: geo.size.width * CGFloat(min(max(pos / max(m.duration, 0.001), 0), 1)))
                            // 平常一秒一秒順順地走；拖著的時候直接跟手；自己拖進度的那一下快快到位
                            .animation(held ? nil : s.seekTarget.map { Date().timeIntervalSince($0.1) < 1.2 } == true ? Motion.snap : .linear(duration: 1), value: pos)
                    }
                    .frame(height: held ? 7 : 4)
                    .animation(Motion.press, value: held)
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0)
                        .onChanged { v in
                            guard m.duration > 0 else { return }
                            s.scrub = Double(min(max(v.location.x / max(geo.size.width, 1), 0), 1))
                        }
                        .onEnded { v in
                            s.scrub = nil
                            let t = Double(min(max(v.location.x / max(geo.size.width, 1), 0), 1)) * m.duration
                            seek(m, to: t)
                        })
                }
                .frame(height: 14)
                HStack {
                    Text(clock(pos))
                    Spacer()
                    Text("-" + clock(max(0, m.duration - pos)))
                }
                .font(.system(size: 10, weight: .medium, design: .rounded))
                .foregroundStyle(held ? Color.white.opacity(0.85) : Palette.dim)
                .monospacedDigit()
            }
        }
    }

    func seek(_ m: NowPlaying, to t: Double) {
        var n = m                     // 畫面先跳過去，再去讀真的
        n.elapsed = t
        n.stamp = Date()
        s.music = n
        s.seekTarget = (n, Date())
        DispatchQueue.global(qos: .userInitiated).async {
            MediaControl.seek(to: t, app: m.app)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { s.refreshMusic() }
        }
    }

    func clock(_ t: Double) -> String {
        let s = Int(t.rounded(.down))
        return String(format: "%d:%02d", s / 60, s % 60)
    }

    static var appIcons: [String: NSImage] = [:]      // 查過的記起來（畫面每重算一次都會問）
    func appIcon(_ bundle: String) -> NSImage? {
        guard !bundle.isEmpty else { return nil }
        if let i = Self.appIcons[bundle] { return i }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle) else { return nil }
        let i = NSWorkspace.shared.icon(forFile: url.path)
        Self.appIcons[bundle] = i
        return i
    }

    func mediaButton(_ icon: String, _ size: CGFloat, _ action: @escaping () -> Void) -> some View {
        Button {
            guard !s.layoutUI.editing else { return }
            action()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { s.refreshMusic() }
        } label: {
            Image(systemName: icon)
                .font(.system(size: size, weight: .bold))
                .foregroundStyle(.white)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: size + 14, height: size + 14)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressScale(to: 0.82))
        .animation(Motion.snap, value: icon)
    }

    // 所有裝置的電量（像系統的「電池」小工具）：兩個一排的大圈，圈裡是裝置圖示、圈的長度＝電量，下面寫幾 %
    var batteryGrid: some View {
        let list = Array(s.batteries.prefix(4))
        return Group {
            if list.isEmpty {
                Image(systemName: "battery.100").font(.system(size: 30)).foregroundStyle(Palette.dim)
            } else {
                LazyVGrid(columns: [GridItem(.fixed(62), spacing: 16), GridItem(.fixed(62))], spacing: 6) {
                    ForEach(list) { batteryRing($0) }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    static var symbols: [String: Bool] = [:]          // 系統有沒有這個圖示：查過的記起來
    static func symbol(_ n: String) -> String {
        let ok = symbols[n] ?? (NSImage(systemSymbolName: n, accessibilityDescription: nil) != nil)
        symbols[n] = ok
        return ok ? n : "battery.100"
    }

    func batteryRing(_ d: DeviceBattery) -> some View {
        let tint = d.charging ? Palette.green : d.percent <= 20 ? Palette.red : Palette.green.opacity(0.9)
        return VStack(spacing: 3) {
            ZStack {
                Circle().stroke(Color.black.opacity(0.3), lineWidth: 5)
                Circle()
                    .trim(from: 0, to: CGFloat(d.percent) / 100)
                    .stroke(tint, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(Motion.glide, value: d.percent)
                Image(systemName: Self.symbol(d.symbol))
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.92))
            }
            .frame(width: 46, height: 46)
            HStack(spacing: 2) {
                if d.charging { Image(systemName: "bolt.fill").font(.system(size: 9, weight: .bold)).foregroundStyle(Palette.green) }
                Text("\(d.percent)%").contentTransition(.numericText())
            }
            .animation(Motion.glide, value: d.percent)
            .font(.system(size: 13, weight: .semibold, design: .rounded))
            .foregroundStyle(.white.opacity(0.85))
            .monospacedDigit()
        }
        .help(d.name)
    }

    // 角色＋時間（別的程式叫它說話時，時間換成那句話）；compact＝旁邊有音樂，角色小一點
    func clock(compact: Bool) -> some View {
        HStack(spacing: compact ? 12 : 18) {
            ClockMate(desk: s.desk, compact: compact, fallback: s.art.pet ?? s.art.idle)
            if let m = s.message {
                Text(m)
                    .font(.system(size: 22, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
                    .lineLimit(3)
            } else if s.pomodoro.running {
                PomodoroCountdown(p: s.pomodoro)      // 番茄鐘在跑：整張換成倒數
            } else {
                TimelineView(.everyMinute) { ctx in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(ctx.date, format: .dateTime.hour().minute().locale(Lang.locale))
                            .font(.system(size: 46, weight: .bold, design: .rounded))
                            .foregroundStyle(.white)
                            .minimumScaleFactor(0.45)      // 12 小時制有「晚上」「PM」比較長
                            .lineLimit(1)
                            .contentTransition(.numericText())
                            .animation(Motion.glide, value: Int(ctx.date.timeIntervalSinceReferenceDate / 60))
                        Text(ctx.date, format: .dateTime.month().day().weekday().locale(Lang.locale))
                            .font(.system(size: 16, design: .rounded))
                            .foregroundStyle(Palette.dim)
                    }
                    .environment(\.locale, Lang.locale)      // Text 寫日期時看的是這個
                }
            }
            Spacer(minLength: 0)
        }
        .frame(maxHeight: .infinity)
    }

    private func agentChips(short: Bool) -> some View {
        ForEach(AgentHooks.Agent.allCases, id: \.self) { a in AgentHookChip(ui: s.settingsUI, agent: a, short: short) }
    }

    // 每個 Claude 在幹嘛：等你的排最前面；compact＝旁邊有音樂，不寫「做事中」（看圖示的顏色）
    func claudeList(compact: Bool) -> some View {
        TimelineView(.everyMinute) { ctx in
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 6) {
                    Image(systemName: "sparkle").foregroundStyle(Palette.accentDeep)
                    Text("AI").foregroundStyle(Palette.dim).fixedSize()
                    Spacer(minLength: 6)
                    // 連接 AI 的開關（Claude、Codex、Antigravity）：放得下寫全名，再不行寫短名，
                    // 還是不行只留 Claude 的圖示，最後都不放（按右鍵也能開關）
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 6) { ClaudeHookChip(ui: s.settingsUI); agentChips(short: false); newTerminalButtons }
                        HStack(spacing: 6) { ClaudeHookChip(ui: s.settingsUI, short: true); agentChips(short: true); newTerminalButtons }
                        HStack(spacing: 6) { ClaudeHookChip(ui: s.settingsUI, compact: true); newTerminalButtons }
                        newTerminalButtons
                    }
                }
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .contentShape(Rectangle())
                .contextMenu { ClaudeHookMenu(ui: s.settingsUI) }
                ClaudeHookError(ui: s.settingsUI)
                AgentNoteLine(ui: s.settingsUI)
                if s.sessions.isEmpty && s.reviewers.isEmpty {
                    ClaudeIdleLine(ui: s.settingsUI)
                        .transition(.opacity)
                    Spacer(minLength: 0)
                } else {
                    // 全部列出來，多了往下捲
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(alignment: .leading, spacing: 9) {
                            ForEach(s.sessions) { c in sessionRow(c, compact: compact, now: ctx.date).transition(Motion.pop) }
                            ForEach(s.reviewers, id: \.self) { reviewerRow($0).transition(Motion.pop) }
                        }
                    }
                    .transition(.opacity)
                }
            }
            // 動畫掛在一直都在的這層：從沒有到有、清到沒有也有過場
            .animation(Motion.glide, value: s.sessions.map { $0.id })
            .animation(Motion.glide, value: s.reviewers)
        }
    }

    // 開新終端：一個螢幕一顆（只有一個螢幕就只寫「終端」）
    var newTerminalButtons: some View {
        let ts = NewTerminal.targets()
        return HStack(spacing: 6) {
            ForEach(ts) { t in
                Button { live { s.openTerminal(t.id) } } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "plus")
                        Image(systemName: ts.count > 1 ? t.icon : "terminal")
                        if ts.count == 1 { Text(L("終端", "Terminal")) }
                    }
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(Capsule().fill(Palette.chip))
                    .contentShape(Capsule())
                }
                .buttonStyle(PressScale())
                .hoverGlow("term.\(t.id)", Capsule(), on: !s.layoutUI.editing)
                .help(L("在\(t.label)螢幕開新桌面＋全螢幕終端", "New desktop with a full-screen terminal on the \(t.label) display"))
            }
        }
    }

    func sessionRow(_ c: ClaudeSession, compact: Bool, now: Date) -> some View {
        Button { live { s.focusSession(c) } } label: {   // 點一下跳到那個 Claude 的視窗
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 10) {
                    ClaudeIcon(state: c.state, size: 14).frame(width: 22)
                    if !c.agent.isEmpty {   // 不是 Claude：寫是哪個 AI
                        Text(c.agent)
                            .font(.system(size: 11, weight: .bold, design: .rounded))
                            .foregroundStyle(.black)
                            .padding(.horizontal, 6)
                            .frame(height: 17)
                            .background(Capsule().fill(Color.white.opacity(0.7)))
                    }
                    Text(c.title)
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Spacer(minLength: 6)
                    if !compact { Text(c.label).foregroundStyle(color(c.state)) }
                    Text(ago(c.since, now)).foregroundStyle(Palette.dim)
                        .frame(width: 52, alignment: .trailing)
                }
                .font(.system(size: 16, weight: .medium, design: .rounded))
                if c.state == .waiting, !c.note.isEmpty {   // 等你：它在問什麼
                    Text(c.note)
                        .font(.system(size: 12, design: .rounded))
                        .foregroundStyle(Palette.yellow.opacity(0.9))
                        .lineLimit(1)
                        .padding(.leading, 32)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressScale(to: 0.985))
        .hoverGlow("s." + c.id, RoundedRectangle(cornerRadius: 8, style: .continuous).inset(by: -5), on: !s.layoutUI.editing)
    }

    // GPT／Gemini 複查在跑
    func reviewerRow(_ k: Walker.Kind) -> some View {
        HStack(spacing: 10) {
            Image(systemName: k == .gpt ? "antenna.radiowaves.left.and.right" : "sparkles")
                .foregroundStyle(k == .gpt ? Palette.green : Color(red: 0.45, green: 0.65, blue: 1))
                .frame(width: 22)
            Text(k == .gpt ? L("GPT 複查", "GPT review") : L("Gemini 複查", "Gemini review")).foregroundStyle(.white)
            Spacer(minLength: 6)
            Text(L("跑著", "running")).foregroundStyle(Palette.dim)
        }
        .font(.system(size: 16, weight: .medium, design: .rounded))
    }

    func color(_ c: ClaudeState) -> Color {
        switch c {
        case .waiting: return Palette.yellow
        case .working: return Palette.orange
        default: return Palette.green
        }
    }

    func ago(_ d: Date, _ now: Date) -> String {
        let m = Int(now.timeIntervalSince(d) / 60)
        return m < 1 ? L("剛剛", "now") : m < 60 ? L("\(m) 分", "\(m)m") : L("\(m / 60) 小時", "\(m / 60)h")
    }
}
