import AppKit
import DeskArt
import SwiftUI

let notifyName = Notification.Name("com.crazyjimmy0623.deskmates.notify")
let reopenName = Notification.Name("com.crazyjimmy0623.deskmates.reopen")   // 又開了一份 App：那一份結束，叫開著的這隻出來

extension Notification.Name {
    static let deskToast = Notification.Name("deskToast")      // 引擎要說的話（Deskmates.swift → 島）
    static let deskOpenGift = Notification.Name("deskOpenGift")    // 房子視窗的解鎖路線上按了升級禮物：島打開卡片、停在招募
}

// `Deskmates notify 訊息`：叫已經開著的邦邦跳出來說話，然後結束
if CommandLine.arguments.count >= 3, CommandLine.arguments[1] == "notify" {
    let msg = CommandLine.arguments[2...].joined(separator: " ")
    DistributedNotificationCenter.default().postNotificationName(
        notifyName, object: msg, userInfo: nil, deliverImmediately: true)
    exit(0)
}

// `Deskmates depth 影片…`：幫影片做深度圖（影片旁邊的 .depth.png），不用 Python
if CommandLine.arguments.count >= 2, CommandLine.arguments[1] == "depth" {
    if CommandLine.arguments.count < 3 { FileHandle.standardError.write(L("用法：Deskmates depth 影片.mp4 [更多影片…]\n", "Usage: Deskmates depth video.mp4 [more videos…]\n").data(using: .utf8)!); exit(2) }
    var bad = false
    for path in CommandLine.arguments[2...] {
        let url = URL(fileURLWithPath: path)
        do { try WallpaperImport.shared.makeDepth(url); print("->", url.deletingPathExtension().appendingPathExtension("depth.png").path) }
        catch { FileHandle.standardError.write("\(path): \(error.localizedDescription)\n".data(using: .utf8)!); bad = true }
    }
    exit(bad ? 1 : 0)
}

// `Deskmates status <名字> working|waiting|done|end [在做什麼…]`：任何 AI 或腳本回報狀態，跟 Claude 列在同一張清單
// （寫進 ~/.cache/claude-status/，格式跟 tools/claude-hooks/claude-status.sh 一樣，多一欄是哪個 AI）
if CommandLine.arguments.count >= 2, CommandLine.arguments[1] == "status" {
    let a = CommandLine.arguments
    let name = a.count > 2 ? a[2] : "", state = a.count > 3 ? a[3] : ""
    let clean = { (s: String) in s.replacingOccurrences(of: "\t", with: " ").replacingOccurrences(of: "\n", with: " ").replacingOccurrences(of: "\r", with: " ") }
    let safe = name.filter { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" || $0 == "." }.trimmingCharacters(in: CharacterSet(charactersIn: "."))
    let states = ["working", "waiting", "done", "end"]
    guard !safe.isEmpty, states.contains(state) else {
        FileHandle.standardError.write(L("用法：Deskmates status <名字> working|waiting|done|end [在做什麼]\n", "Usage: Deskmates status <name> working|waiting|done|end [what it is doing]\n").data(using: .utf8)!)
        exit(2)
    }
    let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".cache/claude-status")
    let file = dir.appendingPathComponent("ai-" + safe)
    let fail = { (why: String) -> Never in FileHandle.standardError.write(L("Deskmates status：\(why)\n", "Deskmates status: \(why)\n").data(using: .utf8)!); exit(1) }
    if state == "end" {
        if FileManager.default.fileExists(atPath: file.path) { do { try FileManager.default.removeItem(at: file) } catch { fail(L("刪不掉 \(file.path)", "Couldn't delete \(file.path)")) } }
        exit(0)
    }
    let title = a.count > 4 ? clean(a[4...].joined(separator: " ")) : clean(name)
    let agent = clean(name.split(separator: ":").first.map(String.init) ?? name)
    let line = [state, String(Int(Date().timeIntervalSince1970)), "-", title.isEmpty ? clean(name) : title, "s", "-", "-", "-", agent].joined(separator: "\t") + "\n"
    do {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try line.data(using: .utf8)!.write(to: file, options: .atomic)
    } catch { fail(L("寫不進 \(file.path)", "Couldn't write \(file.path)")) }
    exit(0)
}

// `Deskmates hook <codex|agy> <事件>`：Codex、Antigravity 的 hook 叫的（AgentHooks.swift 裝的）。
// 事件的 JSON 從 stdin 來；不管成不成都回 {}、exit 0，不能擋到 AI
if CommandLine.arguments.count >= 4, CommandLine.arguments[1] == "hook" {
    let data = FileHandle.standardInput.readDataToEndOfFile()
    if let p = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
        AgentHooks.report(CommandLine.arguments[2], CommandLine.arguments[3], p)
    }
    print("{}")
    exit(0)
}

LaunchEnv.clean()      // 上面那些指令要用到原本的環境，所以等它們都過了才清

// 開機時啟動已經關掉，launchd 還照舊的那份把 App 叫起來（當掉之後）：不開（Core/LoginItem.swift）
if LoginItem.stray { exit(0) }

// 已經有一隻開著就結束，叫它把島打開（開機自動啟動之後又手動點開；LaunchAgent 自己開的不叫）。
// 用檔案鎖：同時開兩隻也只會留一隻。exit(0) 讓 launchd 不會再重開；鎖跟著程式結束自動放掉
let instanceLock: Int32 = {
    let fd = open(NSTemporaryDirectory() + "com.crazyjimmy0623.deskmates.lock", O_CREAT | O_RDWR, 0o600)
    if fd < 0 { exit(0) }
    if flock(fd, LOCK_EX | LOCK_NB) != 0 {
        if !LoginItem.isJob {
            DistributedNotificationCenter.default().postNotificationName(reopenName, object: nil, userInfo: nil, deliverImmediately: true)
        }
        exit(0)
    }
    return fd
}()

// 以前叫 KnightNotch。那一隻還開著就讓它（exit(0)，launchd 不會一直重開）：跑一次 tools/login-item.sh 會把它換掉。
// 它沒在跑：握住它的鎖，把它留下的資料夾和設定搬過來（在讀任何設定之前）
let oldInstanceLock: Int32 = {
    guard let fd = Migration.holdOldLock() else {
        NSLog("Deskmates: 舊名字的 KnightNotch 還開著，這次不開。跑一次 tools/login-item.sh 換成新的")
        exit(0)
    }
    return fd
}()
Migration.fromKnightNotch()

// MARK: - 圖

enum Art {
    static let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".deskmates")
    static let bunbun = Mascot(Mascot.standard)   // 桌布營火旁那隻固定是邦邦
    static var idle: Anim? { bunbun.idle }
}

// 角色：每個一個資料夾，裡面 idle＝平常、walk＝走路（沒有就用 idle）、pet＝被摸、rest＝深夜休息（tools/import_frames.py 產）。
// 邦邦在 ~/.deskmates/frames/，其他角色在 ~/.deskmates/characters/<名字>/。沒有圖就畫一團代替
struct Mascot {
    static let standard = "邦邦"
    /// 選單上的名字
    static func title(_ name: String) -> String { name == standard ? L("邦邦", "Bunbun") : name }
    let name: String
    let idle: Anim?
    let walk: Anim?
    let pet: Anim?
    let rest: Anim?

    init(_ name: String) {
        self.name = name
        let base = name == Self.standard ? Art.dir.appendingPathComponent("frames")
                                         : Art.dir.appendingPathComponent("characters").appendingPathComponent(name)
        idle = Anim(dir: base.appendingPathComponent("idle"))
        walk = Anim(dir: base.appendingPathComponent("walk"))
        pet = Anim(dir: base.appendingPathComponent("pet"))
        rest = Anim(dir: base.appendingPathComponent("rest"))
    }

    // 邦邦＋characters/ 裡有 idle 的資料夾
    static var all: [String] {
        let dir = Art.dir.appendingPathComponent("characters")
        let names = ((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? [])
            .filter { $0 != standard && FileManager.default.fileExists(atPath: dir.appendingPathComponent($0).appendingPathComponent("idle").path) }
            .sorted()
        return [standard] + names
    }

    func island(at d: Date) -> Anim? {
        resting(at: d) ? rest : idle
    }

    // 深夜（23 點到 6 點）有休息動畫就休息：小騎士停下來不走
    func resting(at d: Date) -> Bool {
        let h = Calendar.current.component(.hour, from: d)
        return rest != nil && (h >= 23 || h < 6)
    }
}

// 格子動畫：資料夾裡的 NN_<毫秒>ms.png
struct Anim {
    let frames: [NSImage]
    let durs: [Double]
    let total: Double
    var size: CGSize { frames[0].size }

    init?(dir: URL) {
        let files = ((try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "png" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        var fs: [NSImage] = [], ds: [Double] = []
        for f in files {
            guard let img = NSImage(contentsOf: f) else { continue }
            let tail = f.deletingPathExtension().lastPathComponent.split(separator: "_").last ?? ""
            fs.append(img)
            ds.append((Double(tail.replacingOccurrences(of: "ms", with: "")) ?? 100) / 1000)
        }
        guard !fs.isEmpty else { return nil }
        frames = fs
        durs = ds
        total = ds.reduce(0, +)
    }

    func frame(at t: Double) -> NSImage {
        var r = t.truncatingRemainder(dividingBy: total)
        for (i, d) in durs.enumerated() {
            if r < d { return frames[i] }
            r -= d
        }
        return frames[frames.count - 1]
    }
}

/// 像素圖不模糊地放大到 size；outline＝四邊描 1 點框（白色角色在亮的底上才看得到）
struct PixelImage: View {
    let img: NSImage
    let size: CGSize
    var outline: Color? = nil
    var ghost = false      // 還沒拿到：只畫淡淡的白色剪影（Tokens silhouette）

    var body: some View {
        ZStack {
            if ghost {
                Image(nsImage: img).renderingMode(.template).resizable().interpolation(.none)
                    .foregroundStyle(Palette.ghost).frame(width: size.width, height: size.height)
            } else if let outline {
                ForEach(0..<4, id: \.self) { i in
                    Image(nsImage: img).renderingMode(.template).resizable().interpolation(.none)
                        .foregroundStyle(outline)
                        .frame(width: size.width, height: size.height)
                        .offset(x: [-1, 1, 0, 0][i], y: [0, 0, -1, 1][i])
                }
            }
            if !ghost { Image(nsImage: img).resizable().interpolation(.none).frame(width: size.width, height: size.height) }
        }
    }
}

// 像素圖照整數倍放大、不模糊
struct Sprite: View {
    var pick: (Date) -> Anim
    var scale: CGFloat

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1.0 / 20)) { ctx in
            let img = pick(ctx.date).frame(at: ctx.date.timeIntervalSinceReferenceDate)
            let w = img.size.width * scale, h = img.size.height * scale
            Image(nsImage: img).resizable().interpolation(.none).frame(width: w, height: h)
        }
    }
}

// MARK: - 邦邦

// 只裝命令列工具時 @State 巨集不能用，動作照時間算
struct Bunbun: View {
    var awake: Bool
    var size: CGFloat

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1.0 / 30)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            let bob = sin(t * (awake ? 6 : 1.8)) * size * 0.04
            let blink = awake && t.truncatingRemainder(dividingBy: 3.2) < 0.14
            drawn(blink: blink)
                .frame(width: size, height: size)
            .offset(y: bob)
        }
    }

    // 沒有自訂圖時畫一團代替
    func drawn(blink: Bool) -> some View {
        let cream = Color(red: 0.97, green: 0.90, blue: 0.78)
        let eyeH = (awake && !blink) ? size * 0.12 : size * 0.03
        return ZStack {
            HStack(spacing: size * 0.28) {
                Capsule().fill(cream).frame(width: size * 0.16, height: size * 0.34)
                Capsule().fill(cream).frame(width: size * 0.16, height: size * 0.34)
            }
            .offset(y: -size * 0.3)
            Ellipse().fill(cream).frame(width: size * 0.9, height: size * 0.72).offset(y: size * 0.08)
            HStack(spacing: size * 0.22) {
                Capsule().fill(.black).frame(width: size * 0.09, height: eyeH)
                Capsule().fill(.black).frame(width: size * 0.09, height: eyeH)
            }
            .offset(y: size * 0.04)
            HStack(spacing: size * 0.42) {
                Circle().fill(Color.pink.opacity(0.5)).frame(width: size * 0.12)
                Circle().fill(Color.pink.opacity(0.5)).frame(width: size * 0.12)
            }
            .offset(y: size * 0.16)
        }
    }
}

// MARK: - App

final class AppDelegate: NSObject, NSApplicationDelegate {
    lazy var island = IslandController()   // 動態島那隻邦邦（Island/IslandController.swift）
    var wallpaper: DesktopWallpaper?
    private let openedAt = ProcessInfo.processInfo.systemUptime
    private var started = false      // 島出來了（第一次用要先走完權限設定）

    func applicationDidFinishLaunching(_ n: Notification) {
        LoginItem.openedAsItem = LoginItem.isLoginEvent(NSAppleEventManager.shared().currentAppleEvent)
        NSApp.setActivationPolicy(.accessory)
        DistributedNotificationCenter.default().addObserver(forName: reopenName, object: nil, queue: .main) { [weak self] _ in self?.reopened() }
        WheelSideways.shared.install()
        if SelfTest.testing || SelfTest.demo || SelfTest.flight || ProcessInfo.processInfo.environment["DESKMATES_PIN"] != nil {
            startFeatures()
        } else {
            PermissionGuide.shared.launch { [weak self] in self?.startFeatures() }
            let guide = NSApp.windows.first { $0 is PermissionPanel && $0.isVisible }
            LaunchNotice.show(on: guide?.screen ?? IslandController.pickScreen() ?? NSScreen.main,
                              avoiding: guide?.frame)
        }
    }

    /// 開著的時候在 Finder、Spotlight 又點了一次
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        reopened()
        return false
    }

    /// 又被打開一次：島打開給你看（Windows：index.js 的 second-instance）。還在權限設定那一步就把它拿到前面
    private func reopened() {
        guard LoginItem.answers(atLogin: LoginItem.isJob || LoginItem.openedAsItem, after: ProcessInfo.processInfo.systemUptime - openedAt) else { return }
        if started { island.comeUp() } else { PermissionGuide.shared.begin() }
    }

    private func startFeatures() {
        started = true
        DispatchQueue.global(qos: .utility).async { LoginItem.tidy() }
        // 睡醒：另一台電腦可能玩過了，馬上問一次
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { _ in
            DeskmatesLink.engine?.sync.run()
        }
        island.start()
        startWallpaper()
        WallpaperLibrary.shared.restartCarousel()

        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            self?.island.layout()
            self?.screensChanged()
        }

        // 切 Space：系統桌布一次只換一個 Space，切過去時把那個 Space 的也換成現在這張（下次切過來就對了）
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main
        ) { _ in WallpaperLibrary.shared.syncSystemWallpaper() }

        DistributedNotificationCenter.default().addObserver(
            forName: notifyName, object: nil, queue: .main
        ) { [weak self] note in self?.island.say(note.object as? String ?? "") }
        NotificationCenter.default.addObserver(forName: .deskOpenGift, object: nil, queue: .main) { [weak self] _ in self?.island.openGift() }
        NotificationCenter.default.addObserver(forName: .deskOpenWardrobe, object: nil, queue: .main) { [weak self] note in
            if let who = note.object as? String { self?.island.openWardrobe(who) }
        }
        NotificationCenter.default.addObserver(forName: .deskToast, object: nil, queue: .main) { [weak self] note in
            if let t = note.object as? String, !t.isEmpty, Config.shared.matesOn { self?.island.say(t) }   // 夥伴關掉：升級、成就不說
        }
        // 有新版本：島上說一次（夥伴關掉也說），設定 › 資料管理 有下載鍵（App/UpdateCheck.swift）
        if !(SelfTest.testing || SelfTest.demo || SelfTest.flight) {
            UpdateCheck.shared.start { [weak self] version in
                self?.island.say(L("Deskmates \(version) 出來了！到設定 › 資料管理 下載", "Deskmates \(version) is out! Get it in Settings › Data"))
            }
        }
    }

    // 系統說「螢幕變了」：等它說完（0.4 秒內沒有再說；一直說個不停最多等 2 秒），桌布的視窗真的跟螢幕對不上才重蓋。
    // 拍一張螢幕截圖系統會連說幾十次、螢幕其實沒變；每次都重蓋，桌布就一直閃
    private var screensCheck: DispatchWorkItem?
    private var screensSince: TimeInterval?
    private func screensChanged() {
        screensCheck?.cancel()
        let now = ProcessInfo.processInfo.systemUptime, since = screensSince ?? now
        screensSince = since
        let check = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.screensSince = nil
            func sorted(_ frames: [NSRect]) -> [String] { frames.map { NSStringFromRect($0) }.sorted() }
            if let w = self.wallpaper, sorted(w.desktopWindows.map(\.frame)) != sorted(NSScreen.screens.map(\.frame)) { w.buildWindows() }
            WallpaperLibrary.shared.syncSystemWallpaper()     // 新接上的螢幕也換成同一張（已經是那張的不動）
        }
        screensCheck = check
        DispatchQueue.main.asyncAfter(deadline: .now() + (now - since > 1.6 ? 0 : 0.4), execute: check)
    }

    // 選影片就用影片（旁邊有深度圖就用會跟滑鼠互動的）、選 html 就用網頁、選營火就用營火（有以前那份用以前那份），選自己的就什麼都不蓋
    func startWallpaper() {
        let old = wallpaper
        switch WallpaperChoice.now {
        case OwnWallpaper.id: wallpaper = nil
        case WallpaperChoice.pixel: wallpaper = Wallpaper() ?? Campfire()
        default: wallpaper = LiveWallpaper() ?? VideoWallpaper() ?? WebWallpaper() ?? (WallpaperChoice.oldCampfire ? Wallpaper() : nil)
        }
        wallpaper?.start()
        if let old { WallpaperTransition.run(old: old, new: wallpaper) }   // 新桌布準備好再淡出舊桌布
        WallpaperLibrary.shared.syncSystemWallpaper()
    }
}

// 房間的光、調色、泛光交給顯示卡（沒有顯示卡時自己退回 CPU 算）
FastFrame.useGPU = true
let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
