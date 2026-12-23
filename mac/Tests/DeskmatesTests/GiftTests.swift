import Foundation
import Testing
@testable import DeskCore

/// 解鎖路線變長：已經超過新關卡的人，補上那幾關的免費抽，只補一次（跟 scripts/progress.test.js 同一套）
struct GiftTests {
    private func open(_ url: URL, level: Int? = nil) throws -> (Store, DeskCore.Progress) {
        if let level {
            let save = #"{"settings":{"layoutVersion":13},"progress":{"coins":5,"xp":\#(50 * (level - 1) * (level - 1))}}"#
            try save.write(to: url, atomically: true, encoding: .utf8)
        }
        let store = Store(url: url)
        return (store, DeskCore.Progress(store: store))
    }

    @Test func missedStopsAreGivenOnce() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("gifts-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("save.json")
        let added = Catalog.stages.map(\.level).filter { $0 > 10 }

        let (store, p) = try open(url, level: 30)
        #expect(p.gifts == added)
        let got = p.gift()
        #expect(got.level == 11 && got.results.count == 1)
        store.flush()
        #expect(try open(url).1.gifts == Array(added.dropFirst()))      // 再打開一次：不會又補

        let mid = try open(dir.appendingPathComponent("mid.json"), level: 13).1
        #expect(mid.gifts == [11, 12, 13])
        mid.earn(0, Double(50 * 13 * 13) - mid.xp, nil)
        #expect(mid.gifts == [11, 12, 13, 14])
        #expect(try open(dir.appendingPathComponent("low.json"), level: 10).1.gifts.isEmpty)
    }
}
