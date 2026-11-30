import CoreGraphics
import Testing
@testable import Deskmates

// 編輯版面時拖著一格：什麼時候跟隔壁換位置、放開時算第幾個
@MainActor @Suite struct DragTests {
    /// 三格一排，各 100 寬、中間空 12
    private func row() -> LayoutUI {
        let ui = LayoutUI()
        for (i, n) in ["a", "b", "c"].enumerated() { ui.frames["e." + n] = CGRect(x: CGFloat(i) * 112, y: 0, width: 100, height: 50) }
        return ui
    }

    @Test func swapsPastHalfOfNeighbour() {
        let ui = row()
        var got: [String]?
        // 換的門檻：(100 + 12) / 2 + 4 = 60
        ui.move("a", by: CGSize(width: 60, height: 0), order: ["a", "b", "c"], prefix: "e.", gap: 12, lift: 40) { got = $0 }
        #expect(got == nil)
        ui.move("a", by: CGSize(width: 61, height: 0), order: ["a", "b", "c"], prefix: "e.", gap: 12, lift: 40) { got = $0 }
        #expect(got == ["b", "a", "c"])
        #expect(ui.hand.offset.width == CGFloat(61 - 112))       // 換了格子，手還在原地：補回去
    }

    @Test func manyAtOnce() {
        let ui = row()
        var got: [String]?
        ui.move("a", by: CGSize(width: 230, height: 0), order: ["a", "b", "c"], prefix: "e.", gap: 12, lift: 40) { got = $0 }
        #expect(got == ["b", "c", "a"])
    }

    @Test func liftedOffRowDoesNotSwap() {
        let ui = row()
        var got: [String]?
        ui.move("a", by: CGSize(width: 200, height: 41), order: ["a", "b", "c"], prefix: "e.", gap: 12, lift: 40) { got = $0 }
        #expect(got == nil)
        #expect(ui.hand.offset == CGSize(width: 200, height: 41))
    }

    @Test func slotCountsLeftOfHand() {
        let ui = row()
        #expect(ui.slot(["a", "b", "c"], prefix: "e.", x: 0) == 0)
        #expect(ui.slot(["a", "b", "c"], prefix: "e.", x: 51) == 1)
        #expect(ui.slot(["a", "b", "c"], prefix: "e.", x: 500) == 3)
        #expect(ui.slot(["a", "zz"], prefix: "e.", x: 500) == 1)      // 不知道在哪的不算
    }

    @Test func overRowHasSlack() {
        let ui = LayoutUI()
        ui.rows["tabs"] = CGRect(x: 0, y: 0, width: 100, height: 20)
        #expect(ui.over("tabs", CGPoint(x: -7, y: 10)))
        #expect(!ui.over("tabs", CGPoint(x: -9, y: 10)))
        #expect(!ui.over("tabs", CGPoint(x: 50, y: 25)))
        #expect(ui.over("tabs", CGPoint(x: 50, y: 25), slack: 6))
        #expect(!ui.over("page", CGPoint(x: 50, y: 10)))
    }
}
