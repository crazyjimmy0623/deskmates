import DeskArt
import Foundation
import Testing
@testable import DeskCore
@testable import Deskmates

/// 島邊你旁邊說哪一句（Crowd.yours、theirs），泡泡放哪（CrowdScreen.beside）。Windows 是 isle.js 的 placeBubbles
@Suite(.serialized) struct YourLineTests {
    @Test func oneLineAtATime() {
        #expect(Crowd.yours(quip: "哇！", note: "● 錄影中 0:03", say: "👋 歡迎回來！", compiling: "編譯中…") == "哇！")
        #expect(Crowd.yours(quip: nil, note: "● 錄影中 0:03", say: "👋 歡迎回來！", compiling: "編譯中…") == "● 錄影中 0:03")
        #expect(Crowd.yours(quip: nil, note: nil, say: "👋 歡迎回來！", compiling: "編譯中…") == "👋 歡迎回來！")
        #expect(Crowd.yours(quip: nil, note: nil, say: nil, compiling: "編譯中…") == "編譯中…")       // 說完了：編譯中又回來
        #expect(Crowd.yours(quip: nil, note: nil, say: nil, compiling: nil) == nil)
    }

    /// 你喊的在你旁邊，AI 的照樣在；別人喊的蓋過 AI 的
    @Test func theOtherBubble() {
        let ai = Crowd.Talk(id: "mate:claude:s1", text: "✏️ 改 Fx.swift")
        let you = Crowd.Talk(id: "mate:user", text: "哇！"), cat = Crowd.Talk(id: "mate:resident:r1", text: "喵！")
        #expect(Crowd.theirs(quip: nil, talk: ai, me: "mate:user") == ai)
        #expect(Crowd.theirs(quip: you, talk: ai, me: "mate:user") == ai)
        #expect(Crowd.theirs(quip: you, talk: nil, me: "mate:user") == nil)       // 不會兩個泡泡說同一句
        #expect(Crowd.theirs(quip: cat, talk: ai, me: "mate:user") == cat)
        #expect(Crowd.theirs(quip: you, talk: ai, me: nil) == you)                // 你不在島邊
    }

    /// 站在一起的兩隻：AI 的泡泡讓到你的下面，不疊在一起；碰不到的不動
    @Test func bubblesDoNotCover() {
        let box = CGSize(width: 1080, height: 480), size = CGSize(width: 120, height: 20)
        func at(_ x: CGFloat, _ clear: CGRect?) -> CGRect {
            CrowdScreen.beside(CGRect(x: x, y: 4, width: 26, height: 32), size, middle: 540, top: 7, in: box, clear: clear)
        }
        let you = at(700, nil)
        #expect(you.minX == 730 && you.minY == 7)                    // 離島遠的那一邊
        #expect(at(300, nil).maxX == 296)                            // 島左邊的在左邊
        for x in stride(from: CGFloat(560), through: 1040, by: 7) {
            let ai = at(x, you), alone = at(x, nil)
            #expect(!ai.intersects(you), "\(x)")
            #expect(ai == alone || ai.minY == you.maxY)
        }
        #expect(at(300, you) == at(300, nil))
    }

    /// 引擎說的每一句都到得了島邊：歡迎回來、包裹送到、你打的指令，時間到就收
    @Test func whatTheEngineSays() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("line-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("save.json")
        try #"{"settings":{"layoutVersion":13}}"#.write(to: url, atomically: true, encoding: .utf8)
        let d = Desk(store: Store(url: url))
        d.actors.idleSeconds = 10_000
        d.actors.updateUser()
        let you = try #require(d.actors.map["user"])
        #expect(you.state == "sleep" && you.saying == nil)
        d.actors.idleSeconds = 0
        d.actors.updateUser()
        #expect(you.saying == Words.t("👋 歡迎回來！", "👋 Welcome back!"))
        d.fx.chest(you, ttl: 60)
        #expect(you.saying == Words.t("📦 包裹送到！點我打開", "📦 A parcel! Click to open"))
        d.actors.claude(["event": "UserPromptSubmit", "session": "s1", "project": "Proj", "prompt": "修好那個 bug"])
        #expect(you.saying?.contains("修好那個 bug") == true)
        d.actors.say(you, "📦", 0.05)
        #expect(you.saying == "📦")
        Thread.sleep(forTimeInterval: 0.08)
        #expect(you.saying == nil)
        d.store.flush()
    }
}
