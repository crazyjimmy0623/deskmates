import AppKit
import SwiftUI

// 桌布分頁的「Wallpaper Engine」（Windows：src/main/steam.js）：複製創意工坊網址（或編號）後按一下 →
// 這台電腦上 Wallpaper Engine 已經透過 Steam 下載好的那一張，放進桌布資料夾：影片直接加（加完自動做深度圖）、
// 網頁整包放進來、場景用 tools/wallpaper 的 we_pkg.py＋we_scene.py 轉成循環影片（要 uv、ffmpeg，
// 還要這台電腦上裝好的 Wallpaper Engine 的素材）。
//
// 只讀這台電腦上已經有的（跟 linux-wallpaperengine 一樣）：不登入 Steam、不從 Steam 下載、
// 不抓也不存 Wallpaper Engine 的檔案。還沒訂閱的，在 Steam 打開它的創意工坊頁面，讓使用者自己訂閱。
final class WEImport {
    static let shared = WEImport()
    private static let app = "431960"
    private let work = DispatchQueue(label: "com.crazyjimmy0623.deskmates.we", qos: .userInitiated)
    private var busy = false                  // 只在主執行緒動
    private var running: Process?             // 正在跑的轉換（取消用）
    private var stopAsked = false             // 按過取消
    private let runLock = NSLock()
    private var imp: WallpaperImport { .shared }

    struct Oops: LocalizedError { let errorDescription: String? ; init(_ s: String) { errorDescription = s } }

    private init() {
        // 以前的版本用 Steam 下載工具下載、把 Wallpaper Engine 的素材存在這裡：現在都不要了
        work.async {
            for d in ["tools/DepotDownloader", "tools/DepotDownloader.part", "we-assets", "we-downloads"] {
                try? FileManager.default.removeItem(at: Art.dir.appendingPathComponent(d))
            }
            UserDefaults.standard.removeObject(forKey: "steamUser")
        }
    }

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
        imp.setEngineBusy(true)
        runLock.lock(); stopAsked = false; runLock.unlock()
        imp.clearError()
        work.async { [self] in
            do { try run(id) } catch {
                imp.set(nil)
                imp.fail(error.localizedDescription)
            }
            imp.setEngineBusy(false)
            DispatchQueue.main.async { self.busy = false }
        }
    }

    private func checkStop() throws {
        runLock.lock(); let s = stopAsked; runLock.unlock()
        if s { throw Oops(L("取消了", "Cancelled")) }
    }

    /// 卡片上的「取消」：停掉場景的轉換（複製很快，讓它做完）
    func cancel() {
        runLock.lock(); let p = running; stopAsked = true; runLock.unlock()
        p?.terminate()
    }

    // MARK: - 這台電腦上的 Steam

    /// 這台電腦上每個 Steam 資料庫（Steam 自己那個，加上 libraryfolders.vdf 列的）
    static func steamLibraries() -> [URL] {
        let root = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Steam")
        var libs: [URL] = [root]
        for vdf in ["steamapps/libraryfolders.vdf", "config/libraryfolders.vdf"] {
            guard let text = try? String(contentsOf: root.appendingPathComponent(vdf), encoding: .utf8),
                  let re = try? NSRegularExpression(pattern: #""path"\s+"([^"]+)""#) else { continue }
            for m in re.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
                guard let r = Range(m.range(at: 1), in: text) else { continue }
                let u = URL(fileURLWithPath: text[r].replacingOccurrences(of: "\\\\", with: "\\"))
                if !libs.contains(where: { $0.standardizedFileURL == u.standardizedFileURL }) { libs.append(u) }
            }
        }
        return libs
    }

    /// Steam 放 Wallpaper Engine 創意工坊桌布的資料夾（每個資料庫一個，有的才算）
    // Read local Workshop metadata only. The picker never owns or deletes these files.
    static func subscriptions(in roots: [URL]) -> [WallpaperItem] {
        let fm = FileManager.default
        var seen = Set<String>(), result = [WallpaperItem]()
        for root in roots {
            let base = root.resolvingSymlinksInPath()
            let folders = (try? fm.contentsOfDirectory(at: base, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? []
            for folder in folders where folder.lastPathComponent.allSatisfy(\.isNumber) {
                let id = folder.lastPathComponent
                let prefix = folder.resolvingSymlinksInPath().path + "/"
                let meta = folder.appendingPathComponent("project.json")
                guard !seen.contains(id), (try? folder.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == false,
                      meta.resolvingSymlinksInPath().path == prefix + "project.json",
                      let data = try? Data(contentsOf: meta),
                      let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let type = (json["type"] as? String)?.lowercased(), type == "video" || type == "web" else { continue }
                let name = (json["file"] as? String) ?? (type == "web" ? "index.html" : "")
                let file = folder.appendingPathComponent(name).standardizedFileURL.resolvingSymlinksInPath()
                guard file.path.hasPrefix(prefix),
                      (try? file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true,
                      type == "web" ? file.pathExtension.lowercased() == "html" : WallpaperImport.isVideo(file) else { continue }
                seen.insert(id)
                result.append(WallpaperItem(id: file.path, name: json["title"] as? String ?? id,
                                            kind: type == "video" ? .video : .web, workshop: true))
            }
        }
        return result.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    static func workshopDirs() -> [URL] {
        steamLibraries().map { $0.appendingPathComponent("steamapps/workshop/content/\(app)") }
            .filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    /// 裝在這台電腦上的 Wallpaper Engine 自己的素材（場景要用），沒有就 nil
    static func installedAssets() -> URL? {
        steamLibraries().map { $0.appendingPathComponent("steamapps/common/wallpaper_engine/assets") }
            .first { FileManager.default.fileExists(atPath: $0.appendingPathComponent("materials").path) }
    }

    private func run(_ id: String) throws {
        imp.set(L("找這張桌布…", "Looking for this wallpaper…"))
        let fm = FileManager.default
        guard let src = Self.workshopDirs().map({ $0.appendingPathComponent(id) })
                .first(where: { fm.fileExists(atPath: $0.appendingPathComponent("project.json").path) }) else {
            // 這台電腦上沒有：在 Steam 打開它的創意工坊頁面，讓使用者自己訂閱
            if let u = URL(string: "steam://url/CommunityFilePage/\(id)") { DispatchQueue.main.async { NSWorkspace.shared.open(u) } }
            throw Oops(L("這台電腦上還沒有這張：Steam 已打開它的頁面，按「訂閱」，等 Wallpaper Engine 下載好再按一次",
                         "It isn't on this computer yet: Steam has opened its page. Subscribe, let Wallpaper Engine download it, then press again"))
        }
        try checkStop()
        let proj = (try? JSONSerialization.jsonObject(with: Data(contentsOf: src.appendingPathComponent("project.json")))) as? [String: Any] ?? [:]
        guard !proj.isEmpty else { throw Oops(L("這張桌布讀不出來", "Couldn't read this wallpaper")) }
        let type = (proj["type"] as? String ?? "").lowercased()
        let title = Self.fileName(proj["title"] as? String ?? id)
        let wall = Art.dir.appendingPathComponent("wallpaper")
        try? fm.createDirectory(at: wall, withIntermediateDirectories: true)
        let root = src.resolvingSymlinksInPath().path + "/"
        // file 不准指到這張桌布的資料夾外面
        let inside = { (f: String) -> URL? in
            let u = src.appendingPathComponent(f).standardizedFileURL
            return u.resolvingSymlinksInPath().path.hasPrefix(root) ? u : nil
        }

        switch type {
        case "video":
            guard let f = proj["file"] as? String, WallpaperImport.isVideo(URL(fileURLWithPath: f)),
                  let file = inside(f), fm.fileExists(atPath: file.path) else { throw Oops(L("影片桌布裡找不到影片", "No video inside this wallpaper")) }
            imp.set(L("複製中…", "Copying…"))
            let dst = wall.appendingPathComponent(imp.freeName(title)).appendingPathExtension(file.pathExtension.lowercased())
            do { try fm.copyItem(at: file, to: dst) } catch { throw Oops(L("放不進桌布資料夾", "Couldn't copy it into the wallpaper folder")) }
            DispatchQueue.main.async { self.imp.add([dst]) }
        case "web":
            var name = title, n = 2
            while fm.fileExists(atPath: wall.appendingPathComponent(name).path) { name = "\(title) \(n)"; n += 1 }
            let dst = wall.appendingPathComponent(name)
            imp.set(L("複製中…", "Copying…"))
            do { try fm.copyItem(at: src, to: dst) } catch { throw Oops(L("放不進桌布資料夾", "Couldn't copy it into the wallpaper folder")) }
            imp.set(nil)
            DispatchQueue.main.async {
                let lib = WallpaperLibrary.shared
                lib.refresh()
                if let item = lib.items.first(where: { $0.id == dst.path || $0.id.hasPrefix(dst.path + "/") }) { lib.select(item) }
            }
        case "scene":
            try scene(src, title, into: wall)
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
        guard let assets = Self.installedAssets() else {
            throw Oops(L("場景桌布要用這台電腦上 Wallpaper Engine 的素材：請先從 Steam 安裝 Wallpaper Engine",
                         "Scene wallpapers use the materials of Wallpaper Engine on this computer: install Wallpaper Engine from Steam first"))
        }
        try checkStop()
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
            let r = sh(uv, py + [tools.appendingPathComponent("we_pkg.py").path, pkg.path, sceneDir.path])
            try checkStop()
            guard r.ok else { throw Oops(L("拆不開場景：", "Couldn't unpack the scene: ") + Self.tail(r.out)) }
        }
        imp.set(L("轉成影片（要幾分鐘）…", "Rendering to video (a few minutes)…"))
        let out = tmp.appendingPathComponent("out.mp4")
        let r = sh(uv, py + [tools.appendingPathComponent("we_scene.py").path, sceneDir.path, assets.path, out.path])
        try checkStop()
        guard r.ok, fm.fileExists(atPath: out.path) else { throw Oops(L("這個場景轉不了：", "Couldn't render this scene: ") + Self.tail(r.out)) }
        // 畫完才搬進桌布資料夾，桌布清單不會看到一半的檔
        let dst = wall.appendingPathComponent(imp.freeName(title)).appendingPathExtension("mp4")
        do { try fm.moveItem(at: out, to: dst) } catch { throw Oops(L("放不進桌布資料夾", "Couldn't move it into the wallpaper folder")) }
        DispatchQueue.main.async { self.imp.add([dst]) }
    }

    /// 跑轉換工具到結束（可以取消）
    private func sh(_ exe: String, _ args: [String]) -> (ok: Bool, out: String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: exe)
        p.arguments = args
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = (Self.searchPath + ["/usr/bin", "/bin", "/usr/sbin", "/sbin"]).joined(separator: ":")
        p.environment = env
        p.standardInput = FileHandle.nullDevice
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe
        var buf = Data()
        let q = DispatchQueue(label: "com.crazyjimmy0623.deskmates.we.out")
        let done = DispatchSemaphore(value: 0)
        pipe.fileHandleForReading.readabilityHandler = { h in
            let d = h.availableData
            q.sync {
                if d.isEmpty { h.readabilityHandler = nil; done.signal(); return }
                buf.append(d)
                if buf.count > 400_000 { buf = buf.suffix(200_000) }      // 只要最後面
            }
        }
        do { try p.run() } catch {
            pipe.fileHandleForReading.readabilityHandler = nil
            return (false, error.localizedDescription)
        }
        runLock.lock(); running = p; let stop = stopAsked; runLock.unlock()
        if stop { p.terminate() }
        p.waitUntilExit()
        _ = done.wait(timeout: .now() + 5)
        runLock.lock(); running = nil; runLock.unlock()
        return (p.terminationStatus == 0, q.sync { String(decoding: buf, as: UTF8.self) })
    }

    // MARK: - 小工具

    private static let searchPath = ["/opt/homebrew/bin", "/usr/local/bin",
                                     FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".local/bin").path]
    static func tool(_ name: String) -> String? {
        searchPath.map { "\($0)/\(name)" }.first { FileManager.default.isExecutableFile(atPath: $0) }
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

