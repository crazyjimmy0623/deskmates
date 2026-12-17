import Foundation

/// 有新版本的提示。Mac 版不會自己更新：沒有付費的 Apple 開發者簽名，系統把每個新版本都當成另一個 App
/// （權限要重給），所以只說一聲、給下載鍵（Windows 的自動更新在 src/main/updater.js）。
/// 打開一分鐘後問一次 GitHub 最新的 Release，之後每 6 小時一次。比自己新、又有 Mac 的 dmg 才算：
/// 島上說一次（每個版本只說一次），設定 › 資料管理 一直顯示到更新為止。只送這一個請求，不帶你的任何資料
final class UpdateCheck: ObservableObject {
    static let shared = UpdateCheck()

    struct Release: Equatable {
        let version: String
        let page: URL       // Release 頁：更新內容
        let dmg: URL        // 直接下載
    }

    @Published private(set) var newer: Release?
    private var timer: Timer?
    private static let api = URL(string: "https://api.github.com/repos/crazyjimmy0623/deskmates/releases/latest")!
    private static let announcedKey = "updateAnnounced"

    static var current: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    /// announce：第一次發現某個新版本時叫一次（島上說話）
    func start(announce: @escaping (String) -> Void) {
        guard timer == nil else { return }
        let check = { [weak self] in self?.check(announce: announce) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 60) { check() }
        timer = Timer.scheduledTimer(withTimeInterval: 6 * 60 * 60, repeats: true) { _ in check() }
    }

    private func check(announce: @escaping (String) -> Void) {
        var req = URLRequest(url: Self.api, timeoutInterval: 20)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("Deskmates/\(Self.current)", forHTTPHeaderField: "User-Agent")   // GitHub 要有 User-Agent
        URLSession.shared.dataTask(with: req) { [weak self] data, resp, _ in
            guard let self, let data, (resp as? HTTPURLResponse)?.statusCode == 200,
                  let found = Self.parse(data), Self.isNewer(found.version, than: Self.current) else { return }
            DispatchQueue.main.async {
                self.newer = found
                let d = UserDefaults.standard
                if d.string(forKey: Self.announcedKey) != found.version {
                    d.set(found.version, forKey: Self.announcedKey)
                    announce(found.version)
                }
            }
        }.resume()
    }

    /// GitHub 的 releases/latest（已經不含草稿和預覽版）：版本、Release 頁、Mac 的 dmg。沒有 dmg（只發 Windows 的那種）就不算
    static func parse(_ data: Data) -> Release? {
        guard let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tag = o["tag_name"] as? String,
              let page = (o["html_url"] as? String).flatMap(URL.init(string:)),
              let assets = o["assets"] as? [[String: Any]],
              let dmg = assets.first(where: { ($0["name"] as? String)?.hasSuffix("-mac.dmg") == true })?["browser_download_url"] as? String,
              let dmgURL = URL(string: dmg) else { return nil }
        let version = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
        return Release(version: version, page: page, dmg: dmgURL)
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
}
