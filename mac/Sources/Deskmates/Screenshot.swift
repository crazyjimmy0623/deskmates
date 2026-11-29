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
    private var taken: Set<URL> = []     // 已經收進托盤的（連拍好幾張時，每張各收各的）

    var recording: Bool { recordingSince != nil }
    /// 還在拉框、選視窗（這時候卡片不打開，不然會被拍進去）
    var picking: Bool { busy && !recording }

    func shoot(_ m: Mode) {
        guard proc == nil else { return }
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.firstIndex { $0.frame.contains(mouse) } ?? 0
        var args = ["-u"]          // 拍完冒系統的縮圖（後面給的檔名系統不用，但不給它會不拍）
        switch m {
        case .area: args += ["-i", "-s"]
        case .window: args += ["-i", "-w"]
        case .screen: args += ["-D\(screen + 1)"]
        case .recArea: args += ["-i", "-v", "-s"]
        case .recScreen: args += ["-v", "-D\(screen + 1)"]
        }
        if delay > 0 && !m.video { args.append("-T\(delay)") }
        args.append(FileManager.default.temporaryDirectory.appendingPathComponent("deskmates-shot." + (m.video ? "mov" : "png")).path)

        busy = true
        collapse()
        // 卡片收完再開始（全螢幕那張才不會拍到收到一半的卡片）
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in self?.run(args, m) }
    }

    private func run(_ args: [String], _ m: Mode) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        p.arguments = args
        let since = Date()
        p.terminationHandler = { [weak self] _ in DispatchQueue.main.async { self?.finished(m, since: since) } }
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

    private func finished(_ m: Mode, since: Date) {
        if let mon = upMonitor { NSEvent.removeMonitor(mon); upMonitor = nil }
        proc = nil
        busy = false
        let wasRecording = recording
        recordingSince = nil
        if wasRecording { changed() }
        // 縮圖還在右下角時檔案還沒存（滑鼠停在縮圖上會一直留著）：每半秒看一次資料夾，5 分鐘內出現新的才收
        //（按了 Esc、從縮圖刪掉、拖去別的地方＝不會出現）
        let dir = Self.folder(), ext = m.video ? "mov" : "png", start = since.addingTimeInterval(-1)
        var tries = 0
        Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] t in
            tries += 1
            guard let self else { return t.invalidate() }
            if let url = Self.fresh(in: dir, ext: ext, after: start, skip: self.taken) {
                t.invalidate()
                self.taken.insert(url)
                self.collect(url, m)
            } else if tries >= 600 { t.invalidate() }
        }
    }

    /// 資料夾裡 after 之後才出現、還沒收過的最早那個檔（存檔中的暫存檔是點開頭的，不算）。
    /// 照片要有系統截圖蓋的章（kMDItemIsScreenCapture），別的程式剛好存進來的圖不收
    private static func fresh(in dir: URL, ext: String, after: Date, skip: Set<URL>) -> URL? {
        let keys: [URLResourceKey] = [.creationDateKey]
        let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles])) ?? []
        return files.filter { $0.pathExtension.lowercased() == ext && !skip.contains($0) && (ext == "mov" || isCapture($0)) }
            .compactMap { u in (try? u.resourceValues(forKeys: Set(keys)).creationDate).flatMap { $0 > after ? (u, $0) : nil } }
            .min { $0.1 < $1.1 }?.0
    }

    private static func isCapture(_ u: URL) -> Bool {
        getxattr(u.path, "com.apple.metadata:kMDItemIsScreenCapture", nil, 0, 0, 0) > 0
    }

    private func collect(_ url: URL, _ m: Mode) {
        let pb = NSPasteboard.general
        pb.clearContents()
        if !m.video, let img = NSImage(contentsOf: url) { pb.writeObjects([img, url as NSURL]) } else { pb.writeObjects([url as NSURL]) }
        done(url)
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

    var body: some View {
        if let since = tool.recordingSince { recordingView(since) } else { picker }
    }

    private var picker: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(L("截圖", "Screenshot"))
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .foregroundStyle(Palette.dim)
                Spacer(minLength: 6)
                let d = tool.delay
                FeatureChip(icon: "timer", title: d == 0 ? L("計時", "Timer") : L("\(d) 秒", "\(d)s"), on: d > 0,
                            tip: L("拍照前等幾秒：不等、3 秒、10 秒，按一下換", "Wait before the shot: none, 3s, 10s. Click to change")) {
                    tool.delay = d == 0 ? 3 : d == 3 ? 10 : 0
                }
                .disabled(locked)
            }
            HStack(spacing: 6) {
                tile("rectangle.dashed", L("範圍", "Area"), .area)
                tile("macwindow", L("視窗", "Window"), .window)
                tile("display", L("全螢幕", "Screen"), .screen)
            }
            HStack(spacing: 6) {
                tile("rectangle.dashed.badge.record", L("錄範圍", "Record area"), .recArea)
                tile("menubar.dock.rectangle.badge.record", L("錄全螢幕", "Record screen"), .recScreen)
            }
        }
    }

    private func tile(_ icon: String, _ title: String, _ m: ShotTool.Mode) -> some View {
        Button { tool.shoot(m) } label: {
            VStack(spacing: 3) {
                Image(systemName: icon)
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(m.video ? Color.red.opacity(0.9) : .white)
                Text(title)
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .foregroundStyle(.white)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Palette.chip))
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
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
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(Color.red.opacity(0.9))
            }
            TimelineView(.periodic(from: .now, by: 1)) { ctx in
                Text(ShotTool.elapsed(since, ctx.date))
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white)
            }
            Button { tool.stop() } label: {
                Label(L("停止", "Stop"), systemImage: "stop.fill")
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 18)
                    .frame(height: 30)
                    .background(Capsule().fill(Color.red.opacity(0.85)))
                    .contentShape(Capsule())
            }
            .buttonStyle(PressScale())
            .disabled(locked)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
