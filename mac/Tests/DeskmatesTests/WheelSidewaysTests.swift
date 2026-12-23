import AppKit
import SwiftUI
import Testing
@testable import Deskmates

// 滑鼠滾輪捲左右捲的那幾排（真的 SwiftUI ScrollView）
@MainActor @Suite struct WheelSidewaysTests {
    private func window<V: View>(_ v: V) -> NSWindow {
        let w = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 200, height: 200), styleMask: .borderless, backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false
        w.contentView = NSHostingView(rootView: v.frame(width: 200, height: 200))
        w.contentView?.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        return w
    }
    private func strip(_ width: CGFloat) -> some View {
        ScrollView(.horizontal, showsIndicators: false) { Color.red.frame(width: width, height: 50) }.frame(height: 50)
    }

    @Test func scrollsARowAndStopsAtTheEnd() throws {
        let w = window(VStack(spacing: 0) { strip(500); Spacer(minLength: 0) })
        let root = try #require(w.contentView)
        #expect(WheelSideways.row(at: CGPoint(x: 100, y: 50), in: root) == nil)      // 下面空的
        let s = try #require(WheelSideways.row(at: CGPoint(x: 100, y: 175), in: root))
        let wheel = WheelSideways()
        #expect(wheel.scroll(s, by: 40, at: 1, animated: false))
        #expect(s.contentView.bounds.minX == 40)
        for i in 1...5 { #expect(wheel.scroll(s, by: 100, at: 1 + Double(i) * 0.1, animated: false)) }
        #expect(s.contentView.bounds.minX == 300)
        #expect(wheel.scroll(s, by: 40, at: 9, animated: false))       // 到底、外面沒有頁面：吃掉
        #expect(wheel.scroll(s, by: -100, at: 10, animated: false))
        #expect(s.contentView.bounds.minX == 200)
    }

    // 螢幕睡著時系統不跑動畫，捲不到底
    @Test(.enabled(if: CGDisplayIsAsleep(CGMainDisplayID()) == 0)) func animatedNotchesAddUp() throws {
        let w = window(strip(500))
        let root = try #require(w.contentView)
        let s = try #require(WheelSideways.row(at: CGPoint(x: 100, y: 100), in: root))
        let wheel = WheelSideways()
        for i in 0..<3 { #expect(wheel.scroll(s, by: 40, at: 1 + Double(i) * 0.02, animated: true)) }
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))
        #expect(abs(s.contentView.bounds.minX - 120) < 1)
    }

    @Test func leavesPagesAndShortRowsAlone() throws {
        let short = window(strip(100))
        let shortRoot = try #require(short.contentView)
        #expect(WheelSideways.row(at: CGPoint(x: 100, y: 100), in: shortRoot) == nil)
        let page = window(ScrollView(.vertical) { VStack(spacing: 0) { strip(500); Color.blue.frame(height: 600) } })
        let root = try #require(page.contentView)
        #expect(WheelSideways.row(at: CGPoint(x: 100, y: 50), in: root) == nil)
        let s = try #require(WheelSideways.row(at: CGPoint(x: 100, y: 175), in: root))
        let wheel = WheelSideways()
        // 頁面捲到一半經過這排：不攔；停一下再滾才捲它；到底後新的一輪還給頁面
        #expect(!wheel.scroll(nil, by: 40, at: 1, animated: false))
        #expect(!wheel.scroll(s, by: 40, at: 1.1, animated: false))
        #expect(wheel.scroll(s, by: 40, at: 2, animated: false))
        #expect(wheel.scroll(s, by: -40, at: 3, animated: false))
        #expect(!wheel.scroll(s, by: -40, at: 4, animated: false))
    }

    @Test func distances() {
        #expect(WheelSideways.distance(-0.1, precise: false) == 40)
        #expect(WheelSideways.distance(3, precise: false) == -120)
        #expect(WheelSideways.distance(-7, precise: true) == 7)
    }
}
