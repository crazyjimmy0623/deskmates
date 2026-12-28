import Foundation

// Two computers changed the same save since they last agreed: one save with what both did. Exactly the
// same as the Windows app (src/main/sync-merge.js; tools/deskart/record-merge.js compares the two).
//
// `base` is the save they agreed on, `here` this computer's now, `theirs` the one on the server. What
// is counted (coins, XP, the stats, each day's work) is theirs plus what was added here since; what is
// collected (items, achievements, days) is everything either has; the check-ins are the days either
// checked in on. What pays once a day pays once, whichever computers it happened on. A setting is
// whichever side changed it, the server's when both did. The room is one piece: changed on both, the one
// changed last stays, and what the other one cost to build is given back.
public enum SyncMerge {
    /// What was changed on both computers and had to give way ("room", or the id of a drawing or character), by whose it was.
    public struct Gave: Equatable { public var here: [String] = [], theirs: [String] = [] }

    /// Where a day's coins and XP came from that pay once a day (Progress.tally).
    private static let once = ["checkin", "bonus"]
    /// Records, not counts.
    private static let best: Set<String> = ["maxHelpers", "checkInBest"]
    /// What has rules of its own in the progress.
    private static let own: Set<String> = ["coins", "xp", "owned", "achievements", "stats", "checkIn", "gifts", "days", "festivals", "routeEnd", "built", "roomAt", "seen"]
    private static let pulled = Set(Catalog.items.filter { (Catalog.weight[$0.rarity] ?? 0) > 0 }.map(\.id))

    private static func num(_ v: JSON?) -> Double { v?.double.flatMap { $0.isFinite ? $0 : nil } ?? 0 }
    private static func cents(_ v: Double) -> Double { jsRoundD(v * 100) / 100 }      // pomodoros count in hundredths
    private static func get(_ o: JSON?, _ k: String) -> JSON? { o?.object?[k] }
    private static func keys(_ a: JSON?, _ b: JSON?) -> Set<String> {
        Set((a?.object ?? [:]).keys).union((b?.object ?? [:]).keys).subtracting(["__proto__"])
    }

    private static func named(_ v: JSON?) -> Bool { v?.array.map { !$0.isEmpty && $0.allSatisfy { $0["id"].string != nil } } ?? false }
    private static func listed(_ v: JSON?) -> Bool { v == nil || v?.array?.isEmpty == true || named(v) }

    /// Whichever side changed it; both: object by object, list by list (things with an id), else the server's.
    /// `gave` hears of a thing with an id that was changed on both, where this computer's gives way.
    private static func three(_ b: JSON?, _ l: JSON?, _ r: JSON?, _ gave: (String) -> Void = { _ in }) -> JSON? {
        if l == b || l == r { return r }
        if r == b { return l }
        if l?.object != nil, r?.object != nil {
            var out: [String: JSON] = [:]
            for k in keys(r, l) { out[k] = three(get(b, k), get(l, k), get(r, k), gave) }
            return .object(out)
        }
        if named(l) || named(r), listed(l), listed(r) {
            var order: [String] = []
            func by(_ v: JSON?) -> [String: JSON] {
                var out: [String: JSON] = [:]
                for x in v?.array ?? [] { if let id = x["id"].string { out[id] = x } }
                return out
            }
            for v in [r, l] { for x in v?.array ?? [] { if let id = x["id"].string, !order.contains(id) { order.append(id) } } }
            let B = by(b), L = by(l), R = by(r)
            var out: [JSON] = []
            for id in order {
                let x = B[id], y = L[id], z = R[id]
                // One drawing or character is one piece: half of each would be neither.
                if y == x || y == z { if let z { out.append(z) } } else if z == x { if let y { out.append(y) } } else {
                    if y != nil, z != nil { gave(id) }
                    if let one = z ?? y { out.append(one) }     // changed on one side, gone on the other: it stays
                }
            }
            return .array(out)
        }
        return r ?? l
    }

    /// Counts, one inside another: theirs, and what was added here.
    private static func sum(_ b: JSON?, _ l: JSON?, _ r: JSON?) -> JSON? {
        guard let l, let r else { return l ?? r }
        if let x = l.double, let y = r.double { return .number(max(0, cents(y + x - num(b)))) }
        if l.object != nil, r.object != nil {
            var out: [String: JSON] = [:]
            for k in keys(r, l) { out[k] = sum(get(b, k), get(l, k), get(r, k)) }
            return .object(out)
        }
        return three(b, l, r)
    }

    // A day as a number, so that the next day is one more. nil = not a day.
    private static let utc: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }()
    private static func dayName(_ n: Int) -> String {
        let c = utc.dateComponents([.year, .month, .day], from: Date(timeIntervalSince1970: Double(n) * 86400))
        return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }
    private static func dayNo(_ key: String?) -> Int? {
        guard let key, key.utf8.count == 10 else { return nil }
        let p = key.split(separator: "-", omittingEmptySubsequences: false).compactMap { Int($0) }
        guard p.count == 3, let d = utc.date(from: DateComponents(year: p[0], month: p[1], day: p[2])) else { return nil }
        let n = Int((d.timeIntervalSince1970 / 86400).rounded(.down))
        return dayName(n) == key ? n : nil
    }

    /// Each side's check-ins are a run of days that ends on its last one. Two runs that touch are one run.
    /// A day still to come (a clock that was wrong) is no check-in; tomorrow may be today further east.
    private static func checkIns(_ l: JSON?, _ r: JSON?, _ today: Int) -> JSON? {
        func run(_ c: JSON?) -> (start: Int, end: Int)? {
            guard let end = dayNo(get(c, "last")?.string), end <= today + 1 else { return nil }
            return (end - Int(max(1, num(get(c, "streak")))) + 1, end)
        }
        guard let a = run(l) else { return r }
        guard let b = run(r) else { return l }
        let (late, early) = a.end >= b.end ? (a, b) : (b, a)
        let start = early.end >= late.start - 1 ? min(early.start, late.start) : late.start
        var out = r?.object ?? [:]
        out["last"] = .string(dayName(late.end))
        out["streak"] = .number(Double(late.end - start + 1))
        return .object(out)
    }

    /// The free pulls still waiting. One is waiting only if no side that has reached its level has taken it.
    private static func gifts(_ l: JSON, _ r: JSON) -> JSON {
        func list(_ p: JSON) -> [Double] { (p["gifts"].array ?? []).compactMap(\.double) }
        func taken(_ p: JSON, _ level: Double) -> Bool {
            let end = num(p["routeEnd"])
            return Double(Progress.level(num(p["xp"]))) >= level && (end == 0 ? 10 : end) >= level && !list(p).contains(level)
        }
        return .array(Set(list(l) + list(r)).filter { !taken(l, $0) && !taken(r, $0) }.sorted().map { .number($0) })
    }

    /// The day's work of both. `twice`: the coins and XP that were paid on both for what pays once a day.
    private static func daysOf(_ b: JSON?, _ l: JSON?, _ r: JSON?, _ twice: inout (coins: Double, xp: Double)) -> [String: JSON] {
        var out: [String: JSON] = [:]
        for k in keys(r, l) {
            let x = get(b, k), y = get(l, k), z = get(r, k)
            guard var day = sum(x, y, z) else { continue }
            if y?.object != nil, z?.object != nil {
                for by in ["coinsBy", "xpBy"] {
                    for source in once {
                        let both = min(num(get(get(y, by), source)), num(get(get(z, by), source))) - num(get(get(x, by), source))
                        guard both > 0 else { continue }
                        if by == "coinsBy" { twice.coins += both } else { twice.xp += both }
                        day[by][source] = .number(num(day[by][source]) - both)
                    }
                }
                // Full only where it was filled, and paid: short of that, the next point fills it.
                let full = Double(Catalog.bonusPoints)
                if num(day["bonus"]) >= full { day["bonus"] = .number(max(num(get(y, "bonus")), num(get(z, "bonus"))) >= full ? full : full - 1) }
            }
            out[k] = day
        }
        for k in out.keys.sorted().dropLast(Progress.keepDays) { out[k] = nil }
        return out
    }

    /// Days worked in a row up to the last one there is (Progress.updateStreak).
    private static func streakOf(_ days: [String: JSON], _ today: Int) -> Double {
        let all = Set(days.keys.compactMap { dayNo($0) }.filter { $0 <= today + 1 })
        var n = all.max() ?? 0, streak = 0
        while all.contains(n) { streak += 1; n -= 1 }
        return Double(streak)
    }

    private static func progressOf(_ b: JSON, _ l: JSON, _ r: JSON, _ today: Int, roomAt: Double, gaveHere: Bool?) -> JSON {
        var out: [String: JSON] = [:]
        for k in keys(r, l) { out[k] = own.contains(k) ? get(r, k) ?? get(l, k) : three(get(b, k), get(l, k), get(r, k)) }

        var twice = (coins: 0.0, xp: 0.0)
        let days = daysOf(get(b, "days"), l["days"], r["days"], &twice)
        out["days"] = .object(days)
        out["checkIn"] = checkIns(get(l, "checkIn"), get(r, "checkIn"), today)
        func owned(_ p: JSON) -> [String] { (p["owned"].array ?? []).compactMap(\.string) }
        let mine = owned(l), had = Set(owned(b)), has = Set(owned(r))
        var seen = Set<String>()
        out["owned"] = .array((owned(r) + mine).filter { seen.insert($0).inserted }.map { .string($0) })
        out["gifts"] = gifts(l, r)
        if out["festivals"]?.truthy == true {
            out["festivals"] = .object(Dictionary(uniqueKeysWithValues: keys(r["festivals"], l["festivals"]).map { ($0, .number(max(num(l["festivals"][$0]), num(r["festivals"][$0])))) }))
        }
        if out["routeEnd"]?.truthy == true { out["routeEnd"] = .number(max(num(l["routeEnd"]), num(r["routeEnd"]))) }
        if get(l, "dupes") != get(b, "dupes"), get(r, "dupes") != get(b, "dupes") { out["dupes"] = .number(max(num(l["dupes"]), num(r["dupes"]))) }

        var stats: [String: JSON] = [:]
        for k in keys(r["stats"], l["stats"]) {
            let y = get(l["stats"], k), z = get(r["stats"], k)
            stats[k] = best.contains(k) ? .number(max(num(y), num(z))) : sum(get(b["stats"], k), y, z)
        }
        stats["checkInBest"] = .number(max(num(stats["checkInBest"]), num(get(out["checkIn"], "streak"))))
        let streak = streakOf(days, today)
        stats["streak"] = .number(streak != 0 ? streak : max(num(l["stats"]["streak"]), num(r["stats"]["streak"])))
        out["stats"] = .object(stats)

        // An achievement both reached was paid on both; one thing both pulled is a duplicate for one of them.
        var coins = num(r["coins"]) + num(l["coins"]) - num(b["coins"]) - twice.coins
        var achievements: [String: JSON] = [:]
        for k in keys(r["achievements"], l["achievements"]) {
            guard let y = get(l["achievements"], k), let z = get(r["achievements"], k) else { achievements[k] = get(l["achievements"], k) ?? get(r["achievements"], k); continue }
            achievements[k] = .number(min(num(y), num(z)))
            if get(b["achievements"], k) == nil { coins -= Double(Catalog.achievements.first { $0.id == k }?.reward ?? 0) }
        }
        out["achievements"] = .object(achievements)
        for id in mine where pulled.contains(id) && has.contains(id) && !had.contains(id) { coins += Double(Catalog.duplicateRefund) }

        // `built`: what building has cost so far (Progress.spend). The room that gives way is paid back.
        let spentHere = num(l["built"]) - num(b["built"]), spentThere = num(r["built"]) - num(b["built"])
        let back = gaveHere.map { $0 ? spentHere : spentThere } ?? 0
        if out["built"] != nil { out["built"] = .number(num(b["built"]) + spentHere + spentThere - back) }
        out["coins"] = .number(max(0, coins + back))
        // XP only ever goes up, also when a day's check-in counts once.
        out["xp"] = .number(max(num(l["xp"]), num(r["xp"]), num(r["xp"]) + num(l["xp"]) - num(b["xp"]) - twice.xp))
        out["roomAt"] = roomAt != 0 ? .number(roomAt) : nil
        out["seen"] = get(r, "seen")        // Sync: whose uploads are in it
        return .object(out)
    }

    /// No save to count from (the first time after an update, say): what both have is what they agreed on.
    /// Counts come out as the higher of the two, collections as both together, coins and settings as theirs.
    private static func meet(_ l: JSON, _ r: JSON) -> JSON {
        if let x = l.double, let y = r.double { return .number(min(x, y)) }
        guard let a = l.object, let b = r.object else { return r }
        var out: [String: JSON] = [:]
        for (k, v) in a { if let w = b[k] { out[k] = meet(v, w) } }
        return .object(out)
    }
    private static func guess(_ l: JSON, _ r: JSON) -> JSON {
        let p = l["progress"], theirs = r["progress"]["owned"].array ?? []
        var both = meet(p, r["progress"])
        both["owned"] = .array((p["owned"].array ?? []).filter { theirs.contains($0) })
        both["coins"] = p["coins"]
        both["dupes"] = p["dupes"]
        both["built"] = .number(num(p["built"]))
        return .object(["progress": both, "room": .null, "settings": .object([:])])
    }

    /// All three as Store.fit gives them (Sync.doc's shape).
    public static func merge(base: JSON?, here: JSON, theirs: JSON, today: String) -> (doc: JSON, gave: Gave) {
        let b = base ?? guess(here, theirs)
        var gave = Gave()
        let at = { (s: JSON) in num(s["progress"]["roomAt"]) }

        // Whose room stays, and whether the other one was changed too.
        var mine = false, both = false
        if here["room"] != b["room"], here["room"] != theirs["room"] {
            both = theirs["room"] != b["room"]
            mine = !both || theirs["room"].isNull || (!here["room"].isNull && at(here) > at(theirs))
        }
        if both, !here["room"].isNull, !theirs["room"].isNull { if mine { gave.theirs.append("room") } else { gave.here.append("room") } }

        var settings: [String: JSON] = [:]
        for k in keys(theirs["settings"], here["settings"]).sorted() {
            settings[k] = three(get(b["settings"], k), get(here["settings"], k), get(theirs["settings"], k)) { gave.here.append($0) }
        }
        var doc = theirs
        doc["progress"] = progressOf(b["progress"], here["progress"], theirs["progress"], dayNo(today) ?? 0, roomAt: at(mine ? here : theirs), gaveHere: both ? !mine : nil)
        doc["room"] = (mine ? here : theirs)["room"]
        doc["settings"] = .object(settings)
        return (doc, gave)
    }
}
