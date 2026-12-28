import DeskArt
import Foundation

// The whole cast running inside the notch app (what Deskmates' main process did): the save, coins,
// who is on screen, their looks, the front app and idle time, and the local endpoint for hooks.
public final class Desk {
    public let store: Store
    public let progress: Progress
    public let actors: Actors
    public let fx: Fx
    public let cast: Cast
    /// The room on the 房間 page (RoomEngine on its own queue).
    public let room: DeskRoom
    public let activity = Activity()
    public let server = EventServer()
    /// The same save on several computers.
    public let sync: Sync
    /// Anything the island shows changed (cast, coins, looks).
    public var onChange: () -> Void = {}
    /// How far the computer in use is to its next coin (0…1): the bar over your mate. nil while you're away (it stops),
    /// or once today's bonus is full (nothing more until tomorrow)
    public var earnFill: Double? {
        guard let me = actors.map["user"], me.state != "sleep" else { return nil }
        let points = progress.bonusPoints, every = Catalog.bonusCoinEvery
        guard points < Catalog.bonusPoints else { return nil }
        return Double((points % every) * 60 + actors.activeSeconds) / Double(every * 60)
    }
    public var onToast: (String) -> Void = { _ in }
    private var checkInTimer: Timer?

    public init(store: Store = Store()) {
        self.store = store
        progress = Progress(store: store)
        actors = Actors(store: store)
        fx = Fx(store: store, actors: actors, progress: progress)
        cast = Cast(store: store, progress: progress, actors: actors)
        room = DeskRoom(store: store, progress: progress)
        sync = Sync(store: store)
        // With both computers on, saves are joined every few minutes: that is not news. What is: the first of it
        // after a while apart, and a room changed on both, of which only one can stay.
        sync.onTook = { [weak self] room, late in
            guard room || late else { return }
            self?.onToast(room ? Words.t("🔄 兩台電腦都改了房間，留下最後改的那一間", "🔄 The room was changed on both computers: kept the latest")
                               : Words.t("🔄 已同步另一台電腦的進度", "🔄 Synced with your other computer"))
        }
        sync.onJoined = { [weak self] level in self?.progress.joined(from: level) }

        // Coins and stats for real work only; a demo session just plays it out.
        actors.onTool = { [weak self] a, ev in if !a.demo { self?.progress.onTool(actorId: a.id, tool: ev["tool"], rawTool: ev["rawTool"]) } }
        actors.onTurn = { [weak self] a, duration in
            if !a.demo { self?.progress.onTurn(actorId: a.id, actorName: a.name) }
            self?.fx.turn(a, duration)
        }
        actors.onFailure = { [weak self] a in
            if !a.demo { self?.progress.onFailure() }
            self?.fx.bug(a)
        }
        actors.onPermission = { [weak self] a in if !a.demo { self?.progress.onPermission() } }
        actors.onHelpers = { [weak self] a in if !a.demo { self?.progress.onHelpers(a.helpers) } }
        actors.onCompact = { [weak self] a in self?.fx.ufo(a) }
        actors.onActiveMinute = { [weak self] st in
            self?.progress.onActiveMinute(station: st, focusing: self?.actors.focusPhase != nil)
            self?.fx.minute()
        }
        actors.onChange = { [weak self] in self?.syncRoom(); self?.onChange() }
        actors.onTalk = { [weak self] from, to in self?.room.talk(from.id, to: to.id) }
        // Pastimes go to furniture the room has (Deskmates' island mode keeps the room too).
        actors.stationsHere = { [weak self] in self?.room.stations }
        progress.onToast = { [weak self] text, _ in self?.onToast(text) }
        store.onChange = { [weak self] what in
            guard let self else { return }
            if what != "room" { self.room.refresh() }
            if what == "settings" {
                if self.store.settings["sources"]["activity"].bool == false { self.activity.stop() } else { self.activity.start() }
                self.actors.updateUser()
                self.actors.syncResidents()
            }
            self.onChange()
        }
        store.onAdopt = { [weak self] in self?.room.reload() }
        sync.beforeTake = { [weak self] in self?.room.flush() }
        activity.onForeground = { [weak self] app, alias in self?.actors.setForeground(app, alias: alias) }
        activity.onIdle = { [weak self] s in self?.actors.setIdle(s) }

        server.routes = [
            "/event": { [weak self] body in
                guard let p = body as? [String: Any], let ev = Hooks.summarize(p) else { return }
                self?.actors.claude(ev)
            },
            "/api/event": { [weak self] body in if let p = body as? [String: Any] { self?.actors.api(p) } },
            "/codex": { [weak self] body in if let p = body as? [String: Any] { self?.actors.codex(p) } },
        ]
    }

    public func start() {
        store.hold()
        let was = server.onState
        // Sync only once the save is really ours (the port is).
        server.onState = { [weak self] up in if up { self?.store.release(); self?.sync.start() }; was(up) }
        server.start()
        actors.start()
        if store.settings["sources"]["activity"].bool != false { activity.start() }
        actors.updateUser()
        actors.syncResidents()
        settleRoomCast()
        syncRoom()
        // Opening counts as checking in for the day, and so does being back at the keyboard on a later day.
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in self?.progress.checkIn() }
        let t = Timer(timeInterval: 5 * 60, repeats: true) { [weak self] _ in if Activity.idleSeconds < 300 { self?.progress.checkIn() } }
        RunLoop.main.add(t, forMode: .common)
        checkInTimer = t
    }

    /// Hands the room the cast as it is now (also call now and then: a bubble running out doesn't count as a change).
    public func syncRoom() { room.sync(actors.list().filter { inRoom($0.id) }) }

    // ---- Who is where: the island or the room ---------------------------------------------------
    // Everyone stands on the island but the ones the player carried into the room (settings.roomCast),
    // and those only while the room window is open: closing it, they walk back to the island; opening it
    // again, they come back in. The one in the player's hand between the two is in neither.
    // Same rule as src/main/carry.js placeOf.

    /// The room window is open.
    public var roomOpen = false {
        didSet { if roomOpen != oldValue { syncRoom(); onChange() } }
    }
    /// In the air: in the player's hand, or flying between the island and the room (opening or closing it).
    public private(set) var carried: Set<String> = []
    /// The ones the player put in the room.
    public var roomCast: Set<String> { Set(store.settings["roomCast"].array?.compactMap(\.string) ?? []) }
    public func inRoom(_ id: String) -> Bool { roomOpen && !carried.contains(id) && roomCast.contains(id) }
    public func onIsland(_ id: String) -> Bool { !carried.contains(id) && !(roomOpen && roomCast.contains(id)) }

    /// Picked up, or taking off: in neither place till they land.
    public func lift(_ ids: [String]) {
        carried.formUnion(ids)
        syncRoom()
        onChange()
    }

    /// Landed where the rule puts them (the room list unchanged): a flight that opening or closing the room sent.
    public func land(_ id: String) {
        guard carried.remove(id) != nil else { return }
        syncRoom()
        onChange()
    }

    /// Let go: in the room, or back on the island. Ones no longer about are dropped from the list.
    public func place(_ id: String, inRoom: Bool) {
        carried.remove(id)
        let here = Set(actors.list().map(\.id))
        var set = roomCast.filter { here.contains($0) }
        if inRoom { set.insert(id) } else { set.remove(id) }
        if set != roomCast { store.updateSettings(["roomCast": .array(set.sorted().map { .string($0) })]) }
        syncRoom()
        onChange()
    }

    /// The first time: you and the residents live in the room (as everyone did before there was a choice);
    /// those who turn up later start on the island.
    private func settleRoomCast() {
        guard store.settings["roomCast"].array == nil else { return }
        let home = actors.list().filter { $0.kind == "user" || $0.kind == "resident" }.map(\.id)
        store.updateSettings(["roomCast": .array(home.sorted().map { .string($0) })])
    }

    public func stop() {
        room.flush()
        store.flush()
        sync.stop()      // one last upload of what changed, a few seconds at most
        server.stop()
        activity.stop()
        actors.stop()
        checkInTimer?.invalidate()
    }

    /// The old Deskmates got the port first: stop without writing the save again.
    public func abandon() {
        store.freeze()
        server.stop()
        activity.stop()
        actors.stop()
        checkInTimer?.invalidate()
    }

    /// Is something (Deskmates) already answering on the hooks port?
    public static func deskmatesRunning() -> Bool {
        guard let url = URL(string: "http://127.0.0.1:\(EventServer.port)/health") else { return false }
        var req = URLRequest(url: url, timeoutInterval: 0.6)
        req.cachePolicy = .reloadIgnoringLocalCacheData
        let sem = DispatchSemaphore(value: 0)
        var up = false
        URLSession.shared.dataTask(with: req) { _, r, _ in up = (r as? HTTPURLResponse)?.statusCode == 200; sem.signal() }.resume()
        _ = sem.wait(timeout: .now() + 1)
        return up
    }
}
