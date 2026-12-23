import AppKit
import ImageIO
import UniformTypeIdentifiers

/// 你自己的桌布：Deskmates 第一次換掉系統桌布之前先記下來，選「你的桌布」時換回去（Windows：src/main/wallpaper.js 的 original）。
/// - 一個螢幕記一份：檔案、怎麼擺（填滿、置中…）、補邊的顏色。我們自己的圖（~/.deskmates 裡的）不記
/// - macOS 只讓 App 用「一個圖檔」換桌布。會動的、照時間變的、從一個資料夾輪流換的，問到的不是真的那張，
///   換掉就回不來：那個螢幕的系統桌布就不動，只用 Deskmates 的桌布蓋在上面，關掉之後原本的還在
/// - 一次只看得到「現在這個空間」：別的空間切過去時才換（main.swift 切空間時叫 syncSystemWallpaper）
enum OwnWallpaper {
    static let id = "system"             // 清單上的 id，也是 WallpaperChoice 存的
    static let key = "ownWallpaper"

    struct Picture: Equatable {
        var path: String
        var scaling: Int?                // NSImageScaling
        var clip: Bool?
        var fill: [Double]?              // 紅綠藍 0…1

        init(path: String, scaling: Int? = nil, clip: Bool? = nil, fill: [Double]? = nil) {
            self.path = path; self.scaling = scaling; self.clip = clip; self.fill = fill
        }
        init(_ url: URL, _ o: [NSWorkspace.DesktopImageOptionKey: Any]) {
            path = url.path
            scaling = (o[.imageScaling] as? NSNumber)?.intValue
            clip = (o[.allowClipping] as? NSNumber)?.boolValue
            fill = (o[.fillColor] as? NSColor)?.usingColorSpace(.sRGB).map { [Double($0.redComponent), Double($0.greenComponent), Double($0.blueComponent)] }
        }
        var options: [NSWorkspace.DesktopImageOptionKey: Any] {
            var o: [NSWorkspace.DesktopImageOptionKey: Any] = [:]
            if let scaling { o[.imageScaling] = NSNumber(value: scaling) }
            if let clip { o[.allowClipping] = NSNumber(value: clip) }
            if let f = fill, f.count == 3 { o[.fillColor] = NSColor(srgbRed: f[0], green: f[1], blue: f[2], alpha: 1) }
            return o
        }
        // 存在 UserDefaults 裡的樣子
        init?(saved: Any?) {
            guard let d = saved as? [String: Any], let p = d["path"] as? String else { return nil }
            path = p; scaling = d["scaling"] as? Int; clip = d["clip"] as? Bool; fill = d["fill"] as? [Double]
        }
        var saved: [String: Any] {
            var d: [String: Any] = ["path": path]
            if let scaling { d["scaling"] = scaling }
            if let clip { d["clip"] = clip }
            if let fill { d["fill"] = fill }
            return d
        }
        var exists: Bool { FileManager.default.fileExists(atPath: path) }
    }

    /// 螢幕上現在這張系統桌布是什麼
    enum Shown: Equatable {
        case ours                        // Deskmates 換上去的靜態圖
        case file                        // 使用者的，一個讀得到的圖檔
        case unreadable                  // 使用者的，但 macOS 說不出是哪個檔：換掉就回不來
    }

    /// store＝macOS 自己記的桌布裡有哪些圖檔（files）；nil＝讀不到，就信 NSWorkspace 說的
    static func shown(_ path: String?, home: String = NSHomeDirectory(), store: () -> Set<String>?) -> Shown {
        guard let path else { return .unreadable }
        if isOurs(path, home: home) { return .ours }
        var folder: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &folder), !folder.boolValue,
              UTType(filenameExtension: (path as NSString).pathExtension)?.conforms(to: .image) == true,
              // 會動的桌布，問到的是 macOS 的預設圖
              !path.hasSuffix("/DefaultDesktop.heic"), !path.hasPrefix("/System/Library/Wallpapers/") else { return .unreadable }
        if let known = store(), !known.contains(real(path)) { return .unreadable }      // 換成會動的之後，問到的可能還是上一張圖檔
        return .file
    }

    static func isOurs(_ path: String, home: String = NSHomeDirectory()) -> Bool {
        [".deskmates", ".knightnotch"].contains { path.hasPrefix("\(home)/\($0)/") || real(path).hasPrefix(real("\(home)/\($0)") + "/") }
    }

    static func real(_ path: String) -> String { URL(fileURLWithPath: path).resolvingSymlinksInPath().path }

    /// macOS 記桌布的檔案（沒有文件，看不懂就回 nil）：裡面選了「圖檔」的那些，哪幾個檔。輪流換的不算
    static func files(_ data: Data?) -> Set<String>? {
        guard let data, let root = try? PropertyListSerialization.propertyList(from: data, format: nil) else { return nil }
        var out = Set<String>(), images = 0
        func walk(_ v: Any) {
            if let list = v as? [Any] { list.forEach(walk); return }
            guard let d = v as? [String: Any] else { return }
            guard let choices = d["Choices"] as? [[String: Any]] else { d.values.forEach(walk); return }
            for c in choices where c["Provider"] as? String == "com.apple.wallpaper.choice.image" {
                if let s = d["Shuffle"], s as? String != "$null" { continue }
                images += 1
                let config = (c["Configuration"] as? Data).flatMap { try? PropertyListSerialization.propertyList(from: $0, format: nil) } as? [String: Any]
                let urls = [config?["url"] as? [String: Any]] + (c["Files"] as? [[String: Any]?] ?? [])
                for u in urls {
                    if let s = u?["relative"] as? String, let url = URL(string: s), url.isFileURL { out.insert(real(url.path)) }
                }
            }
        }
        walk(root)
        return images > 0 && out.isEmpty ? nil : out
    }
    private static func store() -> Set<String>? {
        files(try? Data(contentsOf: FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/com.apple.wallpaper/Store/Index.plist")))
    }

    // MARK: 真的去換（都在主執行緒）

    private static var saved: [String: Any] {
        get { UserDefaults.standard.dictionary(forKey: key) ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: key) }
    }
    /// 螢幕的記號：拔掉再接上還是同一個
    private static func name(_ scr: NSScreen) -> String {
        guard let d = NewTerminal.displayID(scr), let u = CGDisplayCreateUUIDFromDisplayID(d)?.takeRetainedValue() else { return "display" }
        return CFUUIDCreateString(nil, u) as String
    }
    private static func kept(_ scr: NSScreen) -> Picture? { Picture(saved: saved[name(scr)]) }

    private static func keep(_ scr: NSScreen, _ url: URL) {
        let now = Picture(url, NSWorkspace.shared.desktopImageOptions(for: scr) ?? [:])
        if kept(scr) != now { saved[name(scr)] = now.saved }
    }

    /// Deskmates 要把這個螢幕的系統桌布換成 url。你的那張先記下來（記過就不改，除非那個檔不見了）；回不來的那種不換
    static func replace(on scr: NSScreen, with url: URL) {
        let now = NSWorkspace.shared.desktopImageURL(for: scr)
        guard now?.standardizedFileURL.path != url.standardizedFileURL.path else { return }
        switch shown(now?.path, store: store) {
        case .ours: break
        case .file: if let now, kept(scr)?.exists != true { keep(scr, now) }
        case .unreadable: return
        }
        try? NSWorkspace.shared.setDesktopImageURL(url, for: scr, options: [:])
    }

    /// 選了「你的桌布」：還是我們的圖的螢幕換回你的；已經是你的，就記住現在這張（之後你可能又換過）。
    /// 回換不換得回去（沒記到、檔案不見了是 false）
    @discardableResult static func putBack() -> Bool {
        var ok = true
        for scr in NSScreen.screens {
            let now = NSWorkspace.shared.desktopImageURL(for: scr)
            if let now, isOurs(now.path) {
                guard let p = kept(scr), p.exists,
                      (try? NSWorkspace.shared.setDesktopImageURL(URL(fileURLWithPath: p.path), for: scr, options: p.options)) != nil else { ok = false; continue }
            } else if let now, now.path == kept(scr)?.path || shown(now.path, store: store) == .file {      // 同一張也可能改了擺法
                keep(scr, now)
            }
        }
        return ok
    }

    /// 換得回去嗎：每個螢幕不是還是你的那張，就是記得你的、檔案也還在
    static var ready: Bool { NSScreen.screens.allSatisfy { !oursOn($0) || kept($0)?.exists == true } }
    /// 有沒有哪個螢幕現在是我們的圖
    static var replaced: Bool { NSScreen.screens.contains(where: oursOn) }
    private static func oursOn(_ scr: NSScreen) -> Bool { NSWorkspace.shared.desktopImageURL(for: scr).map { isOurs($0.path) } ?? false }

    /// 清單的小圖要用的檔：主螢幕你的那張。kept＝現在是我們的圖，用記下來的
    static var tile: (path: String, kept: Bool)? {
        guard let scr = NSScreen.screens.first, let now = NSWorkspace.shared.desktopImageURL(for: scr) else { return nil }
        return isOurs(now.path) ? kept(scr).map { ($0.path, true) } : (now.path, false)
    }
    /// 桌面、文件、下載、iCloud、外接硬碟裡的圖不讀：會跳出「想要取用檔案」的系統視窗，只為了一張小圖不值得（換回去不用讀）
    static func asksFirst(_ path: String, home: String = NSHomeDirectory()) -> Bool {
        path.hasPrefix("/Volumes/") || ["Desktop", "Documents", "Downloads", "Library/Mobile Documents", "Library/CloudStorage"].contains { path.hasPrefix("\(home)/\($0)/") }
    }

    /// 在背景叫。會動的桌布問到的不是真的那張：不畫，免得看起來像會換成另一張
    static func thumb(_ path: String, kept: Bool) -> NSImage? {
        guard !asksFirst(path), kept || shown(path, store: store) == .file,
              let src = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil),
              let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                                                                    kCGImageSourceThumbnailMaxPixelSize: 480] as CFDictionary) else { return nil }
        return NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
    }

    static func openSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Wallpaper-Settings.extension") { NSWorkspace.shared.open(url) }
    }
}
