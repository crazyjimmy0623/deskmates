import AppKit
import CoreAudio
import Darwin
import SwiftUI

/// 在跑、但沒有回報的 AI（codex exec、agy -p）
enum Reviewer { case gpt, gemini }

// 正在跑的 codex exec（GPT 複查）、agy -p（Gemini 複查，執行檔叫 antigravity）；同一種跑幾個都只算一隻。
// 讀不到程序清單回傳 nil（不要當成都跑完了）
enum AgentWatch {
    static func read() -> Set<Reviewer>? {
        let n = proc_listallpids(nil, 0)
        guard n > 0 else { return nil }
        var pids = [pid_t](repeating: 0, count: Int(n) + 64)
        let got = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size))   // 回傳的是幾個 pid
        guard got > 0 else { return nil }
        var out = Set<Reviewer>()
        var name = [CChar](repeating: 0, count: 256)
        for pid in pids.prefix(Int(got)) where pid > 0 {
            guard proc_name(pid, &name, UInt32(name.count)) > 0 else { continue }
            let s = String(cString: name)
            if s == "codex", !out.contains(.gpt), args(pid).dropFirst().prefix(12).contains("exec") {
                out.insert(.gpt)
            } else if s == "antigravity", !out.contains(.gemini), args(pid).contains("-p") {
                out.insert(.gemini)
            }
        }
        return out
    }

    // 別的程式的參數（KERN_PROCARGS2：argc、執行檔路徑、再來一個一個參數）
    private static func args(_ pid: pid_t) -> [String] {
        var mib = [CTL_KERN, KERN_PROCARGS2, pid]
        var size = 0
        guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > 8 else { return [] }
        var buf = [UInt8](repeating: 0, count: size)
        guard sysctl(&mib, 3, &buf, &size, nil, 0) == 0, size > 8 else { return [] }
        let argc = Int(buf.withUnsafeBytes { $0.load(as: Int32.self) })
        var i = 4
        while i < size && buf[i] != 0 { i += 1 }
        while i < size && buf[i] == 0 { i += 1 }
        var out: [String] = []
        while out.count < argc && i < size {
            let start = i
            while i < size && buf[i] != 0 { i += 1 }
            out.append(String(decoding: buf[start..<i], as: UTF8.self))
            i += 1
        }
        return out
    }
}
