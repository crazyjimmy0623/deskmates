import CoreGraphics
import DeskArt
import Foundation

// The cast's looks and the 夥伴 page's data, from Deskmates' index.js (equip, the studio, drawings,
// residents, collection) and room.js (__islandSprite, __islandIcon, __islandArt, __islandRecipe).
public final class Cast {
    public let store: Store
    public let progress: Progress
    public let actors: Actors

    public init(store: Store, progress: Progress, actors: Actors) {
        self.store = store; self.progress = progress; self.actors = actors
        syncLooks()
    }

    static let recipeColors = ["skin", "body", "leg", "boot", "hair", "cape"]

    /// Only known keys and #rrggbb colours survive (the recipe ends up in the save).
    public static func cleanRecipe(_ r: JSON) -> JSON {
        var out: [String: JSON] = [:]
        for k in ["head", "hat", "body", "extra"] { if let v = r[k].string { out[k] = .string(String(v.prefix(20))) } }
        var colors: [String: JSON] = [:]
        for k in recipeColors {
            if let v = r["colors"][k].string, v.range(of: "^#[0-9a-fA-F]{6}$", options: .regularExpression) != nil { colors[k] = .string(v) }
        }
        out["colors"] = .object(colors)
        return .object(out)
    }

    static func skin(of recipe: JSON) -> Skin {
        Sprites.skinFor(head: recipe["head"].string, hat: recipe["hat"].string, body: recipe["body"].string, extra: recipe["extra"].string,
                        colors: (recipe["colors"].object ?? [:]).compactMapValues(\.string))
    }

    static func pixels(_ art: JSON) -> [String?] { Sprites.decodeArt(pal: art["pal"].array?.compactMap(\.string) ?? [], px: art["px"].string ?? "", width: art["w"].double == 48 ? 48 : 32) }

    /// Home-made and drawn characters become skins the sprites know ('mix:<id>', 'draw:<id>').
    public func syncLooks() {
        Sprites.lock.lock(); defer { Sprites.lock.unlock() }
        let chars = store.settings["characters"]
        for k in Sprites.skins.keys where k.hasPrefix("mix:") || (k.hasPrefix("draw:") && !k.hasPrefix("draw:__")) { Sprites.skins[k] = nil }
        for k in Sprites.drawn.keys where k.hasPrefix("draw:") && !k.hasPrefix("draw:__") { Sprites.drawn[k] = nil }
        for m in chars["customs"].array ?? [] { if let id = m["id"].string { Sprites.skins["mix:\(id)"] = Self.skin(of: m["recipe"]) } }
        Sprites.fits = (chars["fits"].object ?? [:]).mapValues { look in
            (look.object ?? [:]).compactMapValues { v in
                let xy = v.array?.compactMap(\.int) ?? []
                return xy.count == 2 ? xy : nil
            }
        }
        Sprites.looksStamp &+= 1
        for m in chars["drawings"].array ?? [] {
            guard let id = m["id"].string else { continue }
            if let art = m["art"].object {
                var pics: [String: [String?]] = [:]
                for (k, a) in art where k != "motion" { pics[k] = Self.pixels(a) }
                let motion = (try? art["motion"]?.data(pretty: false)).flatMap(ImportedMotion.init)
                if let motion { pics["base"] = motion.front }
                let drawn = Sprites.makeDrawn(pics)
                drawn.motion = motion
                Sprites.drawn["draw:\(id)"] = drawn
            } else if !m["recipe"].isNull {
                Sprites.skins["draw:\(id)"] = Self.skin(of: m["recipe"])
            }
        }
    }

    // ---- Changing characters (each change is one save) ----------------------------------------

    @discardableResult
    func editCharacters(_ change: (inout JSON) -> Bool) -> Bool {
        var chars = store.settings["characters"]
        guard change(&chars) else { return false }
        store.editSettings { $0["characters"] = chars }
        syncLooks()
        actors.syncResidents()
        return true
    }

    /// accessory: .some(nil) takes it off.
    public func equip(target: String, skin: String? = nil, accessory: String?? = nil) {
        editCharacters { chars in
            func apply(_ slot: inout JSON) {
                if let skin { slot["skin"] = .string(skin) }
                if let accessory { slot["accessory"] = accessory.map { .string($0) } ?? .null }
            }
            if target == "user" || target == "ai" { apply(&chars[target]); return true }
            if target.hasPrefix("resident:") {
                let id = String(target.dropFirst(9))
                guard var list = chars["residents"].array, let i = list.firstIndex(where: { $0["id"].string == id }) else { return false }
                apply(&list[i]); chars["residents"] = .array(list); return true
            }
            if target.hasPrefix("project:") {
                let name = String(target.dropFirst(8))
                if name == "__proto__" { return false }
                if chars["projects"][name].isNull { chars["projects"][name] = chars["ai"] }
                apply(&chars["projects"][name]); return true
            }
            return false
        }
    }

    /// 調整位置：把一個外觀上某一格（頭頂、眼睛、口鼻、脖子、腰、背後）的配件挪 dx, dy 格，reset 放回原位。
    /// 記在外觀上，穿它的每個人都一樣。As fit in character-edits.js.
    public static let fitSlots = Sprites.SLOTS
    @discardableResult
    public func fit(skin: String, slot: String, dx: Int = 0, dy: Int = 0, reset: Bool = false) -> Bool {
        guard !skin.isEmpty, skin.count <= 80, skin != "__proto__", Self.fitSlots.contains(slot) else { return false }
        return editCharacters { chars in
            var all = chars["fits"].object ?? [:]
            var look = all[skin]?.object ?? [:]
            let had = look[slot]?.array?.compactMap(\.int) ?? []
            let was = had.count == 2 ? had : [0, 0]
            let c = { (n: Int) in max(-Sprites.FIT_MAX, min(Sprites.FIT_MAX, n)) }
            let next = reset ? [0, 0] : [c(was[0] + dx), c(was[1] + dy)]
            if next == was { return false }
            if next != [0, 0] { look[slot] = .array(next.map { .number(Double($0)) }) } else { look[slot] = nil }
            if look.isEmpty { all[skin] = nil } else { all[skin] = .object(look) }
            chars["fits"] = .object(all)
            return true
        }
    }

    /// 這個專案的 AI 夥伴不再自己一套，改回穿「AI 夥伴」那套
    public func forgetProject(_ name: String) {
        editCharacters { chars in
            guard var projects = chars["projects"].object, projects[name] != nil else { return false }
            projects[name] = nil
            chars["projects"] = .object(projects)
            return true
        }
    }

    public func saveCustom(id: String?, name: String, recipe: JSON) -> (id: String?, error: String?) {
        var out: (String?, String?) = (nil, nil)
        editCharacters { chars in
            var list = chars["customs"].array ?? []
            let n = String(name.trimmingCharacters(in: .whitespaces).prefix(12))
            let clean = Self.cleanRecipe(recipe)
            if let id, let i = list.firstIndex(where: { $0["id"].string == id }) {
                list[i]["name"] = .string(n.isEmpty ? Words.name("我的角色") : n); list[i]["recipe"] = clean; out = (id, nil)
            } else {
                if list.count >= 12 { out = (nil, Words.t("最多做 12 個角色，先刪掉一個吧", "You can make up to 12 characters. Delete one first")); return false }
                let nid = Self.newId()
                list.append(.object(["id": .string(nid), "name": .string(n.isEmpty ? Words.name("我的角色") : n), "recipe": clean])); out = (nid, nil)
            }
            chars["customs"] = .array(list)
            return true
        }
        return out
    }

    /// Deletes a character you made ('mix:<id>') or drew ('draw:<id>'). Whoever wore it goes back to the office worker.
    public func removeHomemade(_ skin: String) {
        let parts = skin.split(separator: ":", maxSplits: 1).map(String.init)
        guard parts.count == 2, parts[0] == "mix" || parts[0] == "draw" else { return }
        let list = parts[0] == "mix" ? "customs" : "drawings"
        editCharacters { chars in
            guard let all = chars[list].array, all.contains(where: { $0["id"].string == parts[1] }) else { return false }
            chars[list] = .array(all.filter { $0["id"].string != parts[1] })
            func back(_ slot: JSON) -> JSON {
                guard slot["skin"].string == skin else { return slot }
                var s = slot
                s["skin"] = .string("office")
                return s
            }
            for key in ["user", "ai"] where !chars[key].isNull { chars[key] = back(chars[key]) }
            if let residents = chars["residents"].array { chars["residents"] = .array(residents.map(back)) }
            if let projects = chars["projects"].object { chars["projects"] = .object(projects.mapValues(back)) }
            return true
        }
    }

    /// Saves the front of a drawing (other poses drawn before stay), new or over `id`.
    public func saveDrawing(id: String?, px: [String?], name: String = "", motion: JSON? = nil) -> (id: String?, error: String?) {
        let typed = String(name.trimmingCharacters(in: .whitespaces).prefix(12))
        let clean = px.map { c in c.flatMap { $0.range(of: "^#[0-9a-fA-F]{6}$", options: .regularExpression) != nil ? $0.lowercased() : nil } }
        guard clean.count == Sprites.ART.W * Sprites.ART.H else { return (nil, Words.t("圖的大小不對", "The picture is the wrong size")) }
        guard clean.contains(where: { $0 != nil }) else { return (nil, Words.t("先畫點東西吧", "Draw something first")) }
        let enc = Self.encodeArt(clean)
        var newArt = ["base": enc]
        if let motion {
            guard let data = try? motion.data(pretty: false), ImportedMotion(data) != nil else { return (nil, "Invalid animation") }
            newArt["motion"] = motion
        }
        var out: (String?, String?) = (nil, nil)
        editCharacters { chars in
            var list = chars["drawings"].array ?? []
            let mine = list.filter { !$0["friend"].truthy }
            if motion == nil, let id, let i = list.firstIndex(where: { $0["id"].string == id && !$0["friend"].truthy && $0["art"]["motion"].isNull }) {
                var art = list[i]["art"].object ?? [:]
                art["base"] = enc
                list[i]["art"] = .object(art)
                list[i].remove("recipe")
                if !typed.isEmpty { list[i]["name"] = .string(typed) }
                out = (id, nil)
            } else {
                if mine.count >= 12 { out = (nil, Words.t("最多畫 12 個角色，先刪掉一個吧", "You can draw up to 12 characters. Delete one first")); return false }
                let nid = Self.newId()
                list.append(.object(["id": .string(nid), "name": .string(typed.isEmpty ? Words.t("我畫的角色 \(mine.count + 1)", "My drawing \(mine.count + 1)") : typed), "art": .object(newArt)]))
                out = (nid, nil)
            }
            chars["drawings"] = .array(list)
            return true
        }
        return out
    }

    /// A secret character joins the collection (once) and says so.
    func unlockSecret(_ skin: String) {
        let id = "skin:\(skin)"
        guard !progress.owned.contains(id), let item = Catalog.items.first(where: { $0.id == id }) else { return }
        store.editProgress { $0["owned"] = .array(($0["owned"].array ?? []) + [.string(id)]) }
        progress.commit()
        progress.onToast(Words.t("✨ \(item.name)來了！", "✨ \(Words.name(item.name)) is here!"), "user")
    }

    /// The studio's name box: a secret name brings its character (into the collection, once) and puts it
    /// on `target` instead of making one. nil for any other name.
    public func trySecret(name: String, target: String) -> (skin: String, name: String)? {
        guard let skin = Catalog.secretSkin(for: name) else { return nil }
        unlockSecret(skin)
        equip(target: target, skin: skin)
        return (skin, Catalog.items.first { $0.id == "skin:\(skin)" }?.name ?? skin)
    }

    /// Your own name, the tag over your character. A secret name brings its character along and puts it on you.
    public func setUserName(_ name: String) {
        let n = String(name.trimmingCharacters(in: .whitespaces).prefix(12))
        guard !n.isEmpty else { return }
        if store.settings["userName"].string != n { store.editSettings { $0["userName"] = .string(n) } }
        // The whole name (before it was cut to 12), and only the first time: afterwards you wear what you like.
        if let skin = Catalog.secretSkin(for: name), !progress.owned.contains("skin:\(skin)") { unlockSecret(skin); equip(target: "user", skin: skin) }
    }

    public func addResident(name: String, skin: String = "office") -> (id: String?, error: String?) {
        var out: (String?, String?) = (nil, nil)
        // A resident with a secret name arrives as that character.
        let secret = Catalog.secretSkin(for: name)
        let skin = secret ?? skin
        defer { if out.0 != nil, let secret { unlockSecret(secret) } }      // only once the resident is really in
        editCharacters { chars in
            var list = chars["residents"].array ?? []
            if list.count >= Actors.maxResidents { out = (nil, Words.t("房間最多住 \(Actors.maxResidents) 位居民", "The room holds up to \(Actors.maxResidents) residents")); return false }
            let id = Self.newId()
            let n = String(name.trimmingCharacters(in: .whitespaces).prefix(12))
            list.append(.object(["id": .string(id), "name": .string(n.isEmpty ? Words.t("居民 \(list.count + 1)", "Resident \(list.count + 1)") : n), "skin": .string(String(skin.prefix(40))), "accessory": .null]))
            chars["residents"] = .array(list)
            out = (id, nil)
            return true
        }
        return out
    }

    public func removeResident(_ id: String) {
        editCharacters { chars in chars["residents"] = .array((chars["residents"].array ?? []).filter { $0["id"].string != id }); return true }
    }

    /// Deskmates' ids: the time in base 36.
    static func newId() -> String { String(Int(Date().timeIntervalSince1970 * 1000), radix: 36) }

    static func encodeArt(_ canvas: [String?]) -> JSON {
        let width = Sprites.ART.W
        let inset = (width - Sprites.legacyWidth) / 2
        let center = inset..<(width - inset)
        let wide = canvas.enumerated().contains { $0.element != nil && !center.contains($0.offset % width) }
        let px = wide ? canvas : canvas.enumerated().filter { center.contains($0.offset % width) }.map(\.element)
        let keys = Array("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ")
        var pal: [String] = []
        func key(_ c: String?) -> Character {
            guard let c else { return "." }
            if let i = pal.firstIndex(of: c) { return keys[i] }
            if pal.count >= keys.count { return keys[0] }
            pal.append(c)
            return keys[pal.count - 1]
        }
        var out = ""
        var i = 0
        while i < px.count {
            let k = key(px[i])
            var n = 1
            while i + n < px.count && key(px[i + n]) == k { n += 1 }
            out += (n > 1 ? String(n) : "") + String(k)
            i += n
        }
        var art: [String: JSON] = ["pal": .array(pal.map { .string($0) }), "px": .string(out)]
        if wide { art["w"] = .number(Double(width)) }
        return .object(art)
    }

    // ---- Pictures ----------------------------------------------------------------------------------

    /// One fine pixel = one image pixel (the island draws 1 px = 1 point).
    static func image(_ w: Int, _ h: Int, _ fills: [Fill]) -> CGImage? {
        guard let ctx = Painter.context(w, h) else { return nil }
        Painter.draw(fills, in: ctx, height: h)
        return ctx.makeImage()
    }

    public static func characterImage(_ skin: String, accessory: String? = nil, prop: Bool = true, pose: String = "rest", frame: Int = 0, col: ActorColors = .hue(210)) -> CGImage? {
        let g = Sprites.buildCharacter(skin, pose, frame, col, accessory: accessory, prop: prop)
        return image(Sprites.W * 2, Sprites.H * 2, Painter.fills(g, unit: 2, facing: 1, width: Sprites.W))
    }

    /// Characters and accessories as pictures (the room's furniture comes from the room engine).
    public func icon(_ id: String) -> CGImage? {
        let parts = id.split(separator: ":", maxSplits: 1).map(String.init)
        guard parts.count == 2 else { return nil }
        switch parts[0] {
        case "skin": return Self.characterImage(parts[1])
        case "acc", "accessory": return Painter.accessoryIcon(parts[1])
        case "mix", "draw", "custom": return Self.characterImage(id, prop: false)
        default: return nil
        }
    }

    public func preview(recipe: JSON) -> CGImage? {
        Sprites.lock.lock(); defer { Sprites.lock.unlock() }
        Sprites.skins["mix:__island"] = Self.skin(of: Self.cleanRecipe(recipe))
        return Self.characterImage("mix:__island", prop: false)
    }

    /// A character as a 48x44 drawing to start from (a drawn one comes back as it was, with its id).
    public func art(skin: String) -> (px: [String?], id: String?) {
        if skin.hasPrefix("draw:"), let d = (store.settings["characters"]["drawings"].array ?? []).first(where: { "draw:\($0["id"].string ?? "")" == skin }),
           !d["art"]["base"].isNull {
            return (Self.pixels(d["art"]["base"]), d["art"]["motion"].isNull ? d["id"].string : nil)
        }
        // Drawn standing still, then the drawing box is cut out over the body (5, 10), like the guild book.
        let W = Sprites.W * Sprites.RES, H = Sprites.H * Sprites.RES
        guard let ctx = Painter.context(W, H) else { return ([String?](repeating: nil, count: Sprites.ART.W * Sprites.ART.H), nil) }
        let g = Sprites.buildCharacter(skin, "rest", 0, .hue(210), prop: false)
        Painter.draw(Painter.fills(g, unit: Sprites.RES, facing: 1, width: Sprites.W), in: ctx, height: H)
        var px = [String?](repeating: nil, count: Sprites.ART.W * Sprites.ART.H)
        if let data = ctx.data {
            let row = ctx.bytesPerRow
            let b = data.bindMemory(to: UInt8.self, capacity: row * H)
            for y in 0..<Sprites.ART.H { for x in 0..<Sprites.ART.W {
                let o = (y + 10) * row + (x + 5) * 4
                let a = Int(b[o + 3])
                guard a > 128 else { continue }
                // Premultiplied: back to straight colour.
                func ch(_ v: UInt8) -> Int { min(255, Int((Double(v) * 255 / Double(a)).rounded())) }
                px[y * Sprites.ART.W + x] = String(format: "#%02x%02x%02x", ch(b[o]), ch(b[o + 1]), ch(b[o + 2]))
            } }
        }
        return (px, nil)
    }

    // ---- The island's view of the cast --------------------------------------------------------

    /// You and the residents, then the AI partners, at most 8 of those.
    public func islandMates() -> [ActorView] {
        let all = actors.list()
        return all.filter { $0.kind == "user" || $0.kind == "resident" } + Array(all.filter { $0.kind == "ai" }.prefix(8))
    }

    public static let islandPoses: [(pose: String, frames: Int, ms: Double)] = [("rest", 8, 160), ("walk", 4, 110), ("sleep", 2, 1400), ("done", 2, 200), ("wait", 2, 250), ("dangle", 2, 700), ("keys", 4, 180)]

    /// What a look depends on: when this changes the sheet is drawn again.
    public func lookKey(_ a: ActorView) -> String {
        let chars = store.settings["characters"]
        let own = ((chars["customs"].array ?? []) + (chars["drawings"].array ?? [])).first { "mix:\($0["id"].string ?? "")" == a.skin || "draw:\($0["id"].string ?? "")" == a.skin }
        let ownData = own.flatMap { try? $0.data(pretty: false) }.map { String(decoding: $0, as: UTF8.self) } ?? ""
        // Where the player moved the extras on this look (調整位置) changes the picture too.
        let fit = a.accessory == nil ? "" : (Sprites.fits[a.skin].map { look in look.keys.sorted().map { k in "\(k)\(look[k] ?? [])" }.joined() } ?? "")
        return "\(a.skin)|\(a.accessory ?? "")|\(a.hue)|\(ownData.hashValue)|\(fit)"
    }

    /// One actor as a sprite sheet: a row per pose, frames left to right, facing right, 1 fine pixel = 1 px.
    public func sheet(_ a: ActorView) -> CGImage? {
        let w = Sprites.W * 2, h = Sprites.H * 2
        let cols = Self.islandPoses.map(\.frames).max() ?? 1
        guard let ctx = Painter.context(w * cols, h * Self.islandPoses.count) else { return nil }
        let H = h * Self.islandPoses.count
        for (row, p) in Self.islandPoses.enumerated() {
            for f in 0..<p.frames {
                let g = Sprites.buildCharacter(a.skin, p.pose, f, .hue(a.hue), accessory: a.accessory, prop: false)
                Painter.draw(Painter.fills(g, unit: 2, facing: 1, width: Sprites.W, at: Place(e: Double(f * w), f: Double(row * h))), in: ctx, height: H)
            }
        }
        return ctx.makeImage()
    }

    // ---- The 夥伴 page ------------------------------------------------------------------------------

    /// AI partners that can wear their own look: projects given one, and those on screen now.
    public func projectNames() -> [String] {
        var names = Set(store.settings["characters"]["projects"].object?.keys.map { $0 } ?? [])
        for a in actors.list() where a.kind == "ai" && !a.name.isEmpty { names.insert(a.name) }
        return names.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    public func collection() -> JSON {
        let snap = progress.snapshot()
        let owned = Set(snap.owned)
        var stats = snap.stats
        stats["owned"] = .number(Double(snap.owned.count))
        stats["totalItems"] = .number(Double(Catalog.total(owned: snap.owned)))
        let chars = store.settings["characters"]
        func slot(_ target: String, _ name: String, _ s: JSON) -> JSON {
            .object(["target": .string(target), "name": .string(name), "skin": .string(s["skin"].string ?? ""), "accessory": s["accessory"].string.map { .string($0) } ?? .null])
        }
        var people: [JSON] = [slot("user", Words.userName(store.settings["userName"].string), chars["user"]), slot("ai", Words.name("AI 夥伴"), chars["ai"])]
        // 每個專案資料夾的 AI 夥伴可以各穿一套：換過的、和現在在場的；沒換過的穿「AI 夥伴」那套
        for name in projectNames() where name != "__proto__" {
            let own = chars["projects"][name]
            var p = slot("project:\(name)", name, own.isNull ? chars["ai"] : own)
            if !own.isNull, case .object(var o) = p { o["own"] = .bool(true); p = .object(o) }
            people.append(p)
        }
        for r in chars["residents"].array ?? [] { people.append(slot("resident:\(r["id"].string ?? "")", r["name"].string ?? "", r)) }
        let homemade = (chars["customs"].array ?? []).map { JSON.object(["id": .string("mix:\($0["id"].string ?? "")"), "name": $0["name"]]) }
            + (chars["drawings"].array ?? []).filter { !$0["friend"].truthy }.map { JSON.object(["id": .string("draw:\($0["id"].string ?? "")"), "name": $0["name"]]) }
        let partFrom = ["head:ninja": "ninja", "body:gi": "ninja", "hat:chef": "chef", "body:apron": "chef", "head:astronaut": "astronaut",
                        "head:cat": "cat", "head:bunny": "bunny", "head:robot": "robot", "head:droid": "droid",
                        "body:suit": "astronaut", "extra:backpack": "astronaut", "head:helmet": "commander", "body:plain": "commander", "extra:cape": "commander",
                        "hat:spiky": "rockstar", "body:jacket": "rockstar", "hat:crown": "king", "body:robe": "king",
                        "hat:dragonhelm": "dragonknight", "body:armor": "dragonknight", "hat:starhat": "astronomer", "body:starrobe": "astronomer"]
        var parts: [String: JSON] = [:]
        for (kind, list) in Sprites.PARTS {
            parts[kind] = .array(list.map { key, name in
                let from = partFrom["\(kind):\(key)"]
                return .object(["key": .string(key), "name": .string(Words.name(name)), "open": .bool(from == nil || owned.contains("skin:\(from!)"))])
            })
        }
        let swatches: [String: [String]] = [
            "skin": ["#f6cfa6", "#e8b48a", "#c98e64", "#8d5a3c", "#f6f4f0", "#f0a35e", "#9a9aa6", "#b8c0cc"],
            "body": ["#f4f4f6", "#e2564a", "#f0b54d", "#7cc47f", "#5aa7ff", "#8a6ad8", "#ff8fb1", "#34373f"],
            "leg": ["#3b4256", "#6b4a32", "#5a7a4a", "#2c3a5a", "#7a2a3a", "#d8d4cc", "#34373f", "#4a5a8a"],
            "boot": ["#262a38", "#5a3a24", "#c9473d", "#f4f4f6", "#3a5a8a", "#e8b13a"],
            "hair": ["#3a2a20", "#6b4423", "#d9a24a", "#e8e0d0", "#c9473d", "#5aa7ff", "#ff8fb1", "#2b2233"],
        ]
        return .object([
            "coins": .number(Double(snap.coins)), "level": .number(Double(snap.level)), "xp": .number(snap.xp),
            "levelFloor": .number(snap.levelFloor), "levelCeil": .number(snap.levelCeil),
            "open": .number(Double(snap.open)), "gifts": .array(snap.gifts.map { .number(Double($0)) }),
            "dupes": .number(Double(snap.dupes)), "dupePity": .number(Double(Catalog.dupePity)),
            // 今天的金幣和經驗，照從哪裡來（路線頁的「怎麼賺」）
            "todayCoins": .object(snap.days[Progress.dayKey()]?["coinsBy"].object ?? [:]),
            "todayXP": .object(snap.days[Progress.dayKey()]?["xpBy"].object ?? [:]),
            // The unlock route: Lv1's stop holds what the machine has from the start, each other stop what its level puts in.
            "stages": .array(Catalog.stages.map { st in
                let items = st.level == 1 ? Catalog.poolFor(1).map(\.id) : st.items
                return .object(["level": .number(Double(st.level)), "name": .string(Words.name(st.name)), "icon": .string(st.icon),
                                "land": .number(Double(st.land ?? 0)), "items": .array(items.map { .string($0) })])
            }),
            // The festivals on now (Catalog.festivals) and their sets: during one some pulls bring what of its set isn't owned yet.
            "events": .array(Catalog.festivalsAt().map { f in .object(["id": .string(f.id), "name": .string(Words.name(f.name)), "to": .string(f.to),
                                                                      "share": .number(Catalog.festivalShare), "items": .array(f.items.map { .string($0) })]) }),
            "pullCost": .number(Double(Catalog.pullCost)), "refund": .number(Double(Catalog.duplicateRefund)),
            "rarity": .object(Dictionary(uniqueKeysWithValues: Catalog.rarities.map { ($0.id, JSON.object(["name": .string(Words.name($0.name)), "color": .string($0.color)])) })),
            "items": .array(Catalog.items.filter { $0.rarity != "secret" || owned.contains($0.id) }.map { .object(["id": .string($0.id), "type": .string($0.type), "rarity": .string($0.rarity), "name": .string(Words.name($0.name)),
                                                          "desc": .string(Words.name($0.desc)), "owned": .bool(owned.contains($0.id))]) }),
            "achievements": .array(Catalog.achievements.map { a in
                .object(["id": .string(a.id), "name": .string(Words.name(a.name)), "desc": .string(Words.name(a.desc)), "reward": .number(Double(a.reward)),
                         "done": .bool(!(snap.achievements[a.id] ?? .null).isNull),
                         "count": .number(stats[a.count]?.double ?? 0),
                         "goal": .number(a.goal.map(Double.init) ?? stats[a.goalCount ?? ""]?.double ?? 0)])
            }),
            "homemade": .array(homemade),
            "fits": chars["fits"].object.map { .object($0) } ?? .object([:]),
            "people": .array(people),
            "parts": .object(parts),
            "swatches": .object(swatches.mapValues { .array($0.map { .string($0) }) }),
        ])
    }
}
