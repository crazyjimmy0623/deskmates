import CoreGraphics
import Foundation
import Testing
@testable import Deskmates

// 捷徑那一格（Card/Shortcuts.swift）：存成什麼、排成幾欄、拖著換順序

@Suite struct ShortcutTests {
    private func decode(_ json: String) throws -> Config { try JSONDecoder().decode(Config.self, from: Data(json.utf8)) }

    @Test func oldSettingsKeepTheTerminal() throws {
        #expect(try decode("{}").shortcutList == ["terminal"])
        #expect(try decode(#"{"shortcuts": []}"#).shortcutList == [])      // 全部拿掉就是空的，不會自己長回來
        #expect(try decode(#"{"shortcuts": ["", "/a.app", "terminal", "/a.app"]}"#).shortcutList == ["/a.app", "terminal"])
    }

    @Test func homeIsWrittenAsTilde() {
        let u = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Documents/x y.txt")
        #expect(Shortcuts.key(u) == "~/Documents/x y.txt")
        #expect(Shortcuts.url("~/Documents/x y.txt").path == u.path)
        #expect(Shortcuts.key(URL(fileURLWithPath: "/Applications/Safari.app/")) == "/Applications/Safari.app")
    }

    @Test func droppedOnesGoLastAndOnlyOnce() {
        let a = URL(fileURLWithPath: "/Applications/A.app"), b = URL(fileURLWithPath: "/Applications/B.app")
        #expect(Shortcuts.adding([a, b, a], to: ["terminal"]) == ["terminal", "/Applications/A.app", "/Applications/B.app"])
        #expect(Shortcuts.adding([a], to: ["/Applications/A.app", "terminal"]) == ["/Applications/A.app", "terminal"])
        #expect(Shortcuts.adding([URL(string: "https://example.com")!], to: []) == [])
    }

    @Test func whichTerminal() {
        let have = [SessionFocus.ghostty, SessionFocus.terminal]
        #expect(Shortcuts.bundle("terminal", installed: have) == SessionFocus.ghostty)      // 以前的寫法：裝了的第一個
        #expect(Shortcuts.bundle("terminal", installed: [SessionFocus.terminal]) == SessionFocus.terminal)
        #expect(Shortcuts.bundle("terminal:com.apple.Terminal", installed: have) == SessionFocus.terminal)
        #expect(Shortcuts.bundle("terminal:com.googlecode.iterm2", installed: have) == nil)  // 沒裝：先不列
        #expect(Shortcuts.bundle("/Applications/Ghostty.app", installed: have) == nil)       // 直接打開 App 的捷徑不算
        #expect(!Shortcuts.isTerminal("~/terminal"))
        #expect(TerminalApp.known.last?.id == SessionFocus.terminal)
        #expect(Set(TerminalApp.known.map(\.id)).count == TerminalApp.known.count)
        for t in TerminalApp.known { if case .script = t.way { #expect(AutomationAccess.targets.contains(t.id)) } }   // 要控制它的，權限說明裡也要有
    }

    @Test func launchedFromAToolLeavesNoMarks() {
        let mine = ["PATH": "/usr/bin", "HOME": "/Users/x", "CLAUDE_CONFIG_DIR": "/x", "DESKMATES_PIN": "1"]
        let marks = ["CLAUDECODE": "1", "CLAUDE_CODE_SESSION_ID": "x", "TERM": "xterm-ghostty", "GHOSTTY_RESOURCES_DIR": "/x", "SHLVL": "2"]
        #expect(LaunchEnv.markers(in: mine.merging(marks) { a, _ in a }) == marks.keys.sorted())
        #expect(LaunchEnv.markers(in: mine) == [])
        #expect(LaunchEnv.markers(in: ["CLAUDE_CODE_USE_BEDROCK": "1", "PATH": "/usr/bin"]) == [])      // 從 Dock 打開：使用者自己設的不動
    }

    /// 拖到一半卡片收起來：下次打開照樣能點、能拖
    @Test @MainActor func halfADragIsForgottenWhenTheCardCloses() {
        let ui = ShortcutUI.shared
        ui.drag = (item: "/a.app", order: ["/b.app", "/a.app"], offset: CGSize(width: 40, height: 0))
        ui.dragged = true
        ui.letGo()
        #expect(ui.drag == nil && !ui.dragged)
    }

    @Test func appsAndFilesGoToDifferentPlaces() {
        func u(_ p: String) -> URL { URL(fileURLWithPath: p) }
        #expect(Shortcuts.onlyApps([u("/Applications/A.app"), u("/Applications/B.APP")]))
        #expect(!Shortcuts.onlyApps([u("/Applications/A.app"), u("/tmp/x.png")]))
        #expect(!Shortcuts.onlyApps([]))
    }

    @Test func columnsFit() {
        #expect(Shortcuts.columns(178) == 3)      // 那一格最窄（210）時，裡面 178
        #expect(Shortcuts.columns(300) == 5)
        #expect(Shortcuts.columns(20) == 1)
    }

    /// 拖著換順序：挑離手最近的位置
    @Test func draggingPutsItWhereTheHandIs() {
        let l = ["a", "b", "c", "d", "e"]      // 三欄：a b c／d e
        #expect(Shortcuts.order(l, moving: "a", to: CGPoint(x: 0.2, y: 0.1), columns: 3) == l)
        #expect(Shortcuts.order(l, moving: "a", to: CGPoint(x: 2.1, y: 0), columns: 3) == ["b", "c", "a", "d", "e"])
        #expect(Shortcuts.order(l, moving: "a", to: CGPoint(x: 0, y: 1), columns: 3) == ["b", "c", "d", "a", "e"])
        #expect(Shortcuts.order(l, moving: "e", to: CGPoint(x: 0, y: -2), columns: 3) == ["e", "a", "b", "c", "d"])
        #expect(Shortcuts.order(l, moving: "a", to: CGPoint(x: 9, y: 9), columns: 3) == ["b", "c", "d", "e", "a"])
        #expect(Shortcuts.order(l, moving: "zzz", to: .zero, columns: 3) == l)
    }

    /// 終端機右鍵選單裡的螢幕：只有一個外接的不編號，兩個以上才編
    @Test func displaysAreToldApart() {
        let one = NewTerminal.labels([("Color LCD", true), ("DELL", false)]), two = NewTerminal.labels([("DELL", false), ("Color LCD", true), ("DELL", false)])
        #expect(one == [L("開在內建螢幕", "Open on the built-in display"), L("開在外接螢幕（DELL）", "Open on the external display (DELL)")])
        #expect(two == [L("開在螢幕 1（DELL）", "Open on display 1 (DELL)"), L("開在內建螢幕", "Open on the built-in display"), L("開在螢幕 2（DELL）", "Open on display 2 (DELL)")])
    }

    /// 照「第幾格」拖過去，放開後就在那一格（全部是一格寬的時候）
    @Test func everySlotIsReachable() {
        let l = (0..<8).map(String.init)
        for item in l { for to in l.indices {
            let got = Shortcuts.order(l, moving: item, to: CGPoint(x: to % 3, y: to / 3), columns: 3)
            #expect(got.firstIndex(of: item) == to)
            #expect(got.filter { $0 != item } == l.filter { $0 != item })
        } }
    }
}

/// 點開著的終端機：新視窗放在島的那個螢幕
@Suite struct NewWindowPlaceTests {
    private let main = CGRect(x: 0, y: 33, width: 1736, height: 1022)
    @Test func staysWhenAlreadyThere() {
        #expect(NewTerminal.place(CGRect(x: 200, y: 200, width: 800, height: 600), in: main) == nil)
    }
    @Test func movesToTheMiddle() {
        #expect(NewTerminal.place(CGRect(x: -1500, y: 0, width: 800, height: 600), in: main) == CGRect(x: 468, y: 244, width: 800, height: 600))
    }
    @Test func shrinksToFit() {
        #expect(NewTerminal.place(CGRect(x: -1590, y: -19, width: 2400, height: 1152), in: CGRect(x: 2000, y: 0, width: 1000, height: 700)) == CGRect(x: 2000, y: 0, width: 1000, height: 700))
    }
}

/// 從 Dock 拖 App：Dock 不交出檔案，靠「按下去時底下是哪個 App」
@Suite struct DockDragTests {
    private let safari = URL(fileURLWithPath: "/Applications/Safari.app")

    @Test func countsOnceAwayFromTheDock() {
        var asked = 0
        let d = DockDrag { _ in asked += 1; return URL(fileURLWithPath: "/Applications/Safari.app") }
        #expect(d.step(pressed: false, mouse: CGPoint(x: 800, y: 30)) == nil)
        #expect(asked == 0)                                                        // 沒按就不問
        #expect(d.step(pressed: true, mouse: CGPoint(x: 800, y: 30)) == nil)       // 只是按著
        #expect(d.step(pressed: true, mouse: CGPoint(x: 850, y: 40)) == nil)       // 在 Dock 裡換位置
        #expect(d.step(pressed: true, mouse: CGPoint(x: 820, y: 500)) == safari)
        #expect(d.step(pressed: true, mouse: CGPoint(x: 805, y: 60)) == safari)    // 拖出來過就算，直到放開
        #expect(asked == 1)                                                        // 按一次只問一次
        #expect(d.step(pressed: false, mouse: CGPoint(x: 820, y: 500)) == nil)
        #expect(d.app == nil)
    }

    @Test func otherDragsAreIgnored() {
        let d = DockDrag { _ in nil }
        _ = d.step(pressed: true, mouse: .zero)
        #expect(d.step(pressed: true, mouse: CGPoint(x: 900, y: 900)) == nil)
    }

    /// 接過來的圖示：離開卡片先藏著，拖回來還在，放開才沒了
    @Test @MainActor func heldIconFollowsUntilDropped() {
        let h = HeldApp()
        h.drop()
        #expect(h.icon == nil && !h.shown)
        h.take(URL(fileURLWithPath: "/System/Applications/Notes.app"))
        h.move(to: CGPoint(x: 10, y: 20), shown: true)
        #expect(h.icon != nil && h.shown && h.at == CGPoint(x: 10, y: 20))
        h.move(to: CGPoint(x: 10, y: 900), shown: false)
        #expect(h.icon != nil && !h.shown)
        h.move(to: CGPoint(x: 30, y: 40), shown: true)
        #expect(h.shown)
        h.drop()
        #expect(h.icon == nil && !h.shown)
    }

    @Test func onlyAsksNearTheEdges() {
        let f = CGRect(x: 0, y: 0, width: 1736, height: 1133)
        #expect(DockDrag.nearEdge(CGPoint(x: 800, y: 40), f))
        #expect(DockDrag.nearEdge(CGPoint(x: 20, y: 600), f))
        #expect(DockDrag.nearEdge(CGPoint(x: 1720, y: 600), f))
        #expect(!DockDrag.nearEdge(CGPoint(x: 800, y: 600), f))
    }
}
