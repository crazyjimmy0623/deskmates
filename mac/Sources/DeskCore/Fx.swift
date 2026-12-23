import DeskArt
import Foundation

/// Random events (src/main/fx.js): a bug when an AI's tool fails, a parcel after a long turn, a UFO over the room when an
/// AI compacts its context; and while you're at the computer, now and then a bug your mate fights by itself and a parcel
/// to open, so something happens while it's open, with or without AI. The island and the room show them (Deskmates
/// Critters; the UFO only the room); a bug pays when it's caught, a parcel when it's opened.
public final class Fx {
    public enum Event: Equatable {
        case bug(id: String, actor: String, until: Date)
        case chest(id: String, actor: String)
        case chestOpen(id: String, actor: String, coins: Int)
        case chestGone(id: String)
        case ufo(id: String, actor: String)
    }

    static let bugTime: TimeInterval = 3.5
    static let chestTTL: TimeInterval = 15 * 60
    static let longTurn: TimeInterval = 10 * 60
    /// Your own: active minutes between bugs and between parcels (a random number in the range each time)
    static let bugEvery = 15...30
    static let parcelEvery = 45...75
    /// A parcel of your own waits this long to be opened
    static let parcelTTL: TimeInterval = 2 * 60 * 60

    public var onEvent: (Event) -> Void = { _ in }
    /// The mates are out (the app's setting): none to fight a bug with otherwise
    public var on: () -> Bool = { true }
    private let store: Store
    private let actors: Actors
    private let progress: Progress
    public private(set) var chests: [String: String] = [:]    // parcel id -> whose it is
    private var seq = 0
    private var nextBug = Int.random(in: Fx.bugEvery)
    private var nextParcel = Int.random(in: Fx.parcelEvery)

    init(store: Store, actors: Actors, progress: Progress) {
        self.store = store
        self.actors = actors
        self.progress = progress
    }

    /// The room's events setting on, and the mates out
    var enabled: Bool { store.settings["ambient"].bool != false && on() }

    private func nextId(_ kind: String) -> String {
        seq += 1
        return "\(kind)-\(Int(Date().timeIntervalSince1970 * 1000))-\(seq)"
    }

    /// A minute of you at the computer: count down to your next bug and parcel
    func minute() {
        guard enabled, let me = actors.map["user"], me.state != "sleep" else { return }
        nextBug -= 1
        if nextBug <= 0 {
            nextBug = Int.random(in: Self.bugEvery)
            bug(me)
        }
        nextParcel -= 1
        if nextParcel <= 0 {
            nextParcel = Int.random(in: Self.parcelEvery)
            if !chests.values.contains(me.id) { chest(me, ttl: Self.parcelTTL) }
        }
    }

    /// A bug scurries in and they fight it; caught, the coin pops up over them (Progress.onBug)
    func bug(_ a: Actor) {
        guard enabled else { return }
        let id = nextId("bug"), who = a.id, demo = a.demo
        onEvent(.bug(id: id, actor: who, until: Date().addingTimeInterval(Self.bugTime)))
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.bugTime) { [weak self] in
            if !demo { self?.progress.onBug(actorId: who) }
        }
    }

    /// 開發者測試（設定 › 資料管理，defaults 的 devTools 打開才有）：現在就來一隻 bug 或一個包裹給你的小人。As test in fx.js
    public func test(_ kind: String) {
        guard let me = actors.map["user"] else { return }
        if kind == "bug" { bug(me) } else if kind == "chest", !chests.values.contains(me.id) { chest(me, ttl: Self.parcelTTL) }
    }

    /// A long turn done: a parcel for them
    func turn(_ a: Actor, _ duration: TimeInterval) {
        if duration >= Self.longTurn { chest(a, ttl: Self.chestTTL) }
    }

    func chest(_ a: Actor, ttl: TimeInterval) {
        guard enabled, !a.demo else { return }
        let id = nextId("chest")
        chests[id] = a.id
        onEvent(.chest(id: id, actor: a.id))
        actors.say(a, Words.t("📦 包裹送到！點我打開", "📦 A parcel! Click to open"), 4)
        DispatchQueue.main.asyncAfter(deadline: .now() + ttl) { [weak self] in
            guard let self, self.chests.removeValue(forKey: id) != nil else { return }
            self.onEvent(.chestGone(id: id))
        }
    }

    /// Opened: its coins (nil when it's gone or already opened)
    public func openChest(_ id: String) -> Int? {
        guard let who = chests.removeValue(forKey: id) else { return nil }
        let coins = progress.onChest(actorId: who)
        onEvent(.chestOpen(id: id, actor: who, coins: coins))
        return coins
    }

    /// A UFO crosses the sky over the room. It counts whether the room is open or not (a demo's doesn't), as in fx.js
    func ufo(_ a: Actor) {
        guard enabled else { return }
        onEvent(.ufo(id: nextId("ufo"), actor: a.id))
        if !a.demo { progress.onUfo() }
    }
}
