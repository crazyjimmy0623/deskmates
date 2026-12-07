import CryptoKit
import Foundation

// 連接 Codex、Antigravity（Gemini）：在它們的 hooks 設定裡加上我們的，別人的 hook 原樣留著。
// hook 跑的是這個 app 自己（`Deskmates hook codex PreToolUse`），從 stdin 讀事件、寫進 ~/.cache/claude-status/，
// 跟 Claude 列在同一張清單——不用 Python，也不用 jq。
// 以前是 tools/agent-hooks/install.py 裝的 agent-status.py：看到那種的也算我們的，打開時換成新的。
// Windows 版做一樣的事：src/main/agent-hooks.js
enum AgentHooks {
    enum Agent: String, CaseIterable {
        case codex, agy

        var file: URL {
            let home = FileManager.default.homeDirectoryForCurrentUser
            switch self {
            case .codex: return home.appendingPathComponent(".codex/hooks.json")
            case .agy: return home.appendingPathComponent(".gemini/config/hooks.json")
            }
        }
        var events: [String] {
            switch self {
            case .codex: return ["SessionStart", "UserPromptSubmit", "PreToolUse", "PostToolUse", "PermissionRequest", "Stop", "Interrupt", "SessionEnd"]
            case .agy: return ["SessionStart", "PreInvocation", "PreToolUse", "PostToolUse", "Stop"]
            }
        }
        var label: String { self == .codex ? "Codex" : "Antigravity" }
    }

    private static let legacyScript = ".deskmates/hooks/agent-status.py"
    private static var exe: String? { Bundle.main.executablePath }
    private static func quoted(_ s: String) -> String { "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }
    private static func command(_ agent: Agent, _ event: String) -> String? {
        exe.map { "\(quoted($0)) hook \(agent.rawValue) \(event)" }
    }
    /// 指到我們的：這個 app（不管裝在哪）的 `hook <agent>`，或以前那支 agent-status.py
    private static func ours(_ cmd: String, _ agent: Agent) -> Bool {
        cmd.contains(legacyScript) || cmd.range(of: #"Deskmates'? hook \#(agent.rawValue) "#, options: .regularExpression) != nil
    }

    private static func load(_ agent: Agent) -> [String: Any]? {
        let url = agent.file.resolvingSymlinksInPath()
        guard FileManager.default.fileExists(atPath: url.path) else { return [:] }
        guard let d = try? Data(contentsOf: url) else { return nil }
        if d.isEmpty { return [:] }
        return (try? JSONSerialization.jsonObject(with: d)) as? [String: Any]
    }

    /// 我們的 hook 指令（全部事件的）
    private static func commands(_ agent: Agent, in root: [String: Any]) -> [String] {
        var out: [String] = []
        func walk(_ v: Any) {
            if let d = v as? [String: Any] {
                if let c = d["command"] as? String, ours(c, agent) { out.append(c) }
                d.values.forEach(walk)
            } else if let a = v as? [Any] { a.forEach(walk) }
        }
        walk(agent == .codex ? root["hooks"] as Any : root["deskmates"] as Any)
        return out
    }

    static func installed(_ agent: Agent) -> Bool {
        guard let root = load(agent) else { return false }
        return !commands(agent, in: root).isEmpty
    }

    /// 裝過的、但指到別的地方（以前的 Python 那支、app 搬過位置）：換成現在這個 app。每次打開叫一次
    static func upgrade() {
        guard let exe else { return }
        for agent in Agent.allCases {
            guard let root = load(agent) else { continue }
            let mine = commands(agent, in: root)
            if !mine.isEmpty && mine.contains(where: { !$0.contains(exe) }) { _ = set(agent, true) }
        }
    }

    /// 打開或關掉。回錯誤原因；成功回 nil
    static func set(_ agent: Agent, _ on: Bool) -> String? {
        let fm = FileManager.default
        let target = agent.file.resolvingSymlinksInPath()
        let name = "~/" + agent.file.path.replacingOccurrences(of: fm.homeDirectoryForCurrentUser.path + "/", with: "")
        guard var root = load(agent) else { return L("\(name) 讀不懂，沒有改", "Couldn't read \(name); left it alone") }
        let untouched = commands(agent, in: root).isEmpty   // 還沒有我們的：現在這份才是使用者原本的
        if on && exe == nil { return L("找不到 app 自己的路徑", "Couldn't find the app's own path") }

        if agent == .codex {
            if root["hooks"] != nil && !(root["hooks"] is [String: Any]) { return L("\(name) 讀不懂，沒有改", "Couldn't read \(name); left it alone") }
            var hooks = root["hooks"] as? [String: Any] ?? [:]
            for (event, value) in hooks {
                guard let groups = value as? [[String: Any]] else { continue }
                let kept = groups.compactMap { g -> [String: Any]? in
                    guard let list0 = g["hooks"] as? [[String: Any]] else { return g }
                    let list = list0.filter { !ours(($0["command"] as? String) ?? "", agent) }
                    if list.isEmpty && !list0.isEmpty { return nil }
                    var g = g; g["hooks"] = list; return g
                }
                hooks[event] = kept.isEmpty ? nil : kept
            }
            if on {
                for e in agent.events {
                    guard let c = command(agent, e) else { continue }
                    var groups = hooks[e] as? [[String: Any]] ?? []
                    groups.append(["hooks": [["type": "command", "command": c, "timeout": 3]]])
                    hooks[e] = groups
                }
            }
            root["hooks"] = hooks.isEmpty ? nil : hooks
        } else {
            // Antigravity 每個工具的 hook 自己一組，我們的叫 "deskmates"
            root["deskmates"] = nil
            if on {
                var group: [String: Any] = [:]
                for e in agent.events {
                    guard let c = command(agent, e) else { continue }
                    let handler: [String: Any] = ["type": "command", "command": c]
                    group[e] = (e == "PreToolUse" || e == "PostToolUse") ? [["matcher": ".*", "hooks": [handler]]] : [handler]
                }
                root["deskmates"] = group
            }
        }

        // 第一次改之前留一份使用者原本的
        let backup = URL(fileURLWithPath: target.path + ".deskmates-backup")
        if untouched && fm.fileExists(atPath: target.path) && !fm.fileExists(atPath: backup.path) {
            guard (try? fm.copyItem(at: target, to: backup)) != nil else { return L("備份不了 \(name)，沒有改", "Couldn't back up \(name); left it alone") }
        }
        do {
            let out = try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
            try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try (out + Data("\n".utf8)).write(to: target, options: .atomic)
        } catch {
            return L("寫不進 \(name)", "Couldn't write \(name)")
        }
        return nil
    }

    // MARK: - hook 本身：`Deskmates hook <codex|agy> <事件>`，事件的 JSON 從 stdin 來

    /// 寫一行狀態，格式跟 tools/claude-hooks/claude-status.sh 一樣，多一欄是哪個 AI。
    /// 出什麼錯都安靜跳過：顯示用的 hook 不能擋到 AI
    static func report(_ provider: String, _ event: String, _ p: [String: Any]) {
        guard event != "SessionStart" else { return }      // 開一個沒在做事的對話，不算在做事
        guard let session = (provider == "codex" ? p["session_id"] : p["conversationId"]) as? String, !session.isEmpty else { return }
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser
        let dir = home.appendingPathComponent(".cache/claude-status")
        let locks = home.appendingPathComponent(".cache/deskmates-hook-locks")
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        try? fm.createDirectory(at: locks, withIntermediateDirectories: true)
        let key = SHA256.hash(data: Data(session.utf8)).map { String(format: "%02x", $0) }.joined().prefix(32)
        let name = "hook-\(provider)-\(key)"
        let target = dir.appendingPathComponent(name)

        // 同一個對話的事件可能同時到：一次只讓一隻寫
        let fd = open(locks.appendingPathComponent(name).path, O_CREAT | O_RDWR, 0o600)
        guard fd >= 0 else { return }
        defer { close(fd) }
        flock(fd, LOCK_EX)

        if event == "SessionEnd" { try? fm.removeItem(at: target); return }
        let previous = (try? String(contentsOf: target, encoding: .utf8))?.trimmingCharacters(in: .newlines)
            .split(separator: "\t", omittingEmptySubsequences: false).map(String.init) ?? []
        var state = "working", note = ""
        switch event {
        case "PermissionRequest":
            state = "waiting"
            note = ((p["tool_input"] as? [String: Any])?["description"] as? String) ?? ""
            if note.isEmpty { note = L("等待授權", "Waiting for permission") }
        case "Interrupt":
            state = "done"; note = L("已中斷", "Interrupted")
        case "Stop":
            if provider == "agy" && (p["fullyIdle"] as? Bool) != true { return }   // 一步做完，不是整個做完
            state = "done"
            let reason = p["terminationReason"] as? String
            if p["error"] != nil && !(p["error"] is NSNull) || reason == "error" || reason == "max_steps_exceeded" {
                note = L("執行結束，請查看錯誤", "Finished with an error")
            }
        default: break
        }
        let roots = p["workspacePaths"] as? [String] ?? []
        let cwd = (p["cwd"] as? String) ?? roots.first ?? ""
        let title = cwd.isEmpty ? (previous.count > 3 ? previous[3] : provider) : URL(fileURLWithPath: cwd).lastPathComponent
        var agent = provider == "codex" ? "GPT · Codex" : "Gemini · agy"
        if provider == "agy", let model = p["modelName"] as? String {
            if model.contains("claude") { agent = "Claude · agy" } else if model.contains("gpt") { agent = "GPT · agy" }
        }
        // 點一下跳過去：在終端機裡跑的跳終端機，不然跳它自己的 app
        let terminals = ["Apple_Terminal": "com.apple.Terminal", "iTerm.app": "com.googlecode.iterm2", "ghostty": "com.mitchellh.ghostty"]
        let app = terminals[ProcessInfo.processInfo.environment["TERM_PROGRAM"] ?? ""]
            ?? (provider == "codex" ? "com.openai.chat" : "com.google.antigravity")
        let fields = [state, String(Date().timeIntervalSince1970), cwd, title, "s", "-", app, note, agent]
        let line = fields.map { String($0.replacingOccurrences(of: "\t", with: " ").replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ").prefix(500)) }.joined(separator: "\t") + "\n"
        try? Data(line.utf8).write(to: target, options: .atomic)
    }
}
