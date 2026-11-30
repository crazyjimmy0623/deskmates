import AppKit
import Carbon.HIToolbox
import ApplicationServices
import IOKit.ps
import SwiftUI
import UniformTypeIdentifiers
import Combine

// 面板蓋住螢幕頂端正中間一塊（平常滑鼠穿透），島的位置每秒讀 10 次（背景佇列）；
// 有東西在動時用螢幕更新率算彈簧，全部停下來就停掉，不讓 ProMotion 一直跑 120Hz
final class IslandController: NSObject {
    let state = NotchState()
    private let tracker = IslandTracker()
    private let queue = DispatchQueue(label: "com.crazyjimmy0623.deskmates.island")
    private var panel: NSPanel?
    private var screen: NSScreen?
    private var link: CADisplayLink?
    private var lastFrame: CFTimeInterval = 0
    private var ticks = 0               // 一秒 30 拍（讀狀態、電量那些照這個數）
    private var lastBeat: CFTimeInterval = 0   // poll 一秒叫 60 次；離上一拍 1/30 秒以上才算一拍（主執行緒忙、少叫幾次也不會變慢）
    private var hideWork: DispatchWorkItem?
    private var reading = false
    private var readingStatus = false
    private var generation = 0          // 換螢幕後丟掉舊的讀取結果
    private var readGen = -1            // 讀到島的那一次是第幾代（＝generation：這台螢幕的島讀到了）

    // 主島、整群的四個邊（minX minY maxX maxY），展開
    private var edges = (0..<4).map { _ in Spring(0, response: 0.3, damping: 0.86, eps: 0.05) }
    private var groupEdges = (0..<4).map { _ in Spring(0, response: 0.3, damping: 0.86, eps: 0.05) }
    private var seenEdges = (0..<2).map { _ in Spring(0, response: 0.3, damping: 0.86, eps: 0.05) }   // 主島加緊貼的小泡泡：左、右
    private var open = Spring(0, response: 0.42, damping: 0.72)
    private var reveal = Spring(1, response: 0.5, damping: 1)   // 黑條上的字：卡片收回黑條後才淡進來
    private var hover = Spring(0, response: 0.14, damping: 0.9)  // 滑鼠在系統的島上：黑條跟著島長大（快長、慢縮）
    private var cardHalf = Spring(CardLayout.width / 2, response: 0.34, damping: 0.86, eps: 0.05)   // 卡片半寬：換頁時跟著那一頁變
    private var cardBelow = Spring(0, response: 0.34, damping: 0.86)                               // 分頁那排搬到島下面
    private var hoverUntil: CFTimeInterval = 0                    // 滑鼠離開島後系統的島還大一下下，黑條留到這時候
    private var lastCard = CGRect.zero         // 上一拍的卡片
    private var shrinkMouse: CGPoint?          // 卡片從游標底下縮走那時游標在哪：游標沒動就不收（換到窄的那頁不會一點就收掉）
    private var editWide = false               // 編輯版面：長按那一下放開後才撐寬（按著時寬度跳，手上那格會跑掉）
    private static let hoverLift: CGFloat = 3.5
    private var walkers: [Walker] = []  // 每個 Claude、GPT／Gemini 各一隻小騎士，最多 maxWalkers 隻
    private var knight = Walker.makeKnight()
    private var aiLines: [String: String] = [:]   // 每隻 AI 上次說的那句（變了才冒泡泡）
    private var talkUntil = Date.distantPast
    private var mates: [Walker] = []    // Deskmates 動態島模式：你的角色、居民、AI 夥伴，取代小騎士
    private var lastRoomBody: CGFloat = 0
    private var lastPoll: CFTimeInterval = 0
    private static let maxWalkers = 6
    private let watchQueue = DispatchQueue(label: "com.crazyjimmy0623.deskmates.watch", qos: .utility)
    private let unityWatch = UnityWatch()   // 只在 watchQueue 上用
    private var readingWatch = false
    private var agents = Set<Walker.Kind>()   // 現在在跑的 GPT／Gemini
    private var mic = false
    private var compileStart: Date?
    private var bubbleWork: DispatchWorkItem?
    private var tempBubble: String?      // 一下下的話（編譯好了、Play），編譯中的話優先
    private var dragTabbed = false       // 這次拖檔案已經切到托盤了
    private var lastRawHalf: CGFloat = 0
    private var dragID: String?         // 正被滑鼠抓著拖的那隻（島邊的角色）
    private var dragMonitor: Any?
    private var editMonitors: [Any] = []
    private let mediaQueue = DispatchQueue(label: "com.crazyjimmy0623.deskmates.media", qos: .utility)
    private var readingBatteries = false
    private var dragBase = 0             // 滑鼠放開時拖曳剪貼簿的編號；按著時變了＝正在拖東西
    private var dragging = false
    private var musicKey = ""            // 換歌才重抓封面
    private var readingMusic = false
    private var island = CGRect.zero    // 主島現在真正的位置（面板座標，沒平滑）
    private var group = CGRect.zero     // 主島加旁邊的小泡泡（沒平滑）
    private var near = CGRect.zero      // 主島加緊貼著它的小泡泡（沒平滑）
    private var pieces: [CGRect] = []   // 島和旁邊的小泡泡，一塊一塊
    private var expanded = false
    private var primed = false
    private var tapPanel: NSPanel?       // 島兩邊那條上面一塊透明的，接手指（觸控沒有「滑鼠移過去」）
    private var closedAt = Date.distantPast   // 上次收起來的時間（記得分頁）
    private var sticky = false                // 快捷鍵打開的：滑鼠動了也不收，再按一次或點外面才收
    private var hotKey: HotKey?
    private var recordLink: AnyCancellable?
    private var bodyLink: AnyCancellable?
    private var editLink: AnyCancellable?
    private var scrollMonitor: Any?
    private var screenSleepObs: [Any] = []
    private var pollTimer: Timer?
    private var hotKeySpec = ""
    private var keyMonitors: [Any] = []
    private let shots = ScreenshotWatch()
    private var scrollAcc = CGSize.zero
    private var scrollAt = Date.distantPast
    private var scrollSkipped = false         // 這次滑動已經切過歌了（慣性的那幾格不再切）
    private let terminalQueue = DispatchQueue(label: "com.crazyjimmy0623.deskmates.terminal")   // 開新桌面會等好幾秒，不佔音樂那條
    private var dismissPanel: NSPanel?   // 用手點開時蓋滿螢幕，點卡片外面收起來
    private var touchMode = false
    private var touchMouse = CGPoint.zero   // 用手點開那時游標在哪（游標一動＝改用滑鼠了）
    private var mouseMonitors: [Any] = []   // 觸控模式時聽滑鼠真的在動（事件監聽器收不到手指）

    static let size = CGSize(width: 1080, height: 480)
    static let micIsland: CGFloat = 112     // 有程式在用麥克風時系統畫的島至少這麼寬（比讀到的相機孔寬）
    // 除錯：DESKMATES_PIN=1 卡片一直開著（截圖看版面不用動滑鼠），=tray／wallpaper／pomodoro／git／room／mates 停在放著它的那一頁，=settings 設定卡、=layout 編輯版面、=name 創角的名字那格，
    // =house 蓋房子的土地藍圖、=draw 自己畫、=cheer 招募頁演一次翻牌和慶祝（假的，不動存檔）
    private let pin: String? = {
        let v = ProcessInfo.processInfo.environment["DESKMATES_PIN"]
        return v == "1" || v == "wallpaper" || v == "tray" || v == "pomodoro" || v == "git" || v == "settings" || v == "room" || v == "mates" || v == "house" || v == "draw" || v == "layout" || v == "cheer" || v == "name" ? v : nil
    }()

    func start() {
        layout()
        SelfTest.run({ [weak self] in self?.panel }, expand: { [weak self] on in self?.setExpanded(on) }, show: { [weak self] e in self?.state.show(e) })     // 除錯：DESKMATES_TEST 送一串假的滑鼠動作
        readStatus(battery: true)
        watchPower()
        readWatchers()
        readBatteries()
        state.refreshMusic = { [weak self] in self?.readMusic() }
        state.focusSession = { [weak self] c in self?.focus(c) }
        registerHotKey()
        var style = Config.shared.islandStyle, place = Config.shared.islandScreen
        ConfigStore.shared.onChange = { [weak self] in   // 設定卡改了：快捷鍵、截圖、剪貼簿跟著開關
            guard let self else { return }
            if !self.state.settingsUI.recording { self.registerHotKey() }
            self.shots.start()
            self.state.clips.start()
            if Config.shared.islandStyle != style { style = Config.shared.islandStyle; self.layout() }   // 島的樣子換了
            if Config.shared.islandScreen != place {    // 島換螢幕（還是同一台就不重排，不然開著的設定卡會被收掉）
                place = Config.shared.islandScreen
                if Self.pickScreen()?.frame != self.screen?.frame { self.layout() }
            }
        }
        state.layoutUI.onBegin = { [weak self] in     // 在設定卡上按「編輯版面」：先回到某一頁
            guard let st = self?.state else { return }
            if case .page = st.tab { return }
            st.home()
        }
        state.settingsUI.editLayout = { [weak self] in self?.state.layoutUI.begin() }
        state.settingsUI.done = { [weak self] in
            self?.touchClose()
            self?.setExpanded(false)
        }
        recordLink = state.settingsUI.$recording.dropFirst().sink { [weak self] on in self?.recordHotKey(on) }
        // 換頁、進出編輯版面、版面改了：下面那排的高度可能變了，馬上重算（不等下一次讀島）
        bodyLink = state.objectWillChange.sink { [weak self] _ in
            DispatchQueue.main.async { if let self, self.primed { self.publish() } }
        }
        if ConfigStore.shared.firstRun {   // 第一次打開：島自己長出設定卡
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
                guard let self else { return }
                self.touchOpen(sticky: true)
                self.state.tab = .settings
            }
        }
        shots.found = { [weak self] urls in self?.state.tray.add(urls) }
        state.shot.collapse = { [weak self] in self?.touchClose(); self?.setExpanded(false) }
        state.shot.done = { [weak self] url in
            self?.state.tray.add([url])
            self?.shotNote(url.pathExtension == "mov" ? L("錄好了，在托盤", "Saved to the tray") : L("截好了，在托盤", "Saved to the tray"))
        }
        state.shot.changed = { [weak self] in self?.showBubble() }
        shots.start()
        state.clips.start()
        scrollMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] e in
            guard let self, self.expanded, self.state.overMusic, self.state.music != nil else { return e }
            self.musicScroll(e)
            return nil
        }
        state.openPlayer = { [weak self] m in
            self?.touchClose()
            self?.setExpanded(false)
            self?.mediaQueue.async { PlayerFocus.run(m) }
        }
        state.openTerminal = { [weak self] d in
            self?.touchClose()
            self?.setExpanded(false)
            self?.terminalQueue.async {
                if let why = NewTerminal.open(on: d) { DispatchQueue.main.async { self?.say(why) } }
            }
        }
        state.pomodoro.announce = { [weak self] m in self?.say(m) }
        state.pomodoro.save = { [weak self] f, r in self?.state.desk.savePomodoro(focus: f, rest: r) }
        state.desk.onPomodoro = { [weak self] f, r in self?.state.pomodoro.apply(focus: f, rest: r) }
        state.pomodoro.onPhase = { [weak self] p, _, _ in
            self?.state.desk.focus(phase: p == .focus ? "focus" : p == .rest ? "break" : nil)
        }
        state.pomodoro.reward = { [weak self] minutes, done in
            guard let self else { done(nil); return }
            self.state.desk.focusDone(minutes: minutes, done: done)
        }
        if pin != nil {
            setExpanded(true)
            if let pin, Config.allElements.contains(pin) { state.show(pin) }     // DESKMATES_PIN=git：停在放著它的那一頁
            if pin == "settings" { state.tab = .settings }
            if pin == "layout" { state.layoutUI.begin() }
            if pin == "room" { state.tab = .room }
            if pin == "house" { state.tab = .room; state.roomUI.shelf = "house"; state.desk.buildOp("edit", ["on": true]) }
            if pin == "draw" { state.show("mates"); state.matesUI.page = .studio; state.matesUI.drawMode = true }
            if pin == "name" { state.show("mates"); state.matesUI.page = .studio; state.matesUI.drawMode = false }     // 創角（拼零件）：測名字那一格
            if pin == "cheer" {
                state.show("mates")
                state.matesUI.page = .gacha
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [state] in
                    guard let c = state.desk.collection else { return }
                    // 每種稀有度挑幾個湊十個，第二個當重複的
                    let picks = ["common", "rare", "epic", "legend"].flatMap { r in c.items.filter { $0.rarity == r }.prefix(3) }.prefix(10)
                    state.matesUI.pulled = picks.enumerated().map { PullResult(id: $1.id, duplicate: $0 == 1) }
                    state.matesUI.reveal(picks.count)
                    let best = picks.last { $0.rarity == "legend" } ?? picks.last
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) {
                        guard let best else { return }
                        state.matesUI.celebrate(Cheer(icon: best.id, title: best.name, sub: L("傳說・新夥伴！", "Legendary · new!"),
                                                      color: Color(hex: c.rarity[best.rarity]?.color ?? "#ffffff"), big: true))
                    }
                }
            }
        }
        if !AXIsProcessTrusted() {
            _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
        }
        // 螢幕睡了、醒了（鎖定、切使用者是 IslandSpace 在聽）
        let ws = NSWorkspace.shared.notificationCenter
        screenSleepObs = [
            ws.addObserver(forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main) { [weak self] _ in self?.screensAsleep = true; self?.sleepNoticeAt = CACurrentMediaTime() },
            ws.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { [weak self] _ in self?.screensAsleep = false; self?.sleepNoticeAt = CACurrentMediaTime() },
        ]
        // .common：開右鍵選單、拖視窗時也照常跑
        let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in self?.poll() }
        RunLoop.main.add(timer, forMode: .common)
        pollTimer = timer
        // 島邊的角色可以抓起來拖：按下時滑鼠在哪一隻上就抓那隻，放開就放下（位置在 stepWalkers 跟著滑鼠）
        dragMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .leftMouseUp]) { [weak self] e in
            guard let self, let panel = self.panel, e.window === panel else { return e }
            if e.type == .leftMouseDown, !self.expanded, let id = self.underMouse { self.dragID = id; return nil }
            if e.type == .leftMouseUp, self.dragID != nil { self.dragID = nil; return nil }
            return e
        }
        // 編輯版面時點卡片外面（別的 App、桌面、房間視窗）＝編輯好了，不用按「完成」。只在編輯中聽
        editLink = state.layoutUI.$editing.removeDuplicates().sink { [weak self] on in self?.watchOutside(on) }
    }

    private func watchOutside(_ on: Bool) {
        editMonitors.forEach { NSEvent.removeMonitor($0) }
        editMonitors = []
        guard on else { return }
        let outside: (NSEvent) -> Void = { [weak self] e in
            guard let self, self.state.layoutUI.editing, let panel = self.panel else { return }
            let m = e.window.map { $0.convertPoint(toScreen: e.locationInWindow) } ?? e.locationInWindow   // 按下那一刻的位置
            let p = CGPoint(x: m.x - panel.frame.minX, y: panel.frame.maxY - m.y)
            if !CardLayout.current(self.state.geo).rect.contains(p) { self.state.layoutUI.end() }
        }
        let clicks: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        if let g = NSEvent.addGlobalMonitorForEvents(matching: clicks, handler: outside) { editMonitors.append(g) }
        if let l = NSEvent.addLocalMonitorForEvents(matching: clicks, handler: { outside($0); return $0 }) { editMonitors.append(l) }
    }

    func layout() {
        SelfTest.armFlight()
        guard let scr = Self.pickScreen() else {
            panel?.orderOut(nil)
            screen = nil
            generation += 1
            return
        }
        screen = scr
        CardLayout.screenW = scr.frame.width
        generation += 1
        queue.async { [tracker] in tracker.reset() }
        // 面板跟螢幕一樣寬：島邊的角色可以一路走到螢幕兩邊；卡片的寬度照 CardLayout.fit
        let hole = IslandTracker.hole(scr), sz = CGSize(width: scr.frame.width, height: Self.size.height)
        let frame = NSRect(x: scr.frame.minX, y: scr.frame.maxY - sz.height, width: sz.width, height: sz.height)

        if panel == nil {
            let p = IslandPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                                backing: .buffered, defer: false)
            p.floatOverIsland(level: Int(CGWindowLevelForKey(.mainMenuWindow)) + 3)
            p.contentView = FirstClickHost(rootView: IslandView(s: state, size: sz))
            p.releaseHold = { [weak self] at in self?.state.layoutUI.releaseHold(at: at) ?? false }
            panel = p
            let l = p.contentView!.displayLink(target: self, selector: #selector(step(_:)))
            l.isPaused = true
            l.add(to: .main, forMode: .common)
            link = l
        }
        if let h = panel?.contentView as? FirstClickHost<IslandView>, h.rootView.size != sz { h.rootView = IslandView(s: state, size: sz) }
        panel?.setFrame(frame, display: true)
        panel?.orderFrontRegardless()
        if let p = panel { IslandSpace.shared?.adopt(p) }      // 切換空間時島不跟著滑走（IslandSpace.swift）
        if tapPanel == nil {
            // 滑鼠靠近就會打開，所以接手指那塊不收滑鼠；收起用的那張滑鼠點也收
            tapPanel = Self.overlay(level: Int(CGWindowLevelForKey(.mainMenuWindow)) + 3, mouse: false) { [weak self] in self?.touchOpen() }
            dismissPanel = Self.overlay(level: Int(CGWindowLevelForKey(.mainMenuWindow)) + 2, mouse: true) { [weak self] in self?.touchClose() }
            state.dismissTap = { [weak self] in self?.touchClose() }
        }
        tapPanel?.orderOut(nil)        // poll 擺到對的位置再出來
        touchClose()
        primed = false
        apply(.items([]), hole: hole)    // 先放在相機孔，讀到島再彈過去
        readIsland()
    }

    /// 島放哪個螢幕（設定卡選的）：有瀏海那台（沒有就主螢幕）、主螢幕（選單列那台）、跟著滑鼠
    static func pickScreen() -> NSScreen? {
        let all = NSScreen.screens
        if let i = SelfTest.flyTo, !all.isEmpty { return all[i % all.count] }
        switch Config.shared.islandScreen {
        case "main": return all.first
        case "mouse":
            let m = NSEvent.mouseLocation
            return all.first { NSMouseInRect(m, $0.frame, false) } ?? all.first
        default: return all.first { $0.safeAreaInsets.top > 0 } ?? all.first     // NSScreen.main 是作用中視窗那台，會跟著跳
        }
    }

    /// 跟著滑鼠換螢幕：小人躲回島後面，這邊的島收起來、新螢幕同時長出來（IslandSwap）
    private var moving = false
    private var swap: IslandSwap?
    private func moveScreen() {
        guard !moving, let p = panel else { return }
        moving = true
        state.crowd.tuckAt = CACurrentMediaTime()      // 小人先躲回島後面，島才收
        let s = IslandSwap(from: blackRect(in: p), level: p.level.rawValue + 1) { [weak self] in
            guard let self, let p = self.panel else { return nil }
            return self.blackRect(in: p)       // 每一格都重看：新螢幕的島長到一半位置變了也跟得上
        }
        swap = s
        s.run(prepare: { [weak self] in      // 一樣的黑已經疊在上面了：這時才收掉真的島、搬到新螢幕（很花時間，搬完才開始動）
            guard let self else { return }
            self.panel?.alphaValue = 0
            self.layout()
            self.publish()
        }, ready: { [weak self] in
            guard let self else { return true }
            return self.readGen == self.generation
        }, landed: { [weak self] in
            guard let self else { return }
            self.emerge()
            self.panel?.alphaValue = 1
        }, done: { [weak self] in
            guard let self else { return }
            self.panel?.alphaValue = 1
            self.state.crowd.tuckAt = 0
            self.swap = nil
            self.moving = false
        })
    }

    /// 新螢幕的島長好、真的島出來那一格：小人從島後面彈出來，黑條上的電量、時間重新滑出來（不然一下全冒出來）
    private func emerge() {
        state.crowd.tuckAt = 0
        state.crowd.emergeAt = CACurrentMediaTime()
        reveal.snap(0)
        reveal.target = 1
        publish()
        state.crowd.screen?.update()
        wake()
    }

    /// 現在黑的那塊（黑條，沒有就主島）在螢幕上的位置
    private func blackRect(in p: NSWindow) -> CGRect {
        let g = state.geo, r = g.bar.width > 0 ? g.bar : g.island
        return CGRect(x: p.frame.minX + r.minX, y: p.frame.maxY - r.maxY, width: r.width, height: r.height)
    }

    // 要說的話排隊，一句一句來（升級＋成就常常一起到）；說在卡片的時間格上
    private var sayQueue: [String] = []
    private var saying = false              // 正在說一句，或說完停一下的那段
    private var sayRetry: DispatchWorkItem?

    func say(_ raw: String) {
        let msg = raw.isEmpty ? L("嗨！", "Hi!") : raw
        if msg != state.message, !sayQueue.contains(msg), sayQueue.count < 5 { sayQueue.append(msg) }
        sayNext()
    }

    private func sayNext() {
        guard !saying, !sayQueue.isEmpty else { return }
        // 看不到就等一下再試：鎖著、螢幕睡了、正在拉截圖的框或錄影（不然會被拍進去）、換螢幕途中、卡片開著但停在沒有時間格的那頁（你在看別的）
        if unseen || state.shot.picking || state.shot.recording || moving || (expanded && anyPage("clock") && !state.on("clock")) {
            sayRetry?.cancel()
            let w = DispatchWorkItem { [weak self] in self?.sayNext() }
            sayRetry = w
            DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: w)
            return
        }
        saying = true
        state.message = sayQueue.removeFirst()
        setExpanded(true)
        state.show("clock")
        NSSound(named: "Pop")?.play()
        NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)   // 手指在觸控板上會輕輕震一下
        hideWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.state.message = nil
            self.hideWork = nil
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in      // 停一下再說下一句
                self?.saying = false
                self?.sayNext()
            }
        }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 4, execute: work)
    }

    private func setExpanded(_ v: Bool) {
        // 正在拉截圖的框：什麼都不打開卡片（不然會被拍進去）；換螢幕途中也不打開（搬完會被收掉）
        guard v != expanded, !(v && (state.shot.picking || moving)) else { return }
        expanded = v
        shrinkMouse = nil
        lastCard = .zero
        Hover.shared.clear()       // 開、收的那一下不算指著誰（收起來時畫面不一定會說滑鼠離開了）
        if v {
            state.rescan()
            state.tray.prune()
            // 收起來沒多久又打開：停在上次的分頁；不然回第一頁
            let keep = Date().timeIntervalSince(closedAt) < (Config.shared.rememberTabMinutes ?? 3) * 60
            if !keep { state.home() }
            if state.shot.recording {       // 錄影中：打開就是停止鍵那頁；那格被拿掉了就直接停下來存好
                if state.pagesShown.contains(where: { $0.items.contains("shot") }) { state.show("shot") } else { state.shot.stop() }
            }
            if state.on("git") { state.git.refresh(force: true) } else if anyPage("git") { state.git.refresh() }
            musicShown = false; batteryCardShown = false        // 歌、電量由 reads() 在那一格出現的那一拍讀
        }
        if !v { closedAt = Date(); sticky = false; state.overMusic = false; state.settingsUI.recording = false; state.layoutUI.end(); (panel as? IslandPanel)?.endTyping() }
        open.target = v ? 1 : 0
        open.damping = v ? 0.72 : 1      // 打開彈一下，收回不彈（不然在 0 附近閃）
        if v { reveal.snap(0) }          // 打開時字馬上收掉（卡片從黑條長出來會蓋住）
        wake()
    }

    private var screensAsleep = CGDisplayIsAsleep(CGMainDisplayID()) != 0
    private var sleepNoticeAt = 0.0     // 上次收到螢幕睡著、醒來的通知
    /// 沒人看得到島：螢幕睡了，或鎖著、切到別的使用者（IslandSpace 把島藏起來了）
    private var unseen: Bool { screensAsleep || IslandSpace.shared?.hidden == true }

    private var musicShown = false, batteryCardShown = false      // 上一拍音樂格、電池格在不在畫面上（而且讀過了）
    /// 有沒有哪一頁放著這個元素
    private func anyPage(_ e: String) -> Bool { state.pagesShown.contains { $0.items.contains(e) } }

    /// 照拍子讀的那些（ticks 一秒 30 拍）
    private func reads() {
        if ticks % 30 == 0 { readStatus(battery: ticks % 600 == 0) }   // Claude 每秒、電池每 20 秒
        if ticks % 60 == 0 { readWatchers(); state.desk.read() }        // Unity、GPT／Gemini、麥克風、Deskmates 每 2 秒
        // 下面三個卡片收著＝沒人看，不讀
        // 那一格出現的那一拍馬上讀（上一次還在讀就下一拍再試）
        let battery = expanded && state.on("battery"), wasBattery = readingBatteries   // 電量：這頁有電池格才讀，每分鐘
        if battery && (!batteryCardShown || ticks % 1800 == 900) { readBatteries() }
        batteryCardShown = battery && (batteryCardShown || !wasBattery)
        let music = expanded && state.on("music"), wasMusic = readingMusic             // 歌：這頁有音樂格才讀，3 秒一次（進度條自己推）
        if music && (!musicShown || ticks % 90 == 15) { readMusic() }
        musicShown = music && (musicShown || !wasMusic)
        if expanded && ticks % 300 == 150 && anyPage("git") { state.git.refresh() }    // Git 分頁上的數字（GitWatch 自己一分鐘最多讀一次）
        if ticks % 30 == 0 && state.shot.recording { showBubble() }     // 島邊的錄影秒數
    }

    private func poll() {
        guard let panel, screen != nil else { return }
        // 角色走路、滑鼠一秒 60 次；下面這些讀取一秒 30 拍就夠
        let t = CACurrentMediaTime()
        let beat = t - lastBeat >= 1.0 / 30 - 0.004
        if beat {
            lastBeat = t
            ticks += 1
            if ticks % 30 == 0 {      // 睡著、醒來、鎖定、解鎖的通知漏掉了也跟得上：一秒照系統現在說的對一次
                if t - sleepNoticeAt > 5 { screensAsleep = CGDisplayIsAsleep(CGMainDisplayID()) != 0 }    // 通知比螢幕真的睡著先到
                IslandSpace.shared?.recheck()
            }
            // 跟著滑鼠：滑鼠到別的螢幕、卡片收著時，島搬過去
            if ticks % 10 == 0, !moving, Config.shared.islandScreen == "mouse", !expanded, let cur = screen,
               let to = Self.pickScreen(), to.frame != cur.frame { moveScreen(); return }
            if unseen {
                // 沒人看得到：不走路、不重畫（白白吃 CPU）。讀狀態那些照原本的拍子做：回來時是最新的
                reads()
                return
            }
            // 島換螢幕的那半秒什麼都不讀（新螢幕的島讀到一次就好）：每讀一次畫面要重排，動畫會頓一兩格
            let swapping = moving && readGen == generation
            if ticks % (expanded ? 1 : 3) == 0, !swapping { readIsland() }    // 卡片開著時島一變就跟上，不然被長大的島蓋住
            if !moving { reads() }
        } else if unseen { return }

        let m = NSEvent.mouseLocation
        let p = CGPoint(x: m.x - panel.frame.minX, y: panel.frame.maxY - m.y)
        let now = CACurrentMediaTime()
        let dt = lastPoll == 0 ? 1.0 / 60 : min(now - lastPoll, 0.1)   // 照真的經過時間走；卡住很久也不瞬移
        lastPoll = now
        let bodyH = roomBody
        if bodyH != lastRoomBody {   // 換頁、進出編輯：卡片要重新長
            lastRoomBody = bodyH
            publish()      // 彈簧都停了也要把新的大小送出去
        }
        let card = CardLayout.card(for: state.geo)
        if beat { roomTick() }
        if dragID != nil && NSEvent.pressedMouseButtons & 1 == 0 { dragID = nil }    // 在別的地方放開了
        let (lobe, under) = stepWalkers(dt, mouse: p)
        underMouse = under
        let onSystem = pieces.contains { $0.contains(p) }
        let drawn = CardLayout.current(state.geo).rect

        // 正在拖檔案：滑鼠按著、拖曳剪貼簿換了、裡面有檔案
        let pb = NSPasteboard(name: .drag)
        if NSEvent.pressedMouseButtons & 1 == 0 {
            dragBase = pb.changeCount
            dragging = false
            dragTabbed = false
        } else if !dragging && pb.changeCount != dragBase {
            dragging = pb.types?.contains(.fileURL) ?? false
            dragBase = pb.changeCount
        }
        let approach = CGRect(x: island.midX - 220, y: 0, width: 440, height: island.maxY + 60)
        if touchMode && (!expanded || (!sticky && hypot(m.x - touchMouse.x, m.y - touchMouse.y) > 2)) {
            endTouch()           // 游標動了＝改用滑鼠，回到滑鼠離開就收
        }
        placeTapPanel()
        // 滑鼠在看得到的島上（亮麥克風時比相機孔寬；多算旁邊 4 點，比系統早一點長）。
        // 卡片開著也算：滑鼠經過島再離開，卡片縮回來時島還大著，黑條要已經跟著大
        let wide = near
        let seenHalf = max(state.crowd.half, wide.width / 2)
        let seen = CGRect(x: wide.midX - seenHalf, y: island.minY - 1, width: seenHalf * 2, height: island.height + 1)
        if ([seen] + pieces).contains(where: { $0.insetBy(dx: -4, dy: -4).contains(p) }) { hoverUntil = now + 0.6 }
        let overIsland: CGFloat = now < hoverUntil ? 1 : 0
        if hover.target != overIsland {
            hover.target = overIsland
            hover.response = overIsland > 0 ? 0.14 : 0.3
        }

        if expanded {
            // 卡片還在變大變小時，滑鼠在畫出來的那張上也算在裡面
            // 編輯版面中：拖著不收；滑鼠要離卡片 120 點遠才收（拖的時候常常滑出去一點）
            state.layoutUI.unstick()
            let editing = state.layoutUI.editing && (NSEvent.pressedMouseButtons & 1 != 0 || card.insetBy(dx: -120, dy: -120).contains(p))
            let typing = (panel as? IslandPanel)?.typing ?? false       // 正在打名字：滑鼠滑出去也不收
            if card.width < lastCard.width - 0.5, lastCard.contains(p), shrinkMouse == nil { shrinkMouse = p }
            if let s = shrinkMouse, card.contains(p) || hypot(p.x - s.x, p.y - s.y) > 2 { shrinkMouse = nil }
            lastCard = card
            if !touchMode && !card.contains(p) && !drawn.contains(p) && !(dragging && approach.contains(p)) && state.message == nil && pin == nil && !editing && !typing && shrinkMouse == nil {
                setExpanded(false)
            }
        } else if dragging && approach.contains(p) {
            setExpanded(true)    // 拖檔案到島上：打開托盤
        } else if lobe && !onSystem && dragID == nil && !state.shot.picking {      // 正在拉截圖的框：不打開（不然會被拍進去）
            setExpanded(true)    // 摸到島兩邊的電量、時間（摸到角色不打開，角色可以拖）
        }
        if expanded && dragging && approach.contains(p) && !dragTabbed {   // 拖檔案靠近島：切到托盤（卡片本來就開著也一樣）
            dragTabbed = true
            // 桌布那頁開著（上面沒有托盤）：留在這裡，放下來的影片才是加桌布
            if !(state.on("wallpaper") && !state.on("tray")) { withAnimation(Motion.fade) { state.show("tray") } }
        }
        // 只有滑鼠在畫出來的卡片上才接點擊；卡片外、還有島和小泡泡本身（音樂暫停之類）穿透給底下
        // 用手點開的：整張面板都接（手指點哪裡事先不知道），面板裡卡片外面的地方由 IslandView 收
        // 卡片收著時，滑鼠指著島邊的角色（或正在拖）也接，才抓得起來
        panel.ignoresMouseEvents = touchMode ? false : !((expanded && drawn.contains(p) && !onSystem) || (!expanded && !dragging && (under != nil || dragID != nil)))
        wake()
    }

    // MARK: 觸控

    // 一塊透明的小視窗，點一下就叫 action（手指一定收，mouse＝滑鼠也收）
    private static func overlay(level: Int, mouse: Bool, _ action: @escaping () -> Void) -> NSPanel {
        let p = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 10, height: 10), styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        p.floatOverIsland(level: level, clicks: true)
        p.contentView = TapView(mouse: mouse, action)
        return p
    }

    // 接手指的那塊放在島兩邊那條（電量、時間）上：從螢幕頂到島底下一點，至少 36 點高（觸控的目標大小）
    private func placeTapPanel() {
        guard let panel, let tap = tapPanel else { return }
        let gi = state.geo.seen
        guard !expanded, Crowd.cover(gi) > 0, gi.width > 0 else {
            if tap.isVisible { tap.orderOut(nil) }
            return
        }
        let b = Crowd.bar(island: gi, vis: state.crowd.half)
        let h = max(gi.maxY + 4, b.maxY + 4, 36)
        let r = NSRect(x: panel.frame.minX + b.minX, y: panel.frame.maxY - h, width: b.width, height: h)
        let f = tap.frame
        if abs(r.minX - f.minX) + abs(r.minY - f.minY) + abs(r.width - f.width) + abs(r.height - f.height) > 0.5 {
            tap.setFrame(r, display: false)
        }
        if !tap.isVisible { tap.order(.above, relativeTo: panel.windowNumber); IslandSpace.shared?.adopt(tap) }   // 面板收合時不接點擊，放上面才不會被它擋到手指
    }

    private func registerHotKey() {
        let spec = Config.shared.hotkeySpec
        if hotKey != nil && spec == hotKeySpec { return }   // 沒換就不重來（別的設定改了也會叫到這裡）
        hotKey = nil   // 先放掉舊的，同一組才註冊得回去
        hotKey = HotKey(spec) { [weak self] in self?.toggleByKey() }
        hotKeySpec = spec
    }

    // 錄快捷鍵：先放掉現在的（按同一組也錄得到），下一個有修飾鍵的組合就是新的；Esc 取消
    private func recordHotKey(_ on: Bool) {
        keyMonitors.forEach { NSEvent.removeMonitor($0) }
        keyMonitors = []
        guard on else { registerHotKey(); return }
        hotKey = nil
        let handle: (NSEvent) -> Void = { [weak self] e in
            guard let self, self.state.settingsUI.recording else { return }
            if e.keyCode == UInt16(kVK_Escape) { self.state.settingsUI.recording = false; return }
            guard let spec = HotKey.spec(from: e) else { return }
            // 這組被別的程式用掉了（註冊不起來）：不存，繼續等下一組；原本那組在結束錄的時候註冊回去
            guard HotKey(spec, action: {}) != nil else { NSSound.beep(); return }
            self.state.settingsUI.recording = false
            ConfigStore.shared.update { $0.hotkey = spec }
        }
        if let g = NSEvent.addGlobalMonitorForEvents(matching: .keyDown, handler: handle) { keyMonitors.append(g) }
        if let l = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { handle($0); return nil }) { keyMonitors.append(l) }
    }

    // 快捷鍵：開著就收，收著就打開（滑鼠不在島上也不會自己收）
    private func toggleByKey() {
        if moving { return }      // 正在換螢幕：等搬完
        // 跟著滑鼠：還沒搬過去（每 1/3 秒才看一次）就先搬，卡片才開在滑鼠那台
        if !expanded, Config.shared.islandScreen == "mouse", let cur = screen, let to = Self.pickScreen(), to.frame != cur.frame { layout() }
        if expanded {
            touchClose()
            setExpanded(false)
        } else {
            touchOpen(sticky: true)
        }
    }

    // 音樂小卡上兩指滑：上下調音量、左右切歌
    private func musicScroll(_ e: NSEvent) {
        if e.phase == .began || Date().timeIntervalSince(scrollAt) > 0.4 { scrollAcc = .zero; scrollSkipped = false }
        scrollAt = Date()
        if scrollSkipped { return }      // 一次滑動（含慣性）只切一首
        scrollAcc.width += e.scrollingDeltaX
        scrollAcc.height += e.scrollingDeltaY
        if abs(scrollAcc.width) > 70 && abs(scrollAcc.width) > abs(scrollAcc.height) * 1.5 {
            let next = scrollAcc.width < 0   // 往左滑＝下一首
            scrollSkipped = true
            MediaControl.send(next ? .next : .previous)
            NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in self?.readMusic() }
        } else if abs(scrollAcc.height) > 24 {
            let up = scrollAcc.height > 0
            scrollAcc.height = 0
            mediaQueue.async { Volume.nudge(up ? 6 : -6) }
        }
    }

    // 點清單裡的 Claude：收起卡片，跳到它的視窗
    private func focus(_ c: ClaudeSession) {
        touchClose()
        setExpanded(false)
        let tty = c.tty, app = c.app
        mediaQueue.async { SessionFocus.run(tty: tty, app: app) }
    }

    private func touchOpen(sticky keep: Bool = false) {
        guard !expanded, let scr = screen, let panel else { return }
        touchMode = true
        sticky = keep
        touchMouse = NSEvent.mouseLocation
        state.touchMode = true
        dismissPanel?.setFrame(scr.frame, display: false)
        dismissPanel?.order(.below, relativeTo: panel.windowNumber)
        if let d = dismissPanel { IslandSpace.shared?.adopt(d) }       // 跟島同一層，切空間時一起不動
        let moved: (NSEvent) -> Void = { [weak self] _ in if self?.sticky == false { self?.endTouch() } }   // 滑鼠動了（就算一下下又回原位）
        let kinds: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged, .rightMouseDragged, .scrollWheel]
        if let g = NSEvent.addGlobalMonitorForEvents(matching: kinds, handler: moved) { mouseMonitors.append(g) }
        if let l = NSEvent.addLocalMonitorForEvents(matching: kinds, handler: { moved($0); return $0 }) { mouseMonitors.append(l) }
        setExpanded(true)
    }

    private func touchClose() {
        if touchMode { setExpanded(false) }
        endTouch()
    }

    private func endTouch() {
        touchMode = false
        sticky = false
        if state.touchMode { state.touchMode = false }
        dismissPanel?.orderOut(nil)
        mouseMonitors.forEach { NSEvent.removeMonitor($0) }
        mouseMonitors = []
    }

    private var underMouse: String?

    // 走一格；回傳滑鼠有沒有摸到島兩邊的電量、時間，還有指著哪一隻露在島外面的
    private func stepWalkers(_ dt: Double, mouse p: CGPoint) -> (lobe: Bool, walker: String?) {
        let gi = state.geo.seen, b = state.bunSize     // 島旁邊多一顆小泡泡（放音樂）時，當成島變寬了
        // 有程式在用麥克風時系統畫的島（約 111 點）比讀到的相機孔寬：停的位置照 112 算，才不會停在島邊被切一半；
        // 島兩邊還有電量、時間那兩塊，大家走到那兩塊外面才露出來
        let vis = max(gi.width, mic ? Self.micIsland : 0) / 2
        if abs(vis - state.crowd.half) > 0.5 { state.crowd.half = vis }
        let half = vis + Crowd.cover(gi)
        // 島突然變大（放音樂、開麥克風）：用沒平滑的島寬比，本來露在外面、現在被蓋到的嚇一跳被擠出去
        let raw = near.width / 2 + Crowd.cover(island)
        let jolt = lastRawHalf > 0 && raw - lastRawHalf > 7 ? lastRawHalf : nil
        lastRawHalf = raw
        let look: CGFloat? = p.y < gi.maxY + 90 && abs(p.x - gi.midX) < half + 260 ? p.x - gi.midX : nil   // 滑鼠在附近：停著的轉頭看
        // 走到螢幕邊邊為止（島不在正中間時，照比較近的那一邊）
        let edge = min(gi.midX, (panel?.frame.width ?? Self.size.width) - gi.midX)
        let far = { (inner: CGFloat, w: CGFloat) in max(inner + 40, edge - w / 2 - 6) }
        let wk = WalkingLayer.width(knight, bun: b), innerK = half + wk / 2 + 2
        let held = { (w: inout Walker, inner: CGFloat, width: CGFloat) in
            w.held = w.id == self.dragID
            if w.held { w.x = min(max(p.x - gi.midX, -far(inner, width)), far(inner, width)) }
        }
        held(&knight, innerK, wk)
        knight.clamp(far(innerK, wk))
        if let old = jolt { knight.jolt(old: old, new: raw, w: wk) }
        knight.busy = state.unity.compiling
        let quiet = (Config.shared.pomodoroQuiet ?? true) && state.pomodoro.phase == .focus   // 專注中：站著不亂跑
        _ = knight.step(dt, inner: innerK, outer: far(innerK, wk), w: wk, sleeping: state.art.resting(at: Date()) || quiet, look: look)
        syncMates()
        var gone: [String] = []
        for i in mates.indices {
            let w = WalkingLayer.width(mates[i], bun: b), inner = half + w / 2 + 2
            if let old = jolt { mates[i].jolt(old: old, new: raw, w: w) }
            held(&mates[i], inner, w)
            mates[i].clamp(far(inner, w))
            mates[i].busy = i == 0 && state.unity.compiling
            if !mates[i].step(dt, inner: inner, outer: far(inner, w), w: w, sleeping: mates[i].asleep || quiet, look: look) { gone.append(mates[i].id) }
        }
        if !gone.isEmpty { mates.removeAll { gone.contains($0.id) } }
        var i = 0, slot = 0, removed = false
        while i < walkers.count {
            let w = WalkingLayer.width(walkers[i], bun: b), inner = half + w / 2 + 2
            if let old = jolt { walkers[i].jolt(old: old, new: raw, w: w) }
            held(&walkers[i], inner, w)
            walkers[i].clamp(far(inner, w))
            let waiting = walkers[i].state == .waiting && !walkers[i].leaving
            let hush = quiet && walkers[i].state == .working && !walkers[i].leaving   // 等你、做完的照樣跳（要讓你知道）
            let alive = walkers[i].step(dt, inner: inner, outer: far(inner, w), w: w, slot: waiting ? slot : 0, sleeping: hush, look: look)
            if waiting { slot += 1 }
            if alive { i += 1 } else { walkers.remove(at: i); removed = true }
        }
        if removed { syncWalkers() }      // 空出位子給還沒有小人的
        let all = walkers + (mates.isEmpty ? [knight] : mates.reversed())   // 小騎士（或你的 Deskmates 角色）畫在最前面
        // 卡片打開時大家都看不到：停在打開前的樣子（那一層自己會淡到看不見）
        if !(expanded && open.value > 0.3) { state.crowd.walkers = all }
        state.crowd.screen?.update()
        if state.battery != state.crowd.battery { state.crowd.battery = state.battery }
        guard !expanded else { return (false, nil) }
        // 摸到島兩邊的電量、時間
        let lobes = CGRect(x: gi.midX - half, y: gi.minY, width: half * 2, height: min(gi.height, 40))
        let lobe = gi.height <= 50 && lobes.contains(p) && !lobes.insetBy(dx: Crowd.lobe, dy: 0).contains(p)
        // 指著哪一隻：跟畫的位置同一套（WalkingLayer），畫在最前面的先算
        let hit = all.reversed().first { w in
            WalkingLayer.shown(w, half: half, bun: b) &&
                WalkingLayer.frame(w, island: gi, bun: b).insetBy(dx: -4, dy: -4).contains(p)
        }
        return (lobe, hit?.id)
    }

    /// 卡片下面那排多高：照這一頁放的元素（有夥伴就高一點），編輯中下面多一排；房間分頁只剩一顆開視窗的按鈕
    private var roomBody: CGFloat {
        if case .page = state.tab {
            let h = Element.height(state.page?.items ?? [])
            return h + (state.layoutUI.editing ? CardLayout.shelfGap + CardLayout.shelf : 0)
        }
        // 設定卡：有跨電腦同步那一列（兩行）時高一點，左邊那欄才放得完
        if state.tab == .settings { return 280 }
        guard state.desk.active, state.tab == .room else { return CardLayout.body }
        return RoomPage.height
    }

    /// 房間分頁開著：一秒抓 6 張畫面；離開就收工
    private var inRoom = false
    private func roomTick() {
        let now = expanded && state.tab == .room && state.desk.active
        if now != inRoom {
            inRoom = now
            if !now { state.desk.leaveRoom() }
        }
        guard now else { return }
        if ticks % 5 == 0 { state.desk.readRoomFrame() }
        if ticks % 30 == 0 { state.desk.buildOp("state") }   // 金幣、在 Deskmates 那邊開始蓋的，每秒對一次
    }

    // AI 頭上的泡泡：誰開始做新的事（換工具、換檔案、收到指令、做完、出錯）就說 3.5 秒；
    // 一次只一隻，最新的那隻說；沒人有新的事時，在等你的那隻一直說
    // 還在島後面的先不算新的（走出來才說，不然 3.5 秒過了還沒露臉）
    private func updateTalk(_ list: [MateInfo]) {
        let now = Date(), half = max(state.geo.seen.width, mic ? Self.micIsland : 0) / 2 + Crowd.cover(state.geo.seen)
        var fresh: Crowd.Talk?, waiting: Crowd.Talk?
        var alive = Set<String>()
        for m in list where m.ai && m.state != "leaving" {
            alive.insert(m.id)
            guard let w = mates.first(where: { $0.mateID == m.id }), WalkingLayer.shown(w, half: half, bun: state.bunSize) else { continue }
            let line = Self.aiLine(m)
            guard !line.isEmpty else { aiLines[m.id] = nil; continue }
            let t = Crowd.Talk(id: "mate:\(m.id)", text: line.count > 26 ? String(line.prefix(25)) + "…" : line)
            if m.state == "wait" && waiting == nil { waiting = t }
            if aiLines[m.id] != line { fresh = t; aiLines[m.id] = line }
        }
        aiLines = aiLines.filter { alive.contains($0.key) }
        var next = state.crowd.talk
        if let f = fresh {
            next = f
            talkUntil = now.addingTimeInterval(3.5)
        } else if let cur = next, now < talkUntil, alive.contains(String(cur.id.dropFirst(5))) {
            // 還在說（工具一下就做完、狀態換回「想」也說滿 3.5 秒）
        } else {
            next = waiting
        }
        if next != state.crowd.talk { state.crowd.talk = next }
    }

    /// 這隻 AI 現在要說的那句（空＝沒什麼好說）
    private static func aiLine(_ m: MateInfo) -> String {
        let s: String
        if !m.say.isEmpty { s = m.say }
        else {
            switch m.state {
            case "wait": s = "🔔 " + (m.label.isEmpty ? L("在等你", "Waiting for you") : L("等你允許：", "Needs your OK: ") + doing(m.label))
            case "work": s = m.label.isEmpty ? "" : "\(m.icon) \(doing(m.label))"
            case "done": s = L("✅ 做完了", "✅ Done")
            default: s = ""
            }
        }
        return s
    }

    /// 「Edit · Island.swift」→「改 Island.swift」
    private static func doing(_ label: String) -> String {
        let parts = label.components(separatedBy: " · ")
        let tool = parts[0], detail = parts.dropFirst().joined(separator: " · ")
        let verb: String
        switch tool {
        case "Edit", "Write", "MultiEdit", "NotebookEdit": verb = L("改", "Editing")
        case "Read", "NotebookRead": verb = L("看", "Reading")
        case "Grep", "Glob", "LS", "ToolSearch": verb = L("找", "Searching")
        case "Bash", "PowerShell": verb = L("跑", "Running")
        case "WebFetch", "WebSearch": verb = L("查", "Looking up")
        case "Agent", "Task": verb = L("派小幫手", "Delegating")
        case "TodoWrite": verb = L("排待辦", "Planning")
        case "AskUserQuestion": verb = L("問你", "Asking you")
        default: verb = tool
        }
        return detail.isEmpty ? verb : "\(verb) \(detail)"
    }

    // Deskmates 開動態島模式：名單上每個角色一隻（新的從島裡走出來），關掉就換回小騎士。
    // 你離開電腦（sleep）走到島外站著睡；做完事（done）、在等你（wait）跳一下
    private func syncMates() {
        let desk = state.desk
        if desk.active {                      // Deskmates 管全部：Claude、GPT、Gemini 的小騎士走回島裡
            for i in walkers.indices where !walkers[i].leaving { walkers[i].leaving = true }
        }
        let list = desk.active ? desk.mates.filter { desk.sheets[$0.id] != nil } : []
        updateTalk(list)
        guard !list.isEmpty || !mates.isEmpty else { return }
        var next: [Walker] = []
        for m in list {
            let had = mates.first { $0.mateID == m.id }
            if had == nil && m.state == "leaving" { continue }    // 已經走回島裡了，Deskmates 還在等它下班
            var w = had ?? Walker(id: "mate:\(m.id)", kind: .mate, state: .working, since: Date())
            guard let f = desk.sheets[m.id]?.figure else { continue }
            w.fig = CGSize(width: f.width + 2, height: f.height + 1)
            w.ai = m.ai
            w.asleep = m.state == "sleep"
            if m.state == "leaving" { w.leaving = true } else {
                w.leaving = false
                let s: ClaudeState = m.state == "wait" ? .waiting : m.state == "done" ? .done : .working
                if s != w.state { w.set(s, since: Date()) }
            }
            next.append(w)
        }
        for var old in mates where !list.contains(where: { $0.id == old.mateID }) {   // 不在名單上了：走回島裡
            old.leaving = true
            next.append(old)
        }
        mates = next
    }

    // Claude session、GPT／Gemini 清單變了：新的從島裡走出來，換狀態的換動作；
    // Claude 結束的走回島裡，GPT／Gemini 跑完的舉手跳、坐一下再走回去。最多 maxWalkers 隻，排名變動不會趕走在跑的
    private func syncWalkers() {
        guard !state.desk.active else { return }    // Deskmates 管全部（syncMates 把它們送回島裡）
        let sids = Set(state.sessions.map(\.id))
        for i in walkers.indices {
            switch walkers[i].kind {
            case .claude:
                walkers[i].leaving = !sids.contains(walkers[i].id)   // 先標走掉的，名額才算得對
            case .gpt, .gemini:
                if agents.contains(walkers[i].kind) {
                    if walkers[i].state != .working || walkers[i].leaving {   // 又跑起來了：回去工作
                        walkers[i].leaving = false
                        walkers[i].set(.working, since: Date())
                    }
                } else if walkers[i].state == .working {
                    walkers[i].set(.done, since: Date())                    // 跑完了：舉手跳、坐一下、走回去
                }
            case .knight, .mate:
                break
            }
        }
        let room = { self.walkers.filter { !$0.leaving }.count < Self.maxWalkers }
        for c in state.sessions {
            if let i = walkers.firstIndex(where: { $0.id == c.id }) {
                walkers[i].set(c.state, since: c.since)
            } else if room() {
                walkers.append(Walker(id: c.id, kind: .claude, state: c.state, since: c.since))
            }
        }
        for k in [Walker.Kind.gpt, .gemini] where agents.contains(k) && !walkers.contains(where: { $0.kind == k }) {
            walkers.append(Walker(id: k == .gpt ? "gpt" : "gemini", kind: k, state: .working, since: Date()))   // GPT、Gemini 一定有位子
        }
    }

    // Unity、GPT／Gemini、麥克風（背景佇列，每 2 秒）
    private func readWatchers() {
        guard !readingWatch else { return }
        readingWatch = true
        watchQueue.async { [weak self, unityWatch] in
            let (u, builds) = unityWatch.read()
            let a = AgentWatch.read(), m = MicWatch.inUse()
            DispatchQueue.main.async {
                guard let self else { return }
                self.readingWatch = false
                if m != self.mic {            // 島看起來變寬、變窄了：看得到的那塊重算
                    self.mic = m
                    self.near = Self.near(self.island, self.pieces, mic: m)
                    self.seenEdges[0].target = self.near.minX
                    self.seenEdges[1].target = self.near.maxX
                    self.wake()
                }
                if let a, a != self.agents {          // 讀不到程序清單就先不動
                    self.agents = a
                    self.state.reviewers = SelfTest.demo ? [] : [Walker.Kind.gpt, .gemini].filter { a.contains($0) }
                    self.syncWalkers()
                }
                self.state.desk.forward(agents: Set(self.agents.map { $0 == .gpt ? "gpt" : "gemini" }))
                self.applyUnity(u, builds)
            }
        }
    }

    // Unity：編譯中小騎士站著等、旁邊說「編譯中…」，好了說一聲（編很久才跳卡片）；進 Play 說一聲；Build 做完跳卡片
    private func applyUnity(_ u: UnityStatus, _ builds: [(ok: Bool, seconds: Int)]) {
        let prev = state.unity
        if u != prev { state.unity = u }
        if u.compiling && !prev.compiling {
            compileStart = Date()
        } else if !u.compiling && prev.compiling && u.running && !u.lost {   // 編譯中把 Unity 關掉、伺服器失聯都不算編好
            let secs = Int(Date().timeIntervalSince(compileStart ?? Date()))
            flash(L("編譯好了！", "Compiled!"))
            if secs >= 30 { say(L("Unity 編譯好了（\(secs) 秒）", "Unity compiled (\(secs)s)")) }
        }
        if u.playing && !prev.playing { flash("Play ▶") }
        if !u.running { tempBubble = nil }
        showBubble()
        for b in builds {
            let t = b.seconds >= 60 ? L("\(b.seconds / 60) 分 \(b.seconds % 60) 秒", "\(b.seconds / 60)m \(b.seconds % 60)s") : L("\(b.seconds) 秒", "\(b.seconds)s")
            say(b.ok ? L("Build 好了！（\(t)）", "Build done! (\(t))") : L("Build 失敗了", "Build failed"))
        }
    }

    // 小騎士旁邊的話：編譯中一直說「編譯中…」；不然說一下下的那句（3 秒）
    private func flash(_ text: String) {
        tempBubble = text
        bubbleWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.tempBubble == text else { return }
            self.tempBubble = nil
            self.showBubble()
        }
        bubbleWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 3, execute: work)
    }

    private var shotSaid: String?
    private var shotWork: DispatchWorkItem?
    private func shotNote(_ text: String) {
        shotSaid = text
        shotWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.shotSaid = nil; self?.showBubble() }
        shotWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 3, execute: work)
        showBubble()
    }

    private func showBubble() {
        let rec = state.shot.recordingSince.map { "● " + L("錄影中 ", "Recording ") + ShotTool.elapsed($0, Date()) }
        let b = rec ?? shotSaid ?? (state.unity.compiling ? L("編譯中…", "Compiling…") : tempBubble)
        if state.crowd.bubble != b { state.crowd.bubble = b }
    }

    // 所有裝置的電量（背景；卡片打開時、每分鐘）
    private func readBatteries() {
        guard !readingBatteries else { return }
        readingBatteries = true
        mediaQueue.async { [weak self] in
            let list = DeviceBattery.read()
            DispatchQueue.main.async {
                guard let self else { return }
                self.readingBatteries = false
                if list != self.state.batteries { self.state.batteries = list }
            }
        }
    }

    // 正在播的歌（卡片開著時每秒，背景佇列）；換歌才重抓封面（Music 才抓得到）
    private func readMusic() {
        if SelfTest.demo { if state.music == nil { state.music = SelfTest.demoMusic }; return }
        guard !readingMusic else { return }
        readingMusic = true
        let lastKey = musicKey
        mediaQueue.async { [weak self] in
            let np = MediaControl.read()
            let key = np.map { "\($0.app)\u{1}\($0.title)\u{1}\($0.artist)\u{1}\($0.duration)" } ?? ""
            // 換歌才抓封面；這次沒抓到下次再試
            let art: NSImage?? = key == lastKey ? .none : .some(np?.app == "com.apple.Music" ? MediaControl.musicArtwork() : nil)
            DispatchQueue.main.async {
                guard let self else { return }
                self.readingMusic = false
                // 剛點過進度條、讀到的還是舊位置（同一首、播放暫停沒變、差超過 1.5 秒）或一時讀不到：3 秒內先留著畫面上跳過去的樣子，
                // 不然會跳回去再跳回來。換歌、按了暫停就照讀到的
                var stale = false
                if let tg = self.state.seekTarget {
                    let now = Date(), was = tg.snap
                    if now.timeIntervalSince(tg.at) >= 3 {
                        self.state.seekTarget = nil
                    } else if let np {
                        if np.title == was.title, np.app == was.app, np.duration == was.duration, np.playing == was.playing,
                           abs(np.position(at: now) - was.position(at: now)) > 1.5 {
                            stale = true
                        } else {
                            self.state.seekTarget = nil
                        }
                    } else {
                        stale = true
                    }
                }
                if !stale, np != self.state.music { self.state.music = np }
                guard case .some(let a) = art else { return }
                self.state.artwork = a
                if a != nil || np?.app != "com.apple.Music" { self.musicKey = key }
            }
        }
    }

    private func readIsland() {
        guard !reading, let scr = screen else { return }
        if IslandTracker.drawn(scr) != nil {   // 自己畫的島：不用讀系統的
            readGen = generation
            apply(.items([]), hole: IslandTracker.hole(scr))
            return
        }
        reading = true
        let f = scr.frame, primaryH = NSScreen.screens.first?.frame.maxY ?? 0
        let hole = IslandTracker.hole(scr), gen = generation
        queue.async { [tracker, weak self] in
            let r = tracker.read(screen: f, primaryH: primaryH)
            DispatchQueue.main.async {
                guard let self else { return }
                self.reading = false
                guard gen == self.generation else { return }
                if case .failed = r {} else { self.readGen = gen }      // 這次沒讀到的不算：換螢幕時再讀，讀到才出發（等太久就不等）
                self.apply(r, hole: hole)
            }
        }
    }

    // 系統的島：讀得到就用讀到的，島裡沒東西或沒權限用相機孔，這次讀不到就維持原樣
    private func apply(_ r: IslandRead, hole: CGRect) {
        guard let panel else { return }
        var items: [CGRect]
        switch r {
        case .failed: return
        case .untrusted: items = []
        case .items(let a): items = a
        }
        let c = CGPoint(x: hole.midX, y: hole.midY)
        let main = items.first { $0.insetBy(dx: 0, dy: -4).contains(c) } ?? hole
        if SelfTest.bubble { items.append(CGRect(x: main.maxX + 8, y: main.minY, width: main.height, height: main.height)) }
        let pf = panel.frame
        let local = { (r: CGRect) in CGRect(x: r.minX - pf.minX, y: pf.maxY - r.maxY, width: r.width, height: r.height) }
        island = local(main)
        pieces = [island] + items.map(local)
        // 主島旁的小泡泡（麥克風、現在播放）外緣塞得進最寬的卡片就算一群，卡片整群包住
        let reach = CardLayout.reach - CardLayout.side
        group = pieces.filter { max(island.midX - $0.minX, $0.maxX - island.midX) <= reach }.reduce(island) { $0.union($1) }
        near = Self.near(island, pieces, mic: mic)

        let e = [island.minX, island.minY, island.maxX, island.maxY]
        let ge = [group.minX, group.minY, group.maxX, group.maxY]
        let se = [near.minX, near.maxX]
        let glide = primed && !moving      // 換螢幕的途中讀到島：直接到位（長出來的位置不會一直動，畫面也不用每格重排）
        for i in 0..<4 {
            if glide { edges[i].target = e[i]; groupEdges[i].target = ge[i] } else { edges[i].snap(e[i]); groupEdges[i].snap(ge[i]) }
        }
        for i in 0..<2 { if glide { seenEdges[i].target = se[i] } else { seenEdges[i].snap(se[i]) } }
        primed = true
        publish()
        wake()
    }

    /// 主島加緊貼著它的小泡泡（跟主島同一排、一顆接一顆、中間空不到 20 點）。放音樂時系統會在島旁邊多一顆圓，
    /// 黑條上的電量、時間要讓到它外面。一邊最多長 176 點（讀到怪東西也不會整條橫過螢幕）
    /// mic＝有程式在用麥克風：系統畫的島（約 111 點）比讀到的相機孔寬，以主島中間為準至少算 112 點，小泡泡是接在這個寬度外面
    static func near(_ island: CGRect, _ pieces: [CGRect], mic: Bool) -> CGRect {
        guard island.width > 0, island.height <= 50 else { return island }
        let row = pieces.filter { $0.height <= 50 && $0.minY < island.maxY && $0.maxY > island.minY }
        var lo = island.minX, hi = island.maxX
        if mic { lo = min(lo, island.midX - micIsland / 2); hi = max(hi, island.midX + micIsland / 2) }
        for p in row.sorted(by: { $0.minX < $1.minX }) where p.minX >= hi - 1 && p.minX - hi <= 20 { hi = max(hi, p.maxX) }
        for p in row.sorted(by: { $0.maxX > $1.maxX }) where p.maxX <= lo + 1 && lo - p.maxX <= 20 { lo = min(lo, p.minX) }
        lo = max(lo, island.midX - 176); hi = min(hi, island.midX + 176)
        return CGRect(x: lo, y: island.minY, width: hi - lo, height: island.height)
    }

    // Claude 狀態（每秒）、電池（偶爾）
    private var batteryPending = false      // 輪到讀電池時正在讀 Claude 狀態：讀完補讀
    private func readStatus(battery: Bool) {
        if battery { batteryPending = true }
        guard !readingStatus else { return }
        readingStatus = true
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let list = SelfTest.demo ? SelfTest.demoSessions : ClaudeState.read()
            DispatchQueue.main.async {
                guard let self else { return }
                self.readingStatus = false
                if list != self.state.sessions {
                    self.state.sessions = list
                    self.syncWalkers()
                }
                if self.batteryPending { self.batteryPending = false; self.readBattery() }
                self.wake()
            }
        }
    }

    private static let batteryQ = DispatchQueue(label: "desk.battery", qos: .utility)
    private static var batteryAsked = 0     // 只在 batteryQ 上動
    private var batteryShown = 0            // 現在顯示的是第幾次讀的：只收比它新的（舊的答案晚到不蓋掉新的）

    private func gotBattery(_ b: Battery?, _ n: Int) {
        guard n > batteryShown else { return }
        batteryShown = n
        if b != state.battery { state.battery = b; wake() }
    }
    private var powerSource: CFRunLoopSource?

    deinit { if let s = powerSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), s, .commonModes) } }    // 它手上的是沒抓住的 self

    /// 插上、拔掉充電線（電源有變）系統會說：馬上讀一次，不等 20 秒那一拍
    private func watchPower() {
        guard powerSource == nil else { return }
        let me = Unmanaged.passUnretained(self).toOpaque()
        guard let src = IOPSNotificationCreateRunLoopSource({ ctx in
            guard let ctx else { return }
            Unmanaged<IslandController>.fromOpaque(ctx).takeUnretainedValue().readBattery()
        }, me)?.takeRetainedValue() else { return }
        CFRunLoopAddSource(CFRunLoopGetMain(), src, .commonModes)
        powerSource = src
    }

    private func readBattery() {
        Self.batteryQ.async { [weak self] in      // 一次讀一個，號碼照讀的先後
            Self.batteryAsked += 1
            let n = Self.batteryAsked, b = Battery.read()
            DispatchQueue.main.async { self?.gotBattery(b, n) }
        }
    }

    private var settled: Bool {
        edges.allSatisfy(\.settled) && groupEdges.allSatisfy(\.settled) && seenEdges.allSatisfy(\.settled) && open.settled && reveal.settled && hover.settled
            && cardHalf.settled && cardBelow.settled
    }

    private func wake() {
        if !settled { link?.isPaused = false }
    }

    @objc private func step(_ l: CADisplayLink) {
        var dt = lastFrame == 0 ? 1.0 / 120 : min(l.timestamp - lastFrame, 1.0 / 20)
        // 卡片剛要打開的頭幾格：畫面第一次把卡片裡的東西排出來會慢一下（20～90 毫秒），那段時間不算進動畫，
        // 不然卡片會一下跳開一大段，看起來像卡住再彈出來
        if expanded && open.value < 0.05 { dt = min(dt, 1.0 / 100) }
        if SelfTest.frames { fputs("FRAME \(String(format: "%.1f", lastFrame == 0 ? 0 : (l.timestamp - lastFrame) * 1000)) open=\(String(format: "%.3f", open.value)) target=\(open.target)\n", stderr) }
        lastFrame = l.timestamp
        for i in 0..<4 {
            edges[i].step(CGFloat(dt))
            groupEdges[i].step(CGFloat(dt))
        }
        for i in 0..<2 { seenEdges[i].step(CGFloat(dt)) }
        open.step(CGFloat(dt))
        reveal.target = !expanded && state.crowd.tuckAt == 0 && open.value < 0.15 ? 1 : 0   // 卡片差不多縮回黑條了，字才淡進來（要換螢幕、小人躲起來時先淡掉）
        reveal.step(CGFloat(dt))
        hover.step(CGFloat(dt))
        cardHalf.step(CGFloat(dt))
        cardBelow.step(CGFloat(dt))
        publish()
        if settled {
            l.isPaused = true
            lastFrame = 0
        }
    }

    private func publish() {
        let rect = { (e: [Spring]) in
            CGRect(x: e[0].value, y: e[1].value, width: e[2].value - e[0].value, height: e[3].value - e[1].value)
        }
        let isl = rect(edges)
        let lift = hover.value * Self.hoverLift
        // 主島加緊貼的小泡泡：左右兩邊另外平滑，上下跟主島
        let lo = min(seenEdges[0].value, isl.minX), hi = max(seenEdges[1].value, isl.maxX)
        let seen = CGRect(x: lo, y: isl.minY, width: hi - lo, height: isl.height)
        var g = IslandGeo(island: isl, group: rect(groupEdges), seen: seen, open: open.value,
                          bar: Crowd.bar(island: seen, vis: state.crowd.half, lift: lift), reveal: reveal.value, lift: lift)
        g.body = roomBody
        let want = CardLayout.fit(island: g.island, group: g.group, bar: g.bar, content: contentWidth(), tabs: tabsWidth())
        if !expanded && open.value < 0.01 {       // 收著：直接換成這一頁的大小，打開時從黑條長到對的大小
            cardHalf.snap(want.half)
            cardBelow.snap(want.below ? 1 : 0)
        } else {
            cardHalf.target = want.half
            cardBelow.target = want.below ? 1 : 0
        }
        g.half = cardHalf.value
        g.below = cardBelow.value
        g.goalHalf = want.half
        g.tabsBelow = want.below
        g.drawn = screen.flatMap(IslandTracker.drawn)
        if g != state.geo { state.geo = g }
        wake()
    }

    /// 卡片下面那排要多寬：每一頁都照最寬那一頁（換頁不變寬變窄；音樂沒在播也算它的位置，歌停了寬度不跳）。
    /// 編輯版面時至少以前那麼寬（下面那排還沒放上去的要排得下）
    private func contentWidth() -> CGFloat {
        let widest = state.pagesShown.map { Element.natural($0.items) }.max() ?? 0
        // 編輯版面（下面那排還沒放上去的）、設定卡（兩欄）至少以前那麼寬
        let ui = state.layoutUI
        if !ui.editing { editWide = false } else if ui.holdKey == nil && ui.dragId == nil { editWide = true }
        if editWide || state.tab == .settings { return max(widest, CardLayout.width - CardLayout.pad * 2) }
        return widest
    }

    /// 分頁那排最擠的樣子（只有圖示、左右留少一點，CardBody.tabRow 的 tight）大概多寬：一顆圖示約 18，再多留一點。
    /// 放得進就在島左邊（ViewThatFits 會挑放得下最寬鬆的那排）
    private func tabsWidth() -> CGFloat {
        let font = NSFont.systemFont(ofSize: 13, weight: .semibold)
        var w: CGFloat = 0
        for p in state.pagesShown {
            let n = p.items.count, icons = n > 4 ? 3 : n
            var b = CGFloat(icons) * 18 + CGFloat(max(0, icons - 1)) * 5 + 14
            if n > 4 { b += 5 + ceil(("+\(n - 3)" as NSString).size(withAttributes: [.font: font]).width) }
            if p.items.contains("mates") { b += 18 + 14 }      // 左邊接的「房間」
            w += b + 3
        }
        return w + 18 + 14 + 12      // 齒輪
    }
}
