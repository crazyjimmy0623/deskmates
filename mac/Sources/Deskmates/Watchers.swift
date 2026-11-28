import AppKit
import CoreAudio
import Darwin
import SwiftUI

// MARK: - Unity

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
        let re = try! NSRegularExpression(pattern: "Build completed with a result of '(\\w+)' in (\\d+) seconds")
        for m in re.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            guard let r1 = Range(m.range(at: 1), in: text), let r2 = Range(m.range(at: 2), in: text) else { continue }
            out.append((text[r1] == "Succeeded", Int(text[r2]) ?? 0))
        }
        return out
    }
}

// MARK: - GPT／Gemini

// 正在跑的 codex exec（GPT 複查）、agy -p（Gemini 複查，執行檔叫 antigravity）；同一種跑幾個都只算一隻。
// 讀不到程序清單回傳 nil（不要當成都跑完了）
enum AgentWatch {
    static func read() -> Set<Walker.Kind>? {
        let n = proc_listallpids(nil, 0)
        guard n > 0 else { return nil }
        var pids = [pid_t](repeating: 0, count: Int(n) + 64)
        let got = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size))   // 回傳的是幾個 pid
        guard got > 0 else { return nil }
        var out = Set<Walker.Kind>()
        var name = [CChar](repeating: 0, count: 256)
        for pid in pids.prefix(Int(got)) where pid > 0 {
            guard proc_name(pid, &name, UInt32(name.count)) > 0 else { continue }
            let s = String(cString: name)
            if s == "codex", !out.contains(.gpt), args(pid).dropFirst().prefix(12).contains("exec") {
                out.insert(.gpt)
            } else if s == "antigravity", !out.contains(.gemini), args(pid).contains("-p") {
                out.insert(.gemini)
            }
        }
        return out
    }

    // 別的程式的參數（KERN_PROCARGS2：argc、執行檔路徑、再來一個一個參數）
    private static func args(_ pid: pid_t) -> [String] {
        var mib = [CTL_KERN, KERN_PROCARGS2, pid]
        var size = 0
        guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > 8 else { return [] }
        var buf = [UInt8](repeating: 0, count: size)
        guard sysctl(&mib, 3, &buf, &size, nil, 0) == 0, size > 8 else { return [] }
        let argc = Int(buf.withUnsafeBytes { $0.load(as: Int32.self) })
        var i = 4
        while i < size && buf[i] != 0 { i += 1 }
        while i < size && buf[i] == 0 { i += 1 }
        var out: [String] = []
        while out.count < argc && i < size {
            let start = i
            while i < size && buf[i] != 0 { i += 1 }
            out.append(String(decoding: buf[start..<i], as: UTF8.self))
            i += 1
        }
        return out
    }
}

// MARK: - 麥克風

// 有程式在用麥克風時，系統的島會亮一顆橘點、變寬（約 111 點），但輔助使用讀不到那塊。
// 問 CoreAudio 每個程式有沒有在收音（系統亮橘點看的也是這個，只讀狀態，不會跳權限）
enum MicWatch {
    static func inUse() -> Bool {
        guard #available(macOS 14.2, *) else { return false }
        let sys = AudioObjectID(kAudioObjectSystemObject)
        var a = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyProcessObjectList,
                                           mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(sys, &a, 0, nil, &size) == noErr, size > 0 else { return false }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(sys, &a, 0, nil, &size, &ids) == noErr else { return false }
        let me = getpid()
        return ids.prefix(Int(size) / MemoryLayout<AudioObjectID>.size).contains { id in
            var input: UInt32 = 0, pid: pid_t = 0
            var n = UInt32(MemoryLayout<UInt32>.size)
            var q = AudioObjectPropertyAddress(mSelector: kAudioProcessPropertyIsRunningInput,
                                               mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
            guard AudioObjectGetPropertyData(id, &q, 0, nil, &n, &input) == noErr, input != 0 else { return false }
            n = UInt32(MemoryLayout<pid_t>.size)
            q.mSelector = kAudioProcessPropertyPID
            return AudioObjectGetPropertyData(id, &q, 0, nil, &n, &pid) != noErr || pid != me
        }
    }
}

// MARK: - 正在播的歌

// 系統的「正在播放」：MediaRemote 只給蘋果簽名的程式讀，所以叫系統的 osascript（JavaScript）去讀，約 0.07 秒，放背景、限時。
// 讀得到歌名、歌手、播到哪、在不在播、哪個 app；讀不到封面。封面：Music 在播時叫 osascript 問 Music（第一次系統會問要不要讓 Deskmates 控制「音樂」）。
// 上一首／播放暫停／下一首：模擬鍵盤的媒體鍵（要輔助使用權限），哪個 app 在播都能控制
struct NowPlaying: Equatable {
    var title: String
    var artist: String
    var playing: Bool
    var app: String          // 在播的 app（bundle id）
    var elapsed: Double      // 讀的那一刻播到第幾秒
    var duration: Double     // 0＝不知道
    var stamp: Date          // elapsed 是哪一刻的
    var rate: Double

    /// 現在播到第幾秒（在播卻沒給速度的 app 當一倍速）
    func position(at d: Date) -> Double {
        let p = elapsed + (playing ? d.timeIntervalSince(stamp) * (rate > 0 ? rate : 1) : 0)
        return duration > 0 ? min(max(p, 0), duration) : max(p, 0)
    }
}

enum MediaControl {
    private static let script = """
    ObjC.import('Foundation');
    function run() {
      $.NSBundle.bundleWithPath('/System/Library/PrivateFrameworks/MediaRemote.framework/').load;
      const R = $.NSClassFromString('MRNowPlayingRequest');
      if (!R || R.isNil()) return '{}';
      const item = R.localNowPlayingItem;
      if (!item || item.isNil()) return '{}';
      const info = item.nowPlayingInfo;
      const g = k => { const v = info.objectForKey(k); return (v && !v.isNil()) ? ObjC.unwrap(v) : null; };
      const ts = info.objectForKey('kMRMediaRemoteNowPlayingInfoTimestamp');
      let app = null;
      try { app = ObjC.unwrap(R.localNowPlayingPlayerPath.client.bundleIdentifier); } catch (e) {}
      return JSON.stringify({ title: g('kMRMediaRemoteNowPlayingInfoTitle'), artist: g('kMRMediaRemoteNowPlayingInfoArtist'),
                              playing: ObjC.unwrap(R.localIsPlaying), app: app,
                              elapsed: g('kMRMediaRemoteNowPlayingInfoElapsedTime'), duration: g('kMRMediaRemoteNowPlayingInfoDuration'),
                              rate: g('kMRMediaRemoteNowPlayingInfoPlaybackRate'),
                              stamp: (ts && !ts.isNil()) ? ts.timeIntervalSince1970 : null });
    }
    """

    /// 背景佇列上叫；讀不到（沒在播、osascript 卡住）回 nil
    static func read() -> NowPlaying? {
        guard let data = osascript(["-l", "JavaScript", "-e", script], timeout: 3),
              let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let title = j["title"] as? String, !title.isEmpty else { return nil }
        let num = { (k: String) in (j[k] as? NSNumber)?.doubleValue ?? 0 }
        return NowPlaying(title: title, artist: j["artist"] as? String ?? "",
                          playing: j["playing"] as? Bool ?? false, app: j["app"] as? String ?? "",
                          elapsed: num("elapsed"), duration: num("duration"),
                          stamp: j["stamp"] is NSNumber ? Date(timeIntervalSince1970: num("stamp")) : Date(), rate: num("rate"))
    }

    /// Music 現在那首的封面（背景佇列，osascript 寫到暫存檔再讀）
    static func musicArtwork() -> NSImage? {
        guard !NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Music").isEmpty else { return nil }
        let path = NSTemporaryDirectory() + "deskmates-artwork.bin"
        try? FileManager.default.removeItem(atPath: path)
        let src = """
        tell application "Music"
            if (count of artworks of current track) is 0 then return ""
            set d to raw data of artwork 1 of current track
        end tell
        set f to open for access (POSIX file "\(path)") with write permission
        set eof f to 0
        write d to f
        close access f
        return "ok"
        """
        guard let out = osascript(["-e", src], timeout: 4), String(decoding: out, as: UTF8.self).hasPrefix("ok"),
              let data = try? Data(contentsOf: URL(fileURLWithPath: path)) else { return nil }
        return NSImage(data: data)
    }

    // 跑系統的 osascript，限時；超時就收掉
    static func osascript(_ args: [String], timeout: Double) -> Data? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        p.arguments = args
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return nil }
        final class Box: @unchecked Sendable { var data = Data() }
        let box = Box(), done = DispatchGroup()
        done.enter()
        DispatchQueue.global(qos: .utility).async {
            box.data = out.fileHandleForReading.readDataToEndOfFile()
            done.leave()
        }
        if done.wait(timeout: .now() + timeout) == .timedOut {
            p.terminate()
            _ = done.wait(timeout: .now() + 1)
            return nil
        }
        p.waitUntilExit()
        return p.terminationStatus == 0 ? box.data : nil
    }

    /// 跳到第幾秒（背景佇列）：Music、Spotify 用它們自己的 AppleScript；別的叫系統的「正在播放」（osascript 才叫得動）
    private static let seekQueue = DispatchQueue(label: "com.crazyjimmy0623.deskmates.seek")   // 連點兩下照順序送，最後停在後點的

    static func seek(to t: Double, app: String) {
        seekQueue.sync { send(seek: t, app: app) }
    }

    private static func send(seek t: Double, app: String) {
        let sec = String(format: "%.2f", max(0, t))
        switch app {
        case "com.apple.Music":
            _ = osascript(["-e", "tell application \"Music\" to set player position to \(sec)"], timeout: 3)
        case "com.spotify.client":
            _ = osascript(["-e", "tell application \"Spotify\" to set player position to \(sec)"], timeout: 3)
        default:
            let js = """
            ObjC.import('Foundation');
            $.NSBundle.bundleWithPath('/System/Library/PrivateFrameworks/MediaRemote.framework/').load;
            ObjC.bindFunction('MRMediaRemoteSetElapsedTime', ['void', ['double']]);
            $.MRMediaRemoteSetElapsedTime(\(sec));
            """
            _ = osascript(["-l", "JavaScript", "-e", js], timeout: 3)
        }
    }

    enum Key: Int { case toggle = 16, next = 17, previous = 18 }   // NX_KEYTYPE_PLAY／NEXT／PREVIOUS

    static func send(_ k: Key) {
        for down in [true, false] {
            let ev = NSEvent.otherEvent(with: .systemDefined, location: .zero,
                                        modifierFlags: NSEvent.ModifierFlags(rawValue: down ? 0xa00 : 0xb00),
                                        timestamp: 0, windowNumber: 0, context: nil, subtype: 8,
                                        data1: (k.rawValue << 16) | ((down ? 0xa : 0xb) << 8), data2: -1)
            ev?.cgEvent?.post(tap: .cghidEventTap)
        }
    }
}

// MARK: - 檔案托盤

// 拖到島上的檔案先放這裡（只記路徑，不複製）；檔案被搬走或刪掉就從清單拿掉（外接碟沒插著的留著）
final class Tray: ObservableObject {
    @Published private(set) var items: [URL] = []

    init() {
        items = (UserDefaults.standard.stringArray(forKey: "tray") ?? []).map { URL(fileURLWithPath: $0) }
        prune()
    }

    func add(_ urls: [URL]) {
        for u in urls where !items.contains(u) { items.append(u) }
        save()
    }

    func remove(_ u: URL) {
        items.removeAll { $0 == u }
        save()
    }

    func clear() {
        items = []
        save()
    }

    func prune() {
        let fm = FileManager.default
        let alive = items.filter { fm.fileExists(atPath: $0.path) || !fm.fileExists(atPath: $0.deletingLastPathComponent().path) }
        if alive != items { items = alive; save() }
    }

    private func save() { UserDefaults.standard.set(items.map(\.path), forKey: "tray") }
}

// 托盤分頁：一排檔案（圖示＋名字）。點一下打開、拖出去放到別的地方、右鍵在 Finder 顯示或拿掉
struct TrayView: View {
    @ObservedObject var tray: Tray
    let target: Bool          // 檔案正拖在卡片上
    @ObservedObject private var store = ConfigStore.shared

    // 托盤自己的兩個開關：截圖自動進來、右邊記剛剛複製的文字。寬的寫字，窄的只留圖示
    private func switches(words: Bool) -> some View {
        let shots = store.c.screenshotsToTray ?? true, clips = (store.c.clipboardHistory ?? 8) > 0
        return HStack(spacing: 5) {
            FeatureChip(icon: "camera.viewfinder", title: words ? L("截圖", "Shots") : nil, on: shots,
                        tip: shots ? L("截圖會自動放進托盤。按一下關掉", "Screenshots land in the tray. Click to turn off") : L("截圖不進托盤。按一下打開", "Screenshots stay out of the tray. Click to turn on")) {
                store.update { $0.screenshotsToTray = !shots }
            }
            FeatureChip(icon: "doc.on.clipboard", title: words ? L("剪貼簿", "Clipboard") : nil, on: clips,
                        tip: clips ? L("記著剛剛複製的文字（托盤夠寬時在右邊）。按一下關掉", "Keeps the text you copied (on the right when the tray is wide). Click to turn off")
                            : L("不記複製的文字。按一下打開", "Copied text isn't kept. Click to turn on")) {
                store.update { $0.clipboardHistory = clips ? 0 : 8 }
            }
        }
        .fixedSize()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "tray.full.fill").foregroundStyle(Palette.accent)
                Text(tray.items.isEmpty ? L("托盤", "Tray") : L("托盤（\(tray.items.count)）", "Tray (\(tray.items.count))")).foregroundStyle(Palette.dim).lineLimit(1).fixedSize()
                Spacer(minLength: 4)
                ViewThatFits(in: .horizontal) {
                    switches(words: true)
                    switches(words: false)
                }
                if !tray.items.isEmpty {
                    Button(L("清空", "Clear")) { tray.clear() }
                        .buttonStyle(PressScale())
                        .foregroundStyle(.white.opacity(0.7))
                }
            }
            .font(.system(size: 13, weight: .semibold, design: .rounded))
            ZStack {
                if tray.items.isEmpty || target {
                    VStack(spacing: 6) {
                        Image(systemName: target ? "arrow.down.circle.fill" : "tray.and.arrow.down")
                            .font(.system(size: 30, weight: .semibold))
                        Text(target ? L("放開就收進托盤", "Drop to keep it in the tray") : L("把檔案拖到島上先放著，之後再拖出去", "Drag files onto the island to keep them here, drag them out later"))
                            .font(.system(size: 14, design: .rounded))
                    }
                    .foregroundStyle(.white.opacity(target ? 0.95 : 0.5))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(style: StrokeStyle(lineWidth: 2, dash: [7, 5]))
                        .foregroundStyle(.white.opacity(target ? 0.7 : 0.2)))
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            ForEach(tray.items, id: \.self) { item($0).transition(Motion.pop) }
                        }
                    }
                }
            }
            .frame(maxHeight: .infinity)
            .animation(Motion.fade, value: target)
            .animation(Motion.glide, value: tray.items)       // 第一個放進來、清空也有過場（掛在一直都在的這層）
        }
    }

    private func item(_ url: URL) -> some View {
        VStack(spacing: 4) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                .resizable()
                .frame(width: 60, height: 60)
            Text(url.lastPathComponent)
                .font(.system(size: 11, design: .rounded))
                .foregroundStyle(.white.opacity(0.85))
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .frame(width: 84)
        }
        .frame(width: 88)
        .hoverGlow("tray." + url.path, RoundedRectangle(cornerRadius: 10, style: .continuous).inset(by: -4))
        .contentShape(Rectangle())
        .onTapGesture { NSWorkspace.shared.open(url) }
        .onDrag { NSItemProvider(object: url as NSURL) }
        .contextMenu {
            Button(L("在 Finder 顯示", "Show in Finder")) { NSWorkspace.shared.activateFileViewerSelecting([url]) }
            Button(L("從托盤拿掉", "Remove from tray")) { tray.remove(url) }
        }
    }
}
