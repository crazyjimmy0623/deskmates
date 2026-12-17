import AppKit
import Testing
@testable import Deskmates

// 泡泡裡 emoji 換成的 SF Symbol 都要在這台系統上有（名字打錯會什麼都不畫）
@Suite struct GlyphsTests {
    @Test func everySymbolExists() {
        for name in Set(Glyphs.emoji.values) {
            #expect(NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil, "\(name)")
        }
    }

    @Test func emojiBecomeSymbols() {
        #expect(Glyphs.name("🍅") == "timer")
        #expect(Glyphs.name("🛋️") == "zzz")         // 有 U+FE0F 的也認得
        #expect(Glyphs.name("字") == nil)
        #expect(Glyphs.name("A") == nil)
        for (key, name) in Glyphs.emoji { #expect(Glyphs.name(Character(key)) == name, "\(key)") }    // 每個都認得（不會被當成一般的字跳過）
        #expect(Glyphs.width("🍅 專注", font: .ui(.body, true)) > Glyphs.width("專注", font: .ui(.body, true)))
    }
}
