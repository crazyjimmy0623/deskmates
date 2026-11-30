import AppKit
import CoreAudio
import Darwin
import SwiftUI

// Unity 在編譯、在 Play：問 Unity 的 com.unity.pipeline 套件開的本機伺服器（只聽 127.0.0.1，要帶它寫在專案
// Library/Pipeline/.unity-pipeline-port 裡的 token）。重新載入程式時伺服器會關掉、那個檔會刪掉，也算在編譯。
// Build 做完看 Editor.log 的「Build completed with a result of ...」。只在背景佇列上用
struct UnityStatus: Equatable {
    var running = false
    var compiling = false
    var playing = false
    var lost = false         // 伺服器太久沒回來，不知道在幹嘛（這時候不算「編譯好了」）
}

final class UnityWatch {
    private var descriptor: URL?           // 找到的 .unity-pipeline-port（重新載入時檔案暫時不見，路徑留著）
    private var nextScan = Date.distantPast
    private var seenPid: pid_t = 0         // 這個 pid 的伺服器回應過（之後不見＝在重新載入）
    private var lostSince: Date?           // 伺服器從什麼時候開始沒回應／不見（太久就不是重新載入，重找）
    private var descriptorPid: pid_t = 0   // 找到的那個檔是哪個 Unity 的
    private var last = UnityStatus()
    private var logOffset: UInt64?
    private var logFile: Int?              // Editor.log 的檔案編號：Unity 重開換新檔就從頭讀
    private let log = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/Unity/Editor.log")

    /// 現在的狀態，加上這次讀到的 build 結果（成功？、幾秒）
    func read() -> (UnityStatus, [(ok: Bool, seconds: Int)]) {
        let pids = NSRunningApplication.runningApplications(withBundleIdentifier: "com.unity3d.UnityEditor5.x").map(\.processIdentifier)
        guard !pids.isEmpty else {
            last = UnityStatus()
            seenPid = 0
            return (last, builds())
        }
        var s = UnityStatus(running: true)
        let d = findDescriptor(pids)
        if let d, let st = status(port: d.port, token: d.token) {
            lostSince = nil
            seenPid = d.pid
            s.compiling = (st["compiling"] as? Bool ?? false) || (st["domainReloadInProgress"] as? Bool ?? false)
            s.playing = (st["playMode"] as? String).map { $0 != "stopped" } ?? false
        } else if seenPid != 0 && pids.contains(seenPid) {
            let since = lostSince ?? Date()
            lostSince = since
            if Date().timeIntervalSince(since) < 180 {
                s.compiling = d == nil ? true : last.compiling   // 檔案不見＝在重新載入程式；沒回應＝在忙，維持上一次
                s.playing = last.playing
            } else {                             // 三分鐘都沒回來：不是在重新載入（套件關了、伺服器掛了），重找
                s.lost = true
                seenPid = 0
                descriptor = nil
                lostSince = nil
                nextScan = .distantPast
            }
        }
        last = s
        return (s, builds())
    }

    // 專案在 ~/Documents/GitHub 底下一兩層。檔案裡的 pid 要是現在開著的 Unity 才算（換專案、舊檔留著都不會卡住）
    private func findDescriptor(_ pids: [pid_t]) -> (pid: pid_t, port: Int, token: String)? {
        if let d = descriptor {
            if let r = parse(d, pids) { return r }
            // 檔案不見、那個 Unity 還開著：在重新載入，等它回來；不然（關掉換專案、舊檔）重找
            if !FileManager.default.fileExists(atPath: d.path) && pids.contains(descriptorPid) { return nil }
            descriptor = nil
            nextScan = .distantPast
        }
        guard Date() >= nextScan else { return nil }
        nextScan = Date().addingTimeInterval(30)
        let fm = FileManager.default
        let root = fm.homeDirectoryForCurrentUser.appendingPathComponent("Documents/GitHub")
        var dirs = (try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        dirs += dirs.flatMap { (try? fm.contentsOfDirectory(at: $0, includingPropertiesForKeys: nil)) ?? [] }
        for d in dirs {
            let f = d.appendingPathComponent("Library/Pipeline/.unity-pipeline-port")
            if let r = parse(f, pids) { descriptor = f; descriptorPid = r.pid; return r }
        }
        return nil
    }

    private func parse(_ f: URL, _ pids: [pid_t]) -> (pid: pid_t, port: Int, token: String)? {
        guard let data = try? Data(contentsOf: f),
              let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let n = j["pid"] as? Int, let pid = pid_t(exactly: n), pids.contains(pid),
              let port = j["port"] as? Int, let token = j["evalToken"] as? String else { return nil }
        return (pid, port, token)
    }

    private func status(port: Int, token: String) -> [String: Any]? {
        guard let url = URL(string: "http://127.0.0.1:\(port)/api/editor_status") else { return nil }
        var req = URLRequest(url: url, timeoutInterval: 1.5)
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        final class Box: @unchecked Sendable { let lock = NSLock(); var value: [String: Any]? }
        let box = Box(), sem = DispatchSemaphore(value: 0)
        let task = URLSession.shared.dataTask(with: req) { data, resp, _ in
            if (resp as? HTTPURLResponse)?.statusCode == 200, let data,
               let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                box.lock.lock(); box.value = j; box.lock.unlock()
            }
            sem.signal()
        }
        task.resume()
        if sem.wait(timeout: .now() + 2) == .timedOut { task.cancel(); return nil }
        box.lock.lock(); defer { box.lock.unlock() }
        return box.value
    }

    private static let buildLine = try! NSRegularExpression(pattern: "Build completed with a result of '(\\w+)' in (\\d+) seconds")

    // Editor.log 新長出來、已經寫完整的幾行裡的 build 結果；第一次只記位置，不重播以前的
    private func builds() -> [(ok: Bool, seconds: Int)] {
        let id = (try? FileManager.default.attributesOfItem(atPath: log.path))?[.systemFileNumber] as? Int
        guard let fh = try? FileHandle(forReadingFrom: log) else { return [] }
        defer { try? fh.close() }
        let size = (try? fh.seekToEnd()) ?? 0
        if id != logFile { logOffset = logFile == nil ? size : 0; logFile = id }   // 第一次跳到最後；換新檔從頭
        guard var from = logOffset else { logOffset = size; return [] }
        if size < from { from = 0 }
        if size - from > 4_000_000 { from = size - 4_000_000 }
        guard size > from else { logOffset = size; return [] }
        try? fh.seek(toOffset: from)
        guard let data = try? fh.read(upToCount: Int(size - from)), let nl = data.lastIndex(of: 0x0A) else { return [] }
        logOffset = from + UInt64(nl - data.startIndex + 1)    // 最後沒寫完的那行下次再讀
        let text = String(decoding: data[data.startIndex...nl], as: UTF8.self)
        var out: [(Bool, Int)] = []
        for m in Self.buildLine.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            guard let r1 = Range(m.range(at: 1), in: text), let r2 = Range(m.range(at: 2), in: text) else { continue }
            out.append((text[r1] == "Succeeded", Int(text[r2]) ?? 0))
        }
        return out
    }
}
