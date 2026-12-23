import CoreGraphics
import Testing
@testable import Deskmates

// 編輯版面時拖著一格：手在哪一排、放開時算第幾個
@MainActor @Suite struct DragTests {
    /// 三格一排，各 100 寬、中間空 12
    private func row() -> LayoutUI {
        let ui = LayoutUI()
        for (i, n) in ["a", "b", "c"].enumerated() { ui.frames["e." + n] = CGRect(x: CGFloat(i) * 112, y: 0, width: 100, height: 50) }
        return ui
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
