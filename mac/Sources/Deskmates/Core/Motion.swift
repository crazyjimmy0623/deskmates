import SwiftUI

// 動畫的手感放在一起：同一類的東西用同一種動法。
// 按鈕按下去縮一點、滑鼠指到亮一點；選到的、切換的用 snap；加進來、拿掉、換位置用 glide；
// 換一頁是淡進來同時長到原大（不左右滑）；會變的數字用滾的。

enum Motion {
    static let press = Animation.spring(response: 0.2, dampingFraction: 0.7)
    static let snap = Animation.spring(response: 0.28, dampingFraction: 0.84)
    static let glide = Animation.spring(response: 0.4, dampingFraction: 0.86)
    static let fade = Animation.easeInOut(duration: 0.18)

    /// 換一頁、換一整塊內容：新的馬上淡進來同時從小一點點長到原大，舊的很快淡掉、而且點不到（不會點到底下那頁的東西）
    static let swap = AnyTransition.asymmetric(
        insertion: AnyTransition.opacity.animation(.easeOut(duration: 0.14))
            .combined(with: AnyTransition.scale(scale: 0.975).animation(.spring(response: 0.24, dampingFraction: 0.86))),
        removal: AnyTransition.opacity.animation(.easeOut(duration: 0.1))
            .combined(with: .modifier(active: NoHits(off: true), identity: NoHits(off: false))))
    /// 一列、一顆加進來或拿掉
    static let pop = AnyTransition.opacity.combined(with: .scale(scale: 0.9))
}

/// 淡出中的頁：不接滑鼠
struct NoHits: ViewModifier {
    var off: Bool
    func body(content: Content) -> some View { content.allowsHitTesting(!off) }
}

/// 按下去縮一點、暗一點（系統按鈕的手感）。整列那種寬的縮少一點（to 給 0.985）
struct PressScale: ButtonStyle {
    var to: CGFloat = 0.94
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? to : 1)
            .opacity(configuration.isPressed ? 0.8 : 1)
            .contentShape(Rectangle())      // 點得到的範圍是原本那一塊，不跟著縮（點在邊上不會一縮就跑出去、放開不算）
            .animation(Motion.press, value: configuration.isPressed)
    }
}

/// 滑鼠現在指著哪一顆（一次只有一顆；不能用 @State，放這裡）
final class Hover: ObservableObject {
    static let shared = Hover()
    @Published private(set) var key: String? {
        didSet {
            guard oldValue != key else { return }
            if let o = oldValue { spots[o]?.spot?.lit = false }
            if let k = key { spots[k]?.spot?.lit = true }
        }
    }
    // 每一顆各看自己亮不亮：指到一顆時只有換的那兩顆重算（全部看 key 的話，清單裡每一列都要重算）
    // 只弱弱地記著：畫面不用了就放掉（剪貼簿那列的鍵是整段文字，不放會一直留著）
    private final class Weak { weak var spot: HoverSpot? }
    private var spots: [String: Weak] = [:]
    func spot(_ k: String) -> HoverSpot {
        if let s = spots[k]?.spot { return s }
        if spots.count > 100 { spots = spots.filter { $0.value.spot != nil } }
        let s = HoverSpot(), w = Weak()
        s.lit = key == k
        w.spot = s
        spots[k] = w
        return s
    }
    func set(_ k: String, _ on: Bool) {
        if on { if key != k { key = k } } else if key == k { key = nil }
    }
    func clear() { if key != nil { key = nil } }
}

/// 滑鼠指到：上面蓋一層很淡的白（按鈕、分頁、清單的一列）
final class HoverSpot: ObservableObject { @Published var lit = false }

struct HoverGlow<S: Shape>: ViewModifier {
    @ObservedObject private var spot: HoverSpot
    let key: String
    let shape: S
    var strength = 0.09
    var on = true

    init(key: String, shape: S, strength: Double = 0.09, on: Bool = true) {
        self.key = key
        self.shape = shape
        self.strength = strength
        self.on = on
        spot = Hover.shared.spot(key)
    }

    func body(content: Content) -> some View {
        let lit = on && spot.lit
        content
            .overlay(shape.fill(Color.white.opacity(lit ? strength : 0)).animation(Motion.fade, value: lit).allowsHitTesting(false))
            .onHover { Hover.shared.set(key, $0) }
            .onDisappear { Hover.shared.set(key, false) }
    }
}

extension View {
    func hoverGlow<S: Shape>(_ key: String, _ shape: S, strength: Double = 0.09, on: Bool = true) -> some View {
        modifier(HoverGlow(key: key, shape: shape, strength: strength, on: on))
    }
}
