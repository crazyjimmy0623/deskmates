import Foundation
import Security
import Testing
@testable import Deskmates

/// 自己換新版：只收同一個簽名、版本對得上、沒被動過的；沒過的時候原本那份一個檔都不能少
@Suite struct UpdateInstallTests {
    private let box = FileManager.default.temporaryDirectory.appendingPathComponent("desk-update-\(UUID().uuidString)")
    private let ours = { () -> SecRequirement in
        var r: SecRequirement?
        SecRequirementCreateWithString("identifier \"test.deskmates.update\"" as CFString, [], &r)
        return r!
    }()

    private func make(_ dir: String, _ version: String, id: String = "test.deskmates.update") throws -> URL {
        let fm = FileManager.default, app = box.appendingPathComponent(dir).appendingPathComponent("Deskmates.app"), c = app.appendingPathComponent("Contents")
        try fm.createDirectory(at: c.appendingPathComponent("MacOS"), withIntermediateDirectories: true)
        try fm.createDirectory(at: c.appendingPathComponent("Resources"), withIntermediateDirectories: true)
        try fm.copyItem(atPath: "/usr/bin/true", toPath: c.appendingPathComponent("MacOS/Deskmates").path)
        try Data(version.utf8).write(to: c.appendingPathComponent("Resources/which.txt"))
        let plist: [String: Any] = ["CFBundleIdentifier": id, "CFBundleExecutable": "Deskmates", "CFBundlePackageType": "APPL", "CFBundleShortVersionString": version]
        try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0).write(to: c.appendingPathComponent("Info.plist"))
        #expect(try run("/usr/bin/codesign", "--force", "-s", "-", app.path) == 0)
        return app
    }
    private func run(_ tool: String, _ args: String...) throws -> Int32 {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = args
        p.standardError = FileHandle.nullDevice
        try p.run()
        p.waitUntilExit()
        return p.terminationStatus
    }
    private func which(_ app: URL) -> String? { try? String(contentsOf: app.appendingPathComponent("Contents/Resources/which.txt"), encoding: .utf8) }

    @Test func theNewOneTakesItsPlace() throws {
        defer { try? FileManager.default.removeItem(at: box) }
        let old = try make("in", "1.0.0"), new = try make("new", "1.0.1")
        try UpdateInstall.swap(new, into: old, version: "1.0.1", requirement: ours)
        #expect(which(old) == "1.0.1")
        #expect(UpdateInstall.genuine(old, version: "1.0.1", requirement: ours))
        #expect(try FileManager.default.contentsOfDirectory(atPath: old.deletingLastPathComponent().path) == ["Deskmates.app"])    // 沒有留下別的東西
    }

    @Test func anythingWrongLeavesTheOldOne() throws {
        defer { try? FileManager.default.removeItem(at: box) }
        let old = try make("in", "1.0.0")
        let stranger = try make("stranger", "1.0.1", id: "someone.else")
        let lastYears = try make("lastYears", "0.9.0")
        let touched = try make("touched", "1.0.1")
        try Data("evil".utf8).write(to: touched.appendingPathComponent("Contents/Resources/which.txt"))
        let added = try make("added", "1.0.1")
        try Data("evil".utf8).write(to: added.appendingPathComponent("Contents/Resources/more.txt"))
        for bad in [stranger, lastYears, touched, added, box.appendingPathComponent("nothing/Deskmates.app")] {
            #expect(throws: (any Error).self) { try UpdateInstall.swap(bad, into: old, version: "1.0.1", requirement: ours) }
            #expect(which(old) == "1.0.0")
        }
        #expect(!UpdateInstall.genuine(old, version: "1.0.0", requirement: nil))
    }

    @Test func onlyWhereItCanBeWritten() throws {
        defer { try? FileManager.default.removeItem(at: box) }
        let app = try make("in", "1.0.0")
        #expect(UpdateInstall.canReplace(app))
        #expect(!UpdateInstall.canReplace(app.deletingPathExtension()))     // 不是 .app（swift build 出來的執行檔）
        let dir = app.deletingLastPathComponent().path
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: dir)
        #expect(!UpdateInstall.canReplace(app))
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: dir)
        #expect(!UpdateInstall.canReplace(URL(fileURLWithPath: "/private/var/folders/x/AppTranslocation/1/d/Deskmates.app")))
    }
}

@Suite struct IslandUpdateTests {
    @Test func theIslandGrowsToFitWhatItSays() {
        let offer = IslandUpdate.lobe(.offer("0.1.18"))
        #expect(offer > IslandUpdate.withRing && IslandUpdate.withRing > Crowd.rest)
        #expect(offer < 220)                                          // 小螢幕也放得下（島 186 加兩邊）
        #expect(IslandUpdate.lobe(.offer("10.12.18")) >= offer)
    }

    /// 下載的數字在變，島不能跟著伸縮
    @Test func downloadingKeepsItsWidth() {
        #expect(IslandUpdate.lobe(.working(0.02)) == IslandUpdate.lobe(.working(0.98)))
    }

    @Test func onlyAnOfferCanWait() {
        #expect(UpdateSay.offer("1").canWait && UpdateSay.get("1").canWait && UpdateSay.failed.canWait)
        #expect(!UpdateSay.working(nil).canWait && !UpdateSay.done("1").canWait)
        #expect(UpdateSay.working(nil).button == nil)
    }
}
