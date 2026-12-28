import Foundation
import Testing
@testable import DeskArt
@testable import DeskCore

/// 另一台的存檔進來前（還有結束時）寫進存檔的房間：只有真的改好的，不是畫面上演到一半的
@MainActor struct SyncRoomTests {
    private func open(_ progress: String = "") throws -> (Store, DeskRoom, () -> Void) {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("desk-room-\(UUID().uuidString).json")
        let owned = Catalog.items.map { "\"\($0.id)\"" }.joined(separator: ",")
        try #"{"settings":{"layoutVersion":13},"progress":{"coins":90000,"xp":900000,"owned":[\#(owned)]}}"#.write(to: url, atomically: true, encoding: .utf8)
        let store = Store(url: url), progress = DeskCore.Progress(store: store)      // 房間不留著它，測試要留到最後
        return (store, DeskRoom(store: store, progress: progress), { withExtendedLifetime(progress) { store.freeze(); try? FileManager.default.removeItem(at: url) } })
    }
    /// 在引擎那條線上做一步，等它回來
    private func build(_ room: DeskRoom, _ op: @escaping (RoomEngine) -> RoomBuildState) async -> RoomBuildState {
        await withCheckedContinuation { c in room.build(op) { c.resume(returning: $0) } }
    }
    private func count(_ store: Store) -> Int? { store.room["objects"].array?.count }

    @Test func untouchedRoomIsNotWritten() throws {
        let (store, room, done) = try open(); defer { done() }
        room.flush()
        #expect(store.room.isNull && store.progress["roomAt"].isNull)
    }

    @Test func aPieceInHandStaysInTheSave() async throws {
        let (store, room, done) = try open(); defer { done() }
        room.fit(maxW: 900, maxH: 700, dpr: 1) { _, _, _ in }
        let pieces = Iso.starterRoom().objects.count
        // 點遍整個畫面，直到拿起一件家具
        let held = await build(room) { e in
            var s = e.edit(true)
            scan: for y in stride(from: 0.3, to: 0.9, by: 0.04) {
                for x in stride(from: 0.2, to: 0.8, by: 0.04) { s = e.click(x, y); if s.tool != nil { break scan } }
            }
            return s
        }
        #expect(held.tool?.moving == true)
        room.flush()
        #expect(store.room.isNull, "手裡拿著東西不算改了房間")
        // 右鍵放回去才算：第一次自己動的房間也要記時間
        _ = await build(room) { $0.click(0.5, 0.5, button: 2) }
        room.flush()
        #expect(count(store) == pieces && (store.progress["roomAt"].double ?? 0) > 0)
    }

    @Test func aHouseGoingUpIsWrittenWhole() async throws {
        let (store, room, done) = try open(); defer { done() }
        let state = await build(room) { e in _ = e.edit(true); return e.plan("shop") }
        let want = await withCheckedContinuation { c in room.build({ e in c.resume(returning: e.assembling?.target.objects.count); return e.state() }) { _ in } }
        #expect(want != nil && want! > 3, "蓋房子的動畫還在跑：\(state.note ?? "")")
        room.flush()
        #expect(count(store) == want)
        let at = store.progress["roomAt"]
        room.flush()
        #expect(store.progress["roomAt"] == at, "同一間不再算一次修改")
    }
}
