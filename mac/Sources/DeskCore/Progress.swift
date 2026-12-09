import Foundation
import DeskArt

// Coins, XP, stats, achievements, the daily check-in and the recruit (gacha) machine, ported from
// Deskmates' progress.js. Coins are only ever earned by working; there is no way to buy them.
public final class Progress {
    static let editTools: Set<String> = ["Edit", "Write", "MultiEdit", "NotebookEdit"]
    static let readTools: Set<String> = ["Read", "Grep", "Glob", "LS", "NotebookRead"]
    static let keepDays = 120
    static let flowMinutes = 25
    static let flowGap: TimeInterval = 4.5 * 60

    public let store: Store
    /// A line to show (level up, achievement, check-in…) and who it's about.
    public var onToast: (_ text: String, _ actorId: String?) -> Void = { _, _ in }
    public var onCoins: (_ actorId: String?, _ amount: Int) -> Void = { _, _ in }
    /// Randomness for pulls and chests (tests pass their own).
    public var random: () -> Double = { Double.random(in: 0..<1) }
    private var flow: (station: String?, minutes: Int, at: Date?) = (nil, 0, nil)

    public init(store: Store) {
        self.store = store
        // 玻璃屋方塊變成了玻璃牆（牆改成一面一面自己蓋）：抽到過的人留著玻璃牆。
        let owned = self.owned
        if owned.contains("block:glass") && !owned.contains("wall:glass") {
            store.editProgress { $0["owned"] = .array(($0["owned"].array ?? []) + [.string("wall:glass")]) }
        }
    }

    public static func level(_ xp: Double) -> Int { Int((xp / 50).squareRoot().rounded(.down)) + 1 }

    /// Day keys are always Gregorian in the local time zone (the system calendar may be Buddhist, Japanese…).
    public static var calendar: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = .current; return c }

    public static func dayKey(_ d: Date = Date()) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }

    var p: JSON { store.progress }
    func stat(_ k: String) -> Double { p["stats"][k].double ?? 0 }
    public var coins: Int { p["coins"].int ?? 0 }
    public var xp: Double { p["xp"].double ?? 0 }
    public var owned: [String] { p["owned"].array?.compactMap(\.string) ?? [] }

    public struct Snapshot {
        public let coins: Int, xp: Double, level: Int, levelFloor: Double, levelCeil: Double
        public let owned: [String], achievements: [String: JSON], stats: [String: JSON], days: [String: JSON]
    }
    public func snapshot() -> Snapshot {
        let level = Self.level(xp)
        return Snapshot(coins: coins, xp: xp, level: level, levelFloor: Double(50 * (level - 1) * (level - 1)), levelCeil: Double(50 * level * level),
                        owned: owned, achievements: p["achievements"].object ?? [:], stats: p["stats"].object ?? [:], days: p["days"].object ?? [:])
    }

    // ---- Bookkeeping --------------------------------------------------------------

    @discardableResult
    func today(_ now: Date = Date()) -> String {
        let key = Self.dayKey(now)
        if p["days"][key].isNull {
            store.editProgress { p in
                p["days"][key] = .object(["turns": .number(0), "tools": .number(0), "activeMinutes": .number(0), "focus": .number(0),
                                          "projects": .object([:]), "toolsBy": .object([:])])
                var days = p["days"].object ?? [:]
                let keys = days.keys.sorted()
                for k in keys.prefix(max(0, keys.count - Self.keepDays)) { days[k] = nil }
                p["days"] = .object(days)
            }
            updateStreak(now)
        }
        return key
    }

    func updateStreak(_ now: Date = Date()) {
        var streak = 0
        var d = now
        while !p["days"][Self.dayKey(d)].isNull {
            streak += 1
            d = Self.calendar.date(byAdding: .day, value: -1, to: d)!
        }
        store.editProgress { $0["stats"]["streak"] = .number(Double(streak)) }
    }

    func bump(_ path: [String], by v: Double = 1) {
        store.editProgress { p in
            switch path.count {
            case 1: p[path[0]] = .number((p[path[0]].double ?? 0) + v)
            case 2: p[path[0]][path[1]] = .number((p[path[0]][path[1]].double ?? 0) + v)
            case 3: p[path[0]][path[1]][path[2]] = .number((p[path[0]][path[1]][path[2]].double ?? 0) + v)
            case 4: p[path[0]][path[1]][path[2]][path[3]] = .number((p[path[0]][path[1]][path[2]][path[3]].double ?? 0) + v)
            default: break
            }
        }
    }

    func earn(_ coins: Int, _ xp: Double, _ actorId: String?) {
        let before = Self.level(self.xp)
        bump(["coins"], by: Double(coins))
        bump(["xp"], by: xp)
        if coins > 0 { onCoins(actorId, coins) }
        let after = Self.level(self.xp)
        if after > before { onToast(Words.t("🎉 團隊升到 Lv.\(after)！", "🎉 The team reached Lv.\(after)!"), actorId) }
    }

    /// Achievements reached pay out, then the save is written.
    func commit() {
        var s = p["stats"].object ?? [:]
        s["owned"] = .number(Double(owned.count))
        s["totalItems"] = .number(Double(Catalog.total(owned: owned)))
        for a in Catalog.achievements where p["achievements"][a.id].isNull {
            let have = s[a.count]?.double ?? 0
            let goal = a.goal.map(Double.init) ?? s[a.goalCount ?? ""]?.double ?? 0
            guard have >= goal else { continue }
            store.editProgress { p in
                p["achievements"][a.id] = .number((Date().timeIntervalSince1970 * 1000).rounded(.down))
                p["coins"] = .number((p["coins"].double ?? 0) + Double(a.reward))
            }
            onToast(Words.t("🏆 成就解鎖：\(a.name)（+\(a.reward) 🪙）", "🏆 Achievement: \(Words.name(a.name)) (+\(a.reward) 🪙)"), nil)
        }
        store.touchProgress()
    }

    // ---- Earning ------------------------------------------------------------------

    public func onTool(actorId: String, tool: String?, rawTool: String?) {
        let day = today()
        bump(["stats", "toolCalls"])
        bump(["days", day, "tools"])
        if let t = tool, !t.isEmpty, t != "__proto__" { bump(["days", day, "toolsBy", t]) }
        if let r = rawTool, Self.editTools.contains(r) { bump(["stats", "edits"]) }
        if let r = rawTool, Self.readTools.contains(r) { bump(["stats", "reads"]) }
        earn(Int(stat("toolCalls")) % 20 == 0 ? 1 : 0, 1, actorId)
        commit()
    }

    public func onTurn(actorId: String, actorName: String, now: Date = Date()) {
        let day = today(now)
        bump(["stats", "turns"])
        bump(["days", day, "turns"])
        if actorName != "__proto__" { bump(["days", day, "projects", actorName]) }
        let hour = Calendar.current.component(.hour, from: now)
        if hour < 5 { bump(["stats", "nightTurns"]) }
        if hour >= 5 && hour < 7 { bump(["stats", "earlyTurns"]) }
        earn(1, 5, actorId)
        commit()
    }

    public func onFailure() { bump(["stats", "failures"]); commit() }
    public func onPermission() { bump(["stats", "permissions"]); commit() }

    public func onHelpers(_ helpers: Int) {
        bump(["stats", "subagents"])
        store.editProgress { $0["stats"]["maxHelpers"] = .number(max($0["stats"]["maxHelpers"].double ?? 0, Double(helpers))) }
        commit()
    }

    /// A minute of the user at the computer; `station` is the kind of work in front (nil when unmapped).
    public func onActiveMinute(station: String?, focusing: Bool = false, now: Date = Date()) {
        bump(["stats", "activeMinutes"])
        bump(["days", today(now), "activeMinutes"])
        let fifth = Int(stat("activeMinutes")) % 5 == 0
        earn(fifth ? 1 : 0, fifth ? 1 : 0, "user")
        checkIn(now)
        onFlowMinute(station, focusing, now)
        commit()
    }

    /// 25 minutes on the same kind of work pay like a pomodoro; short pauses don't break the run.
    func onFlowMinute(_ station: String?, _ focusing: Bool, _ now: Date) {
        if focusing || (flow.at.map { now.timeIntervalSince($0) > Self.flowGap } ?? false) { flow = (nil, 0, nil) }
        guard !focusing, let st = station, st != "ignore" else { return }
        if st != flow.station { flow = (st, 0, flow.at) }
        flow.minutes += 1
        flow.at = now
        guard flow.minutes >= Self.flowMinutes else { return }
        flow.minutes = 0
        bump(["stats", "flowSessions"])
        earn(3, 20, "user")
        let name = Catalog.stations.first { $0.id == st }.map { Words.name($0.name) } ?? st
        onToast(Words.t("🔥 專注 \(Self.flowMinutes) 分鐘：\(name)（+3 🪙）", "🔥 \(Self.flowMinutes) minutes of focus: \(name) (+3 🪙)"), "user")
    }

    /// The first time each day: 3 coins, one more for every day in a row, up to 10.
    @discardableResult
    public func checkIn(_ now: Date = Date()) -> Bool {
        let todayKey = Self.dayKey(now)
        guard p["checkIn"]["last"].string != todayKey else { return false }
        let yesterday = Self.dayKey(Self.calendar.date(byAdding: .day, value: -1, to: now)!)
        let streak = p["checkIn"]["last"].string == yesterday ? (p["checkIn"]["streak"].int ?? 0) + 1 : 1
        store.editProgress { p in
            p["checkIn"]["streak"] = .number(Double(streak))
            p["checkIn"]["last"] = .string(todayKey)
            p["stats"]["checkInBest"] = .number(max(p["stats"]["checkInBest"].double ?? 0, Double(streak)))
        }
        let coins = min(10, 2 + streak)
        earn(coins, 5, "user")
        onToast(Words.t("📅 每日簽到：連續 \(streak) 天（+\(coins) 🪙）", "📅 Daily check-in: \(streak) days in a row (+\(coins) 🪙)"), "user")
        commit()
        return true
    }

    /// A pomodoro pays by its length: 3 coins and 20 XP for 25 minutes, in proportion otherwise.
    @discardableResult
    public func onFocusDone(minutes: Double = 25) -> Int {
        let share = max(0, minutes) / 25
        func add(_ v: Double) -> Double { jsRoundD((v + share) * 100) / 100 }
        let day = today()
        store.editProgress { p in
            p["stats"]["focus"] = .number(add(p["stats"]["focus"].double ?? 0))
            p["days"][day]["focus"] = .number(add(p["days"][day]["focus"].double ?? 0))
            // Pomodoros finished today, whatever their length: the island's "今天 N 輪".
            p["days"][day]["rounds"] = .number((p["days"][day]["rounds"].double ?? 0) + 1)
        }
        let coins = Int((3 * share).rounded(.down))
        earn(coins, (20 * share).rounded(.down), "user")
        commit()
        return coins
    }

    public func onBug(actorId: String?) { bump(["stats", "bugs"]); earn(1, 3, actorId); commit() }

    @discardableResult
    public func onChest(actorId: String?) -> Int {
        let coins = 3 + Int((random() * 6).rounded(.down))
        bump(["stats", "chests"])
        earn(coins, 5, actorId)
        commit()
        return coins
    }

    public func onUfo() { bump(["stats", "ufos"]); commit() }

    // ---- Building and recruiting ----------------------------------------------------

    /// Coins spent on building (positive) or given back for taking things away (negative).
    public func spend(_ amount: Double) -> (coins: Int?, error: String?) {
        let n = Int(jsRoundD(amount))
        if n > 0 && coins < n { return (nil, Words.t("金幣不足（需要 \(n) 🪙，現在有 \(coins) 🪙）", "Not enough coins (it costs \(n) 🪙, you have \(coins) 🪙)")) }
        bump(["coins"], by: Double(-n))
        commit()
        return (coins, nil)
    }

    public struct Pull { public let id: String; public let duplicate: Bool }

    public func pull(_ count: Int) -> (results: [Pull], error: String?) {
        let cost = Catalog.pullCost * count
        guard coins >= cost else { return ([], Words.t("金幣不足（需要 \(cost) 🪙）", "Not enough coins (it costs \(cost) 🪙)")) }
        bump(["coins"], by: Double(-cost))
        let weight = Dictionary(uniqueKeysWithValues: Catalog.rarities.map { ($0.id, $0.weight) })
        let fullPool = Catalog.items.filter { (weight[$0.rarity] ?? 0) > 0 }
        var results: [Pull] = []
        for n in 0..<count {
            // A 10-pull always has at least one rare-or-better.
            let pity = count >= 10 && n == count - 1 && results.allSatisfy { r in Catalog.items.first { $0.id == r.id }?.rarity == "common" }
            let pool = pity ? fullPool.filter { $0.rarity != "common" } : fullPool
            let total = pool.reduce(0) { $0 + Double(weight[$1.rarity] ?? 0) }
            var roll = random() * total
            var item = pool[pool.count - 1]
            for i in pool {
                roll -= Double(weight[i.rarity] ?? 0)
                if roll < 0 { item = i; break }
            }
            let duplicate = owned.contains(item.id)
            if duplicate { bump(["coins"], by: Double(Catalog.duplicateRefund)) } else {
                store.editProgress { $0["owned"] = .array(($0["owned"].array ?? []) + [.string(item.id)]) }
            }
            results.append(Pull(id: item.id, duplicate: duplicate))
            bump(["stats", "pulls"])
        }
        commit()
        return (results, nil)
    }
}

/// JS Math.round on a Double.
@inline(__always) func jsRoundD(_ v: Double) -> Double { (v + 0.5).rounded(.down) }

extension Catalog {
    /// What building costs: blocks by the piece, furniture and plants by rarity. Taking away gives half back.
    public static func priceOf(_ id: String) -> Int {
        if id == "land" { return 8 } // one more square of ground past the free ones
        if id == "wallpiece" { return 1 } // one tile's length of wall
        if id == "block:spiral" { return 8 }
        guard let item = items.first(where: { $0.id == id }) else { return id.hasPrefix("block:") ? 2 : 3 }
        if item.type == "block" { return ["starter": 2, "common": 3, "rare": 4][item.rarity] ?? 2 }
        return ["starter": 3, "common": 5, "rare": 8, "epic": 12, "legend": 20][item.rarity] ?? 3
    }
}
