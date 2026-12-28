import AppKit
import SwiftUI

// 有新版本，由島自己說：那條黑的往兩邊拉長（島邊的小人被擠開），左邊寫哪一版、右邊是「更新並重新啟動」，幾秒後縮回原本的大小。
// 之後時間旁邊留一個小圖示；滑過去卡片打開，右上角有同一顆鍵（UpdateChip）。拖曳模式的圓球：圖示在那條黑的裡面（Orb.swift）。
// 從頭到尾是同一塊黑的，不另外多東西出來。Windows：src/renderer/isle/update.js、update.css，數字兩邊一樣

/// 島現在要說什麼
enum UpdateSay: Equatable {
    case offer(String)          // 可以更新了，按了就換
    case get(String)            // 換不了自己：給下載
    case working(Double?)
    case failed
    case done(String)           // 剛更新好

    /// 左邊
    var text: String {
        switch self {
        case .offer(let v), .get(let v): return L("\(v) 可以更新了", "\(v) is ready")
        case .working(.some): return L("下載中", "Downloading")
        case .working(nil): return L("正在更新", "Updating")
        case .failed: return L("沒有更新成功", "Couldn’t update")
        case .done(let v): return L("已更新到 \(v)", "Updated to \(v)")
        }
    }
    /// 右邊的字（沒有按鍵的時候）
    var side: String? {
        switch self {
        case .working(let p?): return "\(Int(p * 100))%"
        case .working(nil): return L("馬上回來", "Back in a moment")
        default: return nil
        }
    }
    var button: String? {
        switch self {
        case .offer: return L("更新並重新啟動", "Update & Restart")
        case .get, .failed: return L("下載", "Download")
        case .working: return nil
        case .done: return L("更新內容", "What’s New")
        }
    }
    var primary: Bool { if case .done = self { return false } else { return true } }
    var busy: Bool { if case .working = self { return true } else { return false } }
    /// 可以收起來（晚點再說）
    var canWait: Bool { switch self { case .offer, .get, .failed: return true; default: return false } }

    static func now(_ u: UpdateCheck) -> UpdateSay? {
        if let v = u.updated { return .done(v) }
        guard let v = u.newer?.version else { return nil }
        switch u.stage {
        case .none: return nil
        case .found, .ready: return u.snoozed ? nil : .offer(v)
        case .manual: return u.snoozed ? nil : .get(v)
        case .working(let p): return .working(p)
        case .failed: return u.snoozed ? nil : .failed
        }
    }
}

final class IslandUpdate: ObservableObject {
    @Published var say: UpdateSay? { didSet { if let say { last = say } } }
    private(set) var last = UpdateSay.working(nil)     // 縮回去的途中還要畫原本那句
    @Published var speaking = false     // 島拉長了，正在說
    @Published var ring = false         // 時間旁邊的小圖示
    private(set) var hush: CGFloat = 0  // 說話時走進島裡的小人要多淡（0…1，慢慢變）
    func ease(_ dt: Double) { hush = speaking ? min(1, hush + CGFloat(dt) * 7) : max(0, hush - CGFloat(dt) * 4) }
    var until: CFTimeInterval = 0       // 說到什麼時候（滑鼠在島上就一直等）
    var act: () -> Void = {}
    var later: () -> Void = {}

    static let ring: CGFloat = 15       // 平常時間旁邊那個小圖示
    static let withRing: CGFloat = 90   // 有小圖示時，島兩邊各多寬（平常 Crowd.rest）
    static let inset: CGFloat = 5, waitW: CGFloat = 26
    private static let font = NSFont.ui(.body, true)
    private static func wide(_ s: String) -> CGFloat { ceil((s as NSString).size(withAttributes: [.font: font]).width) }

    /// 說話時島兩邊各要多寬：左右照比較寬的那邊，島才不會歪
    static func lobe(_ say: UpdateSay) -> CGFloat {
        let left = 36 + wide(say.text) + 14
        var right: CGFloat = 14
        if let b = say.button { right += wide(b) + 24 + inset + (say.canWait ? waitW + 6 : 0) }
        else if let s = say.side { right += wide(say.busy && s.hasSuffix("%") ? "100%" : s) + 18 }     // 數字在變，照最寬的留
        return max(left, right, withRing)
    }
}

/// 圖示：一圈細環。可以更新＝主題色的環和往下的箭頭；下載時環照進度長；換的時候一段弧在轉；好了＝綠色打勾
struct UpdateRing: View {
    let say: UpdateSay
    var size: CGFloat = 22

    var body: some View {
        ZStack {
            Circle().strokeBorder(tint.opacity(say.busy ? 0.25 : 1), lineWidth: line)
            if case .working(let p) = say {
                if let p {
                    Circle().inset(by: line / 2).trim(from: 0, to: max(0.02, p)).stroke(tint, style: StrokeStyle(lineWidth: line, lineCap: .round))
                        .rotationEffect(.degrees(-90)).animation(Motion.glide, value: p)
                } else {
                    TimelineView(.animation(minimumInterval: 1.0 / 60)) { c in
                        Circle().inset(by: line / 2).trim(from: 0, to: 0.28).stroke(tint, style: StrokeStyle(lineWidth: line, lineCap: .round))
                            .rotationEffect(.degrees(c.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 0.9) / 0.9 * 360))
                    }
                }
            }
            if say != .working(nil) {
                Image(systemName: symbol).font(.system(size: size * 0.46, weight: .heavy)).foregroundStyle(tint)
            }
        }
        .frame(width: size, height: size)
    }

    private var line: CGFloat { max(1.5, size / 11) }
    private var tint: Color {
        switch say {
        case .done: return Palette.green
        case .failed: return Palette.yellow
        default: return Palette.accent
        }
    }
    private var symbol: String {
        switch say {
        case .done: return "checkmark"
        case .failed: return "exclamationmark"
        default: return "arrow.down"
        }
    }
}

/// 島拉長時上面的字和按鍵。底下還是同一條黑的（CrowdLobes），電量、時間先讓開；小人這時候走到島後面，不會擋到字
struct IslandUpdateView: View {
    @ObservedObject var u: IslandUpdate
    let bar: CGRect
    let hole: CGFloat       // 中間系統的島多寬（字讓開）

    var body: some View {
        let say = u.last, on = u.speaking, h = bar.height, side = max(0, (bar.width - hole) / 2)
        ZStack(alignment: .leading) {
            HStack(spacing: 0) {
                HStack(spacing: 0) {
                    UpdateRing(say: say).frame(width: h, height: h)
                    Text(say.text)
                }
                .fixedSize()
                .frame(width: side, alignment: .leading)
                .offset(x: on ? 0 : 14)          // 從島後面往外滑出來（電量、時間也是這樣出來的）
                Spacer(minLength: 0)
                HStack(spacing: 6) {
                    if let s = say.side { Text(s).monospacedDigit().foregroundStyle(Palette.label2).padding(.trailing, 18) }
                    if say.canWait {
                        Button { u.later() } label: {
                            Image(systemName: "xmark").font(.system(size: 10, weight: .heavy)).foregroundStyle(Palette.label2)
                                .frame(width: IslandUpdate.waitW, height: IslandUpdate.waitW).background(Circle().fill(Palette.fill)).contentShape(Circle())
                        }
                        .hoverGlow("update.later", Circle())
                        .help(L("晚點再說", "Later"))
                        .accessibilityLabel(L("晚點再說", "Later"))
                    }
                    if let t = say.button {
                        Button { u.act() } label: { Text(t).pill(say.primary ? .primary : .action) }
                            .hoverGlow("update.go", Capsule(), strength: 0.2)
                            .padding(.trailing, (h - PillHeight.regular) / 2)     // 右邊的留白跟上下一樣：兩個圓角同心
                    }
                }
                .buttonStyle(PressScale())
                .fixedSize()
                .frame(width: side, alignment: .trailing)
                .offset(x: on ? 0 : -14)
            }
        }
        .font(.ui(.body, true)).foregroundStyle(Palette.label)
        .frame(width: bar.width, height: h)
        .clipShape(Capsule())
        .blur(radius: on ? 0 : 4)
        .opacity(on ? 1 : 0)
        .animation(on ? .spring(response: 0.4, dampingFraction: 0.86).delay(0.1) : .easeOut(duration: 0.12), value: on)
        .animation(on ? Motion.fade : nil, value: say.button)
        .offset(x: bar.minX, y: bar.minY)
        .allowsHitTesting(on)
        .accessibilityElement(children: .contain)
        .accessibilityHidden(!on)
    }
}

/// 卡片右上角那顆
struct UpdateChip: View {
    @ObservedObject private var u = UpdateCheck.shared

    var body: some View {
        if let say = UpdateSay.now(u) {
            Button { say.primary ? u.go() : (_ = NSWorkspace.shared.open(UpdateCheck.notes(UpdateCheck.current))) } label: {
                HStack(spacing: 6) {
                    switch say {
                    case .offer(let v): Image(systemName: "arrow.down"); Text(L("更新到 \(v)", "Update to \(v)"))
                    case .get(let v): Image(systemName: "arrow.down"); Text(L("下載 \(v)", "Get \(v)"))
                    default:
                        UpdateRing(say: say, size: 14)
                        Text(say.text)
                        if let s = say.side { Text(s).monospacedDigit().foregroundStyle(Palette.label2) }
                    }
                }
                .pill(offering(say) ? .primary : .action)
            }
            .buttonStyle(PressScale())
            .hoverGlow("update.chip", Capsule(), strength: 0.2)
            .help(say.button ?? say.text)
            .transition(Motion.pop)
        }
    }

    private func offering(_ s: UpdateSay) -> Bool { switch s { case .offer, .get: return true; default: return false } }
}

extension IslandController {
    func setUpUpdate() {
        let u = UpdateCheck.shared
        state.update.act = { [weak self] in
            if case .done(let v)? = self?.state.update.say {
                NSWorkspace.shared.open(UpdateCheck.notes(v))
                self?.state.update.until = 0
            } else { u.go() }
        }
        state.update.later = { u.later() }
    }

    /// 一秒 60 次：島要不要拉長說話、時間旁邊有沒有小圖示、兩邊現在該多寬
    func stepUpdate(_ p: CGPoint, now: CFTimeInterval, dt: Double) {
        let b = state.update, u = UpdateCheck.shared, say = UpdateSay.now(u)
        b.ease(dt)
        if b.say != say {
            // 按了更新、沒換成：島說一聲（卡片開著的話，那顆鍵自己會變）
            let news = say?.busy == true || say == .failed
            b.say = say
            if news { b.until = now + 6 }
            if !b.speaking { return }       // 字先換好，下一拍才拉長（不然會看到上一句淡掉）
        }
        if !orbOn, b.ring != (say != nil) { b.ring = say != nil }
        // 卡片收好、字出來了才說；島換螢幕、被拉下來、系統的島整個展開、拉截圖的框、拖著東西時先不說
        let clear = !expanded && !orbOn && peel == nil && undock?.sent != true && !moving && primed && open.value < 0.05
            && state.geo.seen.height <= 50 && state.geo.bar.width > 0 && !state.shot.picking && !dragging && dragID == nil
        if let say, clear, !b.speaking, reveal.value > 0.9 {
            if case .done = say, b.until == 0 { speak(6) }
            else if say.canWait, u.fresh { speak(8); u.announced() }
        }
        let over = b.speaking && state.geo.bar.insetBy(dx: -4, dy: -4).contains(p)
        if over { b.until = max(b.until, now + 0.8) }       // 滑鼠在島上：等你按
        let on = say != nil && clear && (now < b.until || say?.busy == true || SelfTest.speaking)
        if b.speaking, !on, case .done? = say, clear { u.shownUpdated() }      // 說完了
        if b.speaking != on { b.speaking = on }
        let want = on ? IslandUpdate.lobe(say!) : say != nil ? IslandUpdate.withRing : Crowd.rest
        if lobe.target != want {
            lobe.response = want > lobe.target ? 0.46 : 0.36
            lobe.damping = want > lobe.target ? 0.68 : 0.9      // 拉長彈一下，縮回去不彈
            lobe.target = want
            wake()
        }
    }

    private func speak(_ seconds: Double) {
        state.update.until = CACurrentMediaTime() + seconds
        NSSound(named: "Pop")?.play()
        NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
    }

    /// 這一點是說話時右邊的按鍵那半：按下去給按鍵，不是拉島
    func onUpdateKeys(_ p: CGPoint) -> Bool {
        state.update.speaking && state.geo.bar.contains(p) && p.x > state.geo.seen.maxX && state.update.last.button != nil
    }
}
