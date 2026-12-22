import AppKit
import ApplicationServices

enum AutomationAccess {
    static let players = ["com.apple.Music", "com.spotify.client"]
    static let browsers = ["com.apple.Safari", "com.google.Chrome", "com.microsoft.edgemac", "com.brave.Browser", "company.thebrowser.Browser"]
    static let targets = players + browsers + [SessionFocus.terminal, SessionFocus.ghostty, TerminalApp.iterm]

    // Apple Events can wait for the user. All checks, even passive ones, run off the main thread.
    static func status(_ id: String, ask: Bool = false) -> OSStatus {
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: id).first else {
            return OSStatus(procNotFound)
        }
        let target = NSAppleEventDescriptor(processIdentifier: app.processIdentifier)
        return AEDeterminePermissionToAutomateTarget(target.aeDesc, typeWildCard, typeWildCard, ask)
    }

    static func allowed(_ id: String) -> Bool { status(id) == noErr }

    static func require(_ id: String) -> Bool {
        if allowed(id) { return true }
        DispatchQueue.main.async { PermissionGuide.shared.offer(id) }
        return false
    }

    static func name(_ id: String) -> String {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return id }
        return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
    }

    static func request(_ id: String, completion: @escaping (OSStatus) -> Void) {
        func ask() {
            DispatchQueue.global(qos: .userInitiated).async {
                let result = status(id, ask: true)
                DispatchQueue.main.async { completion(result) }
            }
        }
        if !NSRunningApplication.runningApplications(withBundleIdentifier: id).isEmpty { ask(); return }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else {
            completion(OSStatus(procNotFound)); return
        }
        let config = NSWorkspace.OpenConfiguration()
        config.activates = false
        NSWorkspace.shared.openApplication(at: url, configuration: config) { app, _ in
            if app != nil { ask() }
            else { DispatchQueue.main.async { completion(OSStatus(procNotFound)) } }
        }
    }
}
