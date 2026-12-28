import AppKit

// 除錯：DESKMATES_TEST 一串滑鼠動作，直接送給卡片的視窗（不動真的滑鼠），用來自己測長按、拖曳。
// 一步一段，分號隔開，座標是島正中間那塊 1080 點寬的範圍、左上角算起的點：
//   4            等幾秒
//   d:300,60     在那裡按下
//   m:500,60     按著移過去（0.4 秒走完）
//   u            放開
//   c:300,60     點一下
//   o、x         打開、收起卡片
//   r            打開、關掉房間的視窗（卡片不動）
//   n            點名字那一格（DESKMATES_PIN=name 開在創角）
//   k:abc        往正在打字的地方打這幾個字
//   e            Esc
//   t:mates      換到放著那個元素的那一頁（收著的時候也可以，下次打開就在那一頁）
//   w:名字       換成那張桌布（清單上的名字）
//   h:key        假裝滑鼠指著那個東西（Hover 的 key，例：h:mate.own.mix:abc；假事件不會讓「指到」發生）
//   s            把現在的樣子寫進暫存資料夾的 deskmates-selftest.log（面板收著鍵盤嗎、誰在收字、名字那一格寫著什麼）
// 例：DESKMATES_PIN=1 DESKMATES_TEST="4;d:300,150;0.7;m:600,150;2;u"
enum SelfTest {
    static let frames = ProcessInfo.processInfo.environment["DESKMATES_FRAMES"] != nil     // 除錯：開合動畫每一格隔多久印出來（找掉格）
    static let bubble = ProcessInfo.processInfo.environment["DESKMATES_BUBBLE"] != nil     // 除錯：假裝系統的島右邊多一顆小泡泡（放音樂時那顆），看電量、時間有沒有讓開
    static let speaking = ProcessInfo.processInfo.environment["DESKMATES_UPDATE_SAY"] != nil     // 除錯：有新版本時島一直拉長著說（配 DESKMATES_UPDATE）
    static let testing = ProcessInfo.processInfo.environment["DESKMATES_TEST"] != nil
    /// 除錯：DESKMATES_GEO＝系統的島讀到多大、分頁那排排在哪，有變就寫一行進暫存資料夾的 deskmates-geo.log（找分頁被島蓋住）
    static let geo = ProcessInfo.processInfo.environment["DESKMATES_GEO"] != nil
    private static var geoLast: [String: String] = [:]
    static func geo(_ what: String, _ line: @autoclosure () -> String) {
        guard geo else { return }
        let l = line()
        guard geoLast[what] != l else { return }
        geoLast[what] = l
        note("deskmates-geo.log", "\(Date().formatted(.iso8601.time(includingFractionalSeconds: true))) \(what) \(l)")
    }
    /// 除錯：DESKMATES_FLIGHT＝每收到一次 kill -USR1 就把島換到下一台螢幕（不用搬滑鼠；要先選「跟著滑鼠」），
    /// 換的時候每一格隔幾毫秒寫進暫存資料夾的 deskmates-flight.log（找哪一格慢了）
    static let flight = ProcessInfo.processInfo.environment["DESKMATES_FLIGHT"] != nil
    static var flyTo: Int?
    private static var flySource: DispatchSourceSignal?
    static func armFlight() {
        guard flight, flySource == nil else { return }
        signal(SIGUSR1, SIG_IGN)
        let src = DispatchSource.makeSignalSource(signal: SIGUSR1, queue: .main)
        src.setEventHandler { flyTo = (flyTo ?? 0) + 1 }
        src.resume()
        flySource = src
    }
    /// 一行寫進暫存資料夾的那個檔
    static func note(_ file: String, _ line: String) {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(file)
        let data = Data((line + "\n").utf8)
        if let h = try? FileHandle(forWritingTo: url) { h.seekToEndOfFile(); h.write(data); try? h.close() } else { try? data.write(to: url) }
    }
    /// 除錯：DESKMATES_DEMO＝主頁的音樂、AI 清單用假的（錄 README 的圖，不露出自己在聽什麼、在做什麼）
    static let demo = ProcessInfo.processInfo.environment["DESKMATES_DEMO"] != nil
    static let demoMusic = NowPlaying(title: L("營火邊的歌", "Campfire Song"), artist: "Deskmates", playing: true, app: "",
                                      elapsed: 72, duration: 214, stamp: Date(), rate: 1)
    static let demoSessions: [ClaudeSession] = [
        ClaudeSession(id: "demo-a", title: L("幫房間加一張沙發", "Add a sofa to the room"), state: .working, since: Date().addingTimeInterval(-420)),
        ClaudeSession(id: "demo-b", title: L("要不要把測試也跑一次？", "Run the tests too?"), state: .waiting, since: Date().addingTimeInterval(-60)),
        ClaudeSession(id: "demo-c", title: L("整理角色的衣服", "Tidy up the wardrobe"), state: .done, since: Date().addingTimeInterval(-180)),
    ]
    /// 測試在跑時：一行寫進暫存資料夾的 deskmates-selftest.log
    static func log(_ line: @autoclosure () -> String) {
        guard testing else { return }
        note("deskmates-selftest.log", line())
    }
    static var down: Bool?      // 測試在跑時：假的滑鼠現在按著嗎（真的按鍵狀態不會跟著假事件變）
    static func run(_ window: @escaping () -> NSWindow?, expand: @escaping (Bool) -> Void = { _ in }, show: @escaping (String) -> Void = { _ in }, room: @escaping () -> Void = {}) {
        guard let script = ProcessInfo.processInfo.environment["DESKMATES_TEST"] else { return }
        var at = 0.0
        var last = CGPoint.zero
        var n = 0
        func send(_ type: NSEvent.EventType, _ p: CGPoint, after t: Double) {
            n += 1
            let number = n
            DispatchQueue.main.asyncAfter(deadline: .now() + t) {
                guard let w = window() else { return }
                // 座標照島正中間那塊 1080 點寬的範圍算（面板現在跟螢幕一樣寬）
                let loc = CGPoint(x: p.x + (w.frame.width - IslandController.size.width) / 2, y: w.frame.height - p.y)
                if let e = NSEvent.mouseEvent(with: type, location: loc, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                              windowNumber: w.windowNumber, context: nil, eventNumber: number, clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1) {
                    if type == .leftMouseDown { down = true } else if type == .leftMouseUp { down = false }
                    w.sendEvent(e)
                }
            }
        }
        func point(_ s: Substring) -> CGPoint? {
            let v = s.split(separator: ",").compactMap { Double($0) }
            return v.count == 2 ? CGPoint(x: v[0], y: v[1]) : nil
        }
        for step in script.split(separator: ";") {
            if let wait = Double(step) { at += wait; continue }
            let kind = step.prefix(1), rest = step.dropFirst(2)
            switch kind {
            case "d": if let p = point(rest) { send(.leftMouseDown, p, after: at); last = p }
            case "m":
                guard let p = point(rest) else { continue }
                for i in 1...12 {
                    let k = Double(i) / 12
                    send(.leftMouseDragged, CGPoint(x: last.x + (p.x - last.x) * k, y: last.y + (p.y - last.y) * k), after: at + 0.4 * k)
                }
                at += 0.4; last = p
            case "u": send(.leftMouseUp, last, after: at)
            case "c": if let p = point(rest) { send(.leftMouseDown, p, after: at); send(.leftMouseUp, p, after: at + 0.06); at += 0.06; last = p }
            case "n", "k", "e", "s":
                let text = String(rest)
                DispatchQueue.main.asyncAfter(deadline: .now() + at) {
                    guard let w = window() else { return }
                    func field(_ v: NSView?) -> NameInput? { (v as? NameInput) ?? v?.subviews.lazy.compactMap(field).first }
                    let f = field(w.contentView)
                    switch kind {
                    case "n":
                        guard let f else { return }
                        let at = f.convert(CGPoint(x: f.bounds.midX, y: f.bounds.midY), to: nil)
                        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                            if let e = NSEvent.mouseEvent(with: type, location: at, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber,
                                                          context: nil, eventNumber: 0, clickCount: 1, pressure: type == .leftMouseDown ? 1 : 0) { w.sendEvent(e) }
                        }
                    case "k": (w.firstResponder as? NSTextView)?.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
                    case "e": (w.firstResponder as? NSTextView)?.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
                    default:
                        SelfTest.log("state key=\(w.isKeyWindow) typing=\((w as? IslandPanel)?.typing ?? false) first=\(w.firstResponder.map { String(describing: type(of: $0)) } ?? "nil") field=\(f.map { "'\($0.stringValue)'" } ?? "none") visible=\(w.isVisible) front=\(NSWorkspace.shared.frontmostApplication?.localizedName ?? "?")")
                    }
                }
            case "h":
                let key = String(rest)
                DispatchQueue.main.asyncAfter(deadline: .now() + at) { Hover.shared.set(key, true) }
            case "t":
                let element = String(rest)
                DispatchQueue.main.asyncAfter(deadline: .now() + at) { show(element) }
            case "w":
                let name = String(rest)
                DispatchQueue.main.asyncAfter(deadline: .now() + at) {
                    let lib = WallpaperLibrary.shared
                    lib.refresh()
                    if let item = lib.items.first(where: { $0.id == name || $0.name == name }) { lib.select(item) }
                }
            case "o": DispatchQueue.main.asyncAfter(deadline: .now() + at) { expand(true) }
            case "x": DispatchQueue.main.asyncAfter(deadline: .now() + at) { expand(false) }
            case "r": DispatchQueue.main.asyncAfter(deadline: .now() + at) { room() }
            default: break
            }
            at += 0.02
        }
    }
}
