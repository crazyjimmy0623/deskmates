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
    /// A gain worth a pop over the mate (coins, or a job's XP once the AI's coins are spent for the day); `source` as today's tally keeps it
    public var onCoins: (_ actorId: String?, _ amount: Int, _ xp: Double, _ source: String?) -> Void = { _, _, _, _ in }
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
        catchUp()
    }

    /// The route got longer since this save last saw it: whoever is past the new stops already gets their free pulls
    /// too. `routeEnd` is the last stop it knew (0.1.14 kept none, its route ended at Lv10).
    private func catchUp() {
        let end = p["routeEnd"].int ?? 10, top = Catalog.stages.last?.level ?? 1, level = openLevel, had = gifts
        guard end < top else { return }
        let due = Catalog.stages.map(\.level).filter { $0 > end && $0 <= level && !had.contains($0) }
        store.editProgress {
            $0["gifts"] = .array((had + due).map { .number(Double($0)) })
            $0["routeEnd"] = .number(Double(top))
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
    public var activeMinutes: Int { Int(stat("activeMinutes")) }
    public var coins: Int { p["coins"].int ?? 0 }
    public var xp: Double { p["xp"].double ?? 0 }
    public var owned: [String] { p["owned"].array?.compactMap(\.string) ?? [] }

    /// The level the unlock route counts from (Deskmates' test mode opens everything; the Mac has no test mode).
    public var openLevel: Int { Self.level(xp) }
    /// Level-ups whose free pull hasn't been taken yet, oldest first.
    public var gifts: [Int] { p["gifts"].array?.compactMap(\.int) ?? [] }
    /// Duplicates pulled in a row (Catalog.dupePity of them: the next pull is something new).
    public var dupes: Int { p["dupes"].int ?? 0 }

    public struct Snapshot {
        public let coins: Int, xp: Double, level: Int, levelFloor: Double, levelCeil: Double
        /// How far the route has opened, how far across the ground may reach, and the free pulls waiting.
        public let open: Int, landMax: Int, gifts: [Int], dupes: Int
        public let owned: [String], achievements: [String: JSON], stats: [String: JSON], days: [String: JSON]
        /// Today's bonus so far (points of Catalog.bonusPoints): the ring round the coin
        public let bonus: Int
    }
    public func snapshot() -> Snapshot {
        let level = Self.level(xp), open = openLevel
        return Snapshot(coins: coins, xp: xp, level: level, levelFloor: Double(50 * (level - 1) * (level - 1)), levelCeil: Double(50 * level * level),
                        open: open, landMax: Catalog.landMaxFor(open), gifts: gifts, dupes: dupes,
                        owned: owned, achievements: p["achievements"].object ?? [:], stats: p["stats"].object ?? [:], days: p["days"].object ?? [:],
                        bonus: bonusPoints)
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

    /// `source` goes into today's tally of where coins and XP came from (Catalog.earn names them for the gains that pop up
    /// over the mates).
    func earn(_ coins: Int, _ xp: Double, _ actorId: String?, _ source: String? = nil) {
        let before = Self.level(self.xp)
        bump(["coins"], by: Double(coins))
        bump(["xp"], by: xp)
        tally(source, coins, xp)
        if coins > 0 || xp >= 5 { onCoins(actorId, coins, xp, source) }
        let after = Self.level(self.xp)
        if after > before { for level in (before + 1)...after { levelUp(level, actorId) } }
    }

    /// Today's bonus so far (今日獎勵: points of Catalog.bonusPoints, the ring round the coin).
    public var bonusPoints: Int { p["days"][Self.dayKey(Date())]["bonus"].int ?? 0 }

    /// Points toward today's bonus (`kind` is what earned them, Catalog.bonusPays). They pay a coin and XP as they pass every
    /// Catalog.bonusCoinEvery and bonusXPEvery; the day's Catalog.bonusPoints in, filling it pays Catalog.bonusDone and nothing
    /// more comes until tomorrow. The same for an AI's work and your own.
    func bonus(_ kind: String, _ actorId: String?, _ now: Date = Date()) {
        let day = today(now)
        let had = p["days"][day]["bonus"].int ?? 0
        guard had < Catalog.bonusPoints else { return }
        let got = min(Catalog.bonusPoints, had + (Catalog.bonusPays[kind] ?? 0))
        store.editProgress { $0["days"][day]["bonus"] = .number(Double(got)) }
        let step = { (every: Int) in got / every - had / every }
        earn(step(Catalog.bonusCoinEvery), Double(step(Catalog.bonusXPEvery)), actorId, kind)
        guard got >= Catalog.bonusPoints else { return }
        earn(Catalog.bonusDone, 0, "user", "bonus")
        onToast(Words.t("🎁 今日獎勵拿滿了（+\(Catalog.bonusDone) 金幣），明天再來", "🎁 Today's bonus is full (+\(Catalog.bonusDone) coins). More tomorrow"), "user")
    }

    func tally(_ source: String?, _ coins: Int, _ xp: Double) {
        guard let source, coins != 0 || xp != 0 else { return }
        let day = today()
        if coins != 0 { bump(["days", day, "coinsBy", source], by: Double(coins)) }
        if xp != 0 { bump(["days", day, "xpBy", source], by: xp) }
    }

    /// A new level. One that opens a stage of the route says what it opens and gives a free pull from it
    /// (claimed on the 招募 page whenever; nothing runs out).
    func levelUp(_ level: Int, _ actorId: String?) {
        guard let stage = Catalog.stageAt(level) else {
            onToast(Words.t("🎉 團隊升到 Lv.\(level)！", "🎉 The team reached Lv.\(level)!"), actorId)
            return
        }
        if !gifts.contains(level) { store.editProgress { $0["gifts"] = .array(($0["gifts"].array ?? []) + [.number(Double(level))]) } }
        // Two short lines: the island says one at a time, in a few words.
        onToast(Words.t("🎉 團隊升到 Lv.\(level)！解鎖「\(stage.name)」", "🎉 The team reached Lv.\(level)! Unlocked: \(Words.name(stage.name))"), actorId)
        onToast(stage.land.map { Words.t("🎁 招募送一抽，地也能擴到 \($0)×\($0)", "🎁 A free pull waits at Recruit, and the plot can grow to \($0)×\($0)") }
                ?? Words.t("🎁 招募送你一次免費抽", "🎁 A free pull waits at Recruit"), actorId)
    }

    /// This save was just joined with another computer's (Sync), which had come to level `from` at most: the
    /// levels and achievements only the two together reach.
    public func joined(from: Int) {
        let now = Self.level(xp)
        if now > from { for level in (from + 1)...now { levelUp(level, "user") } }
        catchUp()
        commit()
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
            tally("achievement", a.reward, 0)
            onToast(Words.t("🏆 成就解鎖：\(a.name)（+\(a.reward) 金幣）", "🏆 Achievement: \(Words.name(a.name)) (+\(a.reward) coins)"), nil)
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
        // A point of today's bonus every 20 calls (the job done pays on its own, in onTurn).
        if Int(stat("toolCalls")) % 20 == 0 { bonus("tool", actorId) }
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
        bonus("turn", actorId, now)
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
        bonus("active", "user", now)
        checkIn(now)
        festival(now)
        onFlowMinute(station, focusing, now)
        commit()
    }

    /// The first minute at the computer during a festival, once a festival each year: it's on, until when.
    func festival(_ now: Date) {
        for ev in Catalog.festivalsAt(now) where p["festivals"][ev.id].int != ev.year {
            store.editProgress { $0["festivals"][ev.id] = .number(Double(ev.year)) }
            let end = ev.to.split(separator: "-").compactMap { Int($0) }
            let to = end.count == 2 ? "\(end[0])/\(end[1])" : ev.to
            let name = Words.name(ev.name)
            onToast(Words.t("\(ev.mark) \(ev.name)到 \(to)：招募更容易抽到\(ev.name)的東西", "\(ev.mark) \(name) until \(to): pulls bring \(name) pieces more often"), "user")
        }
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
        earn(3, 20, "user", "flow")
        let name = Catalog.stations.first { $0.id == st }.map { Words.name($0.name) } ?? st
        onToast(Words.t("🔥 專注 \(Self.flowMinutes) 分鐘：\(name)（+3 金幣）", "🔥 \(Self.flowMinutes) minutes of focus: \(name) (+3 coins)"), "user")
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
        earn(coins, 5, "user", "checkin")
        onToast(Words.t("📅 每日簽到：連續 \(streak) 天（+\(coins) 金幣）", "📅 Daily check-in: \(streak) days in a row (+\(coins) coins)"), "user")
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
        earn(coins, (20 * share).rounded(.down), "user", "focus")
        commit()
        return coins
    }

    public func onBug(actorId: String?) { bump(["stats", "bugs"]); earn(1, 3, actorId, "bug"); commit() }

    @discardableResult
    public func onChest(actorId: String?) -> Int {
        let coins = 3 + Int((random() * 6).rounded(.down))
        bump(["stats", "chests"])
        earn(coins, 5, actorId, "chest")
        commit()
        return coins
    }

    public func onUfo() { bump(["stats", "ufos"]); commit() }

    // ---- Building and recruiting ----------------------------------------------------

    /// Coins spent on building (positive) or given back for taking things away (negative).
    public func spend(_ amount: Double) -> (coins: Int?, error: String?) {
        let n = Int(jsRoundD(amount))
        if n > 0 && coins < n { return (nil, Words.t("金幣不足（需要 \(n)，現在有 \(coins)）", "Not enough coins (it costs \(n), you have \(coins))")) }
        bump(["coins"], by: Double(-n))
        bump(["built"], by: Double(n))      // the running total: a room that gives way to another computer's is paid back (SyncMerge)
        commit()
        return (coins, nil)
    }

    public struct Pull { public let id: String; public let duplicate: Bool }

    public func pull(_ count: Int, now: Date = Date()) -> (results: [Pull], error: String?) {
        let cost = Catalog.pullCost * count
        guard coins >= cost else { return ([], Words.t("金幣不足（需要 \(cost)）", "Not enough coins (it costs \(cost))")) }
        bump(["coins"], by: Double(-cost))
        // Only what the route has opened so far.
        let fullPool = Catalog.poolFor(openLevel)
        let rares = fullPool.filter { $0.rarity != "common" }
        // During a festival some pulls come from what of its set isn't owned yet (Catalog.festivals). The other
        // festivals' things, out of their days, come up together only offSeasonShare of the time.
        let season = Set(Catalog.festivalsAt(now).flatMap(\.items))
        let away = { (list: [Item]) in list.filter { Catalog.festive.contains($0.id) && !season.contains($0.id) } }
        let home = { (list: [Item]) in list.filter { !Catalog.festive.contains($0.id) || season.contains($0.id) } }
        let festive = fullPool.filter { season.contains($0.id) }
        var results: [Pull] = []
        for n in 0..<count {
            // A 10-pull always has at least one rare-or-better.
            let pity = count >= 10 && n == count - 1 && !rares.isEmpty && results.allSatisfy { r in Catalog.items.first { $0.id == r.id }?.rarity == "common" }
            let have = Set(owned)
            let missing = pity ? [] : festive.filter { !have.contains($0.id) }
            let item: Item
            if !missing.isEmpty && random() < Catalog.festivalShare { item = roll(missing) } else {
                let list = pity ? rares : fullPool
                let out = away(list)
                let usual = home(list)
                item = roll(fresh(!out.isEmpty && (usual.isEmpty || random() < Catalog.offSeasonShare) ? out : usual, fullPool))
            }
            results.append(take(item))
        }
        commit()
        return (results, nil)
    }

    /// The oldest level-up's free pull, from the things that level opened.
    public func gift() -> (results: [Pull], level: Int?, error: String?) {
        guard let level = gifts.first else { return ([], nil, Words.t("沒有升級禮物可以領", "No level-up gift to open")) }
        store.editProgress { $0["gifts"] = .array(Array(($0["gifts"].array ?? []).dropFirst())) }
        let stage = Catalog.stageAt(level)
        let pool = Catalog.items.filter { stage?.items.contains($0.id) == true && (Catalog.weight[$0.rarity] ?? 0) > 0 }
        let results = pool.isEmpty ? [] : [take(roll(fresh(pool)))]
        commit()
        return (results, level, nil)
    }

    /// After Catalog.dupePity duplicates in a row, only what isn't owned yet: from `pool`, else from `wider`
    /// (a 10-pull's rare-or-better promise first), else the pool as it was (everything there is owned).
    func fresh(_ pool: [Item], _ wider: [Item]? = nil) -> [Item] {
        guard dupes >= Catalog.dupePity else { return pool }
        let have = Set(owned)
        for list in [pool, wider ?? pool] {
            let fresh = list.filter { !have.contains($0.id) }
            if !fresh.isEmpty { return fresh }
        }
        return pool
    }

    /// One item out of a pool, by rarity weight.
    func roll(_ pool: [Item]) -> Item {
        let total = pool.reduce(0) { $0 + Double(Catalog.weight[$1.rarity] ?? 0) }
        var roll = random() * total
        for i in pool {
            roll -= Double(Catalog.weight[i.rarity] ?? 0)
            if roll < 0 { return i }
        }
        return pool[pool.count - 1]
    }

    /// A pulled item into the collection; one already there gives coins back instead.
    func take(_ item: Item) -> Pull {
        let duplicate = owned.contains(item.id)
        if duplicate { bump(["coins"], by: Double(Catalog.duplicateRefund)) } else {
            store.editProgress { $0["owned"] = .array(($0["owned"].array ?? []) + [.string(item.id)]) }
        }
        // The duplicates-in-a-row bar: one more, or empty again with something new.
        let dupes = duplicate ? min(Catalog.dupePity, self.dupes + 1) : 0
        store.editProgress { $0["dupes"] = .number(Double(dupes)) }
        bump(["stats", "pulls"])
        return Pull(id: item.id, duplicate: duplicate)
    }
}

/// JS Math.round on a Double.
@inline(__always) func jsRoundD(_ v: Double) -> Double { (v + 0.5).rounded(.down) }

extension Catalog {
    /// How likely each rarity is to come out of the recruit machine.
    static let weight = Dictionary(uniqueKeysWithValues: rarities.map { ($0.id, $0.weight) })
    /// The level an item goes into the recruit machine at (anything not in a stage: Lv1).
    public static func unlockLevel(_ id: String) -> Int { stages.first { $0.items.contains(id) }?.level ?? 1 }
    /// The stage a level opens (nil for levels that open nothing).
    public static func stageAt(_ level: Int) -> Stage? { stages.first { $0.level == level } }
    /// How far across the ground may reach at a level.
    public static func landMaxFor(_ level: Int) -> Int { stages.reduce(stages.first?.land ?? 8) { n, s in s.level <= level ? (s.land ?? n) : n } }
    /// What the recruit machine can give at a level: weighted items unlocked by then.
    public static func poolFor(_ level: Int) -> [Item] { items.filter { (weight[$0.rarity] ?? 0) > 0 && unlockLevel($0.id) <= level } }
    /// Easter Sunday in year y, (month, day) (the Gregorian reckoning).
    static func easter(_ y: Int) -> (Int, Int) {
        let a = y % 19, b = y / 100, c = y % 100
        let h = (19 * a + b - b / 4 - (b - (b + 8) / 25 + 1) / 3 + 15) % 30
        let l = (32 + 2 * (b % 4) + 2 * (c / 4) - h - c % 4) % 7
        let m = (a + 11 * h + 22 * l) / 451
        let n = h + l - 7 * m + 114
        return (n / 31, n % 31 + 1)
    }
    /// The first and last day of a festival's run that begins in year y (local midnights), nil if unknown.
    static func festivalWindow(_ f: Festival, _ y: Int) -> (Date, Date)? {
        let cal = Progress.calendar
        func md(_ s: String) -> (Int, Int)? { let p = s.split(separator: "-").compactMap { Int($0) }; return p.count == 2 ? (p[0], p[1]) : nil }
        func day(_ y: Int, _ md: (Int, Int), _ shift: Int = 0) -> Date? {
            cal.date(from: DateComponents(year: y, month: md.0, day: md.1)).flatMap { cal.date(byAdding: .day, value: shift, to: $0) }
        }
        if !f.from.isEmpty {
            guard let a = md(f.from), let b = md(f.to), let start = day(y, a), let end = day(f.from <= f.to ? y : y + 1, b) else { return nil }
            return (start, end)
        }
        guard let mid = f.on == "easter" ? easter(y) : festivalDays[f.on]?[y].flatMap(md),
              let start = day(y, mid, -f.before), let end = day(y, mid, f.after) else { return nil }
        return (start, end)
    }
    /// The festivals on at a time (most often none, now and then two), in the local (Gregorian) calendar:
    /// each with this run's days as from and to (month-day) and the year it began.
    public static func festivalsAt(_ now: Date = Date()) -> [Festival] {
        let cal = Progress.calendar
        let today = cal.startOfDay(for: now)
        let year = cal.component(.year, from: today)
        let md = { (d: Date) in let c = cal.dateComponents([.month, .day], from: d); return String(format: "%02d-%02d", c.month!, c.day!) }
        var on: [Festival] = []
        for f in festivals {
            for y in [year - 1, year] {
                guard let (start, end) = festivalWindow(f, y), today >= start, today <= end else { continue }
                on.append(Festival(id: f.id, name: f.name, mark: f.mark, from: md(start), to: md(end), on: f.on, before: f.before, after: f.after, icon: f.icon, items: f.items, year: y))
            }
        }
        return on
    }
    /// The chance of each rarity from a machine's pool (leaving out the boost for missing festival pieces): the everyday
    /// things and what's in season, and the other festivals' things together at offSeasonShare, each by rarity weight.
    public static func rarityOdds(_ pool: [(id: String, rarity: String)], season: Set<String> = []) -> [String: Double] {
        let away = pool.filter { festive.contains($0.id) && !season.contains($0.id) }
        let home = pool.filter { !festive.contains($0.id) || season.contains($0.id) }
        let groups = !away.isEmpty && !home.isEmpty ? [(home, 1 - offSeasonShare), (away, offSeasonShare)] : [(away.isEmpty ? home : away, 1.0)]
        var odds: [String: Double] = [:]
        for (list, k) in groups {
            let total = Double(list.reduce(0) { $0 + (weight[$1.rarity] ?? 0) })
            guard total > 0 else { continue }
            for i in list { odds[i.rarity, default: 0] += k * Double(weight[i.rarity] ?? 0) / total }
        }
        return odds
    }

    /// What building costs: blocks by the piece, furniture and plants by rarity. Taking away gives half back.
    public static func priceOf(_ id: String) -> Int {
        if id == "land" { return 2 } // one more square of ground past the free ones: the same as the block laid on it
        if id == "wallpiece" { return 1 } // one tile's length of wall
        if id == "block:spiral" { return 8 }
        guard let item = items.first(where: { $0.id == id }) else { return id.hasPrefix("block:") ? 2 : 3 }
        if item.type == "block" { return ["starter": 2, "common": 3, "rare": 4][item.rarity] ?? 2 }
        return ["starter": 3, "common": 5, "rare": 8, "epic": 12, "legend": 20][item.rarity] ?? 3
    }
}
