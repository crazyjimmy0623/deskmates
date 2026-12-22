import AppKit
import ApplicationServices
import IOKit.ps
import SwiftUI
import UniformTypeIdentifiers
import Combine

// 面板不會變成焦點視窗，第一下點擊預設只拿來「叫醒視窗」被吃掉；直接交給按鈕
final class FirstClickHost<V: View>: NSHostingView<V> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

// 點一下就叫 action：手指一定算（直接觸控只有手勢辨識器收得到），mouse＝滑鼠點也算
final class TapView: NSView {
    private let action: () -> Void

    init(mouse: Bool, _ action: @escaping () -> Void) {
        self.action = action
        super.init(frame: .zero)
        let g = NSClickGestureRecognizer(target: self, action: #selector(tapped))
        g.allowedTouchTypes = [.direct]
        if !mouse { g.buttonMask = 0 }
        addGestureRecognizer(g)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    @objc private func tapped() { action() }
}

/// 島的面板：樣子一直是「作用中」（跟房子的視窗一樣）。液態玻璃在不是作用中的視窗裡會畫成霧的
final class IslandPanel: NSPanel {
    @objc func hasKeyAppearance() -> Bool { true }
    @objc func hasMainAppearance() -> Bool { true }

    var releaseHold: (CGPoint) -> Bool = { _ in false }
    var dragged: (CGPoint) -> Void = { _ in }       // 按著走：編輯版面時手上那塊跟著（Lift.swift）

    // 平常不收鍵盤（不搶你正在打字的視窗）。只有創角的名字那一格在打字時收（NameField.swift），打完還回去
    private(set) var typing = false
    override var canBecomeKey: Bool { typing }

    func beginTyping() {
        typing = true
        makeKey()
        SelfTest.log("beginTyping key=\(isKeyWindow)")
    }

    func endTyping() {
        guard typing else { return }
        SelfTest.log("endTyping key=\(isKeyWindow) from \(Thread.callStackSymbols.dropFirst().prefix(5).map { $0.split(separator: " ").dropFirst(3).first.map(String.init) ?? "" }.joined(separator: " < "))")
        typing = false
        if firstResponder is NSText { makeFirstResponder(nil) }
        // 不在這一下點擊的中間還（收起來再放回去會吃掉那一下）：等它處理完、滑鼠放開
        DispatchQueue.main.async { [weak self] in self?.giveBackKeyboard() }
    }

    /// 還握著鍵盤：收起來再放回去，鍵盤就回到原本在用的那個程式
    private func giveBackKeyboard() {
        guard !typing, isKeyWindow else { return }      // 又點回名字那一格了，或已經不在我們這
        if NSEvent.pressedMouseButtons & 1 != 0 {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in self?.giveBackKeyboard() }
            return
        }
        orderOut(nil)
        orderFrontRegardless()
        IslandSpace.shared?.adopt(self)      // 收起來再打開會回到桌面空間，再搬一次
        SelfTest.log("gave the keyboard back key=\(isKeyWindow)")
    }

    override func resignKey() {
        super.resignKey()
        endTyping()         // 點了別的視窗
    }

    /// 這一下點在名字那一格（或它裡面正在打字的地方）嗎
    private func onNameField(_ e: NSEvent) -> Bool {
        var v = contentView?.hitTest(e.locationInWindow)
        while let now = v {
            if now is NameInput { return true }
            v = now.superview
        }
        return false
    }

    /// 長按進編輯版面的那一下放開（LayoutUI.releaseHold 回 true）：把「放開」改成放在卡片外面再交給畫面，
    /// 手下面剛好是按鈕（開 repo、換桌布、開始番茄鐘…）也不會被當成點了一下
    override func sendEvent(_ e: NSEvent) {
        if typing, e.type == .leftMouseDown, !onNameField(e) { endTyping() }      // 打字中點了卡片別的地方
        // 畫面的座標從左上角算（事件的從左下角）
        let at = CGPoint(x: e.locationInWindow.x, y: (contentView?.bounds.height ?? frame.height) - e.locationInWindow.y)
        if e.type == .leftMouseDragged { dragged(at) }
        if e.type == .leftMouseUp, releaseHold(at),
           let far = NSEvent.mouseEvent(with: .leftMouseUp, location: CGPoint(x: -4000, y: -4000), modifierFlags: e.modifierFlags, timestamp: e.timestamp,
                                        windowNumber: e.windowNumber, context: nil, eventNumber: e.eventNumber, clickCount: e.clickCount, pressure: 0) {
            return super.sendEvent(far)
        }
        super.sendEvent(e)
    }
}

extension NSPanel {
    /// 島用的透明無邊視窗：每個桌面都在、四指上滑看所有空間時藏起來、⌘` 不會切到它。
    /// clicks＝要收點擊（近乎全透明的底，不然點不到）
    func floatOverIsland(level: Int, clicks: Bool = false) {
        self.level = NSWindow.Level(rawValue: level)
        collectionBehavior = [.canJoinAllSpaces, .transient, .fullScreenAuxiliary, .ignoresCycle]
        isOpaque = false
        backgroundColor = clicks ? NSColor.black.withAlphaComponent(0.002) : .clear
        hasShadow = false
        ignoresMouseEvents = !clicks
    }
}
