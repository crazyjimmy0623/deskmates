import CryptoKit
import DeskArt
import Foundation

// Keeps the save the same on every computer that was given the same sync code. The same rules as
// the Windows app (src/main/sync.js), so a Mac and a PC can share one save.
//
// What travels: coins and everything earned, the room, the characters, your name and the few
// settings that are about the game. What stays: how this computer shows it and which programs it
// watches. The save is locked with the code before it leaves (SyncCode); the server (sync-server/)
// only ever holds something it cannot read.
//
// The server gives each save a number (rev) that goes up with every write, and a write names the rev it
// started from. Start from an old one and the server hands back the save it has instead: this computer
// then joins that one with its own (SyncMerge: what each did since they last agreed) and puts the two
// together up at once. So with two computers on, both keep what they earn, and neither says a word.
//
// Joining needs the save the two last agreed on, so that is remembered with the link (`base`). And it has
// to know which of this computer's uploads the server's save already has in it, or what they brought would
// be counted twice: each upload has a number, and `progress.seen` says how far each computer's have come.
// An upload whose answer never arrived is remembered too (`out`), until the server's save tells.
//
// What cannot be joined, the same room changed on both, is set aside in a file first
// (deskmates.before-sync-<time>.json this computer's, deskmates.other-computer-<time>.json the other's;
// no file, no joining).
//
// Everything here runs on the main thread; only the network waits elsewhere.
public final class Sync {
    /// Where sync-server runs (DESKMATES_SYNC_URL points somewhere else, for trying things out); empty = this build has no sync.
    public static let defaultServer = ProcessInfo.processInfo.environment["DESKMATES_SYNC_URL"] ?? "https://deskmates-sync.sunscargames.workers.dev"
    static let travels = ["userName", "characters", "pomodoro", "reminders", "appMap", "timeOfDay", "weather", "ambient"]
    static let quiet: TimeInterval = 20           // upload this long after the last change...
    static let apart: TimeInterval = 3 * 60       // ...but not more often than this
    static let look: TimeInterval = 10 * 60       // ask for news this often
    static let maxBlob = 400 * 1024               // what the server takes
    static let kept = 5                           // set-aside saves to keep
    static let late: TimeInterval = 60 * 60       // this long since the last trade: worth saying that the other computer's progress is here
    static let tries = 3                          // joinings in one round, when others keep getting there first

    /// full = the save is too big to send; newer = the other computer's Deskmates is.
    public enum Status: String { case idle, ok, offline, newer, full }
    /// How one round went. `failed` shows as offline.
    public enum Outcome { case idle, ok, failed, newer, full, later, dropped }
    public struct State: Equatable {
        public var available = false, on = false
        public var code: String?
        public var status = Status.idle
        public var at: Double = 0
        public init(available: Bool = false, on: Bool = false, code: String? = nil, status: Status = .idle, at: Double = 0) {
            self.available = available; self.on = on; self.code = code; self.status = status; self.at = at
        }
    }

    private let store: Store
    private let server: String
    public private(set) var status = Status.idle
    /// The state changed (for the settings card).
    public var onState: () -> Void = {}
    /// The other computer's progress is in this save now. `room`: the room was changed on both, and one gave way;
    /// `late`: the first of it after a while apart.
    public var onTook: (_ room: Bool, _ late: Bool) -> Void = { _, _ in }
    /// Two saves were just joined; each had come to this level at most.
    public var onJoined: (_ level: Int) -> Void = { _ in }
    /// About to take the other save in: anything still on its way into this one (a room edit not written yet)
    /// goes in now, so it counts as changed here.
    public var beforeTake: () -> Void = {}
    private var busy = false
    private var waiting: [(Outcome) -> Void] = []
    private var applying = false
    /// A code is being made or taken up: one at a time.
    private var linking = false
    /// Goes up whenever the link is made, changed for another or dropped: late answers for an old one are ignored.
    private var gen = 0
    private var pushWork: DispatchWorkItem?
    private var lookTimer: Timer?
    private var lastPush = Date.distantPast
    private var started = false

    public init(store: Store, server: String = Sync.defaultServer) {
        self.store = store
        var s = server
        while s.hasSuffix("/") { s.removeLast() }
        self.server = s
    }

    public var available: Bool { !server.isEmpty && !store.readOnly }
    private var link: JSON { store.settings["sync"] }
    private var linked: Bool { link["code"].string != nil }
    public var state: State {
        State(available: available, on: linked, code: link["code"].string.map(SyncCode.pretty), status: linked ? status : .idle, at: link["at"].double ?? 0)
    }

    public func start() {
        guard available, !started else { return }
        started = true
        store.onSave = { [weak self] in self?.changed() }
        let t = Timer(timeInterval: Self.look, repeats: true) { [weak self] _ in self?.run() }
        RunLoop.main.add(t, forMode: .common)
        lookTimer = t
        if linked { run() }
    }

    /// Something was saved: upload once things have been quiet for a moment.
    private func changed() {
        guard linked, !applying else { return }
        pushWork?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.run() }
        pushWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + max(Self.quiet, lastPush.addingTimeInterval(Self.apart).timeIntervalSinceNow), execute: w)
    }

    /// The part of the save that travels.
    func doc() -> JSON { doc(of: store.data) }
    private func doc(of data: JSON) -> JSON {
        var settings: [String: JSON] = [:]
        for k in Self.travels where data["settings"][k] != .null { settings[k] = data["settings"][k] }
        return .object(["v": .number(1), "layoutVersion": store.settings["layoutVersion"], "progress": data["progress"], "room": data["room"], "settings": .object(settings)])
    }
    /// A save that travelled, as this version would hold it.
    private func fit(_ doc: JSON) -> JSON { self.doc(of: store.fit(doc, keys: Self.travels)) }

    /// The save as the link remembers it, on this computer only.
    private static func pack(_ doc: JSON) -> JSON {
        guard let bytes = try? doc.data(pretty: false), let small = try? (bytes as NSData).compressed(using: .zlib) else { return .null }
        return .string((small as Data).base64EncodedString())
    }
    private static func unpack(_ text: JSON) -> JSON? {
        guard let small = text.string.flatMap({ Data(base64Encoded: $0) }), let bytes = try? (small as NSData).decompressed(using: .zlib) else { return nil }
        return try? JSON.parse(bytes as Data)
    }

    /// A fingerprint that is the same before a save leaves and after it comes back (both go through the same text).
    private static func digest(_ doc: JSON) -> String {
        let same = (try? doc.data(pretty: false)).flatMap { try? JSON.parse($0) } ?? doc
        let bytes = (try? JSONSerialization.data(withJSONObject: same.any, options: [.sortedKeys])) ?? Data()
        return SHA256.hash(data: bytes).prefix(8).map { String(format: "%02x", $0) }.joined()
    }

    /// A save this version can take as it is.
    private static func sound(_ doc: JSON) -> Bool {
        guard doc["v"].int == 1, doc["layoutVersion"].int != nil, doc["progress"].object != nil, doc["settings"].object != nil,
              let owned = doc["progress"]["owned"].array, owned.allSatisfy({ $0.string != nil }) else { return false }
        return doc["room"] == .null || doc["room"].object != nil
    }

    /// The link itself: a new one, another one, none. Anything still on its way for the old one is dropped.
    private func relink(_ link: JSON) {
        gen += 1
        pushWork?.cancel()
        applying = true
        store.updateSettings(["sync": link])
        applying = false
    }

    /// What this computer remembers about the link it has:
    ///   code       the sync code
    ///   me, n      this computer's name in `progress.seen`, and the number of its last upload
    ///   rev, hash  the save it last agreed on with the server: its number there, and its fingerprint here
    ///   base       { rev, data }: that save itself
    ///   out        [{ n, data }]: uploads that got no answer (one, or two when the app closed on the first)
    ///   at         when they last agreed
    private func remember(_ patch: [String: JSON]) {
        guard var l = link.object else { return }
        for (k, v) in patch { l[k] = v }
        applying = true
        store.setSync(.object(l))
        applying = false
    }

    /// The server's save and this computer's are the same up to here.
    private func agree(_ rev: Int, _ doc: JSON) {
        let l = link
        applying = true
        store.setSync(.object(["code": l["code"], "me": l["me"], "n": l["n"], "rev": .number(Double(rev)), "hash": .string(Self.digest(doc)),
                               "base": .object(["rev": .number(Double(rev)), "data": Self.pack(doc)]), "out": .array([]), "at": Self.now]))
        applying = false
    }

    private var out: [JSON] { link["out"].array ?? [] }
    private func seen(_ doc: JSON) -> Int { link["me"].string.flatMap { doc["progress"]["seen"][$0].int } ?? 0 }

    /// The save `theirs` and this computer's both come from, nil if that can't be told.
    private func base(for theirs: JSON) -> JSON? {
        let n = seen(theirs)
        if let arrived = out.first(where: { $0["n"].int == n }) { return Self.unpack(arrived["data"]).map(fit) }     // that upload did arrive
        guard let rev = link["rev"].int, link["base"]["rev"].int == rev, let doc = Self.unpack(link["base"]["data"]),
              seen(doc) == n else { return nil }        // else: an upload this computer knows nothing of
        return fit(doc)
    }

    @discardableResult private func set(_ s: Status) -> Outcome {
        status = s
        onState()
        switch s {
        case .ok: return .ok
        case .newer: return .newer
        case .full: return .full
        case .offline: return .failed
        case .idle: return .idle
        }
    }

    private static var now: JSON { .number((Date().timeIntervalSince1970 * 1000).rounded()) }

    // MARK: - The network

    private struct Reply { let status: Int; let data: JSON? }

    private func request(_ method: String, _ code: String, _ query: String = "", _ body: JSON? = nil) -> URLRequest? {
        guard let url = URL(string: "\(server)/v1/save/\(SyncCode.id(of: code))\(query)") else { return nil }
        var r = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
        r.httpMethod = method
        r.setValue("Bearer \(SyncCode.pass(of: code))", forHTTPHeaderField: "authorization")
        if let body, let bytes = try? body.data(pretty: false) {
            r.httpBody = bytes
            r.setValue("application/json", forHTTPHeaderField: "content-type")
        }
        return r
    }

    /// The answer comes back on the main thread; nil = could not reach the server.
    private func call(_ method: String, _ code: String, _ query: String = "", _ body: JSON? = nil, then: @escaping (Reply?) -> Void) {
        guard let r = request(method, code, query, body) else { then(nil); return }
        URLSession.shared.dataTask(with: r) { data, response, _ in
            let reply = (response as? HTTPURLResponse).map { Reply(status: $0.statusCode, data: data.flatMap { try? JSON.parse($0) }) }
            DispatchQueue.main.async { then(reply) }
        }.resume()
    }

    // MARK: - One round

    /// Take what is newer on the server, or put up what changed here. Never two at once: asked again
    /// while one is under way, the answer is that one's.
    public func run(_ then: @escaping (Outcome) -> Void = { _ in }) {
        guard available, linked else { then(.idle); return }
        waiting.append(then)
        guard !busy else { return }
        busy = true
        round(gen, 0) { [weak self] how in
            guard let self else { return }
            self.busy = false
            if how == .failed { self.set(.offline) }
            let all = self.waiting
            self.waiting = []
            for w in all { w(how) }
        }
    }

    /// Once whatever is under way is over.
    private func settled(_ then: @escaping () -> Void) {
        if busy { waiting.append { _ in then() } } else { then() }
    }

    private func round(_ gen: Int, _ tries: Int, _ done: @escaping (Outcome) -> Void) {
        pushWork?.cancel()
        guard let code = link["code"].string else { done(.idle); return }
        name()
        let rev = link["rev"].int ?? 0, doc = self.doc(), same = Self.digest(doc) == link["hash"].string
        // From before this version, and nothing changed since: this is the save they agreed on.
        if same, link["base"]["rev"].int != rev { remember(["base": .object(["rev": .number(Double(rev)), "data": Self.pack(doc)])]) }

        // Nothing to put up: ask for news. Also when the last upload got no answer, to know whether it arrived.
        guard same || !out.isEmpty else { upload(gen, tries, done); return }
        call("GET", code, "?have=\(rev)") { [weak self] r in
            guard let self, gen == self.gen else { done(.dropped); return }     // the link changed while the server was answering
            guard let r else { done(.failed); return }
            switch r.status {
            case 304 where same: done(self.set(.ok))
            case 404 where rev != 0: self.again(gen, tries, done)       // the server no longer has it: put this computer's up as a new one
            case 304, 404: self.upload(gen, tries, done)
            case 200: if let d = r.data { self.take(gen, tries, d, done) } else { done(.failed) }
            default: done(.failed)
            }
        }
    }

    /// This computer's name among those that share the save.
    private func name() {
        if link["me"].string == nil { remember(["me": .string(String(format: "%08x", UInt32.random(in: 0...UInt32.max))), "n": .number(0)]) }
    }

    /// The save as it goes up: numbered, locked, and on disk before it leaves, so that whatever happens to the
    /// answer this computer knows what it sent. nil when it is too big (or can't be locked).
    private func outgoing(_ code: String) -> (doc: JSON, n: Int, blob: String)? {
        let n = max(link["n"].int ?? 0, seen(doc())) + 1
        var doc = self.doc()
        doc["progress"]["seen"][link["me"].string ?? ""] = .number(Double(n))
        guard let blob = SyncCode.seal(code, doc), blob.utf8.count <= Self.maxBlob else { return nil }
        store.editProgress { $0["seen"] = doc["progress"]["seen"] }
        remember(["n": .number(Double(n)), "out": .array(out.suffix(1) + [.object(["n": .number(Double(n)), "data": Self.pack(doc)])])])
        store.flush()
        return (doc, n, blob)
    }

    /// Turned away: that upload is not up there.
    private func refused(_ n: Int) { remember(["out": .array(out.filter { $0["n"].int != n })]) }

    private func upload(_ gen: Int, _ tries: Int, _ done: @escaping (Outcome) -> Void) {
        guard let code = link["code"].string else { done(.idle); return }
        let rev = link["rev"].int ?? 0
        remember(["out": .array([])])       // what got no answer before never arrived (asked just now)
        guard let (doc, n, blob) = outgoing(code) else { done(set(.full)); return }
        let before = lastPush
        lastPush = Date()
        call("PUT", code, "", .object(["base": .number(Double(rev)), "data": .string(blob)])) { [weak self] r in
            guard let self, gen == self.gen else { done(.dropped); return }
            guard let r else { done(.failed); return }
            if r.status == 200 {
                guard let now = r.data?["rev"].int else { done(.failed); return }
                self.agree(now, doc)        // as it was sent: more may have been earned since
                done(self.set(.ok))
                return
            }
            if r.status < 500 { self.refused(n); self.lastPush = before }
            switch r.status {
            case 409: if let d = r.data { self.take(gen, tries, d, done) } else { done(.failed) }
            case 404 where rev != 0: self.again(gen, tries, done)
            case 413: done(self.set(.full))
            case 429: self.changed(); done(.later)      // too soon after the last one: again in a while
            default: done(.failed)
            }
        }
    }

    private func again(_ gen: Int, _ tries: Int, _ done: @escaping (Outcome) -> Void) {
        remember(["rev": .number(0), "hash": .string(""), "base": .null, "out": .array([])])
        round(gen, tries + 1, done)
    }

    /// The server holds a save this computer didn't start from.
    private func take(_ gen: Int, _ tries: Int, _ remote: JSON, _ done: @escaping (Outcome) -> Void) {
        switch absorb(remote, more: tries < Self.tries) {
        case .failed: done(.failed)
        case .newer: done(set(.newer))
        case .agreed: done(set(.ok))
        // What was done here goes up at once: the other computer has it the next time it looks.
        case .ahead where tries < Self.tries: round(gen, tries + 1, done)
        case .ahead: changed(); done(.later)
        }
    }

    /// How the two stand after the server's save was taken in: the same, or this computer has more to put up.
    private enum Stand { case agreed, ahead, newer, failed }

    private func absorb(_ remote: JSON, more: Bool) -> Stand {
        guard let code = link["code"].string, let rev = remote["rev"].int, let blob = remote["data"].string,
              let doc = SyncCode.open(code, blob), doc["v"].int == 1, let version = doc["layoutVersion"].int else { return .failed }
        let ours = store.settings["layoutVersion"].int ?? 0, at = link["at"].double ?? 0
        if version > ours { return .newer }         // made by a newer Deskmates: leave both alone
        guard Self.sound(doc) else { return .failed }
        if version < ours {
            // Made by an older Deskmates, which this one cannot bring up to date in place: this computer's
            // save goes up instead (the older one is then told to update), and theirs is kept in a file.
            guard more, keep("other-computer", doc) else { return .failed }
            remember(["rev": .number(Double(rev)), "hash": .string(""), "base": .null, "out": .array([])])
            return .ahead
        }
        beforeTake()
        let theirs = fit(doc), here = self.doc()
        var next = theirs, gave = SyncMerge.Gave()
        let joining = Self.digest(here) != link["hash"].string
        if joining {
            let base = self.base(for: theirs)
            (next, gave) = SyncMerge.merge(base: base, here: here, theirs: theirs, today: Progress.dayKey())
            // What has to give way goes into a file first; everything here, when what the two agreed on isn't known.
            if base == nil || !gave.here.isEmpty, !setAside() { return .failed }
            if !gave.theirs.isEmpty, !keep("other-computer", doc) { return .failed }
        }
        let level = { (s: JSON) in Progress.level(s["progress"]["xp"].double ?? 0) }
        applying = true
        store.adopt(next, keys: Self.travels)
        if joining { onJoined(max(level(here), level(theirs))) }
        applying = false
        agree(rev, theirs)
        onTook((gave.here + gave.theirs).contains("room"), Date().timeIntervalSince1970 - at / 1000 > Self.late)
        return Self.digest(self.doc()) == link["hash"].string ? .agreed : .ahead
    }

    /// A copy of something about to be replaced: deskmates.<name>-<time>.json next to the save. The last few are kept.
    private func keep(_ name: String, _ content: JSON) -> Bool {
        let dir = store.url.deletingLastPathComponent()
        let stem = "\(store.url.deletingPathExtension().lastPathComponent).\(name)-"
        guard let bytes = try? content.data(pretty: true) else { return false }
        let made = "\(stem)\(Int(Date().timeIntervalSince1970 * 1000))-\(String(format: "%06x", Int.random(in: 0..<0x1000000))).json"
        do {
            try bytes.write(to: dir.appendingPathComponent(made), options: .withoutOverwriting)
        } catch {
            NSLog("Deskmates sync: could not keep a copy (\(name)): \(error.localizedDescription)")
            return false
        }
        let others = ((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []).filter { $0.hasPrefix(stem) && $0.hasSuffix(".json") && $0 != made }.sorted()
        for f in others.dropLast(Self.kept - 1) { try? FileManager.default.removeItem(at: dir.appendingPathComponent(f)) }
        return true
    }

    private func setAside() -> Bool { keep("before-sync", store.data) }

    // MARK: - What the settings card asks for (the answer is an error to show, or nil)

    private static var unreachable: String { Words.t("連不上同步伺服器，等一下再試", "Couldn't reach the sync server. Try again later") }
    private static var wait: String { Words.t("等一下再試", "Try again in a moment") }
    private static var unreadable: String { Words.t("那份存檔讀不懂", "That save can't be read") }

    /// A new code for this computer's save.
    public func create(_ then: @escaping (String?) -> Void) {
        guard available else { then(Words.t("這個版本沒有同步", "This version has no sync")); return }
        guard !linking else { then(Self.wait); return }
        linking = true
        let then: (String?) -> Void = { [weak self] err in self?.linking = false; then(err) }
        let gen = self.gen
        settled { [weak self] in
            guard let self else { return }
            guard gen == self.gen else { then(Self.wait); return }      // stopped, or linked otherwise, while waiting
            self.relink(.object(["code": .string(SyncCode.create()), "rev": .number(0), "hash": .string(""), "at": Self.now]))
            self.run { [weak self] how in
                if how == .ok { then(nil); return }
                self?.relink(.null)
                self?.set(.idle)
                then(how == .full ? Words.t("存檔太大，同步不了", "The save is too big to sync") : Self.unreachable)
            }
        }
    }

    /// A code made on another computer: this computer's save is replaced by that one.
    public func join(_ text: String, _ then: @escaping (String?) -> Void) {
        guard available else { then(Words.t("這個版本沒有同步", "This version has no sync")); return }
        guard let code = SyncCode.normalize(text) else { then(Words.t("剪貼簿裡不是同步碼（20 個字）", "The clipboard doesn't hold a sync code (20 characters)")); return }
        guard !linking else { then(Self.wait); return }
        linking = true
        let then: (String?) -> Void = { [weak self] err in self?.linking = false; then(err) }
        let gen = self.gen
        settled { [weak self] in
            guard let self else { return }
            self.call("GET", code) { [weak self] r in
                guard let self else { return }
                guard gen == self.gen else { then(Self.wait); return }      // stopped, or linked otherwise, in the meantime
                guard let r else { then(Self.unreachable); return }
                if r.status == 404 || r.status == 403 { then(Words.t("找不到這個同步碼", "No save goes with this sync code")); return }
                guard r.status == 200, let rev = r.data?["rev"].int, let blob = r.data?["data"].string else { then(Words.t("同步伺服器現在怪怪的，等一下再試", "The sync server is acting up. Try again later")); return }
                guard let doc = SyncCode.open(code, blob) else { then(Words.t("這個同步碼打不開那份存檔", "This code doesn't open that save")); return }
                guard doc["v"].int == 1, let theirs = doc["layoutVersion"].int else { then(Self.unreadable); return }
                let here = self.store.settings["layoutVersion"].int ?? 0
                if theirs > here { then(Words.t("另一台電腦的 Deskmates 比較新，先更新這一台", "The other computer runs a newer Deskmates. Update this one first")); return }
                if theirs < here { then(Words.t("另一台電腦的 Deskmates 比較舊，先更新那一台", "The other computer runs an older Deskmates. Update that one first")); return }
                guard Self.sound(doc) else { then(Self.unreadable); return }
                self.beforeTake()
                guard self.setAside() else { then(Words.t("這台的存檔備份不了，先不換", "Couldn't back up this Mac's save, so nothing was changed")); return }
                self.relink(.object(["code": .string(code), "rev": .number(Double(rev)), "hash": .string(""), "at": Self.now]))
                self.applying = true
                self.store.adopt(doc, keys: Self.travels)
                self.applying = false
                self.agree(rev, self.doc())
                self.set(.ok)
                then(nil)
            }
        }
    }

    /// Stop: this computer keeps what it has, the save on the server stays for the others.
    public func leave() {
        relink(.null)
        set(.idle)
    }

    /// On the way out: one last upload if something changed, waiting a few seconds at most. The app
    /// is closing (this can be inside the handler of a signal), so nothing is left to the main thread:
    /// the answer is waited for right here. Anything it leaves open is sorted out next time it opens
    /// (what was sent is remembered until the server's save tells whether it arrived).
    public func stop() {
        lookTimer?.invalidate()
        pushWork?.cancel()
        guard available, let code = link["code"].string else { return }
        gen += 1        // whatever is still on its way is dropped: this is the last word
        name()
        let until = DispatchTime.now() + 3
        // Once; and once more, joined, when another computer got there first.
        for more in [true, false] {
            let rev = link["rev"].int ?? 0
            guard Self.digest(doc()) != link["hash"].string, let (doc, n, blob) = outgoing(code),
                  let r = request("PUT", code, "", .object(["base": .number(Double(rev)), "data": .string(blob)])) else { return }
            let wait = DispatchSemaphore(value: 0)
            var reply: Reply?
            URLSession.shared.dataTask(with: r) { data, response, _ in
                reply = (response as? HTTPURLResponse).map { Reply(status: $0.statusCode, data: data.flatMap { try? JSON.parse($0) }) }
                wait.signal()
            }.resume()
            guard wait.wait(timeout: until) == .success, let reply else { return }
            if reply.status == 200, let now = reply.data?["rev"].int { agree(now, doc); store.flush(); return }
            guard reply.status < 500 else { return }
            refused(n)
            guard more, reply.status == 409, let d = reply.data, absorb(d, more: true) == .ahead else { store.flush(); return }
        }
    }
}
