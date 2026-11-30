import AppKit
import ApplicationServices
import IOKit.ps
import SwiftUI
import UniformTypeIdentifiers
import Combine

// 怪物食光的 Resurrect 64 暖色（跟 SwiftBar 外掛同一組）
enum Palette {
    static let orange = Color(red: 0xe6 / 255, green: 0x90 / 255, blue: 0x4e / 255)
    static let yellow = Color(red: 0xfb / 255, green: 0xb9 / 255, blue: 0x54 / 255)
    static let green = Color(red: 0x91 / 255, green: 0xdb / 255, blue: 0x69 / 255)
    static let red = Color(red: 0xe8 / 255, green: 0x3b / 255, blue: 0x3b / 255)
    // 上面四個是狀態的顏色（等你＝黃、做事中＝橘、好了＝綠、出錯＝紅；金幣也是黃），不跟主題換。
    // 主題色：按鈕、小標的圖示、選到的東西。亮的一個、深的一個，設定卡可以換（Theme）
    static var accent: Color { Theme.current.light }
    static var accentDeep: Color { Theme.current.deep }
    // 卡片是清透的玻璃，底下什麼桌布都有：字和按鈕都墊在深色半透明的底上才看得清楚
    static let dim = Color.white.opacity(0.72)          // 次要的字（原本的灰色）
    static let chip = Color.black.opacity(0.32)         // 沒選到的按鈕底
}

/// 主題色：一組兩個顏色（Resurrect 64 調色盤裡挑的，上面放黑字都看得清楚）。存在設定檔的 theme，不寫＝暖黃
struct Theme: Identifiable {
    let id: String
    let zh, en: String
    let light, deep: Color
    var name: String { L(zh, en) }

    private static func hex(_ v: UInt32) -> Color {
        Color(red: Double((v >> 16) & 0xff) / 255, green: Double((v >> 8) & 0xff) / 255, blue: Double(v & 0xff) / 255)
    }
    static let all: [Theme] = [
        Theme(id: "amber", zh: "暖黃", en: "Amber", light: hex(0xfbb954), deep: hex(0xe6904e)),
        Theme(id: "rose", zh: "玫瑰", en: "Rose", light: hex(0xf68181), deep: hex(0xf04f78)),
        Theme(id: "sky", zh: "天藍", en: "Sky", light: hex(0x8fd3ff), deep: hex(0x4d9be6)),
        Theme(id: "mint", zh: "薄荷", en: "Mint", light: hex(0x8ff8e2), deep: hex(0x30e1b9)),
        Theme(id: "violet", zh: "紫", en: "Violet", light: hex(0xc9a8ff), deep: hex(0xa884f3)),
        Theme(id: "mono", zh: "白", en: "Mono", light: hex(0xffffff), deep: hex(0xc7dcd0)),
    ]
    static var current: Theme {
        let v = Config.shared.theme
        if let v, v.hasPrefix("#") { return custom(v) }
        return all.first { $0.id == v } ?? all[0]
    }

    // 自己調的：設定檔的 theme 寫 "#rrggbb"（亮的那個，設定卡的調色盤調的）。深的那個同一個顏色，濃一點、暗一點
    private static var made: (hex: String, theme: Theme)?
    static func custom(_ hex: String) -> Theme {
        if let m = made, m.hex == hex { return m.theme }
        let c = hsb(hex)
        let t = Theme(id: "custom", zh: "自己調的", en: "Custom", light: Color(hue: c.h, saturation: c.s, brightness: c.b),
                      deep: Color(hue: c.h, saturation: Swift.min(1, c.s + 0.2), brightness: c.b * 0.9))
        made = (hex, t)
        return t
    }

    static func hsb(_ hex: String) -> (h: Double, s: Double, b: Double) {
        let v = UInt32(hex.dropFirst(), radix: 16) ?? 0xfbb954
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        NSColor(srgbRed: CGFloat((v >> 16) & 0xff) / 255, green: CGFloat((v >> 8) & 0xff) / 255, blue: CGFloat(v & 0xff) / 255, alpha: 1).getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        return (Double(h), Double(s), Double(b))
    }

    /// 最亮的那個顏色（亮度 1）：色相 0…1、濃淡 0…1
    static func hex(hue: Double, saturation: Double) -> String {
        let h = (hue - hue.rounded(.down)) * 6, s = Swift.min(1, Swift.max(0, saturation))
        let x = 1 - abs(h.truncatingRemainder(dividingBy: 2) - 1)
        let c: (Double, Double, Double)
        switch Int(h) {
        case 0: c = (1, x, 0)
        case 1: c = (x, 1, 0)
        case 2: c = (0, 1, x)
        case 3: c = (0, x, 1)
        case 4: c = (x, 0, 1)
        default: c = (1, 0, x)
        }
        func byte(_ v: Double) -> Int { Int(((1 - s + s * v) * 255).rounded()) }
        return String(format: "#%02x%02x%02x", byte(c.0), byte(c.1), byte(c.2))
    }
}

/// 小卡的底：深色半透明＋一條細亮邊，玻璃上什麼桌布都讀得到字
struct Plate: View {
    var radius: CGFloat = 22
    var lit = false               // 選到的（開關打開）亮一點
    var body: some View {
        RoundedRectangle(cornerRadius: radius, style: .continuous)
            .fill(Color.black.opacity(lit ? 0.26 : 0.34))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(Color.white.opacity(lit ? 0.12 : 0)))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(Color.white.opacity(0.12), lineWidth: 1))
    }
}
