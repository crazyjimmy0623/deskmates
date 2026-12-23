import Testing
@testable import Deskmates

// Unity 編譯好了還是沒過（Readers/UnityWatch.swift）。Editor.log 的規則跟 Windows 的 src/main/unity-log.js 一樣

@Suite struct UnityLogTests {
    private func log(_ text: String) -> CompileLog {
        var l = CompileLog()
        for line in text.split(whereSeparator: \.isNewline) { l.read(line) }
        return l
    }
    private let asked = "[ScriptCompilation] Requested script compilation because: Assetdatabase observed changes in script compilation related files\n"

    @Test func aFailedCompileIsNotGood() {
        let bad = log(asked + "Assets/Scripts/Player.cs(12,9): error CS0103: The name 'x' does not exist in the current context\nAssets/A.cs(1,1): error CS1002: ; expected\n")
        #expect(bad.failed && !bad.compiling && bad.failures == 1)       // 好幾個錯誤只算一次
        #expect(log(asked + "Scripts have compiler errors.\n").failed)
        #expect(log(asked + "Assets/A.cs(1,1): error CS1002: ; expected\r\n" + asked + "- Finished resetting the current domain, in  0.812 seconds\r\n") == {
            var l = CompileLog(); l.read(Substring(asked)); l.read("Scripts have compiler errors"); l.read(Substring(asked)); l.read("- Finished resetting the current domain, in 1"); return l
        }())
    }

    @Test func onlyWhenItReallyFailed() {
        let good = log(asked + "Assets/A.cs(3,1): warning CS0168: The variable 'e' is declared but never used\nReloading assemblies after finishing script compilation.\n")
        #expect(!good.failed && !good.compiling)
        #expect(!log("Assets/A.cs(1,1): error CS1002: ; expected\n").failed)       // 沒有開始編：以前的訊息又印一次
        #expect(!log(asked + "Reloading assemblies after finishing script compilation.\nAssets/A.cs(1,1): error CS1002: ; expected\n").failed)
        #expect(!log(asked + "NullReferenceException in error CSharp thing\n").failed)
        #expect(!log(asked + "Assets/A.cs(1,1): error CS1002: ; expected\n" + asked).failed)      // 又開始編了
    }

    @Test func whatTheIslandSays() {
        let idle = UnityStatus(running: true), busy = UnityStatus(running: true, compiling: true)
        let failed = UnityStatus(running: true, failed: true, failures: 1)
        #expect(idle.finished(since: busy) == .ok)
        #expect(failed.finished(since: busy) == .failed)
        #expect(failed.finished(since: UnityStatus(running: true, compiling: true, failed: true, failures: 1)) == .failed)   // 錯誤先讀到、伺服器晚一拍才說編完
        #expect(failed.finished(since: idle) == .failed)          // 太短，沒看到「編譯中」
        #expect(failed.finished(since: failed) == nil)            // 說過了
        #expect(UnityStatus(running: true, failed: true, failures: 2).finished(since: failed) == .failed)     // 又沒過一次
        #expect(busy.finished(since: idle) == nil && idle.finished(since: idle) == nil && idle.finished(since: failed) == nil)
        #expect(UnityStatus().finished(since: busy) == nil)       // 把 Unity 關了
        #expect(UnityStatus(running: true, lost: true).finished(since: busy) == nil)
    }
}
