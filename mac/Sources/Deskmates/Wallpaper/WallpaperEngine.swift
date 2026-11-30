import AppKit
import CryptoKit
import SwiftUI

// 桌布分頁的「Wallpaper Engine」：複製創意工坊網址後按一下 → 從 Steam 下載 → 影片直接加、網頁整包放進來、
// 場景用 tools/wallpaper 的 we_pkg.py＋we_scene.py 轉成循環影片再加（加完一樣自動做深度圖）。
// 要自己有買 Wallpaper Engine；場景還要 uv、ffmpeg。
// 下載用 DepotDownloader（開源，第一次自己從 GitHub 抓）。登入：第一次在卡片上出 QR 碼，用手機 Steam App 掃，
// 密碼不經過這個 app；之後 DepotDownloader 記得（-remember-password 存的是登入憑證，不是密碼）。
final class WEImport {
    static let shared = WEImport()
    private static let app = "431960", contentDepot = "431961"
    private static let ddVersion = "3.4.0"
    private let work = DispatchQueue(label: "com.crazyjimmy0623.deskmates.we", qos: .userInitiated)
    private var busy = false                  // 只在主執行緒動
    private var running: Process?             // 正在跑的下載（取消用）
    private var fetching: URLSessionTask?     // 第一次抓下載工具（取消用）
    private var stopAsked = false             // 按過取消（還沒開始下載、或在兩步中間按的也算）
    private let runLock = NSLock()
    private var imp: WallpaperImport { .shared }
    private var assets: URL { Art.dir.appendingPathComponent("we-assets") }
    private var ddDir: URL { Art.dir.appendingPathComponent("tools/DepotDownloader") }
    private var dd: URL { ddDir.appendingPathComponent("DepotDownloader") }
    private static let userKey = "steamUser"   // QR 登入過的帳號名（DepotDownloader 照這個找記住的憑證）

    struct Oops: LocalizedError { let errorDescription: String? ; init(_ s: String) { errorDescription = s } }

    /// 網址（…filedetails/?id=123）或純編號
    static func itemID(_ s: String) -> String? {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        if let r = t.range(of: #"[?&]id=\d{5,}"#, options: .regularExpression) { return String(t[r].filter(\.isNumber)) }
        if t.range(of: #"^\d{5,}$"#, options: .regularExpression) != nil { return t }
        return nil
    }

    func fromClipboard() {
        guard !busy else { return }
        guard let s = NSPasteboard.general.string(forType: .string), let id = Self.itemID(s) else {
            imp.fail(L("先複製創意工坊的網址（或編號），再按一次", "Copy a Workshop link (or ID) first, then press again")); return
        }
        busy = true
        runLock.lock(); stopAsked = false; runLock.unlock()
        imp.clearError()
        work.async { [self] in
            do { try run(id) } catch {
                imp.set(nil)
                imp.fail(error.localizedDescription)
            }
            imp.setQR(nil)
            DispatchQueue.main.async { self.busy = false }
        }
    }

    private func checkStop() throws {
        runLock.lock(); let s = stopAsked; runLock.unlock()
        if s { throw Oops(L("取消了", "Cancelled")) }
    }

    /// 卡片上的「取消」：停掉正在跑的下載（QR 登入等太久也可以按）
    func cancel() {
        runLock.lock(); let p = running
        let t = fetching; stopAsked = true; runLock.unlock()
        p?.terminate()
        t?.cancel()
    }

    private func run(_ id: String) throws {
        try ensureTool()
        try checkStop()
        let fm = FileManager.default
        let down = Art.dir.appendingPathComponent("we-downloads/\(id)")
        try? fm.removeItem(at: down)
        try? fm.createDirectory(at: down, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: down) }
        imp.set(L("從 Steam 下載…", "Downloading from Steam…"))
        _ = try steam(["-app", Self.app, "-pubfile", id, "-dir", down.path])

        let proj = (try? JSONSerialization.jsonObject(with: Data(contentsOf: down.appendingPathComponent("project.json")))) as? [String: Any] ?? [:]
        guard !proj.isEmpty else { throw Oops(L("下載不了（這個帳號要有買 Wallpaper Engine，網址也要對）", "Download failed (the account must own Wallpaper Engine, and the link must be right)")) }
        let type = (proj["type"] as? String ?? "").lowercased()
        let title = Self.fileName(proj["title"] as? String ?? id)
        let wall = Art.dir.appendingPathComponent("wallpaper")
        try? fm.createDirectory(at: wall, withIntermediateDirectories: true)

        switch type {
        case "video":
            guard let file = proj["file"] as? String, WallpaperImport.isVideo(URL(fileURLWithPath: file)) else { throw Oops(L("影片桌布裡找不到影片", "No video inside this wallpaper")) }
            let src = down.appendingPathComponent(file).standardizedFileURL
            guard src.resolvingSymlinksInPath().path.hasPrefix(down.resolvingSymlinksInPath().path + "/") else { throw Oops(L("影片桌布裡找不到影片", "No video inside this wallpaper")) }   // file 不准指到下載資料夾外面
            let dst = wall.appendingPathComponent(imp.freeName(title)).appendingPathExtension(src.pathExtension.lowercased())
            do { try fm.moveItem(at: src, to: dst) } catch { throw Oops(L("放不進桌布資料夾", "Couldn't move it into the wallpaper folder")) }
            DispatchQueue.main.async { self.imp.add([dst]) }
        case "web":
            var name = title, n = 2
            while fm.fileExists(atPath: wall.appendingPathComponent(name).path) { name = "\(title) \(n)"; n += 1 }
            let dst = wall.appendingPathComponent(name)
            do { try fm.moveItem(at: down, to: dst) } catch { throw Oops(L("放不進桌布資料夾", "Couldn't move it into the wallpaper folder")) }
            imp.set(nil)
            DispatchQueue.main.async {
                let lib = WallpaperLibrary.shared
                lib.refresh()
                if let item = lib.items.first(where: { $0.id == dst.path || $0.id.hasPrefix(dst.path + "/") }) { lib.select(item) }
            }
        case "scene":
            try scene(down, title, into: wall)
        default:
            throw Oops(L("這種桌布（\(type.isEmpty ? "?" : type)）還不支援", "This kind of wallpaper (\(type.isEmpty ? "?" : type)) isn't supported yet"))
        }
    }

    /// 場景：拆 scene.pkg → 照圖層、特效、粒子畫成 22 秒的循環影片（4K，要幾分鐘）
    private func scene(_ src: URL, _ title: String, into wall: URL) throws {
        guard let uv = Self.tool("uv") else { throw Oops(L("場景桌布要先裝 uv：brew install uv", "Scene wallpapers need uv: brew install uv")) }
        guard Self.tool("ffmpeg") != nil else { throw Oops(L("場景桌布要先裝 ffmpeg：brew install ffmpeg", "Scene wallpapers need ffmpeg: brew install ffmpeg")) }
        guard let tools = Bundle.main.resourceURL?.appendingPathComponent("wallpaper-tools"),
              FileManager.default.fileExists(atPath: tools.appendingPathComponent("we_scene.py").path) else {
            throw Oops(L("app 裡找不到轉換工具（重編一次）", "The converter is missing from the app (rebuild)"))
        }
        try ensureAssets()
        let fm = FileManager.default
        let tmp = fm.temporaryDirectory.appendingPathComponent("deskmates-we-\(UUID().uuidString)")
        try? fm.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tmp) }
        let py = ["run", "-q", "--with", "numpy", "--with", "opencv-python-headless", "--with", "pillow", "--with", "lz4", "python", "-I"]
        var sceneDir = src
        let pkg = src.appendingPathComponent("scene.pkg")
        if fm.fileExists(atPath: pkg.path) {
            imp.set(L("拆場景…", "Unpacking the scene…"))
            sceneDir = tmp.appendingPathComponent("scene")
            let r = Self.sh(uv, py + [tools.appendingPathComponent("we_pkg.py").path, pkg.path, sceneDir.path])
            guard r.ok else { throw Oops(L("拆不開場景：", "Couldn't unpack the scene: ") + Self.tail(r.out)) }
        }
        imp.set(L("轉成影片（要幾分鐘）…", "Rendering to video (a few minutes)…"))
        let out = tmp.appendingPathComponent("out.mp4")
        let r = Self.sh(uv, py + [tools.appendingPathComponent("we_scene.py").path, sceneDir.path, assets.appendingPathComponent("assets").path, out.path])
        guard r.ok, fm.fileExists(atPath: out.path) else { throw Oops(L("這個場景轉不了：", "Couldn't render this scene: ") + Self.tail(r.out)) }
        // 畫完才搬進桌布資料夾，桌布清單不會看到一半的檔
        let dst = wall.appendingPathComponent(imp.freeName(title)).appendingPathExtension("mp4")
        do { try fm.moveItem(at: out, to: dst) } catch { throw Oops(L("放不進桌布資料夾", "Couldn't move it into the wallpaper folder")) }
        DispatchQueue.main.async { self.imp.add([dst]) }
    }

    /// 場景用到 Wallpaper Engine 內建的素材（特效、粒子貼圖）：第一次從 Steam 只抓 assets 那個資料夾（約 85MB）
    private func ensureAssets() throws {
        let fm = FileManager.default
        if fm.fileExists(atPath: assets.appendingPathComponent("assets/materials").path) { return }
        imp.set(L("第一次：下載 Wallpaper Engine 的素材（約 85MB）…", "First time: downloading Wallpaper Engine's assets (~85 MB)…"))
        let tmp = fm.temporaryDirectory.appendingPathComponent("deskmates-weassets-\(UUID().uuidString)")
        try? fm.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tmp) }
        let list = tmp.appendingPathComponent("files.txt")
        try? "regex:^assets/\n".write(to: list, atomically: true, encoding: .utf8)
        let out = tmp.appendingPathComponent("depot")
        _ = try steam(["-app", Self.app, "-depot", Self.contentDepot, "-filelist", list.path, "-dir", out.path])
        guard fm.fileExists(atPath: out.appendingPathComponent("assets/materials").path) else {
            throw Oops(L("Wallpaper Engine 的素材下載不了", "Couldn't download Wallpaper Engine's assets"))
        }
        try? fm.createDirectory(at: assets, withIntermediateDirectories: true)
        try? fm.removeItem(at: assets.appendingPathComponent("assets"))
        do { try fm.moveItem(at: out.appendingPathComponent("assets"), to: assets.appendingPathComponent("assets")) }
        catch { throw Oops(L("Wallpaper Engine 的素材放不進來", "Couldn't keep Wallpaper Engine's assets")) }
    }

    // MARK: - Steam（DepotDownloader）

    /// 跑一次 DepotDownloader：記得帳號就用記住的憑證，沒有（或過期）就在卡片上出 QR 碼讓手機掃
    private func steam(_ args: [String]) throws -> String {
        if let user = UserDefaults.standard.string(forKey: Self.userKey) ?? Self.rememberedAccount() {
            let r = runDD(args + ["-username", user, "-remember-password"])
            if r.cancelled || !Self.authFailed(r.out) { return try checked(r) }
            UserDefaults.standard.removeObject(forKey: Self.userKey)   // 憑證過期：改用 QR 重新登入
        }
        imp.set(L("用手機 Steam App 掃卡片上的 QR 碼登入", "Scan the QR code on the card with the Steam mobile app"))
        let r = runDD(args + ["-qr", "-remember-password"])
        imp.setQR(nil)
        if r.cancelled { throw Oops(L("取消了", "Cancelled")) }
        if Self.authFailed(r.out) { throw Oops(L("Steam 登入沒成功（QR 碼過期或斷線），再按一次", "Steam login didn't go through (QR expired or connection dropped); press again")) }
        if let name = Self.rememberedAccount() { UserDefaults.standard.set(name, forKey: Self.userKey) }
        return try checked(r)
    }

    private func checked(_ r: (ok: Bool, cancelled: Bool, out: String)) throws -> String {
        if r.cancelled { throw Oops(L("取消了", "Cancelled")) }
        if r.out.localizedCaseInsensitiveContains("not available from this account") || r.out.localizedCaseInsensitiveContains("AccessDenied") {
            throw Oops(L("這個 Steam 帳號沒有 Wallpaper Engine", "This Steam account doesn't own Wallpaper Engine"))
        }
        guard r.ok else { throw Oops(L("Steam 下載失敗：", "Steam download failed: ") + Self.tail(r.out)) }
        return r.out
    }

    private static func authFailed(_ out: String) -> Bool {
        ["Unable to get steam3 credentials", "Failed to authenticate", "InvalidPassword", "Enter account password", "AccountLogonDenied", "InitializeSteam failed"]
            .contains { out.localizedCaseInsensitiveContains($0) }
    }

    /// 跑 DepotDownloader 到結束；一邊讀輸出，看到 QR 碼就畫到卡片上（它約 30 秒換一張，換了就跟著換）
    private func runDD(_ args: [String]) -> (ok: Bool, cancelled: Bool, out: String) {
        let p = Process()
        p.executableURL = dd
        p.arguments = args
        p.currentDirectoryURL = ddDir
        p.standardInput = FileHandle.nullDevice
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe
        var buf = Data()
        let q = DispatchQueue(label: "com.crazyjimmy0623.deskmates.dd.out")
        var shown: [[Bool]]?
        let done = DispatchSemaphore(value: 0)
        pipe.fileHandleForReading.readabilityHandler = { [weak self] h in
            let d = h.availableData
            q.sync {
                if d.isEmpty { h.readabilityHandler = nil; done.signal(); return }   // 讀到底（程式結束）
                buf.append(d)
                // 只看最後一段（下載進度很長，不每次重掃全部）；QR 碼換了才更新
                let tail = String(decoding: buf.suffix(60_000), as: UTF8.self)
                if let bits = Self.parseQR(tail), bits != shown {
                    shown = bits
                    self?.imp.setQR(bits)
                }
            }
        }
        do { try p.run() } catch {
            pipe.fileHandleForReading.readabilityHandler = nil
            return (false, false, error.localizedDescription)
        }
        runLock.lock(); running = p; runLock.unlock()
        p.waitUntilExit()
        _ = done.wait(timeout: .now() + 5)
        runLock.lock(); running = nil; runLock.unlock()
        let out = q.sync { String(decoding: buf, as: UTF8.self) }
        return (p.terminationStatus == 0, p.terminationReason == .uncaughtSignal, out)
    }

    /// 最後一個 QR 碼：一格＝兩個字元，「██」黑、「  」白，一行一列（四邊已經留了白邊）
    static func parseQR(_ text: String) -> [[Bool]]? {
        guard let r = text.range(of: "sign in with this QR code", options: .backwards) else { return nil }
        var rows: [[Bool]] = []
        for line in text[r.upperBound...].split(separator: "\n", omittingEmptySubsequences: false).dropFirst() {
            let hasBlock = line.contains("█")
            if !hasBlock { if rows.isEmpty { continue } else { break } }
            let chars = Array(line)
            rows.append(stride(from: 0, to: chars.count, by: 2).map { chars[$0] == "█" })
        }
        guard rows.count >= 21 else { return nil }   // 還沒印完
        let w = rows.map(\.count).max() ?? 0
        guard let firstDark = rows.compactMap({ $0.firstIndex(of: true) }).min(),
              let lastDark = rows.compactMap({ $0.lastIndex(of: true) }).max(), firstDark <= lastDark, lastDark < w else { return nil }
        // 只留黑白格的範圍（左右的白邊畫的時候自己加），每列補齊
        let cut = rows.map { row -> [Bool] in
            let padded = row + Array(repeating: false, count: max(0, w - row.count))
            return Array(padded[firstDark...lastDark])
        }
        guard cut.count == cut.first?.count else { return nil }   // QR 一定是正方形：不是就是還沒印完
        return cut
    }

    /// QR 登入後 DepotDownloader 記住的帳號名：.NET 的 IsolatedStorage 裡 account.config（deflate 壓過），帳號名是解開後第一段可讀的字
    private static func rememberedAccount() -> String? {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let files = ["Library/Application Support/IsolatedStorage", ".local/share/IsolatedStorage"].flatMap { sub -> [URL] in
            guard let e = FileManager.default.enumerator(at: home.appendingPathComponent(sub), includingPropertiesForKeys: [.contentModificationDateKey]) else { return [] }
            return e.compactMap { $0 as? URL }.filter { $0.lastPathComponent == "account.config" }
        }
        let newest = files.max { a, b in
            ((try? a.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast) <
            ((try? b.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast)
        }
        guard let f = newest, let raw = try? Data(contentsOf: f) else { return nil }
        let data = ((try? (raw as NSData).decompressed(using: .zlib)) as Data?) ?? raw
        var runs: [String] = [], cur = ""
        for b in data {
            if b >= 0x21 && b < 0x7f { cur.append(Character(UnicodeScalar(b))) } else { if cur.count >= 2 { runs.append(cur) }; cur = "" }
        }
        if cur.count >= 2 { runs.append(cur) }
        // Steam 帳號名只有英數和底線（CDN 主機名有點、登入憑證有點，都排除）
        return runs.first { $0.range(of: #"^[A-Za-z0-9_]{3,64}$"#, options: .regularExpression) != nil }
    }

    /// 第一次用：從 GitHub 抓 DepotDownloader（約 30MB）放進 ~/.deskmates/tools
    /// DepotDownloader \(ddVersion) 兩個 macOS 壓縮檔的 SHA-256（換版本要一起改）
    private static let ddSHA256 = [
        "arm64": "60e80c7c496f3f9a079cd3c62036b35d088c27bc0149baf38f009eb57a52f6a5",
        "x64": "3214b689564d73e9342a8a4aef693de6ad3d293801b0f300a4466f60ec75befb",
    ]

    private func ensureTool() throws {
        let fm = FileManager.default
        if fm.isExecutableFile(atPath: dd.path) { return }
        imp.set(L("第一次：下載 Steam 下載工具（約 30MB）…", "First time: downloading the Steam downloader (~30 MB)…"))
        var info = utsname(); uname(&info)
        let machine = withUnsafeBytes(of: &info.machine) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        let arch = machine == "arm64" ? "arm64" : "x64"
        guard let url = URL(string: "https://github.com/SteamRE/DepotDownloader/releases/download/DepotDownloader_\(Self.ddVersion)/DepotDownloader-macos-\(arch).zip") else { return }
        let sem = DispatchSemaphore(value: 0)
        var file: URL?, failed: Error?
        // 卡住不會一直等：60 秒沒收到東西、或 10 分鐘還沒抓完就算失敗
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 60
        cfg.timeoutIntervalForResource = 600
        let session = URLSession(configuration: cfg)
        defer { session.finishTasksAndInvalidate() }
        let task = session.downloadTask(with: url) { loc, resp, err in
            if let loc, (resp as? HTTPURLResponse)?.statusCode == 200 {
                let keep = fm.temporaryDirectory.appendingPathComponent("deskmates-dd-\(UUID().uuidString).zip")
                do { try fm.moveItem(at: loc, to: keep); file = keep } catch { failed = error }
            } else { failed = err ?? Oops("HTTP") }
            sem.signal()
        }
        runLock.lock(); fetching = task; runLock.unlock()
        task.resume()
        sem.wait()
        runLock.lock(); fetching = nil; runLock.unlock()
        guard let zip = file, failed == nil else { throw Oops(L("下載工具抓不下來（看看網路）", "Couldn't download the Steam downloader (check the network)")) }
        defer { try? fm.removeItem(at: zip) }
        // 跟這一版記下來的檢查碼對不上就不跑（檔案被換掉）
        guard let bytes = try? Data(contentsOf: zip),
              SHA256.hash(data: bytes).map({ String(format: "%02x", $0) }).joined() == Self.ddSHA256[arch] else {
            throw Oops(L("下載工具的檢查碼對不上，沒有裝", "The Steam downloader failed its checksum; not installed"))
        }
        let part = ddDir.deletingLastPathComponent().appendingPathComponent("DepotDownloader.part")
        try? fm.removeItem(at: part)
        try? fm.createDirectory(at: part, withIntermediateDirectories: true)
        guard Self.sh("/usr/bin/ditto", ["-x", "-k", zip.path, part.path]).ok,
              fm.fileExists(atPath: part.appendingPathComponent("DepotDownloader").path) else {
            throw Oops(L("下載工具解不開", "Couldn't unpack the Steam downloader"))
        }
        try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: part.appendingPathComponent("DepotDownloader").path)
        try? fm.removeItem(at: ddDir)
        do { try fm.moveItem(at: part, to: ddDir) } catch { throw Oops(L("下載工具放不進來", "Couldn't install the Steam downloader")) }
    }

    // MARK: - 小工具

    private static let searchPath = ["/opt/homebrew/bin", "/usr/local/bin",
                                     FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".local/bin").path]
    static func tool(_ name: String) -> String? {
        searchPath.map { "\($0)/\(name)" }.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    /// 跑一個指令到結束，回輸出（stdout＋stderr）
    static func sh(_ exe: String, _ args: [String]) -> (ok: Bool, out: String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: exe)
        p.arguments = args
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = (searchPath + ["/usr/bin", "/bin", "/usr/sbin", "/sbin"]).joined(separator: ":")
        p.environment = env
        p.standardInput = FileHandle.nullDevice
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe
        do { try p.run() } catch { return (false, error.localizedDescription) }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()   // 一直讀到程式結束（只有一條管子，不會卡住）
        p.waitUntilExit()
        return (p.terminationStatus == 0, String(decoding: data, as: UTF8.self))
    }

    private static func tail(_ s: String) -> String {
        s.split(separator: "\n").last(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }).map(String.init) ?? ""
    }

    /// 標題當檔名：拿掉斜線、冒號、換行，太長切掉
    private static func fileName(_ s: String) -> String {
        let bad = CharacterSet(charactersIn: "/:\\\n\r\t").union(.controlCharacters)
        let t = String(String.UnicodeScalarView(s.unicodeScalars.filter { !bad.contains($0) })).trimmingCharacters(in: .whitespaces)
        let cut = String(t.prefix(60)).trimmingCharacters(in: CharacterSet(charactersIn: ". "))
        return cut.isEmpty ? "Wallpaper Engine" : cut
    }
}

/// 卡片上的 Steam 登入 QR 碼：白底黑格，四邊留白
struct SteamQRView: View {
    let bits: [[Bool]]
    var body: some View {
        Canvas { ctx, size in
            let n = CGFloat(bits.count + 4)
            let m = min(size.width, size.height) / n
            ctx.fill(Path(CGRect(origin: .zero, size: CGSize(width: m * n, height: m * n))), with: .color(.white))
            var p = Path()
            for (y, row) in bits.enumerated() {
                for (x, on) in row.enumerated() where on {
                    p.addRect(CGRect(x: (CGFloat(x) + 2) * m, y: (CGFloat(y) + 2) * m, width: m + 0.3, height: m + 0.3))
                }
            }
            ctx.fill(p, with: .color(.black))
        }
        .aspectRatio(1, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

/// 要登入 Steam 時，小圖那排換成 QR 碼＋說明＋取消；平常就是原本的內容
struct SteamLoginOr<Content: View>: View {
    @ObservedObject var imp = WallpaperImport.shared
    @ViewBuilder var content: () -> Content
    var body: some View {
        if let bits = imp.steamQR {
            HStack(spacing: 18) {
                SteamQRView(bits: bits).frame(width: 118, height: 118)
                VStack(alignment: .leading, spacing: 6) {
                    Text(L("用手機的 Steam App 掃這個 QR 碼登入", "Scan this with the Steam mobile app to log in"))
                        .font(.system(size: 15, weight: .semibold, design: .rounded)).foregroundStyle(.white)
                    Text(L("Steam App → 右下角盾牌（Steam Guard）→ 掃描 QR 碼。密碼不會經過這個 app，只登入一次，之後會記得。",
                           "Steam app → Steam Guard (shield) → Scan a QR code. Your password never goes through this app; you only do this once."))
                        .font(.system(size: 12, design: .rounded)).foregroundStyle(.white.opacity(0.7))
                        .fixedSize(horizontal: false, vertical: true)
                    Button { WEImport.shared.cancel() } label: {
                        Text(L("取消", "Cancel"))
                            .font(.system(size: 12, weight: .semibold, design: .rounded)).foregroundStyle(.white.opacity(0.8))
                            .padding(.horizontal, 12).frame(height: 22)
                            .background(Capsule().fill(Palette.chip)).contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .transition(.opacity)
        } else {
            content()
        }
    }
}
