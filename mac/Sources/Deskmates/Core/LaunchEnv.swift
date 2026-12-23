import Foundation

/// 從終端機或 AI 工具裡打開 Deskmates 時，那邊的環境變數會跟著進來，再傳給 Deskmates 打開的每個 App。
/// 例如 CLAUDECODE：終端機的設定看到它，會以為自己在 Claude Code 裡面，跳過開機畫面。
/// 一啟動就拿掉這些「我在哪裡面」的記號。從 Dock、Finder、登入時打開的本來就沒有
enum LaunchEnv {
    private static let names: Set<String> = [
        "CLAUDECODE", "CLAUDE_PID", "CLAUDE_EFFORT", "AI_AGENT",
        "TERM", "TERMINFO", "TERM_PROGRAM", "TERM_PROGRAM_VERSION", "TERM_SESSION_ID", "COLORTERM", "SHLVL",
        "LC_TERMINAL", "LC_TERMINAL_VERSION", "TMUX", "TMUX_PANE", "STY",
    ]
    private static let families = ["CLAUDE_CODE_", "GHOSTTY_", "ITERM_", "WARP_", "WEZTERM_", "KITTY_", "ALACRITTY_", "VSCODE_"]

    /// 這次要拿掉哪些。沒有 TERM 也沒有 CLAUDECODE＝不是從那些地方打開的，一個都不動（可能是使用者自己設給所有 App 的）
    static func markers(in env: [String: String]) -> [String] {
        guard env["TERM"] != nil || env["CLAUDECODE"] != nil else { return [] }
        return env.keys.filter { k in names.contains(k) || families.contains { k.hasPrefix($0) } }.sorted()
    }

    static func clean() { for k in markers(in: ProcessInfo.processInfo.environment) { unsetenv(k) } }
}
