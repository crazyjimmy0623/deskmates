import Foundation
import DeskArt

// Everyone on screen and what they're doing, ported from Deskmates' actors.js, summarize.js and
// app-map.js. Event sources feed in: Claude Code hooks, the generic API (GPT, Gemini…), Codex,
// the user's own activity (front app, idle time) and the residents' daily routine.

public final class Actor {
    public let id: String
    public var kind: String          // user | ai | resident
    public var source: String
    public var name: String
    public var cwd = ""
    public var state = "idle"        // idle | think | work | wait | done | sleep | leaving
    public var station: String?
    public var label = ""
    public var icon = ""
    public var prompt = ""
    public var helpers = 0
    public var since = Date()
    public var startedAt = Date()
    public var lastEvent = Date()
    public var turnStart = Date()
    public var say: (text: String, until: Date)?
    public var demo = false
    public var nextAt = Date.distantPast
    public let seq: Int
    public let hue: Int

    init(id: String, kind: String, source: String, name: String, seq: Int, hue: Int) {
        self.id = id; self.kind = kind; self.source = source; self.name = name; self.seq = seq; self.hue = hue
    }

    public var saying: String? { say.flatMap { $0.until > Date() ? $0.text : nil } }
}

/// What the cast looks like right now, for drawing.
public struct ActorView: Equatable {
    public let id, kind, source, name, state: String
    public let station: String?
    public let label, icon: String
    public let say: String?
    public let skin: String
    public let accessory: String?
    public let hue: Int
    public let helpers: Int
}

public enum Hooks {
    static let readTools: Set<String> = ["Read", "Grep", "Glob", "LS", "NotebookRead", "ToolSearch", "Skill"]
    static let webTools: Set<String> = ["WebFetch", "WebSearch"]
    static let terminalTools: Set<String> = ["Bash", "PowerShell", "BashOutput", "KillShell", "Monitor"]
    static let agentTools: Set<String> = ["Agent", "Task"]
    static let writeTools: Set<String> = ["TodoWrite", "TaskCreate", "TaskUpdate"]

    /// JS clip: whitespace squeezed, cut to `max` with an ellipsis.
    public static func clip(_ v: Any?, _ max: Int) -> String {
        let raw: String
        switch v {
        case nil, is NSNull: raw = ""
        case let s as String: raw = s
        case let n as NSNumber: raw = n.stringValue
        default: raw = "\(v!)"
        }
        let s = raw.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        // JS counts UTF-16 units.
        let u = Array(s.utf16)
        if u.count <= max { return s }
        return (String(utf16CodeUnits: Array(u.prefix(max - 1)), count: max - 1)) + "…"
    }

    static func baseName(_ p: Any?) -> String {
        guard let s = p as? String, !s.isEmpty else { return "" }
        let posix = s.split(separator: "/", omittingEmptySubsequences: false).last.map(String.init) ?? s
        return posix.split(separator: "\\", omittingEmptySubsequences: false).last.map(String.init) ?? posix
    }

    static func shortToolName(_ name: String) -> String {
        guard name.hasPrefix("mcp__"), let r = name.range(of: "__", range: name.index(name.startIndex, offsetBy: 5)..<name.endIndex) else { return name }
        let rest = String(name[r.upperBound...])
        return rest.isEmpty ? name : rest
    }

    public static func stationForTool(_ name: String) -> String {
        if agentTools.contains(name) { return "meeting" }
        if readTools.contains(name) { return "read" }
        if webTools.contains(name) { return "web" }
        if terminalTools.contains(name) { return "terminal" }
        if writeTools.contains(name) { return "write" }
        if name == "AskUserQuestion" { return "wait" }
        if name.hasPrefix("mcp__") { return name.range(of: "(read|get|search|list|look|find|query|fetch)", options: [.regularExpression, .caseInsensitive]) != nil ? "read" : "terminal" }
        return "code"
    }

    static func toolDetail(_ input: Any?) -> String {
        guard let i = input as? [String: Any] else { return "" }
        func has(_ k: String) -> Any? { (i[k] as? String).flatMap { $0.isEmpty ? nil : $0 } }
        if let f = has("file_path") ?? has("notebook_path") { return baseName(f) }
        if let d = has("description") { return clip(d, 28) }
        if let c = has("command") { return clip(c, 28) }
        if let p = has("pattern") { return clip(p, 24) }
        if let u = has("url") as? String { return URL(string: u)?.host ?? clip(u, 24) }
        if let q = has("query") { return clip(q, 24) }
        if let s = has("skill") { return clip(s, 24) }
        if let p = has("path") { return baseName(p) }
        return ""
    }

    /// A raw Claude Code hook payload as the small event the cast needs (nothing taken at any length).
    public static func summarize(_ p: [String: Any]) -> [String: String]? {
        guard let event = p["hook_event_name"] as? String, !event.isEmpty, let sid = p["session_id"], !(sid is NSNull) else { return nil }
        let cwd = (p["cwd"] as? String).map { String($0.prefix(260)) } ?? ""
        let toolName = clip(p["tool_name"], 80)
        var ev: [String: String] = [
            "event": clip(event, 30), "session": clip(sid, 80), "cwd": cwd,
            "project": clip(baseName(cwd), 40).isEmpty ? "Claude" : clip(baseName(cwd), 40),
            "agentId": clip(p["agent_id"], 80),
        ]
        switch event {
        case "UserPromptSubmit": ev["prompt"] = clip(p["prompt"], 60)
        case "PreToolUse", "PostToolUse", "PostToolUseFailure", "PermissionRequest":
            ev["tool"] = shortToolName(toolName)
            ev["rawTool"] = toolName
            ev["station"] = stationForTool(toolName)
            ev["detail"] = toolDetail(p["tool_input"])
        case "Notification":
            ev["message"] = clip(p["message"], 60)
            ev["notificationType"] = clip(p["notification_type"], 30)
        case "SessionStart": ev["source"] = clip(p["source"], 20)
        case "SessionEnd": ev["reason"] = clip(p["reason"], 30)
        case "PreCompact": ev["trigger"] = clip(p["trigger"], 20)
        default: break
        }
        return ev
    }
}

public enum AppMap {
    public static let builtIn: [String: [String]] = [
        "code": ["code", "cursor", "windsurf", "devenv", "rider64", "idea64", "pycharm64", "webstorm64", "clion64", "goland64",
                 "unity", "unity hub", "godot", "sublime_text", "notepad++", "zed", "androidstudio64", "studio64", "unrealeditor",
                 "xcode", "intellij idea", "pycharm", "webstorm", "clion", "goland", "android studio", "nova", "bbedit", "sublime text", "unreal editor", "visual studio code"],
        "terminal": ["windowsterminal", "wt", "powershell", "pwsh", "cmd", "wezterm-gui", "alacritty", "mintty", "conhost", "tabby", "hyper",
                     "terminal", "iterm2", "ghostty", "warp", "kitty"],
        "web": ["chrome", "msedge", "firefox", "brave", "opera", "arc", "vivaldi", "zen", "google chrome", "safari", "microsoft edge", "brave browser", "orion"],
        "art": ["photoshop", "aseprite", "krita", "clipstudiopaint", "illustrator", "blender", "figma", "gimp-2.10", "paintdotnet", "medibangpaintpro", "affinity designer", "affinity photo", "pixelorama",
                "pixelmator pro", "procreate", "clip studio paint", "adobe photoshop", "adobe illustrator", "affinity designer 2", "affinity photo 2", "sketch"],
        "write": ["winword", "notion", "obsidian", "onenote", "typora", "excel", "powerpnt", "wps", "logseq",
                  "microsoft word", "microsoft excel", "microsoft powerpoint", "pages", "numbers", "keynote", "notes", "bear", "craft"],
        "read": ["acrobat", "acrord32", "sumatrapdf", "kindle", "foxitpdfreader", "preview", "books", "adobe acrobat reader"],
        "game": ["steam", "epicgameslauncher", "battle.net", "riotclientservices", "leagueclient", "epic games launcher"],
        "music": ["spotify", "music.ui", "applemusic", "foobar2000", "kkbox", "tidal", "music", "logic pro", "garageband", "fl studio"],
        "chat": ["discord", "line", "slack", "teams", "ms-teams", "telegram", "whatsapp", "messenger", "zoom", "signal",
                 "messages", "facetime", "microsoft teams", "zoom.us"],
        "ignore": ["explorer", "electron", "deskmates", "knightnotch", "searchhost", "searchapp", "shellexperiencehost", "startmenuexperiencehost", "lockapp",
                   "applicationframehost", "textinputhost", "taskmgr", "systemsettings", "finder", "dock", "loginwindow", "system settings", "activity monitor", "spotlight", ""],
    ]
    static let lookup: [String: String] = {
        var out: [String: String] = [:]
        // Same order as the JS object: a later station wins for a name listed twice.
        for st in ["code", "terminal", "web", "art", "write", "read", "game", "music", "chat", "ignore"] { for n in builtIn[st]! { out[n] = st } }
        return out
    }()

    /// The user's own list wins over the built-in one, whichever of the app's two names it used.
    public static func station(app: String, overrides: [String: String], alias: String = "") -> String? {
        let key = app.lowercased(), other = alias.lowercased()
        func own(_ k: String) -> String? { overrides[k].flatMap { $0.isEmpty ? nil : $0 } }
        return own(key) ?? (other.isEmpty ? nil : own(other)) ?? lookup[key] ?? (other.isEmpty ? nil : lookup[other])
    }
}

public final class Actors {
    static let doneAfter: TimeInterval = 6
    static let sleepAfter: TimeInterval = 3 * 60
    /// Something playing, a call: you're here without the keyboard or mouse, for at most this long (a video left
    /// looping all night isn't you at the computer). actors.js PRESENT_MAX_S
    static let presentMax: Double = 2 * 60 * 60
    static let staleAfter: TimeInterval = 2 * 60 * 60
    static let leaveAfter: TimeInterval = 6
    public static let maxResidents = 6
    static let maxAI = 30
    static let pastimes: [(station: String, w: Double, says: [String])] = [
        ("read", 3, ["📖 這本好看", "📚 再一章就好"]), ("coffee", 2, ["☕ 好香～", "☕ 續杯"]), ("rest", 2, ["🛋️ 躺一下", "😌 好舒服"]),
        ("music", 2, ["🎵 ♪～", "🎶 這首超讚"]), ("game", 2, ["🎮 再一場！", "🎮 破關了！"]), ("art", 2, ["🎨 畫點東西", "🖌️ 嗯…"]),
        ("write", 1, ["✏️ 寫日記", "📝 記一下"]), ("chat", 1, ["💬 哈囉～", "💬 今天好嗎？"]), ("code", 1, ["💻 偷用一下電腦", "💻 查個東西"]),
        ("web", 1, ["🌐 滑一下", "🌐 有新消息"]),
    ]
    static let toolIcons: [String: String] = [
        "Read": "📖", "Grep": "🔍", "Glob": "🔍", "ToolSearch": "🔍", "LS": "📂",
        "Edit": "🔨", "Write": "🔨", "MultiEdit": "🔨", "NotebookEdit": "🔨",
        "Bash": "⚡", "PowerShell": "⚡", "WebFetch": "🌐", "WebSearch": "🌐",
        "Agent": "🧙", "Task": "🧙", "Skill": "📜", "TodoWrite": "📋", "AskUserQuestion": "❓",
    ]
    static let validStates: Set<String> = ["idle", "think", "work", "wait", "done", "sleep"]
    static var skinIds: [String] { Catalog.items.filter { $0.type == "skin" }.map { String($0.id.dropFirst(5)) } }

    public let store: Store
    public private(set) var order: [String] = []        // insertion order, like a JS Map
    public private(set) var map: [String: Actor] = [:]
    public var foreground = "", foregroundAlias = ""
    public var idleSeconds: Double = 0
    public private(set) var present: Set<String> = []   // why you're here though idle: "media", "call" (setPresent)
    public internal(set) var activeSeconds = 0        // seconds of the minute under way (not away); a minute full, onActiveMinute
    /// Pomodoro phase from the island ("focus" / "break"), nil when none runs.
    public var focusPhase: String?
    var colorSeq = 0
    /// Which stations the room has furniture for (nil = any); set by the room once it's loaded.
    public var stationsHere: () -> Set<String>? = { nil }
    public var random: () -> Double = { Double.random(in: 0..<1) }

    // What happened, for coins and stats (Progress) and the island (talk, redraw).
    public var onChange: () -> Void = {}
    public var onTool: (Actor, [String: String]) -> Void = { _, _ in }
    public var onTurn: (Actor, TimeInterval) -> Void = { _, _ in }
    public var onFailure: (Actor) -> Void = { _ in }
    public var onPermission: (Actor) -> Void = { _ in }
    public var onHelpers: (Actor) -> Void = { _ in }
    public var onActiveMinute: (String?) -> Void = { _ in }
    public var onTalk: (Actor, Actor) -> Void = { _, _ in }
    private var pending = false
    private var timer: Timer?

    public init(store: Store) { self.store = store }

    public func start() {
        timer?.invalidate()
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    public func stop() { timer?.invalidate(); timer = nil }

    public var all: [Actor] { order.compactMap { map[$0] } }

    // ---- Looks ----------------------------------------------------------------------

    public func resolveLook(_ a: Actor) -> (skin: String, accessory: String?) {
        let chars = store.settings["characters"]
        let owned = Set(store.progress["owned"].array?.compactMap(\.string) ?? [])
        var pick: JSON = .null
        if a.kind == "resident" {
            pick = chars["residents"].array?.first { "resident:\($0["id"].string ?? "")" == a.id } ?? .null
        }
        if pick.isNull {
            if a.kind == "user" { pick = chars["user"] } else {
                let proj = chars["projects"][a.name]
                pick = proj.truthy ? proj : chars["ai"]
            }
        }
        let fallback = "office"
        var skin = pick["skin"].string.flatMap { $0.isEmpty ? nil : $0 } ?? fallback
        if skin == "auto" {
            let userSkin = chars["user"]["skin"].string
            let pool = Self.skinIds.filter { owned.contains("skin:\($0)") && $0 != userSkin }
            skin = pool.isEmpty ? fallback : pool[a.seq % pool.count]
        }
        func listed(_ key: String, _ prefix: String) -> Bool { chars[key].array?.contains { "\(prefix):\($0["id"].string ?? "")" == skin } ?? false }
        let isCustom = (skin.hasPrefix("mix:") && listed("customs", "mix")) || (skin.hasPrefix("draw:") && listed("drawings", "draw"))
        if !isCustom && !(Self.skinIds.contains(skin) && owned.contains("skin:\(skin)")) { skin = fallback }
        let acc = pick["accessory"].string.flatMap { $0.isEmpty ? nil : $0 }
        // Several extras at once ("partyhat,foxtail"): only the ones still owned. As actors.js
        let kept = (acc ?? "").split(separator: ",").map(String.init).filter { owned.contains("acc:\($0)") }.joined(separator: ",")
        return (skin, kept.isEmpty ? nil : kept)
    }

    public func list() -> [ActorView] {
        all.map { a in
            let look = resolveLook(a)
            return ActorView(id: a.id, kind: a.kind, source: a.source, name: a.name, state: a.state, station: a.station, label: a.label,
                             icon: a.icon, say: a.saying, skin: look.skin, accessory: look.accessory, hue: a.hue, helpers: a.helpers)
        }
    }

    func changed() {
        guard !pending else { return }
        pending = true
        DispatchQueue.main.async { [weak self] in
            self?.pending = false
            self?.onChange()
        }
    }

    // ---- Helpers --------------------------------------------------------------------

    @discardableResult
    func ensure(_ id: String, kind: String, source: String, name: String, cwd: String = "", demo: Bool = false) -> Actor {
        if let a = map[id] { return a }
        if kind == "ai" { makeRoom() }
        // Golden-angle hues keep every new character's colour far from the ones already on screen.
        let hue = id == "user" ? 35 : Int(jsRoundD((200 + Double(colorSeq) * 137.508).truncatingRemainder(dividingBy: 360)))
        let a = Actor(id: id, kind: kind, source: source, name: name, seq: colorSeq, hue: hue)
        if id != "user" { colorSeq += 1 }
        a.cwd = cwd
        a.demo = demo
        map[id] = a
        order.append(id)
        changed()
        return a
    }

    func makeRoom() {
        let ai = all.filter { $0.kind == "ai" && $0.state != "leaving" }
        guard ai.count >= Self.maxAI, let oldest = ai.min(by: { $0.lastEvent < $1.lastEvent }) else { return }
        leave(oldest)
    }

    func setState(_ a: Actor, _ state: String, _ station: String? = nil) {
        if a.state == "leaving" { return }
        if a.state == state && a.station == station { return }
        a.state = state
        a.station = station
        a.since = Date()
        changed()
    }

    public func say(_ a: Actor?, _ text: String, _ seconds: TimeInterval = 3) {
        guard let a else { return }
        a.say = (Words.name(text), Date().addingTimeInterval(seconds))      // lines from the tables above come out in the app's language
        changed()
    }

    public func say(to id: String, _ text: String, _ seconds: TimeInterval = 3) { say(map[id], text, seconds) }

    func leave(_ a: Actor) {
        if a.state == "leaving" { return }
        a.state = "leaving"
        a.station = nil
        a.helpers = 0
        say(a, Words.t("👋 收工！", "👋 Done for the day!"), 2.5)
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.leaveAfter) { [weak self, weak a] in
            guard let self, let a, self.map[a.id] === a else { return }
            self.map[a.id] = nil
            self.order.removeAll { $0 == a.id }
            self.changed()
        }
    }

    public func remove(_ id: String) { if let a = map[id], a.kind != "user" { leave(a) } }
    public func clearAll() { for a in all where a.kind == "ai" { leave(a) } }

    // ---- Claude Code hooks ------------------------------------------------------------

    public func claude(_ ev: [String: String]) {
        guard store.settings["sources"]["claude"].bool != false else { return }
        let e = ev["event"] ?? ""
        let id = "claude:\(ev["session"] ?? "")"
        if e == "SessionEnd" { if let a = map[id] { leave(a) }; return }
        let a = map[id] ?? ensure(id, kind: "ai", source: "claude", name: ev["project"] ?? "Claude", cwd: ev["cwd"] ?? "", demo: ev["demo"] == "true")
        if a.state == "leaving" { return }
        a.lastEvent = Date()
        if let cwd = ev["cwd"], !cwd.isEmpty, ev["project"] != a.name {
            a.name = ev["project"] ?? a.name
            a.cwd = cwd
            changed()
        }
        let fromSubagent = !(ev["agentId"] ?? "").isEmpty
        switch e {
        case "SessionStart":
            if ev["source"] == "compact" { break }
            setState(a, "idle")
            say(a, ev["source"] == "resume" ? Words.t("⚔️ 我回來了！", "⚔️ I'm back!") : Words.t("⚔️ 上工！", "⚔️ On it!"), 2.5)
        case "UserPromptSubmit":
            a.prompt = ev["prompt"] ?? ""
            a.turnStart = Date()
            setState(a, "think", "code")
            if let prompt = ev["prompt"], !prompt.isEmpty {
                if let user = map["user"], user.state != "sleep" {
                    say(user, "💬 \(prompt)", 5)       // the user's own character walks over and says it
                    onTalk(user, a)
                } else {
                    say(a, "📝 \(prompt)", 2.5)
                }
            }
        case "PreToolUse":
            if fromSubagent { break }
            let tool = ev["tool"] ?? ""
            let detail = ev["detail"] ?? ""
            a.label = detail.isEmpty ? tool : "\(tool) · \(detail)"
            a.icon = Self.toolIcons[tool] ?? ((ev["rawTool"] ?? "").hasPrefix("mcp__") ? "🔌" : "🛠️")
            a.since = Date()
            setState(a, "work", ev["station"])
            changed()
            onTool(a, ev)
        case "PostToolUse":
            if fromSubagent { break }
            if a.state == "work" || a.state == "wait" { setState(a, "think", "code") }
        case "PostToolUseFailure":
            if fromSubagent { break }
            setState(a, "think", "code")
            say(a, Words.t("💥 \(ev["tool"] ?? "") 失敗了", "💥 \(ev["tool"] ?? "") failed"), 2.5)
            onFailure(a)
        case "PermissionRequest":
            a.label = ev["tool"] ?? ""
            setState(a, "wait", "wait")
            onPermission(a)
        case "Notification":
            let type = ev["notificationType"] ?? "", msg = ev["message"] ?? ""
            if type == "permission_prompt" || msg.range(of: "permission", options: .caseInsensitive) != nil { setState(a, "wait", "wait") }
            else if type == "idle_prompt" || msg.range(of: "waiting for your input", options: .caseInsensitive) != nil {
                if a.state != "sleep" { say(a, Words.t("💬 等你回覆～", "💬 Waiting for your reply"), 6) }
            } else if !msg.isEmpty { say(a, "🔔 \(msg)", 5) }
        case "Stop":
            setState(a, "done")
            onTurn(a, Date().timeIntervalSince(a.turnStart))
        case "StopFailure":
            setState(a, "idle")
            say(a, Words.t("💥 出錯了…", "💥 Something went wrong…"), 5)
        case "SubagentStart":
            a.helpers += 1
            changed()
            onHelpers(a)
        case "SubagentStop":
            a.helpers = max(0, a.helpers - 1)
            changed()
        default:
            break
        }
    }

    // ---- Generic API and Codex -----------------------------------------------------------

    public func api(_ p: [String: Any]) {
        // JS: String(p.id || p.name || 'default').slice(0, 80) — not squeezed like clip.
        func js(_ v: Any?) -> String? {
            switch v { case let s as String: return s.isEmpty ? nil : s
            case let n as NSNumber: return n == 0 ? nil : n.stringValue
            default: return nil }
        }
        let rawId = js(p["id"]) ?? js(p["name"]) ?? "default"
        let id = "api:\(String(utf16CodeUnits: Array(rawId.utf16.prefix(80)), count: min(80, rawId.utf16.count)))"
        let state = p["state"] as? String
        if state == "end" { if let a = map[id] { leave(a) }; return }
        if let old = map[id], old.state == "leaving" {
            // Waving goodbye from the last run while a new run starts: a fresh actor takes over
            // (the delayed removal in leave() checks identity, so it will not remove the new one).
            guard state == "work" || state == "think" else { return }
            map[id] = nil
            order.removeAll { $0 == id }
        }
        let a = map[id] ?? ensure(id, kind: "ai", source: Hooks.clip(p["source"] ?? "api", 20), name: Hooks.clip(p["name"] ?? p["id"] ?? "API", 30))
        a.lastEvent = Date()
        let station = (p["station"] as? String).flatMap { s in Catalog.stations.contains { $0.id == s } ? s : nil }
        let st = station.flatMap { s in Catalog.stations.first { $0.id == s } }
        a.label = Hooks.clip((p["label"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? st.map { Words.name($0.name) } ?? "", 40)
        a.icon = Hooks.clip((p["icon"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? st?.icon ?? "", 4)
        if let s = state, Self.validStates.contains(s) {
            if s == "think" { a.turnStart = Date() }
            let finished = s == "done" && a.state != "done"
            setState(a, s, station ?? (s == "wait" ? "wait" : nil))
            if finished {
                onTurn(a, Date().timeIntervalSince(a.turnStart))
                a.turnStart = Date()
            }
        }
        if let s = p["say"], !(s is NSNull), !Hooks.clip(s, 60).isEmpty { say(a, Hooks.clip(s, 60), 4) }
        changed()
    }

    /// Codex CLI `notify`: { type: "agent-turn-complete", "thread-id", cwd }.
    public func codex(_ p: [String: Any]) {
        let id = "codex:\(Hooks.clip(p["thread-id"] ?? p["thread_id"] ?? "default", 80))"
        let cwd = (p["cwd"] as? String).map { String($0.prefix(260)) } ?? ""
        let name = cwd.isEmpty ? "Codex" : Hooks.clip(Hooks.baseName(cwd), 40)
        let a = ensure(id, kind: "ai", source: "codex", name: name, cwd: cwd)
        a.lastEvent = Date()
        if p["type"] as? String == "agent-turn-complete" {
            setState(a, "done")
            onTurn(a, 0)
        }
    }

    // ---- The user's own activity -----------------------------------------------------------

    public func setForeground(_ app: String, alias: String = "") {
        foreground = app
        foregroundAlias = alias
        updateUser()
    }

    public func setIdle(_ seconds: Double) {
        idleSeconds = seconds
        updateUser()
    }

    /// Watching, listening, in a call: you count as here (and earning) while idle, up to presentMax without input
    public func setPresent(_ kind: String, _ on: Bool) {
        guard present.contains(kind) != on else { return }
        if on { present.insert(kind) } else { present.remove(kind) }
        updateUser()
    }

    public func setFocus(_ phase: String?) {
        focusPhase = phase
        updateUser()
        changed()
    }

    public func updateUser() {
        let s = store.settings
        if s["sources"]["activity"].bool == false {
            if map["user"] != nil { map["user"] = nil; order.removeAll { $0 == "user" }; changed() }
            return
        }
        let userName = Words.userName(s["userName"].string)
        let a = map["user"] ?? ensure("user", kind: "user", source: "activity", name: userName)
        a.lastEvent = Date()
        if a.name != userName { a.name = userName; changed() }
        let away = idleSeconds >= (s["idleMinutes"].double ?? 5) * 60 && !(!present.isEmpty && idleSeconds < Self.presentMax)
        if away {
            if a.state != "sleep" {
                a.label = Words.t("離開中", "Away")
                setState(a, "sleep", "rest")
            }
            return
        }
        if a.state == "sleep" { say(a, Words.t("👋 歡迎回來！", "👋 Welcome back!"), 3) }
        if focusPhase == "break" {
            a.label = Words.t("休息中", "Resting")
            a.icon = "☕"
            setState(a, "work", "coffee")
            return
        }
        let overrides = (s["appMap"].object ?? [:]).compactMapValues(\.string)
        let station = AppMap.station(app: foreground, overrides: overrides, alias: foregroundAlias)
        if station == "ignore" {
            if a.state == "sleep" { setState(a, "idle") }
            return
        }
        if let st = station, let info = Catalog.stations.first(where: { $0.id == st }) {
            a.label = "\(Words.name(info.name)) · \(foreground)"
            a.icon = info.icon
            setState(a, "work", st)
        } else {
            a.label = foreground
            a.icon = ""
            setState(a, "idle")
        }
    }

    // ---- Residents ---------------------------------------------------------------------------

    public func syncResidents() {
        let list = Array((store.settings["characters"]["residents"].array ?? []).prefix(Self.maxResidents))
        let ids = Set(list.map { "resident:\($0["id"].string ?? "")" })
        for a in all where a.kind == "resident" && !ids.contains(a.id) { leave(a) }
        for r in list {
            let id = "resident:\(r["id"].string ?? "")"
            let name = r["name"].string ?? ""
            let a = map[id] ?? ensure(id, kind: "resident", source: "resident", name: name)
            if a.state == "leaving" { continue }
            if a.name != name { a.name = name; changed() }
        }
    }

    func live(_ a: Actor, _ now: Date) {
        if now < a.nextAt { return }
        let hour = Calendar.current.component(.hour, from: now)
        if hour >= 23 || hour < 7 {
            a.label = Words.t("睡覺中", "Sleeping")
            a.icon = "💤"
            setState(a, "sleep", "rest")
            a.nextAt = now.addingTimeInterval(10 * 60)
            return
        }
        if a.state == "sleep" { say(a, Words.t("🌞 早安！", "🌞 Good morning!"), 3) }
        let here = stationsHere()
        let options = Self.pastimes.filter { here == nil || here!.contains($0.station) }
        if options.isEmpty || random() < 0.25 {
            a.label = Words.t("晃晃", "Wandering")
            a.icon = ""
            setState(a, "idle")
            a.nextAt = now.addingTimeInterval(40 + random() * 80)
            return
        }
        var roll = random() * options.reduce(0) { $0 + $1.w }
        let p = options.first { roll -= $0.w; return roll < 0 } ?? options[0]
        let info = Catalog.stations.first { $0.id == p.station }
        a.label = info.map { Words.name($0.name) } ?? p.station
        a.icon = info?.icon ?? ""
        setState(a, "work", p.station)
        if random() < 0.6 { say(a, p.says[Int(random() * Double(p.says.count))], 3) }
        a.nextAt = now.addingTimeInterval((2 + random() * 4) * 60)
    }

    // ---- Clock ----------------------------------------------------------------------------------

    public func tick(_ now: Date = Date()) {
        for a in all {
            if a.kind == "resident" { if a.state != "leaving" { live(a, now) }; continue }
            if a.kind == "user" { continue }
            if a.state == "done" && now.timeIntervalSince(a.since) > Self.doneAfter { setState(a, "idle") }
            if a.state == "idle" && now.timeIntervalSince(a.since) > Self.sleepAfter { setState(a, "sleep", "rest") }
            if a.state != "leaving" && now.timeIntervalSince(a.lastEvent) > Self.staleAfter { leave(a) }
        }
        if let user = map["user"], user.state != "sleep" {
            activeSeconds += 1
            if activeSeconds >= 60 {
                activeSeconds = 0
                onActiveMinute(user.state == "work" ? user.station : nil)
            }
        }
    }
}
