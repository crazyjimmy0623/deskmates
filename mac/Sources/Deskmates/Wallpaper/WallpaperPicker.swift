import AppKit
import AVFoundation
import CoreImage
import CryptoKit
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

// 卡片裡的換桌布：一排小圖，點一下就換；兩邊的箭頭換上一張／下一張，觸控板兩指左右滑也能捲。
// 第一張是你自己的桌布（OwnWallpaper.swift），第二張是內建的像素營火（Campfire.swift），
// 其他掃 ~/.deskmates/wallpaper：mp4/mov 是影片、有 index.html 的資料夾是網頁桌布。
// 縮圖：影片抓第 3 秒、網頁用資料夾裡的 preview.*、營火和你的那張自己畫；只在記憶體留著。
// 卡片的底色（CardBackdrop）用目前那張的縮圖，先模糊好存成小圖，卡片開關動畫時只是放大貼上去。

struct WallpaperItem: Identifiable, Equatable {
    enum Kind { case own, pixel, video, web }
    let id: String          // 檔案路徑；你自己的是 "system"，像素營火是 "pixel"
    let name: String
    let kind: Kind
    var workshop = false
}

final class WallpaperLibrary: ObservableObject {
    static let shared = WallpaperLibrary()
    @Published private(set) var items: [WallpaperItem] = []
    @Published private(set) var thumbs: [String: NSImage] = [:]
    @Published private(set) var current = WallpaperChoice.now
    /// 「你的桌布」換得回去嗎（OwnWallpaper.ready）；換不回去時那一格改成到系統設定選
    @Published private(set) var ownReady = true
    private var ownTile: (path: String, kept: Bool)?
    /// 島所在的螢幕：大小、島的面板左邊離螢幕左邊多遠（卡片拿這個對齊底下的桌布）
    @Published private(set) var carousel = UserDefaults.standard.bool(forKey: "carousel")      // 輪播：每隔一段時間自己換下一張
    @Published private(set) var carouselSeconds: Int = {   // 舊版存分鐘（carouselMinutes），讀得到就換算
        let d = UserDefaults.standard
        let s = d.object(forKey: "carouselSeconds") as? Int ?? (d.object(forKey: "carouselMinutes") as? Int).map { min(max($0, 1), 1440) * 60 } ?? 600
        return min(max(s, 10), 86_400)
    }()
    private var carouselTimer: Timer?
    private var asleep = false, locked = false   // 螢幕睡著或鎖起來：輪播先不換（換了也看不到，還可能卡住）
    private var offObservers: [Any] = []
    private var makingStill: Set<String> = []   // 正在做系統桌布靜態圖的桌布（同一張不重複做）

    // 除錯：DESKMATES_WALLPAPER_DIR＝清單改看這個資料夾（錄 README 的圖時只放自己的桌布）
    private let dir = ProcessInfo.processInfo.environment["DESKMATES_WALLPAPER_DIR"].map { URL(fileURLWithPath: $0) } ?? Art.dir.appendingPathComponent("wallpaper")
    private let queue = DispatchQueue(label: "com.crazyjimmy0623.deskmates.thumbs", qos: .utility)

    @Published private(set) var hidePixel = UserDefaults.standard.bool(forKey: "hidePixel")
    @Published private(set) var showWorkshop = UserDefaults.standard.bool(forKey: "showWorkshop")
    @Published var hovered: String?                   // 滑鼠在哪張小圖上：右上角出現 ✕（不能用 @State，放這裡）
    @Published private(set) var workshop: [WallpaperItem] = []
    private var scanning = false
    private var local: [WallpaperItem] = []

    func toggleWorkshop() {
        showWorkshop.toggle()
        UserDefaults.standard.set(showWorkshop, forKey: "showWorkshop")
        rebuild()
        if !showWorkshop, workshop.contains(where: { $0.id == current }), let next = ours.first ?? items.first { select(next) }
    }

    func setPixelHidden(_ hidden: Bool) {
        hidePixel = hidden
        UserDefaults.standard.set(hidden, forKey: "hidePixel")
        rebuild()
        if hidden, current == WallpaperChoice.pixel, let next = ours.first ?? items.first { select(next) }
    }

    /// Deskmates 的桌布（輪播、移除之後接哪一張只看這些）
    private var ours: [WallpaperItem] { items.filter { $0.kind != .own } }
    /// 左右箭頭會停的：換不回去時不停在你自己的那格（那一格要打開系統設定）
    var stops: [WallpaperItem] { ownReady ? items : ours }

    private func rebuild() {
        let own = WallpaperItem(id: OwnWallpaper.id, name: ownReady ? L("你的桌布", "Your wallpaper") : L("在系統設定選", "Pick in Settings"), kind: .own)
        items = [own] + local.filter { !hidePixel || $0.kind != .pixel } + (showWorkshop ? workshop : [])
        for item in items where !item.workshop && thumbs[item.id] == nil { makeThumb(item) }
    }

    func requestThumb(_ item: WallpaperItem) {
        if item.workshop && thumbs[item.id] == nil { makeThumb(item) }
    }

    func refresh() {
        current = WallpaperChoice.now
        ownReady = OwnWallpaper.ready
        let mine = OwnWallpaper.tile      // 你換過了：小圖重做
        if mine?.path != ownTile?.path { thumbs[OwnWallpaper.id] = nil }
        ownTile = mine
        var found = [WallpaperItem(id: WallpaperChoice.pixel, name: L("像素營火", "Pixel campfire"), kind: .pixel)]
        let fm = FileManager.default
        if let e = fm.enumerator(at: dir, includingPropertiesForKeys: [.isDirectoryKey],
                                 options: [.skipsHiddenFiles, .skipsPackageDescendants]) {
            for case let url as URL in e {
                let isDir = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
                if isDir {
                    let html = url.appendingPathComponent("index.html")
                    if fm.fileExists(atPath: html.path) {
                        found.append(WallpaperItem(id: html.path, name: url.lastPathComponent, kind: .web))
                        e.skipDescendants()   // 網頁資料夾裡的 mp4 是它自己的素材
                    }
                } else if ["mp4", "mov", "m4v"].contains(url.pathExtension.lowercased()) {
                    let name = url.deletingPathExtension().lastPathComponent.replacingOccurrences(of: "_4K", with: "")
                    found.append(WallpaperItem(id: url.path, name: name, kind: .video))
                }
            }
        }
        let pixel = found.filter { $0.kind == .pixel }
        let rest = found.filter { $0.kind != .pixel }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        local = pixel + rest
        rebuild()
        guard !scanning, ProcessInfo.processInfo.environment["DESKMATES_WALLPAPER_DIR"] == nil else { return }
        scanning = true
        queue.async {
            let available = WEImport.subscriptions(in: WEImport.workshopDirs())
            DispatchQueue.main.async {
                self.scanning = false
                if available != self.workshop {
                    self.workshop = available
                    self.rebuild()
                }
            }
        }
    }

    func select(_ item: WallpaperItem) {
        if item.workshop && !FileManager.default.fileExists(atPath: item.id) { refresh(); return }
        if item.kind == .own, !OwnWallpaper.ready { OwnWallpaper.openSettings() }      // 換不回去：關掉我們的，打開系統設定讓你選
        if item.kind != .own, WallpaperChoice.now == OwnWallpaper.id { OwnWallpaper.putBack() }     // 要換上我們的了：先記住你現在這張
        WallpaperChoice.path = item.id
        current = item.id
        (NSApp.delegate as? AppDelegate)?.startWallpaper()
    }

    /// 系統桌布也換成同一張的靜態圖：影片沒蓋到時（切 Space、全螢幕切換、App 還沒開）露出來的也是它。
    /// 系統一次只換「現在這個 Space」，別的 Space 還記著之前那張：所以每張桌布的靜態圖用固定檔名留著，
    /// 別的 Space 記的檔案一直在、不會退回系統預設圖；切到哪個 Space 再補換（App 收到切 Space 就叫這裡）。
    /// 圖存在 ~/.deskmates/system-wallpaper/（wallpaper/ 外面，清單不會掃到）。
    /// 你原本的那張先記下來；選了「你的桌布」就換回去（OwnWallpaper.swift）
    func syncSystemWallpaper() {
        let path = WallpaperChoice.now
        if path == OwnWallpaper.id {
            if !OwnWallpaper.putBack(), OwnWallpaper.ready {      // 記得、檔案也在，macOS 卻不換
                WallpaperImport.shared.fail(L("換不回你原本的桌布，請到系統設定選", "Couldn't put your wallpaper back. Pick it in System Settings"))
            }
            return
        }
        guard !path.lowercased().hasSuffix(".html") else { return }  // Never reuse cached web thumbnails as system wallpaper.
        let dir = Art.dir.appendingPathComponent("system-wallpaper")
        if path == WallpaperChoice.pixel {      // 營火照螢幕的大小畫，一種大小一張
            for scr in NSScreen.screens {
                let size = scr.frame.size, pixels = CGSize(width: size.width * scr.backingScaleFactor, height: size.height * scr.backingScaleFactor)
                let url = Self.campfireStill(pixels, scale: scr.backingScaleFactor, in: dir)
                sync(url, on: [scr], in: dir) { [queue] done in queue.async { done(Campfire.picture(screen: size, pixels: pixels)) } }
            }
            return
        }
        guard let url = Self.still(for: path, in: dir) else { return }   // 桌布檔不見了
        sync(url, on: NSScreen.screens, in: dir) { done in
            let gen = AVAssetImageGenerator(asset: AVURLAsset(url: URL(fileURLWithPath: path)))
            gen.appliesPreferredTrackTransform = true
            gen.generateCGImageAsynchronously(for: CMTime(seconds: 3, preferredTimescale: 600)) { cg, _, _ in
                withExtendedLifetime(gen) { done(cg) }
            }
        }
    }

    /// 這些螢幕的系統桌布換成 url 那張靜態圖；還沒有就先叫 draw 畫（不在主執行緒回來）
    private func sync(_ url: URL, on screens: [NSScreen], in dir: URL, draw: (@escaping (CGImage?) -> Void) -> Void) {
        if FileManager.default.fileExists(atPath: url.path) { screens.forEach { OwnWallpaper.replace(on: $0, with: url) }; return }
        let key = url.lastPathComponent
        guard !makingStill.contains(key) else { return }
        makingStill.insert(key)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        draw { cg in
            // 先寫到暫存檔再換成正式檔名：寫到一半的檔不會被拿去當桌布
            var made = false
            if let cg {
                let tmp = dir.appendingPathComponent(".\(UUID().uuidString).jpg")
                if let dest = CGImageDestinationCreateWithURL(tmp as CFURL, UTType.jpeg.identifier as CFString, 1, nil) {
                    CGImageDestinationAddImage(dest, cg, [kCGImageDestinationLossyCompressionQuality: 0.92] as CFDictionary)
                    if CGImageDestinationFinalize(dest) {
                        made = (try? FileManager.default.moveItem(at: tmp, to: url)) != nil
                            || FileManager.default.fileExists(atPath: url.path)
                    }
                }
                try? FileManager.default.removeItem(at: tmp)
            }
            DispatchQueue.main.async {
                self.makingStill.remove(key)
                guard made else { return }      // 沒做出來：下次換桌布或切 Space 再試
                self.pruneStills(in: dir, keep: url)
                self.syncSystemWallpaper()      // 圖有了，這次就換上；做的時候又換了桌布、影片檔被換掉（檔名變了），就照現在的
            }
        }
    }

    /// 那張桌布的靜態圖放哪：檔名＝路徑＋修改時間的雜湊（同一個檔名內容不會變，系統照路徑快取也沒關係；換了檔案就換名字）
    static func still(for path: String, in dir: URL) -> URL? {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: path),
              let mtime = (attrs[.modificationDate] as? Date)?.timeIntervalSince1970 else { return nil }
        let digest = SHA256.hash(data: Data("\(path)|\(mtime)".utf8))
        return dir.appendingPathComponent(digest.prefix(10).map { String(format: "%02x", $0) }.joined() + ".jpg")
    }

    /// 營火的靜態圖：有以前那份照那份的檔案，內建的照 App 的版本（圖可能改過）；大小不同就是另一張
    static func campfireStill(_ pixels: CGSize, scale: CGFloat, in dir: URL, version: String? = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) -> URL {
        let old = still(for: Art.dir.appendingPathComponent("wallpaper/static.png").path, in: dir)?.lastPathComponent
        let digest = SHA256.hash(data: Data("campfire|\(old ?? version ?? "-")|\(Int(pixels.width))x\(Int(pixels.height))@\(scale)".utf8))
        return dir.appendingPathComponent(digest.prefix(10).map { String(format: "%02x", $0) }.joined() + ".jpg")
    }

    /// 別的 Space 可能還記著任何一張（看不到是哪張），所以不照清單刪：超過 60 張才刪最舊的（一張約 1–2MB）
    private func pruneStills(in dir: URL, keep: URL) {
        let files = ((try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.contentModificationDateKey], options: [.skipsHiddenFiles])) ?? [])
            .filter { $0.pathExtension == "jpg" && $0.lastPathComponent != keep.lastPathComponent }
        guard files.count > 59 else { return }
        let date = { (u: URL) in (try? u.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast }
        for f in files.sorted(by: { date($0) > date($1) }).dropFirst(59) { try? FileManager.default.removeItem(at: f) }
    }

    func setCarousel(_ on: Bool, seconds: Int? = nil) {
        carousel = on
        if let seconds { carouselSeconds = min(max(seconds, 10), 86_400) }
        UserDefaults.standard.set(on, forKey: "carousel")
        UserDefaults.standard.set(carouselSeconds, forKey: "carouselSeconds")
        restartCarousel()
    }

    /// 開著輪播就照間隔換下一張（App 打開時也叫一次）
    func restartCarousel() {
        carouselTimer?.invalidate()
        carouselTimer = nil
        guard carousel else { return }
        watchScreenOff()
        let t = Timer(timeInterval: TimeInterval(carouselSeconds), repeats: true) { [weak self] _ in
            guard let self, !self.asleep, !self.locked, WallpaperChoice.now != OwnWallpaper.id else { return }     // 用你自己的桌布時不輪播
            self.step(1, oursOnly: true)
        }
        RunLoop.main.add(t, forMode: .common)
        carouselTimer = t
    }

    private func watchScreenOff() {
        guard offObservers.isEmpty else { return }
        let ws = NSWorkspace.shared.notificationCenter, dc = DistributedNotificationCenter.default()
        offObservers = [
            ws.addObserver(forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main) { [weak self] _ in self?.asleep = true },
            ws.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { [weak self] _ in self?.asleep = false },
            dc.addObserver(forName: .init("com.apple.screenIsLocked"), object: nil, queue: .main) { [weak self] _ in self?.locked = true },
            dc.addObserver(forName: .init("com.apple.screenIsUnlocked"), object: nil, queue: .main) { [weak self] _ in self?.locked = false },
        ]
    }

    /// 換上一張（-1）／下一張（+1），到頭繞回來
    /// 小圖按右鍵「移除」：自己加的影片（連同旁邊的 .depth.png / .live.json）或網頁桌布的資料夾丟到垃圾桶。
    /// 像素營火不能移除。正在用的那張被移除，就換成前一張。
    func remove(_ item: WallpaperItem) {
        guard !item.workshop, item.kind != .pixel, item.kind != .own else { return }
        let fm = FileManager.default
        let url = URL(fileURLWithPath: item.id)
        guard url.standardizedFileURL.path.hasPrefix(dir.standardizedFileURL.path + "/") else { return }
        if item.id == current, let i = ours.firstIndex(of: item) {
            let rest = ours.filter { $0 != item }
            if let next = rest.isEmpty ? items.first : rest[max(0, i - 1)] { select(next) }      // 一張都沒有了：換回你自己的
        }
        let base = url.deletingPathExtension()
        let gone = item.kind == .web ? [url.deletingLastPathComponent()]
            : [url, base.appendingPathExtension("depth.png"), base.appendingPathExtension("live.json")]
        for f in gone where fm.fileExists(atPath: f.path) { try? fm.trashItem(at: f, resultingItemURL: nil) }
        thumbs[item.id] = nil
        refresh()
    }

    func step(_ d: Int, oursOnly: Bool = false) {
        if items.isEmpty { refresh() }
        let list = oursOnly ? ours : stops
        guard !list.isEmpty else { return }
        let n = list.count
        let i = list.firstIndex { $0.id == current } ?? (d > 0 ? -1 : 0)
        select(list[((i + d) % n + n) % n])
    }

    private func makeThumb(_ item: WallpaperItem) {
        switch item.kind {
        case .own:
            guard let own = ownTile else { return }
            queue.async { self.publish(item.id, OwnWallpaper.thumb(own.path, kept: own.kept)) }
        case .pixel:
            let size = NSScreen.screens.first?.frame.size ?? CGSize(width: 1440, height: 900)
            queue.async { self.publish(item.id, Campfire.thumb(screen: size)) }
        case .web:
            let folder = URL(fileURLWithPath: item.id).deletingLastPathComponent()
            queue.async {
                let img = ["preview.jpg", "preview.png", "preview.gif"].lazy
                    .compactMap { NSImage(contentsOf: folder.appendingPathComponent($0)) }.first
                self.publish(item.id, img)
            }
        case .video:
            let gen = AVAssetImageGenerator(asset: AVURLAsset(url: URL(fileURLWithPath: item.id)))
            gen.appliesPreferredTrackTransform = true
            gen.maximumSize = CGSize(width: 320, height: 180)
            gen.generateCGImageAsynchronously(for: CMTime(seconds: 3, preferredTimescale: 600)) { cg, _, _ in
                withExtendedLifetime(gen) {
                    self.publish(item.id, cg.map { NSImage(cgImage: $0, size: NSSize(width: $0.width, height: $0.height)) })
                }
            }
        }
    }

    private func publish(_ id: String, _ img: NSImage?) {
        guard let img else { return }
        DispatchQueue.main.async {
            self.thumbs[id] = img
        }
    }
}

// 一排小圖（16:9），目前那張有框，換了會自己捲到中間。高 72pt×k，兩邊箭頭各 24pt×k（k＝放大倍數，直接畫大不糊）
struct WallpaperPickerView: View {
    @ObservedObject var lib = WallpaperLibrary.shared
    var k: CGFloat = 1
    static let height: CGFloat = 72
    private var tileW: CGFloat { 80 * k }
    private var tileH: CGFloat { 45 * k }
    private var accent: Color { Palette.accent }      // 主題色（設定卡可以換）

    var body: some View {
        HStack(spacing: 0) {
            arrow("chevron.left") { lib.step(-1) }
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 8 * k) {
                        if lib.hidePixel {
                            Button { lib.setPixelHidden(false) } label: {
                                Label(L("顯示營火", "Show campfire"), systemImage: "flame").pill()
                            }.buttonStyle(.plain)
                        }
                        ForEach(lib.items) { item in
                            Button { lib.select(item) } label: { tile(item) }
                                .buttonStyle(.plain)
                                .overlay(alignment: .topTrailing) { if lib.hovered == item.id { cross(item) } }
                                .onHover { inside in
                                    if inside { lib.hovered = item.id } else if lib.hovered == item.id { lib.hovered = nil }
                                }
                                .contextMenu {
                                    if item.kind == .pixel {
                                        Button(L("從清單隱藏", "Hide from list")) { lib.setPixelHidden(true) }
                                    } else if !item.workshop, item.kind != .own {
                                        Button(L("移除（丟到垃圾桶）", "Remove (to the Trash)")) { lib.remove(item) }
                                    }
                                }
                                .onAppear { lib.requestThumb(item) }
                                .id(item.id)
                        }
                    }
                    .padding(.horizontal, 10 * k)
                }
                .mask(edgeFade)
                .onAppear {
                    lib.refresh()
                    DispatchQueue.main.async { proxy.scrollTo(lib.current, anchor: .center) }
                }
                .onChange(of: lib.current) { _, id in
                    withAnimation(.easeInOut(duration: 0.25)) { proxy.scrollTo(id, anchor: .center) }
                }
            }
            arrow("chevron.right") { lib.step(1) }
        }
        .frame(height: Self.height * k)
    }

    // 兩邊淡出，看得出後面還有
    private var edgeFade: some View {
        HStack(spacing: 0) {
            LinearGradient(colors: [.clear, .white], startPoint: .leading, endPoint: .trailing).frame(width: 14 * k)
            Color.white
            LinearGradient(colors: [.white, .clear], startPoint: .leading, endPoint: .trailing).frame(width: 14 * k)
        }
    }

    /// 滑過小圖時右上角的 ✕，按一下就拿掉（跟右鍵選單一樣）：自己加的丟到垃圾桶，像素營火從清單隱藏；
    /// 訂閱的桌布不是我們的檔案，沒有 ✕
    @ViewBuilder private func cross(_ item: WallpaperItem) -> some View {
        if item.kind != .own, item.kind == .pixel || !item.workshop {
            Button {
                lib.hovered = nil
                if item.kind == .pixel { lib.setPixelHidden(true) } else { lib.remove(item) }
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 7.5 * k, weight: .bold))
                    .foregroundColor(.white)
                    .frame(width: 16 * k, height: 16 * k)
                    .background(Circle().fill(Color.black.opacity(0.62)))
                    .overlay(Circle().stroke(Color.white.opacity(0.35), lineWidth: 0.5))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .padding(4 * k)
            .help(item.kind == .pixel ? L("從清單隱藏", "Hide from list") : L("移除（丟到垃圾桶）", "Remove (to the Trash)"))
            .transition(.opacity)
        }
    }

    private func arrow(_ symbol: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13 * k, weight: .bold))
                .foregroundColor(.white.opacity(lib.stops.count > 1 ? 0.75 : 0.2))
                .frame(width: 24 * k, height: tileH)
                .contentShape(Rectangle())
                .offset(y: -7 * k)   // 對齊小圖，不是連名字一起的中間
        }
        .buttonStyle(.plain)
        .disabled(lib.stops.count < 2)
    }

    private func tile(_ item: WallpaperItem) -> some View {
        let on = item.id == lib.current
        return VStack(spacing: 4 * k) {
            ZStack {
                Palette.sep
                if let t = lib.thumbs[item.id] {
                    Image(nsImage: t)
                        .resizable()
                        .interpolation(item.kind == .pixel ? .none : .medium)
                        .aspectRatio(contentMode: .fill)
                } else if item.kind == .own {      // 拿不到圖（會動的桌布）、或換不回去
                    Image(systemName: lib.ownReady ? "photo" : "gearshape").font(.system(size: 14 * k)).foregroundColor(.white.opacity(0.6))
                }
            }
            .frame(width: tileW, height: tileH)
            .clipShape(RoundedRectangle(cornerRadius: 6 * k, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 6 * k, style: .continuous)
                .stroke(on ? accent : Palette.fill, lineWidth: on ? 2 * k : 1))
            Text(item.name)
                .font(.system(size: 9 * k, weight: on ? .semibold : .regular, design: .rounded))
                .foregroundColor(.white.opacity(on ? 1 : 0.6))
                .lineLimit(1)
                .frame(width: tileW)
        }
        .contentShape(Rectangle())
        .help(item.kind != .own ? "" : lib.ownReady
              ? L("關掉 Deskmates 的桌布，換回你原本的", "Turn off Deskmates wallpapers and put your own back")
              : L("Deskmates 換掉你的桌布時還沒有記下來，換不回去。按一下會關掉 Deskmates 的桌布，到系統設定選一張",
                  "Deskmates changed your wallpaper before it knew how to remember it, so it can't put it back. Click to turn off Deskmates wallpapers and pick one in System Settings"))
    }
}

// 桌布分頁上面那排：輪播開關，開著時選多久換一張
struct CarouselBar: View {
    @ObservedObject var lib = WallpaperLibrary.shared
    @ObservedObject var imp = WallpaperImport.shared
    private var accent: Color { Palette.accent }

    var body: some View {
        HStack(spacing: 6) {
            pill(lib.carousel ? L("輪播中", "Rotating") : L("輪播", "Rotate"), icon: lib.carousel ? "play.circle.fill" : "play.circle", on: lib.carousel) {
                lib.setCarousel(!lib.carousel)
            }
            if lib.carousel {
                ForEach([15, 30, 60, 300, 600, 1800, 3600], id: \.self) { t in
                    pill(t < 60 ? L("\(t) 秒", "\(t)s") : t < 3600 ? L("\(t / 60) 分", "\(t / 60)m") : L("1 小時", "1h"), icon: nil, on: lib.carouselSeconds == t) {
                        lib.setCarousel(true, seconds: t)
                    }
                }
            }
            Spacer(minLength: 0)
            // 加影片：選檔（也可以直接把影片拖到這一頁）；做深度圖時顯示進度，失敗顯示原因
            if let st = imp.status {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.mini)
                    Text(st)
                }
                .pill(.choice, small: true)
                if imp.engineBusy { pill(L("取消", "Cancel"), icon: nil, on: false) { WEImport.shared.cancel() } }
            } else {
                if let e = imp.error {
                    Text(e).font(.ui(.small)).foregroundStyle(Palette.red).lineLimit(1).help(e)
                }
                if !lib.workshop.isEmpty || lib.showWorkshop {
                    Button { lib.toggleWorkshop() } label: {
                        Image(systemName: "square.stack.3d.up.fill").pill(on: lib.showWorkshop, small: true, iconOnly: true)
                    }.buttonStyle(.plain)
                    .help(lib.showWorkshop ? L("隱藏訂閱桌布", "Hide Workshop wallpapers") : L("顯示本機已訂閱的影片和網頁", "Show local Workshop videos and web wallpapers"))
                }
                pill("Wallpaper Engine", icon: "arrow.down.circle", on: false) { WEImport.shared.fromClipboard() }
                    .help(L("匯入你在 Wallpaper Engine 訂閱、已經下載到這台電腦的桌布：複製它在創意工坊的網址，再按這裡，會轉好、換上。還沒訂閱的會在 Steam 打開它的頁面讓你訂閱。Deskmates 跟 Wallpaper Engine 沒有關係；桌布的版權屬於各自的作者，只給你自己用",
                             "Bring in a wallpaper you subscribed to in Wallpaper Engine and that is already on this computer: copy its Workshop link, then press here to convert and switch to it. One you haven't subscribed to opens its page in Steam. Deskmates isn't affiliated with Wallpaper Engine; wallpapers belong to their creators and are for your own use"))
                pill(L("加影片", "Add video"), icon: "plus", on: false) { imp.choose() }
            }
        }
    }

    private func pill(_ text: String, icon: String?, on: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if let icon { Image(systemName: icon) }
                Text(text)
            }
            .pill(on ? .chosen : .action, small: true)
        }
        .buttonStyle(.plain)
    }
}

// 卡片的底：頂端到 black 點（島的底）是純黑，跟系統的島接起來看不出縫；再往下是跟房子視窗一樣的液態玻璃
struct CardBackdrop: View {
    let black: CGFloat
    var radius: CGFloat = 0
    /// 玻璃上壓多暗（設定卡的「卡片背景」）
    var tint: Double = 0.16

    /// 清透（跟房子的視窗一樣）、霧面、深色
    static func tint(_ setting: String?) -> Double { setting == "dark" ? 0.82 : setting == "frost" ? 0.48 : 0.16 }

    var body: some View {
        GeometryReader { geo in
            let h = geo.size.height
            if h > black + 1 {
                let b = max(0, black / h)
                // 系統的毛玻璃（視窗伺服器在 GPU 上直接模糊底下的桌布，自己對齊、跟著動，app 不用抓畫面）
                ZStack {
                    #if compiler(>=6.2)
                    if #available(macOS 26, *) { Glass(radius: radius) } else { BehindBlur() }
                    #else
                    BehindBlur()
                    #endif
                    LinearGradient(stops: [
                        .init(color: .black, location: 0),
                        .init(color: .black, location: b),
                        .init(color: .black.opacity(tint), location: max(b, min(1, (black + 28) / h))),   // 壓一點暗，字才看得清楚（清透時跟房子的視窗一樣）
                        .init(color: .black.opacity(tint), location: 1),
                    ], startPoint: .top, endPoint: .bottom)
                }
            }
        }
        .allowsHitTesting(false)
    }
}

/// macOS 26 的液態玻璃（跟 iPhone 選單一樣：透明、邊緣折光）；舊的 Xcode 沒有這個類別
#if compiler(>=6.2)
@available(macOS 26, *)
private struct Glass: NSViewRepresentable {
    let radius: CGFloat
    func makeNSView(context: Context) -> NSGlassEffectView {
        let v = NSGlassEffectView()
        v.style = .clear        // 跟房子的視窗一樣：清透、邊緣折光
        v.appearance = NSAppearance(named: .darkAqua)
        return v
    }
    func updateNSView(_ v: NSGlassEffectView, context: Context) { v.cornerRadius = radius }
}
#endif

private struct BehindBlur: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = .hudWindow
        v.blendingMode = .behindWindow
        v.state = .active
        v.appearance = NSAppearance(named: .darkAqua)
        return v
    }
    func updateNSView(_ v: NSVisualEffectView, context: Context) {}
}
