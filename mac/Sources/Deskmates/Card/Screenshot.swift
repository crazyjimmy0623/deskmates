import AppKit
import SwiftUI

// 截圖：⌘⇧5 那排搬進島裡。範圍、視窗、全螢幕、錄範圍、錄全螢幕，可以等幾秒再拍。
// 用系統的 screencapture 拍（十字游標、空白鍵切視窗、Esc 取消都跟系統一樣）。
// 加 -u：右下角跟系統一樣冒縮圖（可以點開標註、拖走、刪掉），縮圖收掉後系統自己存到截圖的資料夾、用系統的檔名；
// 我們盯著那個資料夾，新的檔案出現就放進托盤、也複製起來可以直接貼。
// 錄影中島邊冒「● 錄影中」，回島上按停止（打開卡片會直接停在截圖這頁）。
final class ShotTool: ObservableObject {
    enum Mode { case area, window, screen, recArea, recScreen
        var video: Bool { self == .recArea || self == .recScreen }
        var picks: Bool { self == .area || self == .window || self == .recArea }   // 要先拉框或點視窗
    }

    @Published private(set) var recordingSince: Date?
    @Published private(set) var busy = false          // 系統的截圖正開著（拉框、倒數、錄影都算）
    @Published var delay = UserDefaults.standard.integer(forKey: "shotDelay") {
        didSet { UserDefaults.standard.set(delay, forKey: "shotDelay") }
    }
    var collapse: () -> Void = {}                     // 先把卡片收起來，才不會拍到它
    var done: (URL) -> Void = { _ in }                // 拍好了
    var changed: () -> Void = {}                      // 開始、停止錄影（島邊的泡泡跟著換）
    private var proc: Process?
    private var upMonitor: Any?
    private var taken: [URL] = []        // 最近收進托盤的（連拍好幾張時，每張各收各的）
    private var waiting: [Timer] = []    // 等系統存檔的（連拍時每張各等各的；只收檔名時間落在自己那次的，按 Esc 後留著的不會搶走之後拍的）

    var recording: Bool { recordingSince != nil }
    /// 還在拉框、選視窗（這時候卡片不打開，不然會被拍進去）
    var picking: Bool { busy && !recording }

    func shoot(_ m: Mode) {
        guard !busy, proc == nil else { return }
        guard CGPreflightScreenCaptureAccess() else {
            collapse()
            PrivacySettings.open(.screenRecording)
            return
        }
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.firstIndex { $0.frame.contains(mouse) } ?? 0
        // 系統的儲存位置是資料夾：加 -u 拍完冒系統的縮圖（後面給的檔名系統不用，但不給它會不拍）。
        // 選了剪貼簿、預覽程式這些：資料夾不會有檔，改回自己存到截圖資料夾、拍完馬上收
        let thumb = Self.savesToFolder(m.video)
        var args = thumb ? ["-u"] : []
        switch m {
        case .area: args += ["-i", "-s"]
        case .window: args += ["-i", "-w"]
        case .screen: args += ["-D\(screen + 1)"]
        case .recArea: args += ["-i", "-v", "-s"]
        case .recScreen: args += ["-v", "-D\(screen + 1)"]
        }
        if delay > 0 && !m.video { args.append("-T\(delay)") }
        let ext = m.video ? "mov" : "png"
        let own: URL? = thumb ? nil : Self.ownURL(ext)
        args.append((own ?? FileManager.default.temporaryDirectory.appendingPathComponent("deskmates-shot." + ext)).path)

        busy = true
        collapse()
        // 卡片收完再開始（全螢幕那張才不會拍到收到一半的卡片）
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in self?.run(args, m, own: own) }
    }

    private func run(_ args: [String], _ m: Mode, own: URL?) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        p.arguments = args
        let since = Date()
        p.terminationHandler = { [weak self] _ in DispatchQueue.main.async { self?.finished(m, since: since, own: own) } }
        do { try p.run() } catch {
            NSLog("Deskmates: screencapture 開不起來：\(error)")
            busy = false
            return
        }
        proc = p
        if m == .recScreen { startRecording() }
        if m == .recArea {
            // 拉完框、放開滑鼠那一刻才開始錄
            upMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseUp) { [weak self] _ in
                guard let self, self.proc != nil, !self.recording else { return }
                self.startRecording()
            }
        }
    }

    private func startRecording() {
        if let m = upMonitor { NSEvent.removeMonitor(m); upMonitor = nil }
        recordingSince = Date()
        changed()
    }

    /// 停止錄影（跟系統選單列的停止鍵一樣，檔案會好好存完）
    func stop() { proc?.interrupt() }

    private func finished(_ m: Mode, since: Date, own: URL?) {
        if let mon = upMonitor { NSEvent.removeMonitor(mon); upMonitor = nil }
        proc = nil
        busy = false
        let wasRecording = recording
        recordingSince = nil
        if wasRecording { changed() }
        let clip = NSPasteboard.general.changeCount
        if let own {        // 自己存的：拍完就在（按了 Esc 就沒有）
            if FileManager.default.fileExists(atPath: own.path) { collect(own, m, clip: clip) }
            return
        }
        // 縮圖還在右下角時檔案還沒存（滑鼠停在縮圖上會一直留著）：每半秒看一次資料夾，2 分鐘內出現新的才收
        //（按了 Esc、從縮圖刪掉、拖去別的地方＝不會出現）。檔名裡的時間要落在這次拍的期間，之後自己按 ⌘⇧4 拍的不收
        let dir = Self.folder(), ext = m.video ? "mov" : "png", window = (since.addingTimeInterval(-2), Date().addingTimeInterval(2))
        var tries = 0
        let timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] t in
            tries += 1
            guard let self else { return t.invalidate() }
            let url = Self.fresh(in: dir, ext: ext, shot: window, skip: Set(self.taken))
            guard url != nil || tries >= 240 else { return }
            t.invalidate()
            self.waiting.removeAll { $0 === t }
            if let url {
                self.taken.append(url)
                if self.taken.count > 30 { self.taken.removeFirst() }
                self.collect(url, m, clip: clip)
            }
        }
        waiting.append(timer)
        if waiting.count > 4 { waiting.removeFirst().invalidate() }     // 等太多張：最舊的不等了
    }

    /// 資料夾裡這次拍的那個檔（存檔中的暫存檔是點開頭的，不算）：開始拍之後才建的、還沒收過、
    /// 有系統截圖蓋的章（kMDItemIsScreenCapture；錄影沒有章就不看）、檔名裡的時間在這次拍的期間
    private static func fresh(in dir: URL, ext: String, shot: (Date, Date), skip: Set<URL>) -> URL? {
        let keys: [URLResourceKey] = [.creationDateKey]
        let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles])) ?? []
        return files.filter { $0.pathExtension.lowercased() == ext && !skip.contains($0) }
            .compactMap { u in (try? u.resourceValues(forKeys: Set(keys)).creationDate).flatMap { $0 > shot.0 ? (u, $0) : nil } }
            .sorted { $0.1 < $1.1 }
            .first { (ext == "mov" || isCapture($0.0)) && named($0.0, in: shot) }?.0     // 先比日期，剩下的才讀章
    }

    private static func isCapture(_ u: URL) -> Bool {
        getxattr(u.path, "com.apple.metadata:kMDItemIsScreenCapture", nil, 0, 0, 0) > 0
    }

    /// 系統的檔名最後是拍的時間「…2.41.56」（幾點幾分幾秒，上午下午各語言寫法不同，只比分和秒）。
    /// 讀不到時間（自己改過命名）就不擋
    private static func named(_ u: URL, in shot: (Date, Date)) -> Bool {
        let name = u.deletingPathExtension().lastPathComponent
        guard let r = name.range(of: "[0-9]{1,2}[.:][0-9]{2}[.:][0-9]{2}", options: [.regularExpression, .backwards]) else { return true }
        let parts = name[r].split(whereSeparator: { $0 == "." || $0 == ":" }).compactMap { Int($0) }
        guard parts.count == 3 else { return true }
        let sec = parts[1] * 60 + parts[2]
        let cal = Calendar.current, from = cal.component(.minute, from: shot.0) * 60 + cal.component(.second, from: shot.0)
        let span = Int(shot.1.timeIntervalSince(shot.0)) + 1
        return span >= 3600 || (sec - from + 3600) % 3600 <= span
    }

    /// clip：拍完那一刻剪貼簿的號碼。等存檔的這幾秒裡你又複製了別的，就不蓋掉，只進托盤
    private func collect(_ url: URL, _ m: Mode, clip: Int) {
        let pb = NSPasteboard.general
        if pb.changeCount == clip {
            pb.clearContents()
            if !m.video, let img = NSImage(contentsOf: url) { pb.writeObjects([img, url as NSURL]) } else { pb.writeObjects([url as NSURL]) }
        }
        done(url)
    }

    /// 系統的截圖設定是存成檔案（不是剪貼簿、預覽程式、郵件…）。沒設過＝存檔案
    private static func savesToFolder(_ video: Bool) -> Bool {
        let d = UserDefaults(suiteName: "com.apple.screencapture")
        let t = d?.string(forKey: video ? "target-screenrecording" : "target-screenshot") ?? d?.string(forKey: "target")
        return t == nil || t == "file"
    }

    /// 不用系統縮圖時自己存的位置：截圖資料夾裡「Deskmates 日期時間.png」
    private static func ownURL(_ ext: String) -> URL {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH.mm.ss"
        return folder().appendingPathComponent("Deskmates \(f.string(from: Date())).\(ext)")
    }

    /// 系統截圖存哪（截圖工具裡選的「儲存位置」），沒設或資料夾不在了就放桌面
    static func folder() -> URL {
        let fm = FileManager.default
        if let s = UserDefaults(suiteName: "com.apple.screencapture")?.string(forKey: "location") {
            let u = URL(fileURLWithPath: NSString(string: s).expandingTildeInPath)
            var dir: ObjCBool = false
            if fm.fileExists(atPath: u.path, isDirectory: &dir), dir.boolValue { return u }
        }
        return fm.homeDirectoryForCurrentUser.appendingPathComponent("Desktop")
    }

    static func elapsed(_ since: Date, _ now: Date) -> String {
        let s = max(0, Int(now.timeIntervalSince(since)))
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}

// 截圖那一格：上面拍照三顆、下面錄影兩顆，右上角等幾秒；錄影中換成時間和停止鍵
struct ShotPanel: View {
    @ObservedObject var tool: ShotTool
    var locked = false        // 編輯版面中：按鈕不算點
    var wide = false          // 夠寬：五顆排成一排

    var body: some View {
        if let since = tool.recordingSince { recordingView(since) } else { picker }
    }

    private var picker: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(L("截圖", "Screenshot"))
                    .font(.ui(.body, true))
                    .foregroundStyle(Palette.label2)
                Spacer(minLength: 6)
                let d = tool.delay
                FeatureChip(icon: "timer", title: d == 0 ? L("計時", "Timer") : L("\(d) 秒", "\(d)s"), on: d > 0,
                            tip: L("拍照前等幾秒：不等、3 秒、10 秒，按一下換", "Wait before the shot: none, 3s, 10s. Click to change")) {
                    tool.delay = d == 0 ? 3 : d == 3 ? 10 : 0
                }
                .disabled(locked)
            }
            if wide {
                HStack(spacing: 10) { shots; videos }
            } else {
                HStack(spacing: 6) { shots }
                HStack(spacing: 6) { videos }
            }
        }
    }

    @ViewBuilder private var shots: some View {
        tile("rectangle.dashed", L("範圍", "Area"), .area)
        tile("macwindow", L("視窗", "Window"), .window)
        tile("display", L("全螢幕", "Screen"), .screen)
    }
    @ViewBuilder private var videos: some View {
        tile("rectangle.dashed.badge.record", L("錄範圍", "Record area"), .recArea)
        tile("menubar.dock.rectangle.badge.record", L("錄全螢幕", "Record screen"), .recScreen)
    }

    private func tile(_ icon: String, _ title: String, _ m: ShotTool.Mode) -> some View {
        Button { tool.shoot(m) } label: {
            VStack(spacing: 3) {
                Image(systemName: icon)
                    .font(.system(size: wide ? 26 : 17, weight: .medium))
                    .foregroundStyle(m.video ? Color.red.opacity(0.9) : .white)
                Text(title)
                    .font(.ui(.small, true))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .foregroundStyle(.white)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(RoundedRectangle(cornerRadius: Radius.tile, style: .continuous).fill(Palette.fill))
            .contentShape(RoundedRectangle(cornerRadius: Radius.tile, style: .continuous))
        }
        .buttonStyle(PressScale())
        .disabled(locked || tool.busy)
        .help(m.picks ? L("拉一個框或點一個視窗；空白鍵切換，Esc 取消", "Drag a box or click a window; Space switches, Esc cancels") : title)
    }

    private func recordingView(_ since: Date) -> some View {
        VStack(spacing: 10) {
            HStack(spacing: 6) {
                Circle().fill(Color.red).frame(width: 8, height: 8)
                Text(L("錄影中", "Recording"))
                    .font(.ui(.body, true))
                    .foregroundStyle(Color.red.opacity(0.9))
            }
            TimelineView(.periodic(from: .now, by: 1)) { ctx in
                Text(ShotTool.elapsed(since, ctx.date))
                    .font(.ui(.title, true))
                    .monospacedDigit()
                    .foregroundStyle(.white)
            }
            Button { tool.stop() } label: {
                Label(L("停止", "Stop"), systemImage: "stop.fill")
                    .font(.ui(.body, true))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .frame(height: PillHeight.regular)
                    .background(Capsule().fill(Color.red.opacity(0.85)))   // 錄影中：紅的是狀態，不是選項
                    .contentShape(Capsule())
            }
            .buttonStyle(PressScale())
            .disabled(locked)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
