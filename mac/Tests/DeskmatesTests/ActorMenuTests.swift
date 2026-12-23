import DeskArt
import Foundation
import Testing
@testable import DeskCore
@testable import Deskmates

/// 房間裡在角色身上按右鍵的選單（ActorMenu；Windows 是 src/main/index.js 的 'actor:menu'）
@Suite(.serialized) struct ActorMenuTests {
    private func temp() throws -> URL {
        let d = FileManager.default.temporaryDirectory.appendingPathComponent("menu-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    private func entry(_ zh: String, _ en: String, _ act: ActorMenu.Act) -> ActorMenu.Entry { ActorMenu.Entry(title: L(zh, en), act: act) }

    /// 你：只有換角色
    @Test func you() {
        #expect(ActorMenu.entries(id: "user", kind: "user", name: "吉米", folder: nil) == [entry("換角色…", "Change character…", .wardrobe("user"))])
    }

    /// 居民：換角色、請他搬走
    @Test func resident() {
        #expect(ActorMenu.entries(id: "resident:r1", kind: "resident", name: "小花", folder: nil) == [
            entry("換角色…", "Change character…", .wardrobe("resident:r1")),
            entry("請他搬走", "Ask to move out", .moveOut("r1")),
        ])
    }

    /// AI：開專案資料夾（有的話）、換這個專案的角色、叫他下班
    @Test func ai() {
        #expect(ActorMenu.entries(id: "claude:s1", kind: "ai", name: "Deskmates", folder: "/x/Deskmates") == [
            entry("開啟專案資料夾", "Open project folder", .folder("/x/Deskmates")),
            entry("換角色…", "Change character…", .wardrobe("project:Deskmates")),
            entry("叫他下班", "Send home", .sendHome("claude:s1")),
        ])
        #expect(ActorMenu.entries(id: "api:gpt", kind: "ai", name: "", folder: nil).map(\.act) == [.wardrobe("ai"), .sendHome("api:gpt")])
    }

    @Test func onlyRealFolders() throws {
        let dir = try temp()
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("a.txt")
        try "x".write(to: file, atomically: true, encoding: .utf8)
        #expect(ActorMenu.folder(dir.path) == dir.path)
        #expect(ActorMenu.folder(file.path) == nil)                      // 檔案
        #expect(ActorMenu.folder(dir.path + "/gone") == nil)             // 刪掉了
        #expect(ActorMenu.folder("/" + dir.path) == nil)                 // 兩條斜線開頭：網路上的，不問
        #expect(ActorMenu.folder("") == nil && ActorMenu.folder("tmp") == nil && ActorMenu.folder("-") == nil)
    }

    /// 選單裡的事真的做到：換裝頁上有他那一格、搬走的不在名單上、下班的走掉
    @Test func whatTheEntriesDo() throws {
        let dir = try temp()
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("save.json")
        try #"{"settings":{"layoutVersion":13,"characters":{"residents":[{"id":"r1","name":"小花","skin":"cat"},{"id":"r2","name":"阿土","skin":"dog"}]}}}"#
            .write(to: url, atomically: true, encoding: .utf8)
        let d = Desk(store: Store(url: url))
        d.actors.syncResidents()
        d.actors.claude(["event": "UserPromptSubmit", "session": "s1", "project": "Proj", "cwd": dir.path])
        let ai = try #require(d.actors.map["claude:s1"])
        #expect(ActorMenu.folder(ai.cwd) == dir.path)

        // 每一種角色的「換角色…」都指到換裝頁上真的有的一格
        let people = Set((d.cast.collection()["people"].array ?? []).compactMap { $0["target"].string })
        for a in d.actors.list() {
            for case let .wardrobe(who) in ActorMenu.entries(id: a.id, kind: a.kind, name: a.name, folder: nil).map(\.act) {
                #expect(people.contains(who), "\(a.id) → \(who)")
            }
        }

        d.cast.removeResident("r1")
        #expect((d.store.settings["characters"]["residents"].array ?? []).compactMap { $0["id"].string } == ["r2"])
        #expect(d.actors.map["resident:r1"]?.state ?? "leaving" == "leaving")
        #expect(d.actors.map["resident:r2"]?.state != "leaving")
        d.cast.removeResident("nobody")
        #expect(d.store.settings["characters"]["residents"].array?.count == 1)

        d.actors.remove("claude:s1")
        #expect(d.actors.map["claude:s1"]?.state ?? "leaving" == "leaving")
        d.store.flush()
    }
}
