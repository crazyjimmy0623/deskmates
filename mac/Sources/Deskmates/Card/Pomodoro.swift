import SwiftUI

// 番茄鐘：住在島上，像 iPhone 計時器的即時動態。
// 番茄鐘分頁：大圈倒數、選專注／休息幾分、今天做完幾輪。主頁的時間小卡在跑時換成倒數。
// 島兩邊黑條右邊那格：在跑時換成計時器圖示＋倒數。
// 專注時間到：卡片彈出來說一聲、自動開始休息；休息完：說一聲、停下來
final class Pomodoro: ObservableObject {
    enum Phase: Equatable { case idle, focus, rest }
    static let focusChoices = [15, 25, 45, 60]
    static let restChoices = [5, 10, 15]

    // 專注／休息幾分：存在存檔的 settings.pomodoro（跟著同步，跟 Windows 同一格）；引擎沒接手時先記在這台
    @Published var focusMinutes = UserDefaults.standard.object(forKey: "pomodoro.focus") as? Int ?? 25 {
        didSet { UserDefaults.standard.set(focusMinutes, forKey: "pomodoro.focus"); if !applying { save(focusMinutes, restMinutes) } }
    }
    @Published var restMinutes = UserDefaults.standard.object(forKey: "pomodoro.rest") as? Int ?? 5 {
        didSet { UserDefaults.standard.set(restMinutes, forKey: "pomodoro.rest"); if !applying { save(focusMinutes, restMinutes) } }
    }
    var save: (Int, Int) -> Void = { _, _ in }      // 你選了幾分：寫進存檔（DeskmatesLink.savePomodoro）
    private var applying = false

    /// 存檔裡的分鐘數變了（另一台改的、同步過來的）：照著改，不再寫回去
    func apply(focus: Int, rest: Int) {
        applying = true
        if focusMinutes != focus { focusMinutes = focus }
        if restMinutes != rest { restMinutes = rest }
        applying = false
    }
    @Published private(set) var doneToday = Pomodoro.loadToday()

    @Published private(set) var phase = Phase.idle
    @Published private(set) var endsAt = Date.distantPast
    @Published private(set) var total: TimeInterval = 1   // 這一段一共幾秒（畫圈用）
    var announce: (String) -> Void = { _ in }       // 時間到：卡片彈出來說一聲（IslandController.say）
    var onPhase: (Phase, Date, TimeInterval) -> Void = { _, _, _ in }   // 換階段：告訴 Deskmates（你的角色跟著專注／休息）
    var reward: (Int, @escaping (Int?) -> Void) -> Void = { _, done in done(nil) }   // 專注做完幾分：Deskmates 給幾枚金幣
    private var timer: Timer?
    private var dayTimer: Timer?

    init() {
        // 過半夜「今天幾輪」歸零：每分鐘看一下換日了沒
        let t = Timer(timeInterval: 60, repeats: true) { [weak self] _ in self?.refreshToday() }
        RunLoop.main.add(t, forMode: .common)
        dayTimer = t
    }

    var running: Bool { phase != .idle }
    var color: Color { phase == .rest ? Palette.green : Palette.accentDeep }

    func start() { begin(.focus) }

    func stop() {
        timer?.invalidate()
        timer = nil
        phase = .idle
        onPhase(.idle, endsAt, 0)
    }

    func toggle() { running ? stop() : start() }

    /// 剩幾秒（倒數畫面用）
    func left(at d: Date = Date()) -> Int { max(0, Int(endsAt.timeIntervalSince(d).rounded(.up))) }

    /// 這一段走了多少（0～1）
    func progress(at d: Date = Date()) -> Double { running ? min(1, max(0, 1 - endsAt.timeIntervalSince(d) / total)) : 0 }

    static func text(_ seconds: Int) -> String { String(format: "%d:%02d", seconds / 60, seconds % 60) }

    private func begin(_ p: Phase) {
        phase = p
        total = Double(p == .focus ? focusMinutes : restMinutes) * 60
        endsAt = Date().addingTimeInterval(total)
        onPhase(p, endsAt, total)
        timer?.invalidate()
        let t = Timer(fire: endsAt, interval: 0, repeats: false) { [weak self] _ in self?.finish() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func finish() {
        switch phase {
        case .focus:
            countDone()
            let rest = restMinutes, minutes = Int((total / 60).rounded())     // 照這一輪真的跑了幾分算（跑到一半被同步改了分鐘數也一樣）
            begin(.rest)        // 先進休息再問金幣：金幣當場就回來時（引擎在自己這裡）下面那句才說得出來
            let ends = endsAt
            reward(minutes) { [weak self] coins in
                guard let self, self.phase == .rest, self.endsAt == ends else { return }   // 等金幣回來之前按了停止、已經是下一輪：不說了
                let gain = coins.map { $0 > 0 ? "（+\($0) 🪙）" : "" } ?? ""
                self.announce(L("專注完成\(gain)，休息 \(rest) 分鐘", "Focus done\(gain). Take \(rest) minutes off"))
            }
        case .rest:
            stop()
            announce(L("休息結束，回來吧", "Break's over"))
        case .idle:
            break
        }
    }

    // 今天做完幾輪：跨日歸零
    private static func todayKey() -> String {
        let c = Calendar(identifier: .gregorian).dateComponents(in: .current, from: Date())     // 固定西曆（系統換成佛曆也是同一天）
        return "pomodoro.done.\(c.year ?? 0)-\(c.month ?? 0)-\(c.day ?? 0)"
    }
    private static func loadToday() -> Int { max(0, UserDefaults.standard.integer(forKey: todayKey())) }
    private func countDone() {
        doneToday = Self.loadToday() + 1
        UserDefaults.standard.set(doneToday, forKey: Self.todayKey())
    }
    func refreshToday() { if doneToday != Self.loadToday() { doneToday = Self.loadToday() } }
}

// 時間小卡裡的番茄鐘：沒在跑是一顆膠囊；在跑時整張小卡換成倒數
struct PomodoroButton: View {
    @ObservedObject var p: Pomodoro
    var locked = false        // 編輯版面中（主頁的番茄鐘小卡）：不算點

    var body: some View {
        Button { if !locked { p.toggle() } } label: {
            HStack(spacing: 5) {
                Image(systemName: p.running ? "stop.fill" : "timer").contentTransition(.symbolEffect(.replace))
                Text(p.running ? L("停止", "Stop") : L("開始 \(p.focusMinutes) 分", "Start \(p.focusMinutes) min"))
            }
            .font(.system(size: 13, weight: .semibold, design: .rounded))
            .foregroundStyle(p.running ? Color.white : Color.black)
            .padding(.horizontal, 12)
            .frame(height: 26)
            .background(Capsule().fill(p.running ? Palette.chip : Color.white.opacity(0.9)))
            .contentShape(Capsule())
        }
        .buttonStyle(PressScale())
        .animation(Motion.snap, value: p.running)
    }
}

struct PomodoroCountdown: View {
    @ObservedObject var p: Pomodoro

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            VStack(alignment: .leading, spacing: 4) {
                Text(p.phase == .rest ? L("休息中", "Break") : L("專注中", "Focus"))
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .foregroundStyle(p.color)
                Text(Pomodoro.text(p.left(at: ctx.date)))
                    .font(.system(size: 46, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText(countsDown: true))
                    .animation(Motion.snap, value: p.left(at: ctx.date))
                    .foregroundStyle(p.color)
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                PomodoroButton(p: p)
            }
        }
    }
}

// 黑條右邊那格：計時器圖示＋倒數（取代時間）
struct PomodoroChip: View {
    @ObservedObject var p: Pomodoro

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            HStack(spacing: 3) {
                Image(systemName: p.phase == .rest ? "cup.and.saucer.fill" : "timer")
                Text(Pomodoro.text(p.left(at: ctx.date)))
            }
            .foregroundStyle(p.color)
        }
    }
}

// 黑條右邊那格：平常是時間，番茄鐘在跑時換成倒數
struct BarClock: View {
    @ObservedObject var p: Pomodoro

    var body: some View {
        if p.running {
            PomodoroChip(p: p)
        } else {
            TimelineView(.everyMinute) { ctx in
                Text(ctx.date, format: .dateTime.hour(.defaultDigits(amPM: .omitted)).minute())
            }
        }
    }
}

/// 番茄鐘自己的開關：專注中島邊的小人站著不亂跑
struct QuietChip: View {
    @ObservedObject var store: ConfigStore
    let words: Bool

    var body: some View {
        let on = store.c.pomodoroQuiet ?? true
        FeatureChip(icon: "moon.zzz.fill", title: words ? L("專注時小人安靜", "Mates keep quiet while you focus") : nil, on: on,
                    tip: on ? L("專注中小人站著不亂跑。按一下關掉", "Mates stand still while you focus. Click to turn off")
                        : L("專注中小人照常走動。按一下打開", "Mates wander as usual while you focus. Click to turn on")) {
            store.update { $0.pomodoroQuiet = !on }
        }
    }
}

// 番茄鐘分頁：左邊大圈倒數＋開始／停止，右邊選幾分、今天幾輪、專注時小人安不安靜
struct PomodoroPage: View {
    @ObservedObject var p: Pomodoro
    @ObservedObject private var store = ConfigStore.shared

    var body: some View {
        HStack(spacing: 28) {
            TimelineView(.periodic(from: .now, by: 1)) { ctx in
                ZStack {
                    Circle().stroke(Color.black.opacity(0.3), lineWidth: 10)
                    Circle()
                        .trim(from: 0, to: p.progress(at: ctx.date))
                        .stroke(p.color, style: StrokeStyle(lineWidth: 10, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .animation(.linear(duration: 1), value: p.progress(at: ctx.date))
                    VStack(spacing: 2) {
                        Text(p.running ? (p.phase == .rest ? L("休息中", "Break") : L("專注中", "Focus")) : L("準備好了", "Ready"))
                            .font(.system(size: 13, weight: .semibold, design: .rounded))
                            .foregroundStyle(p.running ? p.color : Palette.dim)
                        Text(Pomodoro.text(p.running ? p.left(at: ctx.date) : p.focusMinutes * 60))
                            .font(.system(size: 34, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .contentTransition(.numericText(countsDown: true))
                            .animation(Motion.snap, value: p.running ? p.left(at: ctx.date) : p.focusMinutes * 60)
                            .foregroundStyle(p.running ? p.color : .white)
                    }
                }
                .frame(width: 150, height: 150)
            }
            VStack(alignment: .leading, spacing: 9) {
                row(L("專注", "Focus"), Pomodoro.focusChoices, p.focusMinutes, Palette.accentDeep) { p.focusMinutes = $0 }
                row(L("休息", "Break"), Pomodoro.restChoices, p.restMinutes, Palette.green) { p.restMinutes = $0 }
                HStack(spacing: 14) {
                    PomodoroButton(p: p)
                    HStack(spacing: 4) {
                        ForEach(0..<max(0, min(p.doneToday, 8)), id: \.self) { _ in
                            Circle().fill(Palette.accentDeep).frame(width: 9, height: 9).transition(Motion.pop)
                        }
                        Text(p.doneToday == 0 ? L("今天還沒做完一輪", "None finished today") : L("今天 \(p.doneToday) 輪", "\(p.doneToday) today"))
                            .foregroundStyle(Palette.dim)
                            .padding(.leading, 4)
                    }
                    .font(.system(size: 13, design: .rounded))
                    .animation(Motion.glide, value: p.doneToday)
                }
                .padding(.top, 3)
                QuietChip(store: store, words: true)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear { p.refreshToday() }
    }

    // 一排分鐘數：跑的時候不能換
    private func row(_ title: String, _ list: [Int], _ now: Int, _ tint: Color, _ pick: @escaping (Int) -> Void) -> some View {
        HStack(spacing: 6) {
            Text(title).foregroundStyle(Palette.dim).frame(width: 38, alignment: .leading)
            ForEach(list, id: \.self) { m in
                Button { pick(m) } label: {
                    Text(L("\(m) 分", "\(m) min"))
                        .foregroundStyle(m == now ? Color.black : .white)
                        .padding(.horizontal, 12)
                        .frame(height: 26)
                        .background(Capsule().fill(m == now ? tint : Palette.chip))
                        .contentShape(Capsule())
                }
                .buttonStyle(PressScale())
            }
        }
        .font(.system(size: 13, weight: .semibold, design: .rounded))
        .disabled(p.running)
        .opacity(p.running ? 0.45 : 1)
        .animation(Motion.snap, value: now)
        .animation(Motion.fade, value: p.running)
    }
}
