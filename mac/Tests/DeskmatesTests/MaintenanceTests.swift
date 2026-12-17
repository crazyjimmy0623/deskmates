import Testing
import Foundation
@testable import Deskmates

@Suite struct MaintenanceTests {
    @Test func scopedSelection() {
        let original: [String: Any] = ["videoPath": "/Movies/example.mov", "theme": "test", PermissionSetup.appsKey: ["Safari"]]
        var plan = MaintenancePlan(mode: .reset)
        let result = plan.preferences(original)
        #expect(result["videoPath"] as? String == "/Movies/example.mov")
        #expect(result["theme"] == nil)
        #expect(result[PermissionSetup.key] as? String == "welcome")
        #expect(result[PermissionSetup.appsKey] == nil)
        #expect(!plan.paths.contains(MaintenancePlan.agent))
        plan.keepWallpaper = false
        plan.keepSettings = true
        #expect(plan.preferences(original)["theme"] as? String == "test")
        #expect(plan.preferences(original)["videoPath"] == nil)
        #expect(!plan.paths.contains(".deskmates/frames"))
    }

    @Test func isolatedHome() throws {
        let fm = FileManager.default
        let home = fm.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: home) }
        let save = "Library/Application Support/Deskmates"
        let wall = ".deskmates/wallpaper"
        for path in [save, wall, ".deskmates/unknown", "Movies/test", "Library/Application Support/DeskmatesBackups"] {
            try fm.createDirectory(at: home.appendingPathComponent(path), withIntermediateDirectories: true)
        }
        var plan = MaintenancePlan(mode: .uninstall)
        var moved: [String] = []
        try plan.moveFiles(home: home) { moved.append($0.path) }
        #expect(moved.isEmpty)
        plan.keepSave = false
        plan.keepWallpaper = false
        try plan.moveFiles(home: home) { moved.append($0.path) }
        #expect(moved == [home.path + "/" + save, home.path + "/" + wall])
        let folder = home.appendingPathComponent(".deskmates")
        let target = home.appendingPathComponent("other")
        try fm.moveItem(at: folder, to: target)
        try fm.createSymbolicLink(at: folder, withDestinationURL: target)
        #expect(throws: CocoaError.self) { try plan.moveFiles(home: home) { _ in } }
        #expect(!MaintenancePlan.installedApp(URL(fileURLWithPath: "/Volumes/Test/Deskmates.app"), home: home))
        #expect(MaintenancePlan.installedApp(URL(fileURLWithPath: "/Applications/Deskmates.app"), home: home))
    }

    @Test func unrelatedHooks() {
        #expect(!ClaudeHook.isDeskmatesHook(["command": "/Users/test/claude-status.sh"]))
        #expect(ClaudeHook.isDeskmatesHook(["command": "/Applications/Deskmates.app/Contents/Resources/claude-status.sh"]))
    }
}

@Suite struct PermissionResetTests {
    @Test func scopedCommands() throws {
        for (scope, service) in [(PermissionReset.all, "All"), (.automation, "AppleEvents"), (.screen, "ScreenCapture"), (.accessibility, "Accessibility")] {
            var calls = [[String]]()
            try scope.execute(bundleID: MaintenancePlan.domain) { calls.append($0); return 0 }
            #expect(calls == [["reset", service, "com.crazyjimmy0623.deskmates"]])
            #expect(throws: CocoaError.self) {
                try scope.execute(bundleID: "other.app") { _ in Issue.record("Unexpected reset"); return 0 }
            }
            #expect(throws: CocoaError.self) {
                try scope.execute(bundleID: MaintenancePlan.domain) { _ in 1 }
            }
        }
    }

    @Test func restartScope() throws {
        let name = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set("kept", forKey: "wallpaper")
        defaults.set(["Safari"], forKey: PermissionSetup.appsKey)
        defaults.set(["screenLast"], forKey: PermissionSetup.attemptsKey)
        PermissionReset.screen.prepareSetup(defaults)
        #expect(defaults.string(forKey: PermissionSetup.key) == "screenLast")
        #expect(defaults.stringArray(forKey: PermissionSetup.appsKey) == ["Safari"])
        #expect(defaults.object(forKey: PermissionSetup.attemptsKey) == nil)
        PermissionReset.all.prepareSetup(defaults)
        #expect(defaults.string(forKey: PermissionSetup.key) == "welcome")
        #expect(defaults.object(forKey: PermissionSetup.appsKey) == nil)
        #expect(defaults.string(forKey: "wallpaper") == "kept")
    }

    @Test func removalOptions() {
        var plan = MaintenancePlan(mode: .uninstall)
        #expect(plan.keepSave && plan.keepWallpaper && plan.keepSettings && plan.resetPermissions)
        #expect(plan.paths.contains(MaintenancePlan.agent))
        #expect(plan.preferences([:])[PermissionSetup.key] as? String == "welcome")
        plan.removeAgent = false
        plan.resetPermissions = false
        #expect(!plan.paths.contains(MaintenancePlan.agent))
        #expect(plan.preferences([:])[PermissionSetup.key] == nil)
        #expect(!MaintenancePlan(mode: .reset).resetPermissions)
    }
}
