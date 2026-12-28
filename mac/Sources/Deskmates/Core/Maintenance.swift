import AppKit
import DeskCore

enum MaintenanceMode {
    case reset, uninstall

    var title: String {
        self == .reset ? L("恢復初始設定", "Reset Deskmates") : L("解除安裝 Deskmates", "Uninstall Deskmates")
    }
}

struct MaintenancePlan {
    let mode: MaintenanceMode
    var keepSave = true
    var keepWallpaper = true
    var keepSettings = false
    var resetPermissions = false
    var removeAgent = true

    init(mode: MaintenanceMode, keepSettings: Bool? = nil) {
        self.mode = mode
        self.keepSettings = keepSettings ?? (mode == .uninstall)
        resetPermissions = mode == .uninstall
    }

    static let domain = "com.crazyjimmy0623.deskmates"
    static let agent = "Library/LaunchAgents/\(domain).plist"
    private static let wallpaperKeys: Set<String> = [
        "wallpaper", "live", "videoPath", "systemWallpaperFor", "carousel", "carouselSeconds", "carouselMinutes", "hidePixel", "showWorkshop"
    ]
    /// The user's own wallpaper goes back: the app is leaving, or its wallpapers are.
    var restoresWallpaper: Bool { mode == .uninstall || !keepWallpaper }

    func preferences(_ original: [String: Any]) -> [String: Any] {
        var kept = original.filter { key, _ in
            if Self.wallpaperKeys.contains(key) { return keepWallpaper }
            // Not a preference: other Spaces still show ours until you switch to them, and get yours back then.
            if key == OwnWallpaper.key { return keepWallpaper || mode == .reset }
            if key == PermissionSetup.key || key == PermissionSetup.appsKey || key == PermissionSetup.attemptsKey || key == "claudeHookEngineV2" { return false }
            if ["name.synced", "pomodoro.synced", "roomWindowFrame", "character"].contains(key) && !keepSave { return false }
            return keepSettings
        }
        // Don't import stale settings from the old KnightNotch domain on the next launch.
        kept["movedFromKnightNotch"] = true
        if mode == .reset || resetPermissions || !keepSettings { kept[PermissionSetup.key] = PermissionSetup.welcome.rawValue }
        return kept
    }

    var paths: [String] {
        var list = ["Library/Caches", "Library/HTTPStorages", "Library/WebKit"].map { "\($0)/\(Self.domain)" }
        list += ["Library/Caches/deskmates-dm.txt", ".cache/deskmates-hook-locks", ".deskmates/hooks/agent-status.py"]
        if !keepSettings { list.append(".deskmates/config.json") }
        if !keepSave { list += ["Library/Application Support/Deskmates", ".deskmates/characters"] }
        if !keepWallpaper {
            list += ["wallpaper", "wallpaper-backup", "system-wallpaper", "models", "weassets"].map { ".deskmates/\($0)" }
        }
        // Left by older versions: the stand-in character, also used by the old campfire wallpaper.
        if !keepSave && !keepWallpaper { list.append(".deskmates/frames") }
        if mode == .uninstall && removeAgent { list.append(Self.agent) }
        return list
    }

    func moveFiles(home: URL, move: (URL) throws -> Void) throws {
        let fm = FileManager.default
        for path in paths {
            let url = home.appendingPathComponent(path)
            guard fm.fileExists(atPath: url.path) else { continue }
            // Never follow a linked parent into a separate data library.
            let parent = url.deletingLastPathComponent()
            guard parent.resolvingSymlinksInPath().path == parent.standardizedFileURL.path else {
                throw CocoaError(.fileWriteNoPermission, userInfo: [NSFilePathErrorKey: url.path])
            }
            try move(url)
        }
    }

    static func installedApp(_ url: URL, home: URL) -> Bool {
        let directory = url.deletingLastPathComponent().standardizedFileURL.path
        return url.pathExtension == "app" && ["/Applications", home.appendingPathComponent("Applications").path].contains(directory)
    }
}

enum AppMaintenance {
    static func run(_ plan: MaintenancePlan) {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser
        let app = Bundle.main.bundleURL
        let domain = MaintenancePlan.domain
        guard Bundle.main.bundleIdentifier == domain else {
            showError(L("請從安裝好的 Deskmates.app 執行。", "Open the installed Deskmates.app first."))
            return
        }
        if plan.mode == .uninstall && !MaintenancePlan.installedApp(app, home: home) {
            NSWorkspace.shared.activateFileViewerSelecting([app])
            showError(L("請從「應用程式」打開 Deskmates 再解除安裝。", "Open Deskmates from Applications to uninstall it."))
            return
        }
        if DeskmatesLink.engine?.server.bound != true && Desk.deskmatesRunning() {
            showError(L("另一個 Deskmates 正在使用存檔。請先結束它，再試一次。",
                        "Another copy of Deskmates is using the save. Quit it first and try again."))
            return
        }
        if plan.mode == .uninstall && plan.resetPermissions && !PermissionReset.all.perform() { return }
        if let error = ClaudeHook.disconnectForRemoval() { showError(error); return }
        for agent in AgentHooks.Agent.allCases where AgentHooks.installed(agent) {
            if let error = AgentHooks.set(agent, false) { showError(error); return }
        }

        let hasAgent = fm.fileExists(atPath: home.appendingPathComponent(MaintenancePlan.agent).path)
        DeskmatesLink.stopForMaintenance()
        if plan.restoresWallpaper { OwnWallpaper.putBack() }
        do {
            try plan.moveFiles(home: home) { try fm.trashItem(at: $0, resultingItemURL: nil) }
            let defaults = UserDefaults.standard
            defaults.setPersistentDomain(plan.preferences(defaults.persistentDomain(forName: domain) ?? [:]), forName: domain)
            if plan.mode == .uninstall {
                if plan.removeAgent { LoginItem.forget() }      // macOS can only drop the login item while the app is still there.
                try fm.trashItem(at: app, resultingItemURL: nil)
                if plan.removeAgent && hasAgent {
                    // The job may own this process. Only unload it after the save and cleanup.
                    LoginItem.bootOut()
                }
            } else {
                try scheduleRestart()
            }
        } catch {
            let path = (error as NSError).userInfo[NSFilePathErrorKey] as? String ?? ""
            showError(L("未全部完成。已移除的檔案可從垃圾桶還原。請重新開啟 App 後再試。",
                        "Cleanup was incomplete. Removed files are in Trash. Reopen the app to retry.") + "\n\(path)\n" + error.localizedDescription)
        }
        NSApp.terminate(nil)
    }

    static func scheduleRestart() throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", "while kill -0 \"$1\" 2>/dev/null; do sleep 0.2; done; /usr/bin/open \"$2\" --args --deskmates-restarted",
                             "restart", String(ProcessInfo.processInfo.processIdentifier), Bundle.main.bundlePath]
        try process.run()
    }

    private static func showError(_ message: String) {
        let alert = NSAlert()
        alert.messageText = "Deskmates"
        alert.informativeText = message
        alert.runModal()
    }
}
