import DeskCore
import Foundation

// deskart-check sync <server> <what> [code]: one pretend Mac against a sync server, driven by
// tools/deskart/sync-check.js, which plays the Windows side and reads what this prints.
//   join <code>   take the save that code leads to, print what arrived, change the coins, upload
//   create        make a code for a save of this Mac's own and print it
//   quit <code>   take that save, change the coins and close: the last upload on the way out
//   both <code>   take that save, earn a coin, wait while the PC uploads, then sync: both computers' earnings are in it
//   lost <code>   take that save, earn a coin, upload without getting an answer, earn another, sync again: each counts once
//   part <code>   take that save, close in the middle of an upload with more earned since, open again: each counts once
//   soak <code> <n>  take that save, then n rounds of a job done and a sync, answers lost now and then; prints the jobs done
//                 The server for these two is sync-check.js's own go-between, which loses the answers.
// Also checks, first, that the code maths agrees with the JavaScript (vectors made by sync-code.js).
func checkSync(_ args: [String]) -> Int32 {
    guard args.count >= 2 else { print("usage: deskart-check sync <server> create | join, quit, both, lost <code> | soak <code> <n>"); return 2 }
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

    func turn(for seconds: Double) {
        let until = Date().addingTimeInterval(seconds)
        while Date() < until { RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.02)) }
    }
    /// One round, to its end.
    func round() -> Sync.Outcome? {
        var how: Sync.Outcome?
        sync.run { how = $0 }
        let until = Date().addingTimeInterval(20)
        while how == nil, Date() < until { RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.005)) }
        return how
    }
    func aside() -> Int { ((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []).filter { $0.hasPrefix("deskmates.before-sync-") }.count }

    switch args[1] {
    case "join":
        guard args.count >= 3 else { return 2 }
        store.editProgress { $0["coins"] = .number(5) }
        store.updateSettings(["mode": .string("room")])
        if let err = wait({ sync.join(args[2], $0) }) { print("✗ join: \(err)"); return 1 }
        print("arrived coins=\(store.progress["coins"].int ?? -1) name=\(store.settings["userName"].string ?? "") cat=\(store.progress["owned"].array?.contains(.string("skin:cat")) ?? false) mode=\(store.settings["mode"].string ?? "") rev=\(store.settings["sync"]["rev"].int ?? -1)")
        Thread.sleep(forTimeInterval: 0.3)       // the server wants a moment between two writes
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
        Thread.sleep(forTimeInterval: 0.3)
        store.editProgress { $0["coins"] = .number(555) }
        store.touchProgress()
        let before = store.settings["sync"]["rev"].int ?? 0
        sync.stop()
        print("closed coins=555 rev+\((store.settings["sync"]["rev"].int ?? 0) - before)")
        return 0
    case "both":
        guard args.count >= 3 else { return 2 }
        if let err = wait({ sync.join(args[2], $0) }) { print("✗ join: \(err)"); return 1 }
        store.editProgress { $0["coins"] = .number(($0["coins"].double ?? 0) + 1) }
        store.touchProgress()
        print("joined")
        fflush(stdout)
        turn(for: 1.5)
        var room: Bool?
        sync.onTook = { r, _ in room = r }
        let how = round()
        print("together coins=\(store.progress["coins"].int ?? -1) room=\(room.map(String.init) ?? "-") aside=\(aside()) ok=\(how == .ok)")
        return 0
    case "lost":
        guard args.count >= 3 else { return 2 }
        if let err = wait({ sync.join(args[2], $0) }) { print("✗ join: \(err)"); return 1 }
        for _ in 0..<2 {
            store.editProgress { $0["coins"] = .number(($0["coins"].double ?? 0) + 1) }
            store.touchProgress()
            let how = round()
            print("coins=\(store.progress["coins"].int ?? -1) \(how.map { "\($0)" } ?? "-")")
            fflush(stdout)
            turn(for: 1.5)
        }
        return 0
    case "part":
        guard args.count >= 3 else { return 2 }
        if let err = wait({ sync.join(args[2], $0) }) { print("✗ join: \(err)"); return 1 }
        print("joined")
        fflush(stdout)
        turn(for: 1.5)
        func earn() { store.editProgress { $0["coins"] = .number(($0["coins"].double ?? 0) + 1) }; store.touchProgress() }
        earn()
        sync.run()          // on its way, and nobody waits for it
        earn()
        sync.stop()
        store.flush()
        let again = Store(url: dir.appendingPathComponent("deskmates.json")), next = Sync(store: again, server: args[0])
        var how: Sync.Outcome?
        for _ in 0..<8 where how != .ok {
            turn(for: 0.4)
            how = nil
            next.run { how = $0 }
            let until = Date().addingTimeInterval(20)
            while how == nil, Date() < until { RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.02)) }
        }
        print("back coins=\(again.progress["coins"].int ?? -1) ok=\(how == .ok) aside=\(aside())")
        return 0
    case "soak":
        guard args.count >= 4, let n = Int(args[3]) else { return 2 }
        if let err = wait({ sync.join(args[2], $0) }) { print("✗ join: \(err)"); return 1 }
        let progress = Progress(store: store)
        sync.onJoined = { progress.joined(from: $0) }
        print("joined")
        fflush(stdout)
        for i in 0..<n {
            progress.onTurn(actorId: "m", actorName: "mac")
            if i % 3 == 0 { _ = progress.spend(2) }
            _ = round()
        }
        for _ in 0..<40 { turn(for: 0.25); if round() == .ok { break } }
        // The last of it goes up on the way out, as when the app is closed: it is sent once, so the other side
        // says when (on a good line again, and not right after a write of its own, which the server turns away).
        print("resting")
        fflush(stdout)
        _ = readLine()
        progress.onTurn(actorId: "m", actorName: "mac")
        sync.stop()
        store.flush()
        print("done turns=\(n + 1) spent=\((n + 2) / 3 * 2) aside=\(aside()) left=\((store.settings["sync"]["out"].array ?? []).count) up=\(store.settings["sync"]["base"]["rev"].int == store.settings["sync"]["rev"].int && store.settings["sync"]["at"].double.map { Date().timeIntervalSince1970 * 1000 - $0 < 3000 } == true)")
        return 0
    default:
        return 2
    }
}

// ---- merge: DeskCore's SyncMerge against sync-merge.js (tools/deskart/record-merge.js) ----
func checkMerge(_ url: URL) -> Int32 {
    guard let cases = (try? JSON.parse(Data(contentsOf: url.appendingPathComponent("merge-js.json"))))?.array, !cases.isEmpty else { print("no merge-js.json"); return 2 }
    /// Where two values differ, the first few places.
    func differ(_ a: JSON, _ b: JSON, _ path: String) -> [String] {
        if a == b { return [] }
        if let x = a.object, let y = b.object {
            return Set(x.keys).union(y.keys).sorted().flatMap { k -> [String] in
                guard let v = x[k], let w = y[k] else { return ["\(path).\(k) only in \(x[k] == nil ? "js" : "swift")"] }
                return differ(v, w, "\(path).\(k)")
            }
        }
        func text(_ j: JSON) -> String { (try? JSONSerialization.data(withJSONObject: [j.any])).map { String(String(decoding: $0, as: UTF8.self).prefix(160)) } ?? "?" }
        return ["\(path): swift \(text(a)) js \(text(b))"]
    }
    var bad = 0
    for (i, c) in cases.enumerated() {
        let (doc, gave) = SyncMerge.merge(base: c["base"].isNull ? nil : c["base"], here: c["here"], theirs: c["theirs"], today: c["today"].string ?? "")
        let list = { (l: [String]) in JSON.array(l.sorted().map { .string($0) }) }
        let off = differ(doc, c["doc"], "doc") + differ(.object(["here": list(gave.here), "theirs": list(gave.theirs)]), c["gave"], "gave")
        if !off.isEmpty { bad += 1; if bad <= 8 { print("✗ joining \(i)\n   " + off.prefix(4).joined(separator: "\n   ")) } }
    }
    print(bad == 0 ? "✓ merge: all \(cases.count) joinings match" : "\(bad) of \(cases.count) joinings differ")
    return bad == 0 ? 0 : 1
}
