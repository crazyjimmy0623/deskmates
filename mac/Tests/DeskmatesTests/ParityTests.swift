import Foundation
import Testing
import DeskArt
import DeskCore
@testable import Deskmates

@Suite struct ParityTests {
    @Test func captionKeepsGraphemes() {
        let text = String(repeating: "👩‍💻", count: 59)
        #expect(Crowd.caption(text + "你") == text + "你")
        #expect(Crowd.caption(text + "你好") == text + "…")
    }

    @Test func halfSteps() {
        for (ratio, expected) in [(0.7, 1.0), (1.49, 1), (1.5, 1.5), (2.8, 2.5), (3.5, 3.5), (4.8, 4), (5.8, 5)] {
            #expect(RoomEngine.displayScale(fitting: ratio) == expected)
        }
    }

    @Test func rarePulls() {
        let plan = RevealPlan(ranks: [0, 2, 3, 0, 4])
        #expect(plan.jolts == [plan.times[2] + 0.1, plan.times[4] + 0.1])
        #expect(RevealPlan(ranks: [0, 1, 2]).jolts.isEmpty)
    }

    @Test func musicClassification() {
        var m = NowPlaying(title: "Test", artist: "Artist", playing: false, app: "com.apple.Safari",
                           elapsed: 0, duration: 600, stamp: Date(), rate: 1)
        #expect(m.musicEffects)
        m.duration = 601
        #expect(!m.musicEffects)
        m.album = "Album"
        #expect(m.musicEffects)
        m.app = "org.videolan.vlc"
        #expect(!m.musicEffects)
        m.app = "com.apple.Music"
        #expect(m.musicEffects)
    }

    @Test func hopFromEitherEdge() {
        for side in [CGFloat(-1), 1] {
            var w = Walker(id: "mate:user", kind: .mate, state: .working, since: Date())
            w.hopFromEdge(side, distance: 121)
            #expect(w.x == side * 121 && w.vx == side * 140)
            #expect(w.air && w.vy == -420)
            #expect(!w.thrown && !w.dizzy && !w.arriving)
        }
    }

    @Test func workshopFiles() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: root) }
        for (id, kind, file) in [("1", "video", "a.mp4"), ("2", "web", "index.html"), ("3", "video", "../1/a.mp4"),
                                 ("4", "scene", "a.mp4"), ("5", "video", "missing.mp4"), ("6", "web", "alias.html")] {
            let folder = root.appendingPathComponent(id)
            try fm.createDirectory(at: folder, withIntermediateDirectories: true)
            let json = try JSONSerialization.data(withJSONObject: ["type": kind, "file": file])
            try json.write(to: folder.appendingPathComponent("project.json"))
            if ["1", "2", "4"].contains(id) { try Data().write(to: folder.appendingPathComponent(file)) }
            if id == "6" { try fm.createSymbolicLink(at: folder.appendingPathComponent(file), withDestinationURL: root.appendingPathComponent("2/index.html")) }
        }
        let entries = WEImport.subscriptions(in: [root, root])
        #expect(entries.map(\.name) == ["1", "2"])
        #expect(entries.allSatisfy { $0.workshop })
        let keys = ["showWorkshop": true, "hidePixel": true]
        var plan = MaintenancePlan(mode: .reset)
        #expect(plan.preferences(keys)["hidePixel"] as? Bool == true)
        plan.keepWallpaper = false
        plan.keepSettings = true
        #expect(plan.preferences(keys)["showWorkshop"] == nil)
    }
}
