import CoreGraphics
import Foundation
import Testing
@testable import Deskmates

// 卡片版面的純計算：元素多寬、放不放得下、改版面（搬頁、新頁、拿掉、併頁）

@Suite struct ElementTests {
    @Test func minimums() {
        let min: [String: CGFloat] = ["music": 300, "clock": 240, "battery": 180, "ai": 250, "tray": 240,
                                      "shortcuts": 210, "shot": 250, "wallpaper": 250, "pomodoro": 190, "git": 300, "mates": 600]
        for e in Config.allElements { #expect(Element.min(e) == min[e], "\(e) min") }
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

    /// 自己一頁的，都要補滿整排
    @Test func aloneFillsTheRow() {
        for e in Config.allElements { #expect(Element.widths([e], 1036)[e] == 1036, "\(e)") }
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
}

/// 卡片固定一樣寬：版面怎麼排都不變；拿著一塊時分頁那排也不搬
@Suite struct FixedWidthTests {
    private let isl = CGRect(x: 775, y: 0, width: 186, height: 32)      // 瀏海
    private func fit(_ tabs: CGFloat, _ keep: Bool? = nil) -> (half: CGFloat, below: Bool) {
        CardLayout.fit(island: isl, group: isl, bar: isl, tabs: tabs, keepBelow: keep)
    }
    @Test func sameForEveryLayout() {
        let all = Config.allElements
        for pages in [[["clock"]], [["music", "clock", "battery", "ai"], ["tray", "shot"], ["wallpaper"], ["pomodoro"], ["git"], ["mates"]],
                      [["music", "clock"], ["battery"], ["tray", "shot"], ["wallpaper"], ["pomodoro"], ["git"], ["mates"], ["shortcuts"], ["ai"]],
                      all.map { [$0] }] {
            let w = IslandController.tabsEstimate(pages)
            #expect(fit(w).half == CardLayout.width / 2, "\(pages.count) pages, tabs \(w)")
            #expect(fit(w).below == false, "\(pages.count) pages, tabs \(w)")
        }
    }
    @Test func tabsStayWhileHolding() {
        #expect(fit(460).below == true)              // 真的放不下才搬到島下面
        #expect(fit(460, false).below == false)      // 拿著一塊：不搬
        #expect(fit(460, false).half > CardLayout.width / 2)     // 撐寬放得下分頁
        #expect(fit(300, true).below == true)        // 本來就在下面的也留在下面
        #expect(fit(460).half == CardLayout.width / 2)
    }
}

/// 拿著一塊時排成放開後的樣子（Lift.swift）
@Suite(.serialized) @MainActor struct LiftTests {
    let base = [LayoutPage(id: 1, items: ["music", "clock"]), LayoutPage(id: 2, items: ["tray", "shot"]), LayoutPage(id: 3, items: ["git"])]
    private func lift(_ e: String, _ t: Lifted.Target) -> [[String]] { PageOps.lift([e], to: t, fresh: 9, base: base) { $0 != "mates" }.map(\.items) }

    @Test func showsWhereItWouldLand() {
        #expect(lift("clock", .page(2, nil)) == [["music"], ["tray", "shot", "clock"], ["git"]])
        #expect(lift("clock", .page(2, 0)) == [["music"], ["clock", "tray", "shot"], ["git"]])
        #expect(lift("clock", .page(1, 0)) == [["clock", "music"], ["tray", "shot"], ["git"]])
        #expect(lift("clock", .fresh(nil)) == [["music"], ["tray", "shot"], ["git"], ["clock"]])
        #expect(lift("clock", .fresh(2)) == [["music"], ["clock"], ["tray", "shot"], ["git"]])       // 插在兩頁中間
        #expect(lift("clock", .fresh(1)) == [["clock"], ["music"], ["tray", "shot"], ["git"]])
        #expect(lift("clock", .off) == [["music"], ["tray", "shot"], ["git"]])
        #expect(lift("battery", .page(3, 1)) == [["music", "clock"], ["tray", "shot"], ["git", "battery"]])      // 從下面那排來的
    }

    /// 對準一顆＝併進去，對準兩顆中間＝自己一頁
    @Test func onATabOrBetweenTwo() {
        func f(_ x: CGFloat, _ w: CGFloat) -> CGRect { CGRect(x: x, y: 6, width: w, height: 26) }
        let tabs = [(id: 1, frame: f(30, 90)), (id: 2, frame: f(126, 34)), (id: 3, frame: f(166, 34))]
        func at(_ x: CGFloat) -> PageOps.TabSpot { PageOps.tabSpot(x, tabs, fresh: 9) }
        #expect(at(75) == .on(1))
        #expect(at(143) == .on(2))
        #expect(at(20) == .between(1))        // 最前面
        #expect(at(115) == .between(2))
        #expect(at(123) == .between(2))       // 縫裡
        #expect(at(129) == .between(2))
        #expect(at(163) == .between(3))
        #expect(at(197) == .between(nil))
        #expect(at(400) == .between(nil))     // 「＋」那邊
    }

    /// 分頁讓開之後，手不動，答案不變（不會一直跳）
    @Test func staysPutAfterMakingRoom() {
        func f(_ x: CGFloat, _ w: CGFloat) -> CGRect { CGRect(x: x, y: 6, width: w, height: 26) }
        let w: [CGFloat] = [90, 34, 34, 57]
        func row(_ ids: [Int], _ widths: [CGFloat]) -> [(id: Int, frame: CGRect)] {
            var x: CGFloat = 30
            return zip(ids, widths).map { id, w in defer { x += w + 6 }; return (id: id, frame: f(x, w)) }
        }
        let before = row([1, 2, 3, 4], w)
        for x in stride(from: CGFloat(10), through: 300, by: 1) {
            guard case .between(let b) = PageOps.tabSpot(x, before, fresh: 9) else { continue }
            let i = b.map { $0 - 1 } ?? 4
            var ids = [1, 2, 3, 4], ws = w
            ids.insert(9, at: i); ws.insert(34, at: i)
            let now = PageOps.tabSpot(x, row(ids, ws), fresh: 9)
            #expect(now == .on(9) || now == .between(b), "x=\(x) \(now)")
        }
    }

    @Test func emptiedPageStaysUntilReleased() {
        #expect(lift("git", .page(1, nil)) == [["music", "clock", "git"], ["tray", "shot"], []])
        #expect(PageOps.lift(["git"], to: .page(1, nil), fresh: 9, base: base) { _ in true }.map(\.id) == [1, 2, 3])
    }

    /// 拖整頁（分頁）：到別的分頁上＝整頁併過去，原本那顆空著等放開；到兩顆中間＝換順序
    @Test func wholePage() {
        func whole(_ id: Int, _ t: Lifted.Target, _ from: [LayoutPage]? = nil) -> [LayoutPage] {
            PageOps.lift(base.first { $0.id == id }!.items, to: t, fresh: id, base: from ?? base) { $0 != "mates" }
        }
        func show(_ p: [LayoutPage]) -> [String] { p.map { "\($0.id):" + $0.items.joined(separator: ",") } }
        #expect(whole(3, .fresh(nil)) == base)                 // 剛拿起來：什麼都沒變
        #expect(whole(1, .fresh(2)) == base)
        #expect(show(whole(3, .page(2, nil))) == ["1:music,clock", "2:tray,shot,git", "3:"])
        #expect(show(whole(2, .page(1, 0))) == ["1:tray,shot,music,clock", "2:", "3:git"])
        #expect(show(whole(3, .fresh(1))) == ["3:git", "1:music,clock", "2:tray,shot"])
        #expect(show(whole(1, .fresh(nil))) == ["2:tray,shot", "3:git", "1:music,clock"])
        #expect(show(whole(3, .page(1, nil), whole(3, .fresh(2)))) == ["1:music,clock,git", "3:", "2:tray,shot"])      // 換過順序再併：空的留在換到的地方
    }

    private func hold(_ ui: LiftUI, _ land: @escaping () -> Void = {}) {
        ui.pick(Lifted(items: ["clock"], base: base, fresh: 9, grab: .center, target: .page(1, 1)), at: .zero, track: { _ in }, land: land)
    }

    /// 經過分頁不切，停一下才切；還沒切就放開，現在就切
    @Test func dwellsBeforeSwitching() async throws {
        let ui = LiftUI()
        var went: [String] = [], landed = 0
        hold(ui) { landed += 1 }
        ui.wait("a") { went.append("a") }
        ui.wait("b") { went.append("b") }      // 馬上走到下一顆：a 不算
        try await Task.sleep(nanoseconds: 400_000_000)
        #expect(went == ["b"])
        ui.wait("c") { went.append("c") }
        ui.release()
        #expect(went == ["b", "c"])
        #expect(landed == 1)
        try await Task.sleep(nanoseconds: 300_000_000)
        #expect(went == ["b", "c"])            // 不會再切一次
    }

    @Test func clearsAfterLanding() async throws {
        let ui = LiftUI()
        hold(ui)
        #expect(ui.holding && ui.draft == base)
        ui.settle { CGRect(x: 0, y: 0, width: 10, height: 10) }
        #expect(!ui.holding && ui.draft == nil)
        for _ in 0..<40 where ui.now != nil { try await Task.sleep(nanoseconds: 50_000_000) }
        #expect(ui.now == nil)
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
        #expect(try decode("{}").pageLists == [["music", "clock", "battery", "ai"], ["tray", "shortcuts", "shot"], ["wallpaper"], ["pomodoro"], ["git"], ["mates"]])
    }

    @Test func oldHomeOnlyMusicGetsClock() throws {
        let c = try decode(#"{"pages": ["home", "tray"], "home": ["music"]}"#)
        #expect(c.pageLists == [["music", "clock"], ["tray", "shortcuts", "shot"]])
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
