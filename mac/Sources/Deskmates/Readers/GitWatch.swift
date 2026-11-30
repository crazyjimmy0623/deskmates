import AppKit
import DeskArt
import DeskCore
import Carbon.HIToolbox
import SwiftUI

struct RepoStatus: Identifiable, Equatable {
    let id: String             // 路徑
    let name: String
    let branch: String
    let changed: Int           // 沒 commit 的檔案數
    let ahead: Int             // 還沒推的 commit 數
    let behind: Int
    var url: URL { URL(fileURLWithPath: id) }
    var dirty: Bool { changed > 0 || ahead > 0 }
}

final class GitWatch: ObservableObject {
    @Published private(set) var repos: [RepoStatus] = []
    @Published private(set) var loaded = false
    private let queue = DispatchQueue(label: "com.crazyjimmy0623.deskmates.git", qos: .utility)
    private var reading = false
    private var last = Date.distantPast

    var dirtyCount: Int { repos.filter(\.dirty).count }

    /// force＝打開 Git 分頁時馬上讀；不然 60 秒一次
    func refresh(force: Bool = false) {
        guard !reading, force || Date().timeIntervalSince(last) > 60 else { return }
        reading = true
        last = Date()
        let roots = Config.shared.gitFolders
        queue.async { [weak self] in
            let list = Self.scan(roots)
            DispatchQueue.main.async {
                guard let self else { return }
                self.reading = false
                self.loaded = true
                if list != self.repos { self.repos = list }
            }
        }
    }

    private static func scan(_ roots: [URL]) -> [RepoStatus] {
        let fm = FileManager.default
        var out: [RepoStatus] = []
        for root in roots {
            guard let names = try? fm.contentsOfDirectory(atPath: root.path) else { continue }
            for n in names.sorted() where !n.hasPrefix(".") {
                let dir = root.appendingPathComponent(n)
                guard fm.fileExists(atPath: dir.appendingPathComponent(".git").path) else { continue }
                if let r = status(dir) { out.append(r) }
            }
        }
        // 有改動、沒推的排前面；再照名字
        // 有東西的全列；乾淨的最多 40 個
        let byName = { (a: RepoStatus, b: RepoStatus) in a.name.lowercased() < b.name.lowercased() }
        return out.filter(\.dirty).sorted(by: byName) + out.filter { !$0.dirty }.sorted(by: byName).prefix(40)
    }

    private static func status(_ dir: URL) -> RepoStatus? {
        guard let out = run(["git", "-C", dir.path, "status", "--porcelain=v1", "-b", "--untracked-files=normal"]) else { return nil }
        var lines = out.split(separator: "\n", omittingEmptySubsequences: true)
        guard let head = lines.first, head.hasPrefix("## ") else { return nil }
        lines.removeFirst()
        // ## main...origin/main [ahead 2, behind 1]
        let h = head.dropFirst(3)
        let local = h.range(of: "...").map { h[..<$0.lowerBound] } ?? h.split(separator: " [", maxSplits: 1).first ?? h
        let branch = String(local).replacingOccurrences(of: "No commits yet on ", with: "")
        func num(_ key: String) -> Int {
            guard let r = h.range(of: key + " ") else { return 0 }
            return Int(h[r.upperBound...].prefix { $0.isNumber }) ?? 0
        }
        return RepoStatus(id: dir.path, name: dir.lastPathComponent, branch: branch.trimmingCharacters(in: .whitespaces),
                          changed: lines.count, ahead: num("ahead"), behind: num("behind"))
    }

    private static func run(_ args: [String]) -> String? {
        let p = Process(), pipe = Pipe()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        p.arguments = args
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        p.environment = ["PATH": "/usr/bin:/bin:/opt/homebrew/bin:/usr/local/bin", "GIT_OPTIONAL_LOCKS": "0", "HOME": NSHomeDirectory()]
        do { try p.run() } catch { return nil }
        let guardWork = DispatchWorkItem { if p.isRunning { p.terminate() } }   // 卡住（網路磁碟）5 秒就砍
        DispatchQueue.global().asyncAfter(deadline: .now() + 5, execute: guardWork)
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        guardWork.cancel()
        return p.terminationReason == .exit && p.terminationStatus == 0 ? String(decoding: data, as: UTF8.self) : nil
    }

    /// 照名字找 app（設定檔 gitApp 寫的是名字，像 "GitHub Desktop"；也接受 bundle id、整條路徑）
    private static func appURL(named name: String) -> URL? {
        let fm = FileManager.default
        if name.hasPrefix("/") { return fm.fileExists(atPath: name) ? URL(fileURLWithPath: name) : nil }
        if let u = NSWorkspace.shared.urlForApplication(withBundleIdentifier: name) { return u }
        let file = name.hasSuffix(".app") ? name : name + ".app"
        var dirs = ["/Applications", NSHomeDirectory() + "/Applications", "/System/Applications", "/System/Applications/Utilities", "/Applications/Utilities"]
        dirs += ((try? fm.contentsOfDirectory(atPath: "/Applications")) ?? []).filter { !$0.hasSuffix(".app") }.map { "/Applications/" + $0 }   // Setapp 那種再包一層的
        return dirs.map { URL(fileURLWithPath: $0).appendingPathComponent(file) }.first { fm.fileExists(atPath: $0.path) }
    }

    static func open(_ r: RepoStatus) {
        let name = Config.shared.gitApp ?? "GitHub Desktop"
        if let app = appURL(named: name) {
            NSWorkspace.shared.open([r.url], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
        } else {
            NSWorkspace.shared.open(r.url)
        }
    }
}
