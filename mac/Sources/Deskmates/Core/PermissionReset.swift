import AppKit

enum PermissionReset: String {
    case all = "All", accessibility = "Accessibility", screen = "ScreenCapture", automation = "AppleEvents"

    var arguments: [String] { ["reset", rawValue, MaintenancePlan.domain] }

    var title: String {
        switch self {
        case .all: return L("所有權限", "all permissions")
        case .accessibility: return L("輔助使用", "Accessibility")
        case .screen: return L("螢幕錄製", "Screen Recording")
        case .automation: return L("自動化（所有目標 App）", "Automation for all target apps")
        }
    }

    var resume: PermissionSetup {
        switch self {
        case .all: return .welcome
        case .accessibility: return .accessibility
        case .screen: return .screen
        case .automation: return .automation
        }
    }

    func prepareSetup(_ defaults: UserDefaults) {
        defaults.set(resume.rawValue, forKey: PermissionSetup.key)
        defaults.removeObject(forKey: PermissionSetup.attemptsKey)
        if self == .all || self == .automation { defaults.removeObject(forKey: PermissionSetup.appsKey) }
    }

    func execute(bundleID: String?, run: ([String]) throws -> Int32) throws {
        guard bundleID == MaintenancePlan.domain, try run(arguments) == 0 else {
            throw CocoaError(.fileWriteNoPermission)
        }
    }

    /// Without asking or restarting: clear this one record in the background (PermissionGuide.prepare,
    /// only while it isn't allowed, so nothing is lost), then `done` on the main thread.
    func quietly(_ done: @escaping () -> Void) {
        guard Bundle.main.bundleIdentifier == MaintenancePlan.domain else { done(); return }
        let args = arguments
        DispatchQueue.global(qos: .userInitiated).async {
            let task = Process()
            task.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
            task.arguments = args
            task.standardOutput = FileHandle.nullDevice
            task.standardError = FileHandle.nullDevice
            if (try? task.run()) != nil { task.waitUntilExit() }
            DispatchQueue.main.async(execute: done)
        }
    }

    // Keep the bundle installed until macOS has resolved the identifier.
    func perform() -> Bool {
        do {
            try execute(bundleID: Bundle.main.bundleIdentifier) { args in
                let task = Process()
                task.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
                task.arguments = args
                try task.run()
                task.waitUntilExit()
                return task.terminationStatus
            }
            return true
        } catch {
            let alert = NSAlert()
            alert.window.level = .modalPanel
            alert.messageText = L("無法重設\(title)", "Couldn’t reset \(title)")
            alert.informativeText = L("操作已停止。請到「隱私權與安全性」手動關閉 Deskmates 的權限。若要解除安裝，請取消勾選「清除系統權限」再試一次。",
                "Stopped. Turn off Deskmates access manually in Privacy & Security. To uninstall, uncheck Reset permissions and try again.")
            alert.addButton(withTitle: L("開啟系統設定", "Open Settings"))
            alert.addButton(withTitle: L("關閉", "Close"))
            if alert.runModal() == .alertFirstButtonReturn {
                switch self {
                case .all: NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy")!)
                case .accessibility: PrivacySettings.reveal(.accessibility)
                case .screen: PrivacySettings.reveal(.screenRecording)
                case .automation: PrivacySettings.reveal(.automation)
                }
            }
            return false
        }
    }

    func confirmAndRestart() {
        let alert = NSAlert()
        alert.window.level = .modalPanel
        alert.messageText = L("重設 Deskmates 的\(title)？", "Reset \(title) for Deskmates?")
        alert.informativeText = L("這個 Mac 帳號裡的 Deskmates 會清除這些授權紀錄。重新啟動後，請跟著精靈重新授權。存檔、設定和桌布都會保留。",
            "This clears the selected permissions for Deskmates in your Mac account. After restart, follow setup to grant access again. Saves, preferences and wallpapers stay intact.")
        alert.addButton(withTitle: L("重設並重新啟動", "Reset and restart"))
        alert.addButton(withTitle: L("取消", "Cancel")).keyEquivalent = "\u{1b}"
        guard alert.runModal() == .alertFirstButtonReturn, perform() else { return }
        prepareSetup(.standard)
        do {
            try AppMaintenance.scheduleRestart()
            NSApp.terminate(nil)
        } catch {
            let warning = NSAlert()
            warning.window.level = .modalPanel
            warning.messageText = L("權限已重設，請手動重新開啟 Deskmates。", "Permissions reset. Please reopen Deskmates manually.")
            warning.runModal()
            NSApp.terminate(nil)
        }
    }
}
