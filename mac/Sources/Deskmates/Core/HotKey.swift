import AppKit
import DeskArt
import DeskCore
import Carbon.HIToolbox
import SwiftUI

// 全域快捷鍵（Carbon，不用輔助使用權限）
final class HotKey {
    private var ref: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private let action: () -> Void
    private let number: UInt32
    private static var count: UInt32 = 0

    // 每個快捷鍵各自記自己的 action 和編號：只接自己那組被按的事件（試註冊一組不會換掉正在用的那組）
    init?(_ spec: String, action: @escaping () -> Void) {
        self.action = action
        Self.count += 1
        number = Self.count
        guard let (code, mods) = Self.parse(spec) else {
            if !spec.isEmpty { NSLog("Deskmates: 快捷鍵看不懂：\(spec)") }
            return nil
        }
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        guard InstallEventHandler(GetApplicationEventTarget(), { _, event, me in
            guard let event, let me else { return OSStatus(eventNotHandledErr) }
            let key = Unmanaged<HotKey>.fromOpaque(me).takeUnretainedValue()
            var hit = EventHotKeyID()
            guard GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                    nil, MemoryLayout<EventHotKeyID>.size, nil, &hit) == noErr,
                  hit.id == key.number else { return OSStatus(eventNotHandledErr) }
            let action = key.action
            DispatchQueue.main.async { action() }
            return noErr
        }, 1, &type, Unmanaged.passUnretained(self).toOpaque(), &handler) == noErr else { return nil }
        let id = EventHotKeyID(signature: OSType(0x4B4E4F54), id: number)   // 'KNOT'
        guard RegisterEventHotKey(code, mods, id, GetApplicationEventTarget(), 0, &ref) == noErr else {
            // 接事件的那個由 deinit 拿掉（這裡回 nil 之後 deinit 還是會跑，自己先拿一次就變成拿兩次）
            NSLog("Deskmates: 快捷鍵 \(spec) 被別的程式用了")
            return nil
        }
    }

    deinit {
        if let ref { UnregisterEventHotKey(ref) }
        if let handler { RemoveEventHandler(handler) }
    }

    /// 錄快捷鍵：按下去的那一下換成設定檔的寫法（要有修飾鍵）
    static func spec(from e: NSEvent) -> String? {
        let f = e.modifierFlags.intersection(.deviceIndependentFlagsMask)
        var parts: [String] = []
        if f.contains(.control) { parts.append("ctrl") }
        if f.contains(.option) { parts.append("option") }
        if f.contains(.command) { parts.append("cmd") }
        if f.contains(.shift) { parts.append("shift") }
        guard !parts.isEmpty, parts != ["shift"] else { return nil }   // 只有 Shift 會吃掉平常打大寫
        // 照實體按鍵位置找名字（跟註冊時同一張表；不管現在是什麼輸入法、Shift 有沒有改字）
        guard let key = keyNames.first(where: { $0.value == Int(e.keyCode) })?.key else { return nil }
        return (parts + [key]).joined(separator: "+")
    }

    /// 給人看的樣子：⌃⌥Space
    static func pretty(_ spec: String) -> String {
        guard !spec.isEmpty else { return L("沒有", "None") }
        return spec.split(separator: "+").map { p -> String in
            switch p.lowercased() {
            case "ctrl", "control": return "⌃"
            case "opt", "option", "alt": return "⌥"
            case "cmd", "command": return "⌘"
            case "shift": return "⇧"
            case "space": return "Space"
            default: return p.uppercased()
            }
        }.joined()
    }

    private static func parse(_ spec: String) -> (UInt32, UInt32)? {
        let parts = spec.lowercased().split(separator: "+").map { $0.trimmingCharacters(in: .whitespaces) }
        guard let key = parts.last, !key.isEmpty else { return nil }
        var mods: UInt32 = 0
        for m in parts.dropLast() {
            switch m {
            case "ctrl", "control": mods |= UInt32(controlKey)
            case "opt", "option", "alt": mods |= UInt32(optionKey)
            case "cmd", "command": mods |= UInt32(cmdKey)
            case "shift": mods |= UInt32(shiftKey)
            default: return nil
            }
        }
        if let c = keyNames[key] { return (UInt32(c), mods) }
        return nil
    }

    // 設定檔裡的鍵名 → 實體按鍵位置（美式鍵盤的位置）
    private static let keyNames: [String: Int] = [
        "space": kVK_Space, "return": kVK_Return, "tab": kVK_Tab,
        "`": kVK_ANSI_Grave, "/": kVK_ANSI_Slash, ".": kVK_ANSI_Period, ",": kVK_ANSI_Comma,
        "a": kVK_ANSI_A, "b": kVK_ANSI_B, "c": kVK_ANSI_C, "d": kVK_ANSI_D, "e": kVK_ANSI_E, "f": kVK_ANSI_F, "g": kVK_ANSI_G,
        "h": kVK_ANSI_H, "i": kVK_ANSI_I, "j": kVK_ANSI_J, "k": kVK_ANSI_K, "l": kVK_ANSI_L, "m": kVK_ANSI_M, "n": kVK_ANSI_N,
        "o": kVK_ANSI_O, "p": kVK_ANSI_P, "q": kVK_ANSI_Q, "r": kVK_ANSI_R, "s": kVK_ANSI_S, "t": kVK_ANSI_T, "u": kVK_ANSI_U,
        "v": kVK_ANSI_V, "w": kVK_ANSI_W, "x": kVK_ANSI_X, "y": kVK_ANSI_Y, "z": kVK_ANSI_Z,
        "0": kVK_ANSI_0, "1": kVK_ANSI_1, "2": kVK_ANSI_2, "3": kVK_ANSI_3, "4": kVK_ANSI_4,
        "5": kVK_ANSI_5, "6": kVK_ANSI_6, "7": kVK_ANSI_7, "8": kVK_ANSI_8, "9": kVK_ANSI_9]
}
