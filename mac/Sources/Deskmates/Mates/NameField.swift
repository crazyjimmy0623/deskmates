import AppKit
import SwiftUI

// 創角的名字那一格（跟 Windows 的一樣：空著就叫「我的角色 N」，打密技名字也行）。
// 島的面板平常不收鍵盤，不搶你正在打字的視窗；點這一格才收（IslandPanel.beginTyping），
// 打完就還回去：Enter（順便按「完成」）、Esc、點卡片別的地方、點別的視窗、卡片收起來。
// 用真的輸入框，注音、倉頡這些輸入法才能用

/// 面板還不能收鍵盤的時候，這一下點擊要先把鍵盤要過來
final class NameInput: NSTextField {
    /// 正在把鍵盤要過來：這段時間「打完了」的通知不算（面板一拿到鍵盤可能自己先選中這一格，再選一次會先結束上一次）
    private(set) var starting = false

    override func mouseDown(with e: NSEvent) {
        guard let p = window as? IslandPanel, !p.typing else { return super.mouseDown(with: e) }
        starting = true
        p.beginTyping()
        let ok = currentEditor() != nil || p.makeFirstResponder(self)
        starting = false
        if !ok { p.endTyping() }
    }

    // 這一格從畫面上拿掉了（換頁、換成自己畫）：鍵盤還回去
    override func viewWillMove(toWindow new: NSWindow?) {
        if new == nil { (window as? IslandPanel)?.endTyping() }
        super.viewWillMove(toWindow: new)
    }
}

struct NameField: NSViewRepresentable {
    @Binding var text: String
    let placeholder: String
    var limit = 16                      // 跟 Windows 的一樣。存名字時引擎只留前 12 個字；多的 4 格是給密技名字打完用的（number dungeon 14 個字）
    var submit: () -> Void = {}         // Enter

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NameInput {
        let f = NameInput(string: text)
        f.delegate = context.coordinator
        f.isBordered = false
        f.drawsBackground = false
        f.focusRingType = .none
        f.alignment = .center
        f.lineBreakMode = .byTruncatingTail
        f.cell?.usesSingleLineMode = true
        f.cell?.isScrollable = true
        f.textColor = .white
        let size: CGFloat = 12
        let base = NSFont.systemFont(ofSize: size, weight: .semibold)
        f.font = base.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: size) } ?? base
        f.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return f
    }

    func updateNSView(_ f: NameInput, context: Context) {
        context.coordinator.parent = self
        if f.stringValue != text { f.stringValue = text }     // 存好之後清空
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        f.placeholderAttributedString = NSAttributedString(string: placeholder, attributes: [
            .foregroundColor: NSColor.white.withAlphaComponent(0.4), .font: f.font ?? NSFont.systemFont(ofSize: 12), .paragraphStyle: style,
        ])
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: NameField
        init(_ p: NameField) { parent = p }

        func controlTextDidChange(_ n: Notification) {
            guard let f = n.object as? NSTextField else { return }
            // 輸入法還在組字（注音打到一半）的時候不動它
            let composing = (f.currentEditor() as? NSTextView)?.hasMarkedText() ?? false
            if !composing, f.stringValue.count > parent.limit { f.stringValue = String(f.stringValue.prefix(parent.limit)) }
            parent.text = f.stringValue
        }

        func controlTextDidEndEditing(_ n: Notification) {
            guard let f = n.object as? NSTextField, (f as? NameInput)?.starting != true else { return }
            parent.text = String(f.stringValue.prefix(parent.limit))
            (f.window as? IslandPanel)?.endTyping()
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
            if textView.hasMarkedText() { return false }        // 輸入法還在組字：Enter、Esc 是它的
            if command == #selector(NSResponder.insertNewline(_:)) {
                parent.text = String(control.stringValue.prefix(parent.limit))
                (control.window as? IslandPanel)?.endTyping()
                let go = parent.submit
                DispatchQueue.main.async(execute: go)
                return true
            }
            if command == #selector(NSResponder.cancelOperation(_:)) {
                (control.window as? IslandPanel)?.endTyping()
                return true
            }
            return false
        }
    }
}
