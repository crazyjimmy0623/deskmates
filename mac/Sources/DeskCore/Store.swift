import Foundation

// Settings, progress and the room, in one JSON file — the same file and format Deskmates keeps
// (~/Library/Application Support/Deskmates/deskmates.json), so moving over loses nothing.
// Ported from Deskmates' store.js: defaults merged in, old saves upgraded, saved 0.8 s after a
// change, written to a temp file and renamed so a power cut can't leave an empty save.
public final class Store {
    public static let defaultURL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/Deskmates/deskmates.json")

    public let url: URL
    public private(set) var data: JSON
    public private(set) var readOnly = false
    /// Something changed: "settings", "progress" or "room".
    public var onChange: (String) -> Void = { _ in }
    /// Another computer's room was just taken in (the one on screen has to be read again).
    public var onAdopt: () -> Void = {}
    /// Something is about to be saved (Sync uploads a while after).
    public var onSave: () -> Void = {}
    private var saveWork: DispatchWorkItem?

    public static var starterItems: [String] { Catalog.items.filter { $0.rarity == "starter" }.map(\.id) }

    public static var defaults: JSON {
        func o(_ d: [String: JSON]) -> JSON { .object(d) }
        let n = { (v: Double) in JSON.number(v) }
        return o([
            "settings": o([
                "layoutVersion": n(13), "alwaysOnTop": .bool(true), "hideInFullscreen": .bool(true),
                "timeOfDay": .string("clock"), "weather": .string("auto"),
                "sources": o(["claude": .bool(true), "activity": .bool(true)]), "userName": .string("你"), "idleMinutes": n(5),
                "appMap": o([:]),
                "characters": o([
                    "user": o(["skin": .string("office"), "accessory": .null]),
                    "ai": o(["skin": .string("office"), "accessory": .null]),
                    "projects": o([:]), "residents": .array([]), "customs": .array([]), "drawings": .array([]),
                ]),
                "pomodoro": o(["focus": n(25), "break": n(5)]),
                "reminders": o(["water": n(0), "stretch": n(0)]),
                "ambient": .bool(true),
                "sync": .null,      // the link, once this computer shares its save with others (Sync); never travels
            ]),
            "progress": o([
                "coins": n(20), "xp": n(0), "owned": .array(starterItems.map { .string($0) }), "achievements": o([:]),
                "stats": o(Dictionary(uniqueKeysWithValues: ["turns", "toolCalls", "edits", "reads", "failures", "permissions", "subagents",
                    "maxHelpers", "nightTurns", "earlyTurns", "bugs", "focus", "chests", "ufos", "pulls", "activeMinutes", "streak",
                    "flowSessions", "checkInBest"].map { ($0, n(0)) })),
                "checkIn": o(["last": .string(""), "streak": n(0)]),
                "gifts": .array([]),   // levels reached whose free pull (from what that level opened) hasn't been taken yet
                "dupes": n(0),         // duplicates pulled in a row (Catalog.dupePity of them: the next pull is something new)
                "days": o([:]),
            ]),
            "room": .null,
        ])
    }

    public init(url: URL = Store.defaultURL) {
        self.url = url
        var raw: JSON = .object([:])
        do {
            raw = try JSON.parse(Data(contentsOf: url))
        } catch {
            // First run starts from defaults. A save that can't be read is set aside first, so
            // starting over never writes on top of someone's coins; if even that fails, nothing is written.
            if FileManager.default.fileExists(atPath: url.path) {
                let aside = url.path + ".unreadable-\(Int(Date().timeIntervalSince1970 * 1000))"
                if (try? FileManager.default.moveItem(atPath: url.path, toPath: aside)) == nil { readOnly = true }
            }
        }
        data = JSON.merge(Store.defaults, raw)
        // An older save gets changed on the way in (rooms start over, some characters leave): keep the file as it was beside it, once.
        let version = raw["settings"]["layoutVersion"].int ?? 0
        if raw.object?.isEmpty == false && version < 13 {
            let keep = url.path + ".before-v13"
            // If the copy can't be made, nothing is written (same as a save that can't be read).
            if !FileManager.default.fileExists(atPath: keep), (try? FileManager.default.copyItem(atPath: url.path, toPath: keep)) == nil { readOnly = true }
        }
        upgrade(raw)
    }

    private func upgrade(_ raw: JSON) {
        var owned = data["progress"]["owned"].array?.compactMap(\.string) ?? []
        for id in Store.starterItems where !owned.contains(id) { owned.append(id) }
        // Things taken out of the game leave the collection; whoever wore one changes back.
        let known = Set(Catalog.items.map(\.id))
        owned = owned.filter { known.contains($0) }
        data["progress"]["owned"] = .array(owned.map { .string($0) })
        func wearable(_ s: JSON) -> Bool {
            guard let skin = s.string else { return true }
            return skin == "auto" || skin.hasPrefix("mix:") || skin.hasPrefix("draw:") || skin.hasPrefix("custom:") || known.contains("skin:\(skin)")
        }
        var chars = data["settings"]["characters"]
        for key in ["user", "ai"] where !chars[key].isNull && !wearable(chars[key]["skin"]) { chars[key]["skin"] = .string("office") }
        if var projects = chars["projects"].object {
            for (k, v) in projects where !wearable(v["skin"]) { var x = v; x["skin"] = .string("office"); projects[k] = x }
            chars["projects"] = .object(projects)
        }
        if let residents = chars["residents"].array {
            chars["residents"] = .array(residents.map { r in wearable(r["skin"]) ? r : { var x = r; x["skin"] = .string("office"); return x }() })
        }
        data["settings"]["characters"] = chars
        // The taskbar strip and the corner room are gone (Windows): there is only the island and its room window,
        // which sizes the room itself.
        for k in ["mode", "scale", "roomPos", "roomZoom"] { data["settings"].remove(k) }
        let version = raw["settings"]["layoutVersion"].int ?? 0
        if version < 10 {
            // Older saves had other room layouts (flat strip, tower, street corner): start the room over.
            data["settings"]["layoutVersion"] = .number(10)
            data["room"] = .null
        }
        data["settings"].remove("roomBounds")
        if version < 11 {
            // Only the office worker comes free; the other characters that used to come free leave the collection, and whoever
            // wore one changes to the office worker.
            data["settings"]["layoutVersion"] = .number(11)
            let gone: Set<String> = ["scientist", "cat", "robot", "droid"]
            let owned = (data["progress"]["owned"].array ?? []).filter { j in !(j.string.map { $0.hasPrefix("skin:") && gone.contains(String($0.dropFirst(5))) } ?? false) }
            data["progress"]["owned"] = .array(owned)
            var c = data["settings"]["characters"]
            func fix(_ s: inout JSON, _ usual: String) { if let k = s["skin"].string, gone.contains(k) { s["skin"] = .string(usual) } }
            if !c["user"].isNull { fix(&c["user"], "office") }
            if !c["ai"].isNull { fix(&c["ai"], "office") }
            if var p = c["projects"].object { for k in p.keys { fix(&p[k]!, "office") }; c["projects"] = .object(p) }
            if var r = c["residents"].array { for i in r.indices { fix(&r[i], "office") }; c["residents"] = .array(r) }
            data["settings"]["characters"] = c
        }
        if version < 12 {
            // The commander v11 gave away is pulled again; whoever wore it without having pulled it changes to the office worker.
            data["settings"]["layoutVersion"] = .number(12)
            var owned = data["progress"]["owned"].array ?? []
            if version == 11 { owned.removeAll { $0.string == "skin:commander" } }
            data["progress"]["owned"] = .array(owned)
            let has = owned.contains { $0.string == "skin:commander" }
            var c = data["settings"]["characters"]
            if !has && c["user"]["skin"].string == "commander" { c["user"]["skin"] = .string("office") }
            if !has, var r = c["residents"].array { for i in r.indices where r[i]["skin"].string == "commander" { r[i]["skin"] = .string("office") }; c["residents"] = .array(r) }
            if !has && c["ai"]["skin"].string == "commander" { c["ai"]["skin"] = .string("office") }
            if !has, var p = c["projects"].object { for k in p.keys where p[k]?["skin"].string == "commander" { p[k]!["skin"] = .string("office") }; c["projects"] = .object(p) }
            data["settings"]["characters"] = c
        }
        // Nothing to change here: the catalog grew a lot after 0.1.14, which drops the items it doesn't know when it
        // takes a synced save. The new number keeps the two from trading saves (Sync).
        if version < 13 { data["settings"]["layoutVersion"] = .number(13) }
    }

    public var settings: JSON { data["settings"] }
    public var progress: JSON { data["progress"] }
    public var room: JSON { data["room"] }

    public func updateSettings(_ patch: [String: JSON]) {
        var s = data["settings"].object ?? [:]
        for (k, v) in patch { s[k] = v }
        data["settings"] = JSON.merge(Store.defaults["settings"], .object(s))
        save()
        onChange("settings")
    }

    public func editSettings(_ change: (inout JSON) -> Void) {
        var s = data["settings"]
        change(&s)
        data["settings"] = JSON.merge(Store.defaults["settings"], s)
        save()
        onChange("settings")
    }

    /// What Sync remembers about its link: saved, and nobody else's business.
    func setSync(_ link: JSON) {
        data["settings"]["sync"] = link
        save()
    }

    /// A save from another computer as this one would hold it: what is missing filled in, items this version
    /// doesn't know left out. `keys` are the settings that travel; the rest are as this computer has them.
    func fit(_ doc: JSON, keys: [String]) -> JSON {
        let known = Set(Catalog.items.map(\.id))
        var p = JSON.merge(Store.defaults["progress"], doc["progress"])
        var owned = (p["owned"].array ?? []).compactMap(\.string).filter { known.contains($0) }
        for id in Store.starterItems where !owned.contains(id) { owned.append(id) }
        var seen = Set<String>()
        p["owned"] = .array(owned.filter { seen.insert($0).inserted }.map { .string($0) })
        var s = data["settings"].object ?? [:]
        if let theirs = doc["settings"].object { for k in keys { if let v = theirs[k], v != .null { s[k] = v } } }
        return .object(["progress": p, "room": doc["room"], "settings": JSON.merge(Store.defaults["settings"], .object(s))])
    }

    /// It takes the place of this one's coins, room and characters (Sync). Only what is different is told
    /// about: with two computers on this happens every few minutes, and mostly it is just the counts.
    func adopt(_ doc: JSON, keys: [String]) {
        let was = data, now = fit(doc, keys: keys)
        for part in ["progress", "room", "settings"] { data[part] = now[part] }
        save()
        for part in ["settings", "room", "progress"] where was[part] != now[part] { onChange(part) }
        if was["room"] != now["room"] { onAdopt() }
    }

    public func setRoom(_ room: JSON) {
        // When it was last changed, for when another computer changed it too (SyncMerge).
        if data["room"] != room { data["progress"]["roomAt"] = .number((Date().timeIntervalSince1970 * 1000).rounded()) }
        data["room"] = room
        save()
        onChange("room")
    }

    public func editProgress(_ change: (inout JSON) -> Void) {
        var p = data["progress"]
        change(&p)
        data["progress"] = p
    }

    public func touchProgress() {
        save()
        onChange("progress")
    }

    public func save() {
        onSave()
        saveWork?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.flush() }
        saveWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8, execute: w)
    }

    /// Keep changes in memory until the hooks port is ours (Deskmates may still be about to come back).
    public func hold() { held = true }
    public func release() {
        guard held else { return }
        held = false
        if heldDirty { heldDirty = false; flush() }
    }
    private var held = false
    private var heldDirty = false

    /// Stop writing the save at all (someone else turned out to own it).
    public func freeze() {
        readOnly = true
        saveWork?.cancel()
        saveWork = nil
    }

    public func flush() {
        saveWork?.cancel()
        saveWork = nil
        guard !readOnly else { return }
        if held { heldDirty = true; return }
        guard let bytes = try? data.data() else { return }
        let dir = url.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let tmp = url.appendingPathExtension("tmp")
        guard FileManager.default.createFile(atPath: tmp.path, contents: nil),
              let h = try? FileHandle(forWritingTo: tmp) else { return }
        h.write(bytes)
        try? h.synchronize()
        try? h.close()
        _ = rename(tmp.path, url.path)      // atomic: the old save stays whole until the new one is on disk
    }
}
