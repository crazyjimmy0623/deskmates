import AppKit
import IOKit.ps

// Claude Code 的 hooks 每個 session 寫一個檔：
// ~/.cache/claude-status/<session>，內容「狀態<TAB>時間<TAB>資料夾<TAB>在做什麼<TAB>來源<TAB>tty<TAB>app<TAB>在問什麼」，狀態是 working／waiting／done
// hook 在 repo 的 tools/claude-hooks/claude-status.sh
enum ClaudeState: Equatable {
    case waiting           // 等你回覆（最優先）
    case working
    case done              // 10 分鐘內做完的

    static let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".cache/claude-status")

    /// 每個 session：等你 → 做事中 → 剛做完，同狀態新的在前
    static func read(now: Date = Date(), in dir: URL = dir) -> [ClaudeSession] {
        let fm = FileManager.default
        guard let names = try? fm.contentsOfDirectory(atPath: dir.path) else { return [] }
        var list: [ClaudeSession] = []
        for n in names where !n.hasPrefix(".") {
            guard let s = try? String(contentsOf: dir.appendingPathComponent(n), encoding: .utf8) else { continue }
            let f = s.trimmingCharacters(in: .newlines).split(separator: "\t", omittingEmptySubsequences: false)
            guard f.count >= 2, let ts = Double(f[1]), ts.isFinite else { continue }
            let age = now.timeIntervalSince1970 - ts
            if age > 12 * 3600 || age < -60 { continue }    // 當掉沒收尾的 session、時間怪的
            let state: ClaudeState
            switch f[0] {
            case "working": state = .working
            case "waiting": state = .waiting
            case "done": if age < 600 { state = .done } else { continue }
            default: continue
            }
            // 在做什麼（session 標題）；舊格式沒有就用資料夾名
            let title = [3, 2].lazy.filter { $0 < f.count && !f[$0].isEmpty }.map { String(f[$0]) }.first ?? "Claude"
            let field = { (i: Int) in i < f.count && f[i] != "-" ? String(f[i]) : "" }
            list.append(ClaudeSession(id: n, title: title, state: state, since: Date(timeIntervalSince1970: ts),
                                      tty: field(5), app: field(6), note: field(7), agent: field(8), cwd: field(2)))
        }
        list.sort { ($0.rank, $1.since, $0.id) < ($1.rank, $0.since, $1.id) }   // 同狀態新的在前，再照檔名，順序不跳
        return list
    }
}

struct ClaudeSession: Equatable, Identifiable {
    let id: String
    let title: String          // 在做什麼
    let state: ClaudeState
    let since: Date            // 進到這個狀態的時間
    var tty = ""               // 跑在哪個終端機（/dev/ttys001），點清單時跳過去
    var app = ""               // 終端機 app 的 bundle id
    var note = ""              // 等你時在問什麼（Notification hook 的那句）
    var agent = ""             // 哪個 AI（Deskmates status 回報的；Claude 的 hook 不寫＝Claude）
    var cwd = ""               // 專案資料夾（Codex、Antigravity 寫整個路徑；Claude 的 hook 只寫名字）

    var rank: Int {
        switch state {
        case .waiting: return 0
        case .working: return 1
        case .done: return 2
        }
    }

    var label: String {
        switch state {
        case .waiting: return L("等你回覆", "waiting")
        case .working: return L("做事中", "working")
        case .done: return L("做完了", "done")
        }
    }
}
