import AppKit
import DeskArt
import DeskCore
import Carbon.HIToolbox
import SwiftUI

// MARK: - 設定檔

// ~/.deskmates/config.json（沒有就全用預設；範例在 repo 的 config.example.json）。
// 第一次打開時島上長出設定卡，改了就存、馬上生效；之後從分頁最右邊的齒輪進去改
struct Config: Codable, Equatable {
    var layout: [[String]]? = nil             // 版面：一頁一個陣列，裡面是那一頁放的元素、照順序。能放的：music clock battery ai tray shot wallpaper pomodoro git mates
    var pages: [String]? = nil                // 以前的寫法（分頁一排 pages／tabs、主頁的小卡一排 home）：還讀得懂，改版面時換成 layout
    var tabs: [String]? = nil
    var home: [String]? = nil
    var gitRoots: [String]? = nil             // Git 分頁掃哪些資料夾底下一層的 repo
    var gitApp: String? = nil                 // 點 repo 用什麼開（app 名字；沒裝就在 Finder 打開）
    var hotkey: String? = nil                 // 打開／收起卡片的快捷鍵，例："ctrl+option+space"、"cmd+shift+k"；"" 關掉
    var screenshotsToTray: Bool? = nil        // 截圖自動放進托盤
    var clipboardHistory: Int? = nil          // 托盤記最近幾段複製的文字；0 關掉
    var pomodoroQuiet: Bool? = nil            // 專注中小人站著不亂跑
    var rememberTabMinutes: Double? = nil     // 收起來幾分鐘內再打開，停在上次的分頁
    var language: String? = nil               // "zh"、"en"；不寫＝跟系統（系統第一個語言是中文就中文）
    var islandStyle: String? = nil            // 沒有瀏海的螢幕自己畫哪種：「island」浮起來的膠囊（預設）、「notch」貼著頂端
    var islandScreen: String? = nil           // 島放哪個螢幕：沒寫＝有瀏海那台（沒有就主螢幕）、「main」主螢幕、「mouse」跟著滑鼠
    var theme: String? = nil                  // 主題色：amber（預設）、rose、sky、mint、violet、mono，或自己調的 "#rrggbb"
    var name: String? = nil                   // 你的名字（房間裡你頭上那塊牌子）；不寫＝「你」
    var clockMate: String? = nil              // 時間旁邊放誰：不寫＝你的角色、居民的 id、"none" 不放（在時間那格按右鍵選）

    static let file = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".deskmates/config.json")
    static var shared: Config { ConfigStore.shared.c }
    static let allElements = ["music", "clock", "battery", "ai", "tray", "shot", "wallpaper", "pomodoro", "git", "mates"]

    /// 每一頁放什麼。每個元素只放一個地方（重複的留第一個）；沒有 layout 的舊設定照 pages、home 換過來
    var pageLists: [[String]] {
        var seen = Set<String>()
        func clean(_ l: [String]) -> [String] { l.filter { Config.allElements.contains($0) && seen.insert($0).inserted } }
        var out: [[String]] = []
        if let layout {
            for l in layout { out.append(clean(l)) }
        } else {
            var names = pages ?? tabs.map { $0 + ["mates"] } ?? ["home", "tray", "wallpaper", "pomodoro", "git", "mates"]
            if !names.contains("home") { names.insert("home", at: 0) }
            var first = clean(home ?? ["music", "clock", "battery", "ai"])      // 以前的主頁先拿：兩邊都有的（托盤…）留在主頁
            if !first.contains(where: { $0 != "music" }) { first += clean(["clock"]) }
            for n in names { out.append(n == "home" ? first : clean([n])); if n == "home" { first = [] } }
            if !out.contains(where: { $0.contains("shot") }), let i = out.firstIndex(where: { $0.contains("tray") }) { out[i] += clean(["shot"]) }   // 截圖跟托盤同一頁
        }
        out.removeAll { $0.isEmpty }
        return out.isEmpty ? [["clock"]] : out
    }
    var gitFolders: [URL] {
        (gitRoots ?? ["~/Documents/GitHub"]).map { URL(fileURLWithPath: NSString(string: $0).expandingTildeInPath) }
    }
}

// 設定：讀一次，改了寫回檔案並通知大家（快捷鍵、截圖、剪貼簿跟著開關）
final class ConfigStore: ObservableObject {
    static let shared = ConfigStore()
    @Published private(set) var c: Config
    @Published private(set) var pages: [LayoutPage] = []      // 版面：一頁一頁，每頁放哪些元素（Layout.swift）
    private var lastPage = 0
    let firstRun: Bool                        // 打開時還沒有設定檔：島上長出設定卡
    private(set) var broken = false           // 設定檔讀不懂：不存（不把使用者寫的蓋成預設）
    var onChange: () -> Void = {}

    private init() {
        if let d = try? Data(contentsOf: Config.file) {
            firstRun = false
            do { c = try JSONDecoder().decode(Config.self, from: d) } catch {
                NSLog("Deskmates: config.json 讀不懂，全用預設：\(error)")
                c = Config()
                broken = true
            }
        } else {
            c = Config()
            firstRun = true
        }
        // 截圖是後來才有的：自己排過版面的，第一次放進托盤那一頁（沒有托盤就自己一頁），之後拿掉就不再放回去
        if !UserDefaults.standard.bool(forKey: "shotPlaced") {
            if var l = c.layout, !l.contains(where: { $0.contains("shot") }) {
                let room = CardLayout.width - CardLayout.pad * 2
                if let i = l.firstIndex(where: { $0.contains("tray") }), Element.need(l[i] + ["shot"]) <= room { l[i].append("shot") } else { l.append(["shot"]) }
                c.layout = l
                save()
            }
            UserDefaults.standard.set(true, forKey: "shotPlaced")
        }
        pages = c.pageLists.map { LayoutPage(id: newPageID(), items: $0) }
        Words.english = Lang.english(c)
    }

    func update(_ f: (inout Config) -> Void) {
        var n = c
        f(&n)
        let renamed = n.name != c.name
        if n != c { c = n }
        Words.english = Lang.english(c)       // 引擎那邊的字（物品名、提示、角色說的話）跟著換
        if renamed { DeskmatesLink.applyName(c.name) }      // 名字真的改了才寫進存檔（不然改別的設定會把另一台改的名字蓋回去）
        save()
        onChange()
    }

    /// 按著拖在調的（主題色）：畫面先跟著換；放開再 update 一次才存檔、通知
    func preview(_ f: (inout Config) -> Void) {
        var n = c
        f(&n)
        if n != c { c = n }
    }

    func save() {
        guard !broken else { return }
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let d = try? enc.encode(c) else { return }
        try? FileManager.default.createDirectory(at: Config.file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? d.write(to: Config.file, options: .atomic)
    }

    // 版面（Layout.swift 的編輯）：整份照新的存。空的頁不留；一頁都沒有就不存
    func newPageID() -> Int { lastPage += 1; return lastPage }
    func setLayout(_ list: [LayoutPage]) {
        let list = list.filter { !$0.items.isEmpty }
        guard !list.isEmpty, list != pages else { return }
        pages = list
        update { $0.layout = list.map(\.items); $0.pages = nil; $0.tabs = nil; $0.home = nil }
    }
}

// MARK: - 語言

/// 介面字：中文、英文各一份，照設定檔的 language（不寫跟系統）
enum Lang {
    static var en: Bool { english(Config.shared) }
    static func english(_ c: Config) -> Bool {
        switch c.language?.lowercased() {
        case "en"?: return true
        case "zh"?: return false
        default: return !(Locale.preferredLanguages.first ?? "en").hasPrefix("zh")
        }
    }
    /// 日期、時間照介面的語言寫：跟系統同一種就用系統的（12／24 小時照系統），不同才換
    static var locale: Locale {
        let sys = Locale.autoupdatingCurrent
        let zh = sys.language.languageCode?.identifier == "zh"
        return en == !zh ? sys : Locale(identifier: en ? "en_US" : "zh_Hant_TW")
    }
}
func L(_ zh: String, _ en: @autoclosure () -> String) -> String { Lang.en ? en() : zh }

// MARK: - Git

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

// Git 分頁：每個 repo 一列，有改動、沒推的在前面；點一下用 GitHub Desktop 打開
struct GitPage: View {
    @ObservedObject var git: GitWatch
    var columns = 2           // 窄的時候排一欄

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "arrow.triangle.branch").foregroundStyle(Palette.accentDeep)
                Text(header).foregroundStyle(Palette.dim)
                Spacer()
                Button { git.refresh(force: true) } label: { Image(systemName: "arrow.clockwise") }
                    .buttonStyle(PressScale())
                    .foregroundStyle(.white.opacity(0.7))
                    .help(L("重新讀", "Refresh"))
            }
            .font(.system(size: 13, weight: .semibold, design: .rounded))
            if git.repos.isEmpty {
                Text(git.loaded ? L("找不到 repo（設定檔的 gitRoots）", "No repos found (gitRoots in config.json)") : L("讀取中…", "Loading…"))
                    .font(.system(size: 15, design: .rounded))
                    .foregroundStyle(Palette.dim)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: columns), spacing: 6) {
                        ForEach(git.repos) { row($0) }
                    }
                }
            }
        }
        .onAppear { git.refresh(force: true) }
    }

    private var header: String {
        let d = git.dirtyCount
        return d == 0 ? L("Git：全部乾淨", "Git: all clean") : L("Git：\(d) 個 repo 有東西", "Git: \(d) repo\(d == 1 ? "" : "s") with changes")
    }

    private func row(_ r: RepoStatus) -> some View {
        Button { GitWatch.open(r) } label: {
            HStack(spacing: 8) {
                Circle().fill(r.ahead > 0 ? Palette.orange : r.changed > 0 ? Palette.yellow : Palette.green.opacity(0.6))
                    .frame(width: 8, height: 8)
                Text(r.name).foregroundStyle(r.dirty ? .white : .white.opacity(0.55)).lineLimit(1)
                Text(r.branch).foregroundStyle(Palette.dim).lineLimit(1)
                Spacer(minLength: 4)
                if r.changed > 0 { Text(L("\(r.changed) 改動", "\(r.changed) changed")).foregroundStyle(Palette.yellow) }
                if r.ahead > 0 { Text("↑\(r.ahead)").foregroundStyle(Palette.orange) }
                if r.behind > 0 { Text("↓\(r.behind)").foregroundStyle(Palette.dim) }
            }
            .font(.system(size: 13, weight: .medium, design: .rounded))
            .padding(.horizontal, 10)
            .frame(height: 28)
            .background(Plate(radius: 9))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressScale(to: 0.985))
        .hoverGlow("git." + r.id, RoundedRectangle(cornerRadius: 9, style: .continuous))
        .contextMenu {
            Button(L("在 Finder 顯示", "Show in Finder")) { NSWorkspace.shared.activateFileViewerSelecting([r.url]) }
            Button(L("在終端機打開", "Open in Terminal")) {
                let app = ["com.mitchellh.ghostty", "com.apple.Terminal"].lazy.compactMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }.first
                if let app { NSWorkspace.shared.open([r.url], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration()) }
            }
        }
        .help(r.id)
    }
}

// MARK: - 剪貼簿紀錄

// 最近複製的幾段文字（只放記憶體、不存檔；密碼管理員標成機密的不記）
final class ClipHistory: ObservableObject {
    @Published private(set) var items: [String] = []
    @Published var copied: String?            // 剛點的那段（打勾一下下）
    private var count = NSPasteboard.general.changeCount
    private var timer: Timer?
    private var selfSet = -1
    var limit: Int { max(0, Config.shared.clipboardHistory ?? 8) }

    /// 照設定開或關（關掉時清空）
    func start() {
        if limit == 0 {
            timer?.invalidate()
            timer = nil
            items = []
            return
        }
        if items.count > limit { items.removeLast(items.count - limit) }
        guard timer == nil else { return }
        count = NSPasteboard.general.changeCount
        let t = Timer(timeInterval: 0.7, repeats: true) { [weak self] _ in self?.poll() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func poll() {
        let pb = NSPasteboard.general
        guard pb.changeCount != count else { return }
        count = pb.changeCount
        guard count != selfSet else { return }
        let secret = ["org.nspasteboard.ConcealedType", "org.nspasteboard.TransientType", "com.agilebits.onepassword"]
        if pb.types?.contains(where: { secret.contains($0.rawValue) }) ?? false { return }
        // 原樣記（縮排、前後空白都留著，點回去才一模一樣）；太大的不記
        guard let s = pb.string(forType: .string), !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, s.utf16.count <= 200_000 else { return }
        if SyncCode.normalize(s) != nil { return }      // 同步碼（從別台複製過來要貼的）：存檔的鑰匙，不記
        push(s)
    }

    private func push(_ s: String) {
        items.removeAll { $0 == s }
        items.insert(s, at: 0)
        if items.count > limit { items.removeLast(items.count - limit) }
    }

    /// 點一下：再複製一次（排到最前面）
    func copy(_ s: String) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(s, forType: .string)
        selfSet = pb.changeCount
        count = pb.changeCount
        push(s)
        copied = s
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in if self?.copied == s { self?.copied = nil } }
    }

    func clear() { items = [] }
}

struct ClipColumn: View {
    @ObservedObject var clips: ClipHistory

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "doc.on.clipboard").foregroundStyle(Palette.green)
                Text(L("剛剛複製的", "Recently copied")).foregroundStyle(Palette.dim)
                Spacer()
                if !clips.items.isEmpty {
                    Button(L("清空", "Clear")) { clips.clear() }.buttonStyle(PressScale()).foregroundStyle(.white.opacity(0.7))
                }
            }
            .font(.system(size: 13, weight: .semibold, design: .rounded))
            if clips.items.isEmpty {
                Text(L("複製的文字會出現在這裡，點一下再複製一次", "Text you copy shows up here. Click to copy it again"))
                    .font(.system(size: 13, design: .rounded))
                    .foregroundStyle(.white.opacity(0.45))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(clips.items, id: \.self) { s in
                            Button {
                                clips.copy(s)
                            } label: {
                                HStack {
                                    Text(String(s.trimmingCharacters(in: .whitespacesAndNewlines).prefix(200)).replacingOccurrences(of: "\n", with: " ⏎ "))
                                        .lineLimit(1)
                                        .foregroundStyle(.white.opacity(0.85))
                                    Spacer(minLength: 4)
                                    if clips.copied == s { Image(systemName: "checkmark").foregroundStyle(Palette.green).transition(Motion.pop) }
                                }
                                .font(.system(size: 12, design: .rounded))
                                .padding(.horizontal, 8)
                                .frame(height: 24)
                                .background(Plate(radius: 7))
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(PressScale(to: 0.985))
                            .hoverGlow("clip." + s, RoundedRectangle(cornerRadius: 7, style: .continuous))
                            .transition(Motion.pop)
                        }
                    }
                    .animation(Motion.snap, value: clips.copied)
                }
                .transition(.opacity)
            }
        }
        .animation(Motion.glide, value: clips.items)      // 掛在一直都在的這層：第一條進來、清空也有過場
    }
}

// MARK: - 截圖自動進托盤

// 系統截圖會標 kMDItemIsScreenCapture，用 Spotlight 找打開以後新拍的（不管存到哪、系統語言是什麼）
final class ScreenshotWatch {
    private let query = NSMetadataQuery()
    private var seen = Set<String>()
    private var started = Date()
    var found: ([URL]) -> Void = { _ in }

    private var running = false

    /// 照設定開或關
    func start() {
        let want = Config.shared.screenshotsToTray ?? true
        if !want, running { query.stop(); NotificationCenter.default.removeObserver(self); running = false }
        guard want, !running else { return }
        running = true
        started = Date()        // 從現在開始拍的才算（關著那段時間拍的不補進來）
        query.predicate = NSPredicate(format: "kMDItemIsScreenCapture == 1 AND kMDItemContentCreationDate > %@", started as NSDate)
        query.searchScopes = [NSMetadataQueryLocalComputerScope]
        NotificationCenter.default.addObserver(self, selector: #selector(update), name: .NSMetadataQueryDidUpdate, object: query)
        NotificationCenter.default.addObserver(self, selector: #selector(update), name: .NSMetadataQueryDidFinishGathering, object: query)
        query.start()
    }

    @objc private func update() {
        query.disableUpdates()
        defer { query.enableUpdates() }
        var fresh: [URL] = []
        for case let item as NSMetadataItem in query.results {
            guard let path = item.value(forAttribute: NSMetadataItemPathKey) as? String, !seen.contains(path) else { continue }
            seen.insert(path)
            fresh.append(URL(fileURLWithPath: path))
        }
        if !fresh.isEmpty { found(fresh) }
    }
}

// MARK: - 快捷鍵

// 全域快捷鍵（Carbon，不用輔助使用權限）
final class HotKey {
    private var ref: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private static var action: () -> Void = {}

    init?(_ spec: String, action: @escaping () -> Void) {
        guard let (code, mods) = Self.parse(spec) else {
            if !spec.isEmpty { NSLog("Deskmates: 快捷鍵看不懂：\(spec)") }
            return nil
        }
        Self.action = action
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        guard InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            DispatchQueue.main.async { HotKey.action() }
            return noErr
        }, 1, &type, nil, &handler) == noErr else { return nil }
        let id = EventHotKeyID(signature: OSType(0x4B4E4F54), id: 1)   // 'KNOT'
        guard RegisterEventHotKey(code, mods, id, GetApplicationEventTarget(), 0, &ref) == noErr else {
            // 接事件的那個由 deinit 拿掉（這裡回 nil 之後 deinit 還是會跑，自己先拿一次就變成拿兩次）
            NSLog("Deskmates: 快捷鍵 \(spec) 被別的程式用了")
            return nil
        }
    }

    deinit {
        if let ref { UnregisterEventHotKey(ref) }
        if let handler { RemoveEventHandler(handler) }
    }

    /// 錄快捷鍵：按下去的那一下換成設定檔的寫法（要有修飾鍵）
    static func spec(from e: NSEvent) -> String? {
        let f = e.modifierFlags.intersection(.deviceIndependentFlagsMask)
        var parts: [String] = []
        if f.contains(.control) { parts.append("ctrl") }
        if f.contains(.option) { parts.append("option") }
        if f.contains(.command) { parts.append("cmd") }
        if f.contains(.shift) { parts.append("shift") }
        guard !parts.isEmpty, parts != ["shift"] else { return nil }   // 只有 Shift 會吃掉平常打大寫
        // 照實體按鍵位置找名字（跟註冊時同一張表；不管現在是什麼輸入法、Shift 有沒有改字）
        guard let key = keyNames.first(where: { $0.value == Int(e.keyCode) })?.key else { return nil }
        return (parts + [key]).joined(separator: "+")
    }

    /// 給人看的樣子：⌃⌥Space
    static func pretty(_ spec: String) -> String {
        guard !spec.isEmpty else { return L("沒有", "None") }
        return spec.split(separator: "+").map { p -> String in
            switch p.lowercased() {
            case "ctrl", "control": return "⌃"
            case "opt", "option", "alt": return "⌥"
            case "cmd", "command": return "⌘"
            case "shift": return "⇧"
            case "space": return "Space"
            default: return p.uppercased()
            }
        }.joined()
    }

    private static func parse(_ spec: String) -> (UInt32, UInt32)? {
        let parts = spec.lowercased().split(separator: "+").map { $0.trimmingCharacters(in: .whitespaces) }
        guard let key = parts.last, !key.isEmpty else { return nil }
        var mods: UInt32 = 0
        for m in parts.dropLast() {
            switch m {
            case "ctrl", "control": mods |= UInt32(controlKey)
            case "opt", "option", "alt": mods |= UInt32(optionKey)
            case "cmd", "command": mods |= UInt32(cmdKey)
            case "shift": mods |= UInt32(shiftKey)
            default: return nil
            }
        }
        if let c = keyNames[key] { return (UInt32(c), mods) }
        return nil
    }

    // 設定檔裡的鍵名 → 實體按鍵位置（美式鍵盤的位置）
    private static let keyNames: [String: Int] = [
        "space": kVK_Space, "return": kVK_Return, "tab": kVK_Tab,
        "`": kVK_ANSI_Grave, "/": kVK_ANSI_Slash, ".": kVK_ANSI_Period, ",": kVK_ANSI_Comma,
        "a": kVK_ANSI_A, "b": kVK_ANSI_B, "c": kVK_ANSI_C, "d": kVK_ANSI_D, "e": kVK_ANSI_E, "f": kVK_ANSI_F, "g": kVK_ANSI_G,
        "h": kVK_ANSI_H, "i": kVK_ANSI_I, "j": kVK_ANSI_J, "k": kVK_ANSI_K, "l": kVK_ANSI_L, "m": kVK_ANSI_M, "n": kVK_ANSI_N,
        "o": kVK_ANSI_O, "p": kVK_ANSI_P, "q": kVK_ANSI_Q, "r": kVK_ANSI_R, "s": kVK_ANSI_S, "t": kVK_ANSI_T, "u": kVK_ANSI_U,
        "v": kVK_ANSI_V, "w": kVK_ANSI_W, "x": kVK_ANSI_X, "y": kVK_ANSI_Y, "z": kVK_ANSI_Z,
        "0": kVK_ANSI_0, "1": kVK_ANSI_1, "2": kVK_ANSI_2, "3": kVK_ANSI_3, "4": kVK_ANSI_4,
        "5": kVK_ANSI_5, "6": kVK_ANSI_6, "7": kVK_ANSI_7, "8": kVK_ANSI_8, "9": kVK_ANSI_9]
}

// MARK: - 音量

enum Volume {
    /// 調系統音量（step 正＝大聲）
    static func nudge(_ step: Int) {
        let src = "set volume output volume ((output volume of (get volume settings)) + (\(step)))"
        _ = MediaControl.osascript(["-e", src], timeout: 2)
    }
}
