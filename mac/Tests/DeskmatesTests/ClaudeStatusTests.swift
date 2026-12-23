import Foundation
import Testing
@testable import Deskmates

// ~/.cache/claude-status 的檔：「狀態<TAB>時間<TAB>資料夾<TAB>在做什麼<TAB>來源<TAB>tty<TAB>app<TAB>在問什麼」
@Suite struct ClaudeStatusTests {
    private func folder(_ files: [String: String]) throws -> URL {
        let d = FileManager.default.temporaryDirectory.appendingPathComponent("claude-status-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        for (n, s) in files { try s.write(to: d.appendingPathComponent(n), atomically: true, encoding: .utf8) }
        return d
    }

    @Test func orderAndFields() throws {
        let now = Date(timeIntervalSince1970: 1_000_000)
        let d = try folder([
            "a": "working\t999900\t/x/repo\t修 bug\thook\t/dev/ttys001\tcom.apple.Terminal\t-\n",
            "b": "waiting\t999800\t/x/repo2\t\thook\t-\t-\t要不要繼續？",
            "c": "done\t999990\t/x/r3\t寫完了",
            "old": "done\t\(1_000_000 - 700)\t/x\t太久了",            // 做完超過 10 分鐘：不算
            "stale": "working\t\(1_000_000 - 13 * 3600)\t/x\t當掉的",   // 超過 12 小時：不算
            "junk": "hello",
        ])
        defer { try? FileManager.default.removeItem(at: d) }
        let list = ClaudeState.read(now: now, in: d)
        #expect(list.map(\.id) == ["b", "a", "c"])                 // 等你 → 做事中 → 剛做完
        #expect(list[0].title == "/x/repo2")                       // 沒標題用資料夾
        #expect(list[0].note == "要不要繼續？")
        #expect(list[0].tty == "")                                 // "-"＝沒有
        #expect(list[1].title == "修 bug")
        #expect(list[1].tty == "/dev/ttys001")
        #expect(list[1].app == "com.apple.Terminal")
        #expect(list[1].cwd == "/x/repo")                          // 有標題，資料夾也留著（房間的右鍵選單）
    }

    @Test func missingFolder() {
        #expect(ClaudeState.read(in: URL(fileURLWithPath: "/nonexistent-\(UUID().uuidString)")).isEmpty)
    }
}
