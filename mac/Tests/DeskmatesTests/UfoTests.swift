import DeskArt
import Foundation
import Testing
@testable import DeskCore

/// AI 壓縮 context → 幽浮飛過房間 → 成就「第三類接觸」（Windows 是 actors.js 'compact'、fx.js ufo、progress.js onUfo）
struct UfoTests {
    /// 一份暫存的存檔開出來的引擎（不開伺服器、不看前景 App），和它飛出來的幽浮
    private func desk(_ settings: String = "", _ run: (Desk, () -> [Fx.Event]) throws -> Void) throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("ufo-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("save.json")
        try #"{"settings":{"layoutVersion":13\#(settings)}}"#.write(to: url, atomically: true, encoding: .utf8)
        let d = Desk(store: Store(url: url))
        var seen: [Fx.Event] = []
        d.fx.onEvent = { seen.append($0) }
        try run(d) { seen }
        d.store.flush()
    }

    /// Claude Code 的 hook 原樣送進來（47321 的 /event）
    private func hook(_ d: Desk, _ event: String, _ session: String = "s1") throws {
        let event = ["hook_event_name": event, "session_id": session, "cwd": "/x/Proj", "trigger": "auto"]
        let route = try #require(d.server.routes["/event"])
        route(event)
    }

    private func ufos(_ d: Desk) -> Int { d.store.progress["stats"]["ufos"].int ?? 0 }
    private func done(_ d: Desk) -> Bool { !d.store.progress["achievements"]["ufo"].isNull }

    @Test func compactingEarnsTheAchievement() throws {
        try desk { d, seen in
            var toasts: [String] = []
            d.onToast = { toasts.append($0) }
            #expect(ufos(d) == 0 && !done(d))
            try hook(d, "PreCompact")
            guard case let .ufo(_, actor)? = seen().first else { Issue.record("no UFO: \(seen())"); return }
            #expect(actor == "claude:s1" && seen().count == 1)
            #expect(ufos(d) == 1 && done(d))
            #expect(toasts.contains { $0.contains(Words.name("第三類接觸")) })
            // 壓縮完重新開始（SessionStart 的 source 是 compact）不算第二次；再壓縮一次才再飛
            d.actors.claude(["event": "SessionStart", "session": "s1", "source": "compact"])
            #expect(ufos(d) == 1)
            try hook(d, "PreCompact")
            #expect(ufos(d) == 2 && seen().count == 2)
        }
    }

    /// 示範的 AI：照樣飛，不算數
    @Test func aDemoFliesButDoesNotCount() throws {
        try desk { d, seen in
            d.actors.claude(["event": "PreCompact", "session": "demo-b", "project": "Demo", "demo": "true"])
            #expect(d.actors.map["claude:demo-b"]?.demo == true)
            #expect(seen().count == 1)
            #expect(ufos(d) == 0 && !done(d))
        }
    }

    /// 房間的隨機事件關掉、夥伴關掉：不飛，也不算
    @Test func nothingWithTheEventsOrTheMatesOff() throws {
        try desk(#","ambient":false"#) { d, seen in
            try hook(d, "PreCompact")
            #expect(seen().isEmpty && ufos(d) == 0)
        }
        try desk { d, seen in
            d.fx.on = { false }
            try hook(d, "PreCompact")
            #expect(seen().isEmpty && ufos(d) == 0)
        }
    }

    /// 從右邊飛到左邊，6 秒飛完就沒了
    @Test func crossesTheRoomInSixSeconds() throws {
        func engine() -> RoomEngine {
            let e = RoomEngine(roomJSON: Iso.blueprintRoom("shop", 10).json.stringify())
            var seed: Int64 = 7
            e.random = { seed = (seed * 16807) % 2147483647; return Double(seed) / 2147483647 }
            e.timeOfDay = "day"
            e.weatherSetting = "clear"
            e.fit(maxW: 300, maxH: 300)
            return e
        }
        let with = engine(), without = engine(), t0 = 1_700_000_000_000.0
        with.ufo(now: t0)
        /// 有幽浮和沒幽浮的兩張圖差在哪一段（左右各到哪，0…1）
        func differs(_ ms: Double) throws -> ClosedRange<Double>? {
            let a = try #require(with.render(now: t0 + ms)), b = try #require(without.render(now: t0 + ms))
            let p = [UInt8](try #require(a.dataProvider?.data) as Data), q = [UInt8](try #require(b.dataProvider?.data) as Data)
            var x0 = a.width, x1 = -1
            for y in 0..<a.height { for x in 0..<a.width {
                let i = y * a.bytesPerRow + x * 4
                if p[i] != q[i] || p[i + 1] != q[i + 1] || p[i + 2] != q[i + 2] { x0 = min(x0, x); x1 = max(x1, x) }
            } }
            return x1 < 0 ? nil : Double(x0) / Double(a.width)...Double(x1) / Double(a.width)
        }
        let early = try #require(try differs(1500)), late = try #require(try differs(4500))
        #expect(early.lowerBound > 0.5 && late.upperBound < 0.5)
        #expect(try differs(6000) == nil)
    }
}
