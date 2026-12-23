import AppKit
import Testing
@testable import Deskmates

// 開機時啟動（Core/LoginItem.swift）：只測決定要做什麼，不登記、不碰 ~/Library/LaunchAgents

@Suite struct LoginItemTests {
    private typealias S = LoginItem.State

    @Test func neverTwoWaysAtOnce() {
        #expect(LoginItem.steps(true, S()) == [.register])
        #expect(LoginItem.steps(true, S(app: true)) == [])
        #expect(LoginItem.steps(true, S(agent: true)) == [])                    // 腳本裝的已經會開：不再登記一份
        #expect(LoginItem.steps(true, S(agent: true, app: true)) == [.unregister])
        #expect(LoginItem.steps(true, S(stale: true)) == [.removeAgent, .register])
        #expect(LoginItem.steps(true, S(byHand: true)) == [])
    }

    @Test func offReallyStopsIt() {
        #expect(LoginItem.steps(false, S(agent: true)) == [.removeAgent])
        #expect(LoginItem.steps(false, S(agent: true, app: true)) == [.removeAgent, .unregister])
        #expect(LoginItem.steps(false, S(app: true)) == [.unregister])
        #expect(LoginItem.steps(false, S(byHand: true)) == [.settings])
        #expect(LoginItem.steps(false, S(stale: true)) == [.removeAgent])
    }

    @Test func whatTheSwitchShows() {
        #expect(S(agent: true).on && S(app: true).on && S(byHand: true).on)
        #expect(!S().on && !S(stale: true).on)
    }

    @Test func anAgentWhoseAppIsGoneIsOff() throws {
        func plist(_ program: String) throws -> Data {
            try PropertyListSerialization.data(fromPropertyList: ["Label": MaintenancePlan.domain, "ProgramArguments": [program]], format: .xml, options: 0)
        }
        #expect(LoginItem.runs(try plist("/bin/ls")))
        #expect(!LoginItem.runs(try plist("/nowhere/Deskmates.app/Contents/MacOS/Deskmates")))
        #expect(!LoginItem.runs(Data("?".utf8)) && !LoginItem.runs(nil))
    }

    @Test func whoOpenedIt() {
        #expect(LoginItem.job(["XPC_SERVICE_NAME": "com.crazyjimmy0623.deskmates"], parent: 1))
        #expect(!LoginItem.job(["XPC_SERVICE_NAME": "application.com.crazyjimmy0623.deskmates.123.456"], parent: 1))     // Finder 開的
        #expect(!LoginItem.job(["XPC_SERVICE_NAME": "com.crazyjimmy0623.deskmates"], parent: 400))      // 它叫起來的別的程式
        func event(_ data: AEEventClass?) -> NSAppleEventDescriptor {
            let e = NSAppleEventDescriptor(eventClass: kCoreEventClass, eventID: kAEOpenApplication, targetDescriptor: nil, returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
            if let data { e.setParam(NSAppleEventDescriptor(enumCode: data), forKeyword: keyAEPropData) }
            return e
        }
        #expect(LoginItem.isLoginEvent(event(keyAELaunchedAsLogInItem)))
        #expect(!LoginItem.isLoginEvent(event(nil)) && !LoginItem.isLoginEvent(nil))
    }

    /// 登入時開兩次的那一下不把島打開；人點的才開
    @Test func loginDoesNotOpenTheIsland() {
        #expect(!LoginItem.answers(atLogin: true, after: 5))
        #expect(LoginItem.answers(atLogin: true, after: 60))
        #expect(LoginItem.answers(atLogin: false, after: 1))
    }

    @Test func mustBeInstalledFirst() {
        #expect(LoginItem.misplaced(URL(fileURLWithPath: "/private/var/folders/x/T/AppTranslocation/1-2/d/Deskmates.app")) != nil)
        #expect(LoginItem.misplaced(FileManager.default.temporaryDirectory) == nil)
    }
}
