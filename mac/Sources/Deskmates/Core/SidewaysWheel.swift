import AppKit

/// 滑鼠滾輪（不是觸控板）只會上下滾：游標在只能左右捲的列（換裝的列、房間的家具和地板、天空、桌布、托盤）上時，
/// 換成左右捲。觸控板本來就能左右滑，不動它。Windows 的 mates.js、room/window.js 的 wheel 也這樣做
enum SidewaysWheel {
    private static var monitor: Any?
    /// 一格滾輪捲多遠（點）
    private static let step: CGFloat = 40

    static func install() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { e in
            guard !e.hasPreciseScrollingDeltas, e.scrollingDeltaX == 0, e.scrollingDeltaY != 0,
                  let content = e.window?.contentView, let hit = content.hitTest(e.locationInWindow) else { return e }
            var view: NSView? = hit
            while let v = view {
                if let sv = v as? NSScrollView, let doc = sv.documentView {
                    let clip = sv.contentView, seen = clip.bounds
                    // 自己能上下捲的（整頁、清單）照舊；只有左右多出來的才換
                    if doc.frame.height > seen.height + 1 { return e }
                    if doc.frame.width > seen.width + 1 {
                        let lo = doc.frame.minX, hi = doc.frame.maxX - seen.width
                        let x = min(hi, max(lo, seen.origin.x - e.scrollingDeltaY * step))
                        guard x != seen.origin.x else { return nil }
                        clip.scroll(to: NSPoint(x: x, y: seen.origin.y))
                        sv.reflectScrolledClipView(clip)
                        return nil
                    }
                }
                view = v.superview
            }
            return e
        }
    }
}
