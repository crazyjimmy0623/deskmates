import SwiftUI

// 卡片和房子視窗共用的字級、顏色、圓角。Windows 那份是 src/renderer/tokens.css：數字兩邊一樣。
// 像素美術（小人、家具、房子）有自己的調色盤（DeskArt），不在這裡；動畫在 Motion。

/// 六個字級，一般或半粗，一律 SF 圓體
enum TextSize: CGFloat {
    case hero = 44   // 時鐘、計時器
    case title = 28  // 大時刻：HIT IT、招募到了
    case head = 20   // 整塊只有一行字的時候
    case sub = 15    // 一塊裡的標題、一列的第一行
    case body = 13   // 其他都是這個
    case small = 11  // 提示、數量、圖底下的名字
}

extension Font {
    static func ui(_ size: TextSize, _ strong: Bool = false) -> Font {
        .system(size: size.rawValue, weight: strong ? .semibold : .regular, design: .rounded)
    }
}

extension NSFont {
    /// Font.ui for AppKit (measuring a line the way SwiftUI will draw it)
    static func ui(_ size: TextSize, _ strong: Bool = false) -> NSFont {
        let base = NSFont.systemFont(ofSize: size.rawValue, weight: strong ? .semibold : .regular)
        return base.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: size.rawValue) } ?? base
    }
}

/// 顏色：白色七種深淺、主題色、狀態色
enum Palette {
    static let label = Color.white
    static let label2 = Color.white.opacity(0.6)    // 次要的字
    static let label3 = Color.white.opacity(0.35)   // 提示、還沒到的
    static let sep = Color.white.opacity(0.08)      // 細邊、空格子、軌道
    static let fill = Color.white.opacity(0.12)     // 按鈕
    static let fillHi = Color.white.opacity(0.2)    // 滑鼠在上面的按鈕
    static let on = Color.white.opacity(0.92)       // 選到的（上面放黑字）
    static let onText = Color.black
    static let ghost = Color.white.opacity(0.14)    // 還沒拿到的東西：只剩白色剪影（Windows brightness(0) invert(1) 0.14）

    // 主題色（設定卡可以換，Theme）：主要按鈕、進度、目前在哪
    static var accent: Color { Theme.current.light }
    static var accentDeep: Color { Theme.current.deep }

    // 狀態色，不拿來表示「選到」：好了＝綠、做事中＝橘、等你＝黃（金幣也是黃）、出錯＝紅。怪物食光的 Resurrect 64
    static let orange = Color(red: 0xe6 / 255, green: 0x90 / 255, blue: 0x4e / 255)
    static let yellow = Color(red: 0xfb / 255, green: 0xb9 / 255, blue: 0x54 / 255)
    static let green = Color(red: 0x91 / 255, green: 0xdb / 255, blue: 0x69 / 255)
    static let red = Color(red: 0xe8 / 255, green: 0x3b / 255, blue: 0x3b / 255)
}

/// 膠囊兩種高度、四種圓角。外面的圓角＝裡面的＋中間的留白（同心）。一律連續圓角
enum Radius {
    static let thumb: CGFloat = 8    // 縮圖
    static let tile: CGFloat = 14    // 格子
    static let plate: CGFloat = 22   // 卡片裡的一塊
    static let card: CGFloat = 40    // 卡片
}
enum PillHeight {
    static let regular: CGFloat = 26
    static let small: CGFloat = 20
}

// ---- 元件：每種只有一個定義（Windows 是 components.css）----

/// 膠囊按鈕：一般的（白 12%、白字）、一組選項裡還沒選的（字淡一點）、選到的（白 92%、黑字）、
/// 主要的（主題色、黑字；一個畫面最多一顆）。26 高，小的 20
enum PillLook { case action, choice, chosen, primary }

struct Pill: ViewModifier {
    let look: PillLook
    var small = false
    var iconOnly = false

    func body(content: Content) -> some View {
        let h = small ? PillHeight.small : PillHeight.regular
        content
            .font(.ui(small ? .small : .body, true))
            .lineLimit(1)
            .foregroundStyle(look == .chosen || look == .primary ? Palette.onText : look == .choice ? Palette.label2 : Palette.label)
            .padding(.horizontal, iconOnly ? (small ? 4 : 7) : (small ? 8 : 12))
            .frame(minWidth: h, minHeight: h, maxHeight: h)
            .background(Capsule().fill(look == .chosen ? Palette.on : look == .primary ? Palette.accent : Palette.fill))
            .contentShape(Capsule())
            .animation(Motion.snap, value: look)
    }
}

/// 格子（上面一張像素圖、下面一行字）：空的白 8%；選到的底亮一點、外加一圈 2 點白框
/// （不把整格塗白，裡面的像素圖才看得清楚）
struct TileLook: ViewModifier {
    let on: Bool
    var radius = Radius.tile

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content
            .background(shape.fill(on ? Palette.fill : Palette.sep))
            .overlay(shape.strokeBorder(Palette.on, lineWidth: 2).opacity(on ? 1 : 0))
            .contentShape(shape)
            .animation(Motion.fade, value: on)
    }
}

extension View {
    func pill(_ look: PillLook = .action, small: Bool = false, iconOnly: Bool = false) -> some View {
        modifier(Pill(look: look, small: small, iconOnly: iconOnly))
    }
    /// 一組選項裡的一顆
    func pill(on: Bool, small: Bool = false, iconOnly: Bool = false) -> some View {
        modifier(Pill(look: on ? .chosen : .choice, small: small, iconOnly: iconOnly))
    }
    func tileLook(on: Bool, radius: CGFloat = Radius.tile) -> some View { modifier(TileLook(on: on, radius: radius)) }
}
