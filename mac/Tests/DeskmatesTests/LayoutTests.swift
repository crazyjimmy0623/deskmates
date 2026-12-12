import CoreGraphics
import Foundation
import Testing
@testable import Deskmates

// 卡片版面的純計算：元素多寬、放不放得下、改版面（搬頁、新頁、拿掉、併頁）

@Suite struct ElementTests {
    @Test func minAndPref() {
        let min: [String: CGFloat] = ["music": 300, "clock": 240, "battery": 180, "ai": 250, "tray": 240,
                                      "shot": 250, "wallpaper": 250, "pomodoro": 190, "git": 300, "mates": 600]
        let pref: [String: CGFloat] = ["music": 300, "clock": 240, "battery": 180, "ai": 280, "tray": 320,
                                       "shot": 260, "wallpaper": 300, "pomodoro": 190, "git": 340, "mates": 600]
        for e in Config.allElements {
            #expect(Element.min(e) == min[e], "\(e) min")
            #expect(Element.pref(e) == pref[e], "\(e) pref")
        }
    }

    @Test func natural() {
        #expect(Element.natural(["ai", "tray"]) == 612)
        #expect(Element.natural([]) == 0)
    }

    @Test func spareTakesTheRest() {
        // 沒有會長大的：照 spare 的順序挑一個（時鐘）吃掉剩下的
        let w = Element.widths(["clock", "music"], 700)
        #expect(w["clock"] == 388)
        #expect(w["music"] == 300)
    }

    @Test func growersFillLikeWater() {
        // 先把窄的補到跟寬的一樣，再一起長
        let w = Element.widths(["git", "ai", "battery"], 1000)
        #expect(w["ai"] == 398)
        #expect(w["git"] == 398)
        #expect(w["battery"] == 180)
    }

    @Test func clockWidensWhenRoom() {
        let w = Element.widths(["clock", "ai"], 800)
        #expect(w["clock"] == 330)
        #expect(w["ai"] == 458)
    }

    @Test func tooNarrowKeepsMin() {
        let w = Element.widths(["mates", "git"], 500)
        #expect(w["mates"] == 600)
        #expect(w["git"] == 300)
    }

    @Test func fittingDropsFromTheEnd() {
        #expect(Element.fitting(["mates", "git", "music"], 912) == ["mates", "git"])
        #expect(Element.fitting(["mates", "git"], 911) == ["mates"])
        #expect(Element.fitting(["mates"], 100) == ["mates"])      // 至少留一個
    }

    @Test func height() {
        #expect(Element.height(["mates", "clock"]) == Element.tall)
        #expect(Element.height(["clock"]) == CardLayout.body)
    }
}

@Suite struct PageOpsTests {
    private func pages(_ l: [(Int, [String])]) -> [LayoutPage] { l.map { LayoutPage(id: $0.0, items: $0.1) } }
    private let all: (String) -> Bool = { _ in true }

    @Test func reorderLeavesHiddenInPlace() {
        #expect(PageOps.reorder(["x", "a", "b"], shown: ["a", "b"], to: ["b", "a"]) == ["x", "b", "a"])
    }

    @Test func removeDropsEmptyPages() {
        let p = pages([(1, ["a", "b"]), (2, ["c"])])
        #expect(PageOps.remove("b", from: p) == pages([(1, ["a"]), (2, ["c"])]))
        #expect(PageOps.remove("c", from: p) == pages([(1, ["a", "b"])]))
    }

    @Test func putMovesBetweenPages() {
        let p = pages([(1, ["a", "b"]), (2, ["c"])])
        #expect(PageOps.put("c", in: 1, at: 0, pages: p, visible: all) == pages([(1, ["c", "a", "b"])]))
        #expect(PageOps.put("a", in: 2, at: nil, pages: p, visible: all) == pages([(1, ["b"]), (2, ["c", "a"])]))
        #expect(PageOps.put("a", in: 9, at: nil, pages: p, visible: all) == p)    // 沒有那一頁：不動
    }

    @Test func putCountsOnlyVisibleSlots() {
        let p = pages([(1, ["x", "a", "b"])])
        #expect(PageOps.put("c", in: 1, at: 0, pages: p, visible: { $0 != "x" }) == pages([(1, ["x", "c", "a", "b"])]))
    }

    @Test func splitMakesNewPage() {
        let p = pages([(1, ["a", "b"]), (2, ["c"])])
        #expect(PageOps.split("a", newID: 9, before: nil, pages: p) == pages([(1, ["b"]), (2, ["c"]), (9, ["a"])]))
        // 原本那一頁空了：用原本的號碼
        #expect(PageOps.split("c", newID: 9, before: 1, pages: p) == pages([(2, ["c"]), (1, ["a", "b"])]))
    }

    @Test func mergeWholePage() {
        let p = pages([(1, ["a", "b"]), (2, ["c"])])
        #expect(PageOps.merge(2, into: 1, at: 1, pages: p, visible: all) == pages([(1, ["a", "c", "b"])]))
        #expect(PageOps.merge(1, into: 1, at: 0, pages: p, visible: all) == p)
    }
}

@Suite struct ConfigTests {
    private func decode(_ json: String) throws -> Config { try JSONDecoder().decode(Config.self, from: Data(json.utf8)) }

    @Test func layoutDropsUnknownAndRepeats() throws {
        let c = try decode(#"{"layout": [["music", "music", "bogus"], [], ["clock"]]}"#)
        #expect(c.pageLists == [["music"], ["clock"]])
    }

    @Test func emptyFallsBackToClock() throws {
        #expect(try decode(#"{"layout": [["bogus"]]}"#).pageLists == [["clock"]])
    }

    @Test func oldDefault() throws {
        #expect(try decode("{}").pageLists == [["music", "clock", "battery", "ai"], ["tray", "shot"], ["wallpaper"], ["pomodoro"], ["git"], ["mates"]])
    }

    @Test func oldHomeOnlyMusicGetsClock() throws {
        let c = try decode(#"{"pages": ["home", "tray"], "home": ["music"]}"#)
        #expect(c.pageLists == [["music", "clock"], ["tray", "shot"]])
    }

    @Test func defaults() throws {
        let c = try decode("{}")
        #expect(c.hotkeySpec == "ctrl+option+space")
        #expect(c.shotsToTray)
        #expect(c.clipCount == 8)
        #expect(try decode(#"{"clipboardHistory": -3}"#).clipCount == 0)
    }
}

@Suite struct SpringTests {
    @Test func settlesOnTarget() {
        var s = Spring(0, response: 0.3, damping: 1)
        s.target = 1
        for _ in 0..<600 { s.step(1.0 / 60) }
        #expect(s.settled)
        #expect(s.value == 1)
    }

    @Test func snapStops() {
        var s = Spring(0, response: 0.3, damping: 0.8)
        s.target = 5
        s.step(1.0 / 60)
        s.snap(2)
        #expect(s.settled && s.value == 2)
    }
}
