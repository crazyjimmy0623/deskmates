import AppKit
import SwiftUI

// 從 Dock 拖 App 到島上。Dock 不把檔案交給別的程式（拖曳剪貼簿裡什麼都沒有），一般的拖放收不到；
// 所以滑鼠按下去時問 Dock 那是哪個 App（輔助使用，跟讀島同一個權限），拖離 Dock 夠遠就算正在拖它。
// 圖示在 Dock 外面放開會被「移除」（取消固定）：到了島邊就請 Dock 收回去，換島自己畫一個跟著滑鼠（HeldApp）
final class DockDrag {
    /// 按著的 App（還沒拖遠的也算），放開就沒了
    private(set) var app: URL?
    private var start = CGPoint.zero
    private var pressed = false, away = false
    private let ask: (CGPoint) -> URL?

    init(ask: @escaping (CGPoint) -> URL? = DockDrag.appInDock) { self.ask = ask }

    /// 每一拍叫一次（m＝滑鼠，原點在左下）。回傳正在拖的 App
    func step(pressed now: Bool, mouse m: CGPoint) -> URL? {
        if now && !pressed {
            start = m
            app = ask(m)
        } else if !now {
            app = nil
            away = false
        }
        pressed = now
        guard let app else { return nil }
        if hypot(m.x - start.x, m.y - start.y) > 90 { away = true }      // 在 Dock 裡換位置、點一下手滑了一點不算
        return away ? app : nil
    }

    /// 這個點底下是不是 Dock 上的 App。只在螢幕邊邊（Dock 會在的地方）才問，平常按滑鼠不多做事
    static func appInDock(_ m: CGPoint) -> URL? {
        guard let screen = NSScreen.screens.first(where: { $0.frame.insetBy(dx: -1, dy: -1).contains(m) }), nearEdge(m, screen.frame),
              AXIsProcessTrusted(), let main = NSScreen.screens.first,
              let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else { return nil }
        let el = AXUIElementCreateApplication(dock.processIdentifier)
        AXUIElementSetMessagingTimeout(el, 0.05)       // 平常不到 1 毫秒；Dock 卡住時島不跟著卡
        var hit: AXUIElement?
        guard AXUIElementCopyElementAtPosition(el, Float(m.x), Float(main.frame.maxY - m.y), &hit) == .success, let hit else { return nil }
        AXUIElementSetMessagingTimeout(hit, 0.05)
        func get(_ k: String) -> AnyObject? { var v: AnyObject?; return AXUIElementCopyAttributeValue(hit, k as CFString, &v) == .success ? v : nil }
        guard get(kAXSubroleAttribute) as? String == "AXApplicationDockItem", let url = get("AXURL") as? URL, Shortcuts.onlyApps([url]) else { return nil }
        return url
    }

    /// 請 Dock 把手上的圖示收回去：按一下 Esc，只送給 Dock（送給大家的話，正在用的視窗也會收到）
    static func giveBack() {
        guard let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else { return }
        for down in [true, false] { CGEvent(keyboardEventSource: nil, virtualKey: 53, keyDown: down)?.postToPid(dock.processIdentifier) }
    }

    /// Dock 在下、左或右；放大時最高大約 150
    static func nearEdge(_ m: CGPoint, _ f: CGRect) -> Bool { m.y < f.minY + 170 || m.x < f.minX + 170 || m.x > f.maxX - 170 }
}

/// 從 Dock 接過來、正跟著滑鼠的 App 圖示（面板座標）
final class HeldApp: ObservableObject {
    @Published private(set) var icon: NSImage?
    @Published private(set) var shown = false        // 離開卡片就藏起來（還沒放開，可以再拖回來）
    @Published private(set) var at = CGPoint.zero

    func take(_ app: URL) { icon = NSWorkspace.shared.icon(forFile: app.resolvingSymlinksInPath().path) }
    func move(to p: CGPoint, shown on: Bool) {
        if at != p { at = p }
        if shown != on { shown = on }
    }
    func drop() {
        guard icon != nil else { return }
        icon = nil
        shown = false
    }
}

struct HeldAppView: View {
    @ObservedObject var held: HeldApp
    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            if let icon = held.icon, held.shown {
                Image(nsImage: icon).resizable().interpolation(.high)
                    .frame(width: 56, height: 56)
                    .shadow(color: .black.opacity(0.4), radius: 8, y: 3)
                    .transition(.opacity)
                    .position(held.at)
            }
        }
        .animation(Motion.fade, value: held.shown)
        .allowsHitTesting(false)
    }
}
