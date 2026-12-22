import AppKit
import SwiftUI

/// 角色說的話裡的小圖（島邊、房間的泡泡，有人說話時時鐘那一行，HIT IT）。兩邊的核心還是在一句話前面放
/// emoji（「🍅 專注完成！」）；畫的時候，認得的 emoji 換成對應的 SF Symbol，跟字同一個顏色（白、等你＝黃、
/// 做完＝綠），跟卡片上的圖示同一種樣子；泡泡的黑邊也跟字一樣由外面那 8 份黑字墊出來。不認得的 emoji 照舊。
/// 跟 Windows 的 src/renderer/glyphs.js 同一張表（scripts/glyphs.test.js 對照；Windows 從 symbols.js 畫）。
enum Glyphs {
    /// 哪個 emoji 換成哪個 SF Symbol（去掉 U+FE0F，那個「畫成 emoji」的記號）
    static let emoji: [String: String] = [
        "❗": "hand.raised.fill", "❕": "hand.raised.fill", "🔔": "hand.raised.fill",
        "⚠": "exclamationmark.triangle.fill", "🧪": "exclamationmark.triangle.fill", "💥": "exclamationmark.triangle.fill",
        "✅": "checkmark", "✔": "checkmark", "🔄": "checkmark",
        "✨": "sparkles", "🌟": "sparkles",
        "💭": "ellipsis.bubble.fill",
        "💬": "bubble.left.fill",
        "📖": "book.fill", "📚": "book.fill",
        "🔍": "magnifyingglass", "🔎": "magnifyingglass",
        "📂": "folder.fill", "📁": "folder.fill",
        "🔨": "hammer.fill", "🛠": "hammer.fill", "🔧": "hammer.fill",
        "⚡": "bolt.fill",
        "🌐": "globe",
        "✏": "pencil", "📝": "pencil", "📜": "pencil", "📋": "pencil",
        "❓": "questionmark", "❔": "questionmark",
        "🔌": "powerplug.fill",
        "💻": "laptopcomputer",
        "🎨": "paintpalette.fill", "🖌": "paintpalette.fill",
        "🎮": "gamecontroller.fill",
        "🎵": "music.note", "🎶": "music.note",
        "🧑‍🤝‍🧑": "person.2.fill", "👥": "person.2.fill", "🧙": "person.2.fill",
        "💤": "zzz", "🛋": "zzz", "😌": "zzz",
        "☕": "cup.and.saucer.fill",
        "👋": "hand.wave.fill",
        "⚔": "flag.fill", "🗡": "flag.fill",
        "🌞": "sun.max.fill", "☀": "sun.max.fill",
        "🍅": "timer",
        "⏰": "alarm.fill", "⏱": "alarm.fill",
        "💧": "drop.fill",
        "🙆": "figure.arms.open",
        "🎉": "arrow.up.circle.fill", "⬆": "arrow.up.circle.fill",
        "🎁": "gift.fill",
        "🎄": "gift.fill",
        "🎃": "flame.fill",
        "🥮": "star.fill",
        "🎐": "sun.max.fill",
        "🐉": "flag.fill",
        "🐣": "sparkle",
        "💝": "heart.fill",
        "🧧": "gift.fill",
        "🎆": "sparkles",
        "🏆": "trophy.fill",
        "🔥": "flame.fill",
        "📅": "calendar",
        "📦": "shippingbox.fill",
        "⭐": "star.fill",
        "🏡": "house.fill", "🏠": "house.fill",
        "🤖": "sparkle",
        "❤": "heart.fill", "♥": "heart.fill",
    ]

    /// 一個字（含 emoji 的連接字）該畫哪個符號；不是認得的 emoji 就 nil
    static func name(_ ch: Character) -> String? {
        // 英數、中文這些一般的字不用查表（泡泡每畫一次每個字都會問）
        guard !ch.isASCII, ch.unicodeScalars.contains(where: { $0.properties.isEmoji }) else { return nil }
        var key = String.UnicodeScalarView()
        key.append(contentsOf: ch.unicodeScalars.lazy.filter { $0.value != 0xFE0F })      // 去掉「畫成 emoji」的記號
        return emoji[String(key)]
    }

    // 同一句話、同一個符號會一直被畫、被量（泡泡每一格都重畫、「思考中.」每 0.4 秒量一次）：做過的記住
    private static let lock = NSLock()
    private static var texts: [String: Text] = [:]
    private static var symbolWidths: [String: CGFloat?] = [:]

    /// 一句話：認得的 emoji 換成符號（跟著字的大小、粗細、顏色），其他照字
    static func text(_ s: String) -> Text {
        lock.lock(); let kept = texts[s]; lock.unlock()
        if let kept { return kept }
        var out = Text(verbatim: ""), run = ""
        for ch in s {
            if let n = name(ch) {
                if !run.isEmpty { out = out + Text(verbatim: run); run = "" }
                out = out + Text(Image(systemName: n))
            } else {
                run.append(ch)
            }
        }
        if !run.isEmpty { out = out + Text(verbatim: run) }
        lock.lock(); if texts.count > 200 { texts.removeAll() }; texts[s] = out; lock.unlock()
        return out
    }

    /// 一個 SF Symbol 跟這個字型同樣大小、粗細時多寬（沒有這個符號就 nil）
    static func symbolWidth(_ name: String, font: NSFont) -> CGFloat? {
        let key = "\(name)|\(font.pointSize)"
        lock.lock(); let kept = symbolWidths[key]; lock.unlock()
        if let kept { return kept }
        let config = NSImage.SymbolConfiguration(pointSize: font.pointSize, weight: .semibold)
        let w = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(config)?.size.width
        lock.lock(); symbolWidths[key] = .some(w); lock.unlock()
        return w
    }

    /// 一句話畫出來多寬（BubbleLine 換寬度用）：字用 font 量，符號用同樣大小、粗細的符號量
    static func width(_ s: String, font: NSFont) -> Double {
        var total: CGFloat = 0, run = ""
        let measure = { (t: String) in (t as NSString).size(withAttributes: [.font: font]).width }
        for ch in s {
            if let n = name(ch), let w = symbolWidth(n, font: font) {
                total += measure(run) + w; run = ""
            } else {
                run.append(ch)
            }
        }
        return Double(ceil(total + measure(run)))
    }
}
