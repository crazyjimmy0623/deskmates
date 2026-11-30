import SwiftUI

// 動畫的手感放在一起：同一類的東西用同一種動法。
// 按鈕按下去縮一點、滑鼠指到亮一點；選到的、切換的用 snap；加進來、拿掉、換位置用 glide；
// 換一頁是淡進來同時長到原大（不左右滑）；會變的數字用滾的。

enum Motion {
    static let press = Animation.spring(response: 0.2, dampingFraction: 0.7)
    static let snap = Animation.spring(response: 0.28, dampingFraction: 0.84)
    static let glide = Animation.spring(response: 0.4, dampingFraction: 0.86)
    static let fade = Animation.easeInOut(duration: 0.18)

    /// 換一頁、換一整塊內容：新的淡進來同時從小一點點長到原大，舊的淡掉
    static let swap = AnyTransition.asymmetric(insertion: .opacity.combined(with: .scale(scale: 0.975)), removal: .opacity)
    /// 一列、一顆加進來或拿掉
    static let pop = AnyTransition.opacity.combined(with: .scale(scale: 0.9))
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
    @Published private(set) var key: String?
    func set(_ k: String, _ on: Bool) {
        if on { if key != k { key = k } } else if key == k { key = nil }
    }
    func clear() { if key != nil { key = nil } }
}

/// 滑鼠指到：上面蓋一層很淡的白（按鈕、分頁、清單的一列）
struct HoverGlow<S: Shape>: ViewModifier {
    @ObservedObject private var hover = Hover.shared
    let key: String
    let shape: S
    var strength = 0.09
    var on = true

    func body(content: Content) -> some View {
        let lit = on && hover.key == key
        content
            .overlay(shape.fill(Color.white.opacity(lit ? strength : 0)).animation(Motion.fade, value: lit).allowsHitTesting(false))
            .onHover { hover.set(key, $0) }
            .onDisappear { hover.set(key, false) }
    }
}

extension View {
    func hoverGlow<S: Shape>(_ key: String, _ shape: S, strength: Double = 0.09, on: Bool = true) -> some View {
        modifier(HoverGlow(key: key, shape: shape, strength: strength, on: on))
    }
}
