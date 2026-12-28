import AppKit

/// 有新版本：先在背景下載好，島拉長了說一聲（Island/IslandUpdate.swift），按一下就換上新版、重新啟動
///（Windows 在 src/main/updater.js，做法一樣）。打開一分鐘後問一次 GitHub 最新的 Release，之後每 6 小時一次；
/// 只有這個請求和下載，不帶你的任何資料。
///
/// 換得上去的條件：下載的那份跟現在這份是同一張憑證簽的（UpdateInstall.genuine）、App 放在改得動的地方。
/// 不符合（自己編的、從 dmg 直接打開的）就給下載鍵，照以前那樣自己換
final class UpdateCheck: ObservableObject {
    static let shared = UpdateCheck()

    struct Release: Equatable {
        let version: String
        let page: URL       // Release 頁：更新內容
        let dmg: URL        // 自己下載的那份
        var zip: URL?       // 自己換上去的那份
        var sha256: String? // GitHub 算好的（zip 的）
    }

    enum Stage: Equatable {
        case none
        case found              // 有新的，還沒下載到（用手機熱點、斷線）：按了才下載
        case ready              // 下載好、核對過了：按了馬上換
        case manual             // 這份換不了自己：給下載鍵
        case working(Double?)   // 按了：下載到哪（nil＝正在換）
        case failed             // 沒換成：給下載鍵
    }

    @Published private(set) var newer: Release?
    @Published private(set) var stage = Stage.none
    /// 剛更新完重新啟動的：現在是哪一版（島上說一次就清掉）
    private(set) var updated: String?

    private var timer: Timer?
    private var fetching = false
    private var progress: NSKeyValueObservation?
    // 除錯：DESKMATES_UPDATE_API＝問別的地方（自己電腦上的假 Release），三秒後就問。下載的一樣要過簽名那關
    private static let test = ProcessInfo.processInfo.environment["DESKMATES_UPDATE_API"].flatMap(URL.init(string:))
    private static let api = test ?? URL(string: "https://api.github.com/repos/crazyjimmy0623/deskmates/releases/latest")!
    private static let fromKey = "updatedFrom", laterKey = "updateLater", laterAtKey = "updateLaterAt", announcedKey = "updateAnnounced"

    static var testing: Bool { test != nil }
    static var current: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }
    static func notes(_ version: String) -> URL { URL(string: "https://github.com/crazyjimmy0623/deskmates/releases/tag/v\(version)")! }

    init() {
        let d = UserDefaults.standard
        if let from = d.string(forKey: Self.fromKey) {
            d.removeObject(forKey: Self.fromKey)
            if Self.isNewer(Self.current, than: from) { updated = Self.current }
        }
    }

    func start() {
        guard timer == nil else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + (Self.test == nil ? 60 : 3)) { [weak self] in self?.check() }
        timer = Timer.scheduledTimer(withTimeInterval: 6 * 60 * 60, repeats: true) { [weak self] _ in self?.check() }
    }

    func shownUpdated() { updated = nil }
    /// 只能自己下載、自己換
    var byHand: Bool { stage == .manual || stage == .failed }

    // ---- 島要不要說 ----

    /// 第一次看到這個版本（島拉長說一次；之後時間旁邊留一個小圖示）
    var fresh: Bool { newer.map { said != $0.version && UserDefaults.standard.string(forKey: Self.announcedKey) != $0.version } ?? false }
    func announced() {
        said = newer?.version
        if Self.pretend == nil { UserDefaults.standard.set(said, forKey: Self.announcedKey) }
    }
    private var said: String?

    /// 按了「晚點」：這個版本一天內島上不提（設定 › 資料管理 還在）
    var snoozed: Bool {
        let d = UserDefaults.standard
        guard let v = newer?.version, d.string(forKey: Self.laterKey) == v else { return false }
        return abs(Date().timeIntervalSince1970 - d.double(forKey: Self.laterAtKey)) < 24 * 60 * 60
    }
    func later() {
        guard let v = newer?.version else { return }
        UserDefaults.standard.set(v, forKey: Self.laterKey)
        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: Self.laterAtKey)
        objectWillChange.send()
    }

    // ---- 按下去 ----

    /// 更新並重新啟動；換不了自己的那種打開下載
    func go() {
        guard let r = newer else { return }
        switch stage {
        case .ready: install(r)
        case .found:
            stage = .working(0)
            fetch(r, asked: true)
        case .manual, .failed: NSWorkspace.shared.open(r.dmg)
        case .none, .working: break
        }
    }

    private func install(_ r: Release) {
        stage = .working(nil)
        let app = Bundle.main.bundleURL
        DispatchQueue.global(qos: .userInitiated).async {
            let why = Result { try UpdateInstall.swap(UpdateInstall.app(r.version), into: app, version: r.version) }
            DispatchQueue.main.async {
                do {
                    try why.get()
                    UserDefaults.standard.set(Self.current, forKey: Self.fromKey)
                    try AppMaintenance.scheduleRestart()
                    NSApp.terminate(nil)        // 存檔、最後一次同步照平常結束時做
                } catch {
                    UserDefaults.standard.removeObject(forKey: Self.fromKey)
                    NSLog("Deskmates: 更新沒換成：\(error)")
                    self.stage = .failed
                }
            }
        }
    }

    // ---- 問、下載 ----

    private func check() {
        if case .working = stage { return }
        var req = URLRequest(url: Self.api, timeoutInterval: 20)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("Deskmates/\(Self.current)", forHTTPHeaderField: "User-Agent")   // GitHub 要有 User-Agent
        URLSession.shared.dataTask(with: req) { [weak self] data, resp, _ in
            guard let self, let data, (resp as? HTTPURLResponse)?.statusCode == 200,
                  let found = Self.parse(data), Self.isNewer(found.version, than: Self.current) else { return }
            DispatchQueue.main.async { self.saw(found) }
        }.resume()
    }

    private func saw(_ r: Release) {
        if case .working = stage { return }
        if newer != r { newer = r; stage = .none }
        guard stage == .none || stage == .found else { return }
        guard r.zip != nil, UpdateInstall.canReplace(Bundle.main.bundleURL), UpdateInstall.signedForGood else { stage = .manual; return }
        fetch(r, asked: false)
    }

    /// 下載、解開、核對。asked＝你按了才下載的：用什麼網路都下載，好了直接換；背景的只在一般網路下載
    private func fetch(_ r: Release, asked: Bool) {
        guard !fetching, let zip = r.zip else { return }
        fetching = true
        let done = { [weak self] (stage: Stage) in
            DispatchQueue.main.async {
                guard let self else { return }
                self.fetching = false
                self.progress = nil
                guard self.newer == r else { return }       // 下載途中又出了更新的：下次問再說
                self.stage = stage
                if asked, stage == .ready { self.install(r) }
            }
        }
        DispatchQueue.global(qos: .utility).async {
            UpdateInstall.tidy(keep: r.version)
            if UpdateInstall.genuine(UpdateInstall.app(r.version), version: r.version) { done(.ready); return }     // 上次就下載好了
            let c = URLSessionConfiguration.ephemeral
            c.allowsExpensiveNetworkAccess = asked
            c.allowsConstrainedNetworkAccess = asked
            let session = URLSession(configuration: c)
            let task = session.downloadTask(with: zip) { file, resp, _ in
                guard let file, (resp as? HTTPURLResponse)?.statusCode == 200 else { done(asked ? .failed : .found); return }
                do {
                    try UpdateInstall.unpack(file, sha256: r.sha256, version: r.version)
                    done(.ready)
                } catch {
                    NSLog("Deskmates: 下載的新版不能用：\(error)")
                    done(asked ? .failed : .manual)
                }
            }
            if asked {
                DispatchQueue.main.async {
                    self.progress = task.progress.observe(\.fractionCompleted) { p, _ in
                        let v = p.fractionCompleted
                        DispatchQueue.main.async { if case .working(let was?) = self.stage, v - was > 0.01 { self.stage = .working(v) } }
                    }
                }
            }
            task.resume()
            session.finishTasksAndInvalidate()
        }
    }

    /// GitHub 的 releases/latest（已經不含草稿和預覽版）：版本、Release 頁、Mac 的 dmg 和 zip。沒有 dmg（只發 Windows 的那種）就不算
    static func parse(_ data: Data) -> Release? {
        guard let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tag = o["tag_name"] as? String,
              let page = (o["html_url"] as? String).flatMap(URL.init(string:)),
              let assets = o["assets"] as? [[String: Any]] else { return nil }
        func asset(_ end: String) -> [String: Any]? { assets.first { ($0["name"] as? String)?.hasSuffix(end) == true } }
        func link(_ a: [String: Any]?) -> URL? { (a?["browser_download_url"] as? String).flatMap(URL.init(string:)) }
        guard let dmg = link(asset("-mac.dmg")) else { return nil }
        let version = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
        let zip = asset("-mac.zip"), digest = zip?["digest"] as? String
        // 版本會變成資料夾的名字：只收數字和點
        let plain = !version.isEmpty && version.allSatisfy { $0.isASCII && ($0.isNumber || $0 == ".") } && !version.contains("..")
        return Release(version: version, page: page, dmg: dmg, zip: plain ? link(zip) : nil,
                       sha256: digest.flatMap { $0.hasPrefix("sha256:") ? String($0.dropFirst(7)) : nil })
    }

    /// 0.1.10 比 0.1.9 新：一段一段比數字，少的那段當 0
    static func isNewer(_ a: String, than b: String) -> Bool {
        func parts(_ s: String) -> [Int] { s.split(separator: ".").map { Int($0.prefix { $0.isNumber }) ?? 0 } }
        let x = parts(a), y = parts(b)
        for i in 0..<max(x.count, y.count) {
            let p = i < x.count ? x[i] : 0, q = i < y.count ? y[i] : 0
            if p != q { return p > q }
        }
        return false
    }

    // ---- 除錯：DESKMATES_UPDATE=ready、found、manual、failed、working、done：假裝在那一步（按了不會真的換）----

    static let pretend = ProcessInfo.processInfo.environment["DESKMATES_UPDATE"]
    func startPretending(_ what: String) {
        newer = Release(version: "0.1.18", page: Self.notes("0.1.18"), dmg: Self.notes("0.1.18"))
        switch what {
        case "done": newer = nil; updated = "0.1.18"
        case "found": stage = .found
        case "manual": stage = .manual
        case "failed": stage = .failed
        case "working": stage = .working(0.62)
        default: stage = .ready
        }
        objectWillChange.send()
    }
}
