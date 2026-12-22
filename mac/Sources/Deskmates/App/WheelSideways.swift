import AppKit

/// 滑鼠滾輪只有上下，左右捲的那幾排（托盤、桌布、衣櫃、路線、編輯工具列…）就捲不動。
/// 整個 App 聽一次：指著左右捲的一排時，滾輪往下＝往右、往上＝往左。觸控板和 Magic Mouse 照原本的。
final class WheelSideways {
    static let shared = WheelSideways()
    private var monitor: Any?
    private weak var row: NSScrollView?      // 這一輪在捲哪一排（nil＝這一輪不是從一排上面開始的）
    private var target: CGFloat = 0          // 動畫要去的位置，連滾幾格才接得上
    private var last: TimeInterval = -1
    /// 隔這麼久沒滾就算新的一輪。同一輪不換對象：整頁往下捲，途中經過一排不會被它攔走
    private static let gap: TimeInterval = 0.3

    func install() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] e in
            self?.handle(e) == true ? nil : e
        }
    }

    /// 滑鼠滾輪（觸控板和 Magic Mouse 會帶 phase），而且是上下的（按著 Shift 系統已經換成左右了）
    static func isWheel(_ e: NSEvent) -> Bool {
        e.phase.isEmpty && e.momentumPhase.isEmpty && abs(e.scrollingDeltaY) > abs(e.scrollingDeltaX)
    }

    /// 滑鼠指著的那一排；不是滾輪、沒指著就是 nil
    static func row(under e: NSEvent) -> NSScrollView? {
        guard isWheel(e), let root = e.window?.contentView else { return nil }
        return row(at: e.locationInWindow, in: root)
    }

    /// 最上面、最裡面的捲動區是左右捲的才算。p 是視窗座標
    static func row(at p: CGPoint, in root: NSView) -> NSScrollView? {
        guard let s = scroller(at: p, in: root), sideways(s) else { return nil }
        return s
    }

    private static func scroller(at p: CGPoint, in v: NSView) -> NSScrollView? {
        guard !v.isHidden, v.alphaValue > 0.01 else { return nil }
        let inside = v.bounds.contains(v.convert(p, from: nil))
        if v is NSScrollView, !inside { return nil }
        for s in v.subviews.reversed() { if let hit = scroller(at: p, in: s) { return hit } }
        return inside ? v as? NSScrollView : nil
    }

    private static func sideways(_ s: NSScrollView) -> Bool {
        guard let doc = s.documentView else { return false }
        let see = s.contentView.bounds.size
        return doc.frame.width > see.width + 1 && doc.frame.height <= see.height + 1
    }

    /// 外面還有可以上下捲的頁面嗎
    private static func pageAround(_ s: NSScrollView) -> Bool {
        var v = s.superview
        while let at = v {
            if let o = at as? NSScrollView, let doc = o.documentView, doc.frame.height > o.contentView.bounds.height + 1 { return true }
            v = at.superview
        }
        return false
    }

    /// 處理掉了回 true（事件不再往下傳）
    private func handle(_ e: NSEvent) -> Bool {
        guard Self.isWheel(e) else { return false }
        return scroll(Self.row(under: e), by: Self.distance(e.scrollingDeltaY, precise: e.hasPreciseScrollingDeltas),
                      at: e.timestamp, animated: !e.hasPreciseScrollingDeltas)
    }

    /// 往右多少點。一格一格的滾輪給的是行數，慢慢滾不到一行也算一行
    static func distance(_ dy: CGFloat, precise: Bool) -> CGFloat {
        precise || dy == 0 ? -dy : (dy < 0 ? 1 : -1) * max(1, abs(dy)) * 40
    }

    func scroll(_ under: NSScrollView?, by d: CGFloat, at now: TimeInterval, animated: Bool) -> Bool {
        let fresh = last < 0 || now - last > Self.gap
        last = now
        if fresh {
            row = under
            if let under { target = under.contentView.bounds.minX }
        }
        guard let s = row, s === under else { return false }
        let clip = s.contentView
        var to = clip.bounds
        to.origin.x = target + max(-clip.bounds.width * 0.8, min(clip.bounds.width * 0.8, d))
        to = clip.constrainBoundsRect(to)
        if abs(to.minX - target) < 0.5 {
            // 到底了：再滾一輪就讓外面的頁面捲；沒有外面的頁面就吃掉（不然房間會跟著縮放）
            if fresh, Self.pageAround(s) { row = nil; return false }
            return true
        }
        target = to.minX
        if animated {
            NSAnimationContext.runAnimationGroup { c in
                c.duration = 0.16
                c.timingFunction = CAMediaTimingFunction(name: .easeOut)
                clip.animator().setBoundsOrigin(to.origin)
            }
        } else {
            clip.setBoundsOrigin(to.origin)
        }
        s.reflectScrolledClipView(clip)
        return true
    }
}
