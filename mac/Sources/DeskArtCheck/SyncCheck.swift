import DeskCore
import Foundation

// deskart-check sync <server> <what> [code]: one pretend Mac against a sync server, driven by
// tools/deskart/sync-check.js, which plays the Windows side and reads what this prints.
//   join <code>   take the save that code leads to, print what arrived, change the coins, upload
//   create        make a code for a save of this Mac's own and print it
//   quit <code>   take that save, change the coins and close: the last upload on the way out
//   lose <code>   take that save, change the coins, wait while the PC uploads, then sync: the PC's wins, this Mac's is set aside
// Also checks, first, that the code maths agrees with the JavaScript (vectors made by sync-code.js).
func checkSync(_ args: [String]) -> Int32 {
    guard args.count >= 2 else { print("usage: deskart-check sync <server> join <code> | create"); return 2 }
    let fixed = "23456789ABCDEFGHJKLM"
    guard SyncCode.id(of: fixed) == "4827155beb5d16555b36d88eb14ea42e", SyncCode.pass(of: fixed) == "d880ac036042e863c0ccd8215d7c94ee0e8c1d9dd8fb9fdfee026bd93740fe0c" else { print("✗ id or pass differs from the JavaScript's"); return 1 }
    guard SyncCode.normalize(" 23456-789ab-cdefg-hjklm ") == fixed, SyncCode.pretty(fixed) == "23456-789AB-CDEFG-HJKLM", SyncCode.normalize("0OI1") == nil else { print("✗ typing rules differ"); return 1 }
    let sample = JSON.object(["名": .string("你"), "n": .number(3)])
    guard let blob = SyncCode.seal(fixed, sample), SyncCode.open(fixed, blob) == sample, SyncCode.open(SyncCode.create(), blob) == nil else { print("✗ lock and unlock"); return 1 }

    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("deskmates-sync-mac-\(UUID().uuidString)")
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let store = Store(url: dir.appendingPathComponent("deskmates.json"))
    let sync = Sync(store: store, server: args[0])
    sync.start()
    // The answers come back on the main thread: keep it turning until one arrives.
    func wait(_ what: (@escaping (String?) -> Void) -> Void) -> String? {
        var out: String??
        what { out = .some($0) }
        let until = Date().addingTimeInterval(20)
        while out == nil, Date() < until { RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.05)) }
        return out ?? "timed out"
    }
    /// Upload, and wait until the server has given the save its next number.
    func settle() {
        let before = store.settings["sync"]["rev"].int ?? 0, until = Date().addingTimeInterval(20)
        sync.run()
        while (store.settings["sync"]["rev"].int ?? 0) <= before, Date() < until { RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.05)) }
    }

    switch args[1] {
    case "join":
        guard args.count >= 3 else { return 2 }
        store.editProgress { $0["coins"] = .number(5) }
        store.updateSettings(["mode": .string("room")])
        if let err = wait({ sync.join(args[2], $0) }) { print("✗ join: \(err)"); return 1 }
        print("arrived coins=\(store.progress["coins"].int ?? -1) name=\(store.settings["userName"].string ?? "") cat=\(store.progress["owned"].array?.contains(.string("skin:cat")) ?? false) mode=\(store.settings["mode"].string ?? "") rev=\(store.settings["sync"]["rev"].int ?? -1)")
        Thread.sleep(forTimeInterval: 3.2)       // the server wants a moment between two writes
        store.editProgress { $0["coins"] = .number(1234) }
        store.touchProgress()
        settle()
        print("uploaded coins=1234 rev=\(store.settings["sync"]["rev"].int ?? -1) status=\(sync.state.status.rawValue)")
        return 0
    case "create":
        store.editProgress { $0["coins"] = .number(4321) }
        store.updateSettings(["userName": .string("蘋果")])
        if let err = wait({ sync.create($0) }) { print("✗ create: \(err)"); return 1 }
        print("code=\(sync.state.code ?? "") rev=\(store.settings["sync"]["rev"].int ?? -1)")
        return 0
    case "quit":
        guard args.count >= 3 else { return 2 }
        if let err = wait({ sync.join(args[2], $0) }) { print("✗ join: \(err)"); return 1 }
        Thread.sleep(forTimeInterval: 3.2)
        store.editProgress { $0["coins"] = .number(555) }
        store.touchProgress()
        let before = store.settings["sync"]["rev"].int ?? 0
        sync.stop()
        print("closed coins=555 rev+\((store.settings["sync"]["rev"].int ?? 0) - before)")
        return 0
    case "lose":
        guard args.count >= 3 else { return 2 }
        if let err = wait({ sync.join(args[2], $0) }) { print("✗ join: \(err)"); return 1 }
        store.editProgress { $0["coins"] = .number(1) }
        store.touchProgress()
        print("joined")
        fflush(stdout)
        let until = Date().addingTimeInterval(9)
        while Date() < until { RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.05)) }
        var took: Bool?
        sync.onTook = { took = $0 }
        var how: Sync.Outcome?
        sync.run { how = $0 }
        let end = Date().addingTimeInterval(20)
        while how == nil, Date() < end { RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.05)) }
        let aside = ((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []).filter { $0.hasPrefix("deskmates.before-sync-") }.sorted()
        let last = aside.last.flatMap { try? JSON.parse(Data(contentsOf: dir.appendingPathComponent($0))) }
        print("gave way coins=\(store.progress["coins"].int ?? -1) losing=\(took.map(String.init) ?? "-") aside=\(aside.count) asideCoins=\(last?["progress"]["coins"].int ?? -1) ok=\(how == .ok)")
        return 0
    default:
        return 2
    }
}
