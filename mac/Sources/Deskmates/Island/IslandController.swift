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
    let tracker = IslandTracker()
    let queue = DispatchQueue(label: "com.crazyjimmy0623.deskmates.island")
    var panel: NSPanel?
    var screen: NSScreen?
    var link: CADisplayLink?
    var lastFrame: CFTimeInterval = 0
    var ticks = 0               // 一秒 30 拍（讀狀態、電量那些照這個數）
    var lastBeat: CFTimeInterval = 0   // poll 一秒叫 60 次；離上一拍 1/30 秒以上才算一拍（主執行緒忙、少叫幾次也不會變慢）
    var hideWork: DispatchWorkItem?
    var reading = false
    var readingStatus = false
    var generation = 0          // 換螢幕後丟掉舊的讀取結果
    var readGen = -1            // 讀到島的那一次是第幾代（＝generation：這台螢幕的島讀到了）

    // 主島、整群的四個邊（minX minY maxX maxY），展開
    var edges = (0..<4).map { _ in Spring(0, response: 0.3, damping: 0.86, eps: 0.05) }
    var groupEdges = (0..<4).map { _ in Spring(0, response: 0.3, damping: 0.86, eps: 0.05) }
    var seenEdges = (0..<2).map { _ in Spring(0, response: 0.3, damping: 0.86, eps: 0.05) }   // 主島加緊貼的小泡泡：左、右
    var open = Spring(0, response: 0.42, damping: 0.72)
    var reveal = Spring(1, response: 0.5, damping: 1)   // 黑條上的字：卡片收回黑條後才淡進來
    var hover = Spring(0, response: 0.14, damping: 0.9)  // 滑鼠在系統的島上：黑條跟著島長大（快長、慢縮）
    var cardHalf = Spring(CardLayout.width / 2, response: 0.34, damping: 0.86, eps: 0.05)   // 卡片半寬：平常不變，島旁冒出泡泡時才撐開一點
    var cardBelow = Spring(0, response: 0.34, damping: 0.86)                               // 分頁那排搬到島下面
    var lobe = Spring(Crowd.rest, response: 0.46, damping: 0.68, eps: 0.05)                  // 島兩邊各多寬（有新版本要說時拉長，IslandUpdate.swift）
    var hoverUntil: CFTimeInterval = 0                    // 滑鼠離開島後系統的島還大一下下，黑條留到這時候
    var lastCard = CGRect.zero         // 上一拍的卡片
    var shrinkMouse: CGPoint?          // 卡片從游標底下縮走那時游標在哪：游標沒動就不收（換到窄的那頁不會一點就收掉）
    static let hoverLift: CGFloat = 3.5
    var aiLines: [String: String] = [:]   // 每隻 AI 上次說的那句（變了才冒泡泡）
    var talkUntil = Date.distantPast
    var mates: [Walker] = []    // 島邊的一群：你、居民、AI 夥伴
    var lastRoomBody: CGFloat = 0
    var lastPoll: CFTimeInterval = 0
    let watchQueue = DispatchQueue(label: "com.crazyjimmy0623.deskmates.watch", qos: .utility)
    let unityWatch = UnityWatch()   // 只在 watchQueue 上用
    var readingWatch = false
    var agents = Set<Reviewer>()   // 現在在跑的 GPT／Gemini
    var mic = false
    var watchReads = 0      // readWatchers 讀了幾次：正在播放的每 6 次（約 12 秒）、你沒在動時才讀一次
    var compileStart: Date?
    var bubbleWork: DispatchWorkItem?
    var tempBubble: String?      // 一下下的話（編譯好了、Play），編譯中的話優先
    var dragTabbed = false       // 這次拖檔案已經切到托盤了
    var lastRawHalf: CGFloat = 0
    var dragID: String?         // 正被滑鼠抓著拖的那隻（島邊的角色）
    var landings: [String: (x: CGFloat, dir: CGFloat)] = [:]   // 從房間帶回來的角色（id）要站在島邊哪裡（CarryLayer 放手時給）
    var dragMonitor: Any?
    var editMonitors: [Any] = []
    let mediaQueue = DispatchQueue(label: "com.crazyjimmy0623.deskmates.media", qos: .utility)
    var readingBatteries = false
    var dragBase = 0             // 滑鼠放開時拖曳剪貼簿的編號；按著時變了＝正在拖東西
    var dragging = false
    let dockDrag = DockDrag()    // 從 Dock 拖出來的 App（不走拖曳剪貼簿）
    var dockApp: URL?            // 正拿著它、放在卡片上就做成捷徑
    var musicKey = ""            // 換歌才重抓封面
    var artMisses = (key: "", count: 0)   // 哪一首讀封面失敗幾次（讀不到最多再試幾次就放棄）
    var readingMusic = false
    var island = CGRect.zero    // 主島現在真正的位置（面板座標，沒平滑）
    var group = CGRect.zero     // 主島加旁邊的小泡泡（沒平滑）
    var near = CGRect.zero      // 主島加緊貼著它的小泡泡（沒平滑）
    var pieces: [CGRect] = []   // 島和旁邊的小泡泡，一塊一塊
    var expanded = false
    var blind = false   // 沒給輔助使用、量不到系統的島（apply 設）
    static let blindIsland: CGFloat = 320   // 量不到時當作系統的島（加小泡泡）最寬這麼寬
    var primed = false
    var tapPanel: NSPanel?       // 島兩邊那條上面一塊透明的，接手指（觸控沒有「滑鼠移過去」）
    var closedAt = Date.distantPast   // 上次收起來的時間（記得分頁）
    var sticky = false                // 快捷鍵打開的：滑鼠動了也不收，再按一次或點外面才收
    var hotKey: HotKey?
    var recordLink: AnyCancellable?
    var bodyLink: AnyCancellable?
    var editLink: AnyCancellable?
    var scrollMonitor: Any?
    var screenSleepObs: [Any] = []
    var pollTimer: Timer?
    var hotKeySpec = ""
    var keyMonitors: [Any] = []
    let shots = ScreenshotWatch()
    var scrollAcc = CGSize.zero
    var scrollAt = Date.distantPast
    var scrollSkipped = false         // 這次滑動已經切過歌了（慣性的那幾格不再切）
    let terminalQueue = DispatchQueue(label: "com.crazyjimmy0623.deskmates.terminal")   // 開新桌面會等好幾秒，不佔音樂那條
    var dismissPanel: NSPanel?   // 用手點開時蓋滿螢幕，點卡片外面收起來
    var touchMode = false
    var touchMouse = CGPoint.zero   // 用手點開那時游標在哪（游標一動＝改用滑鼠了）
    var mouseMonitors: [Any] = []   // 觸控模式時聽滑鼠真的在動（事件監聽器收不到手指）
    // 拖曳模式（IslandController+Orb.swift）：島拉下來變成圓球，放在螢幕哪裡都行
    let orb = OrbController()
    var orbOn = UserDefaults.standard.bool(forKey: IslandController.orbKey)
    var peel: Peel?               // 正在把島從頂部扯下來
    var undock: Undock?           // 按在島上（或卡片上島的位置），看要不要拉下來
    var carryFrom: CGPoint?        // 拖曳模式：從開著的卡片拖走圓球時，圓球原本在哪（螢幕座標）：縮回去的卡片跟著它挪
    var undockAt: CFTimeInterval = 0   // 上次看「按著島在拉嗎」是什麼時候（平常跟著螢幕更新；那個鐘沒在跑就由 poll 補）
    var orbMateKey = ""
    var orbDoneAt: CFTimeInterval = 0   // 剛更新好的打勾什麼時候出來的
    var lastBar = CGRect.zero     // 島平常那條黑的（螢幕座標）：拖回頂部時槽畫成它、吸到那裡

    static let size = CGSize(width: 1080, height: 480)
    static let micIsland: CGFloat = 112     // 有程式在用麥克風時系統畫的島至少這麼寬（比讀到的相機孔寬）
    // 除錯：DESKMATES_PIN=1 卡片一直開著（截圖看版面不用動滑鼠），=tray／wallpaper／pomodoro／git／room／mates 停在放著它的那一頁，=settings 設定卡、=layout 編輯版面、=name 創角的名字那格，
    // =house 蓋房子的土地藍圖、=draw 自己畫、=cheer 招募頁演一次翻牌和慶祝（假的，不動存檔）
    let pin: String? = {
        let v = ProcessInfo.processInfo.environment["DESKMATES_PIN"]
        return v == "1" || v == "wallpaper" || v == "tray" || v == "pomodoro" || v == "git" || v == "settings" || v == "room" || v == "mates" || v == "house" || v == "draw" || v == "layout" || v == "cheer" || v == "name" ? v : nil
    }()

    func start() {
        setUpOrb()
        setUpUpdate()
        layout()
        SelfTest.run({ [weak self] in self?.panel }, expand: { [weak self] on in self?.setExpanded(on) }, show: { [weak self] e in self?.state.show(e) },
                     room: { [weak self] in if let s = self?.state { RoomWindow.shared.toggle(desk: s.desk, ui: s.roomUI) } })     // 除錯：DESKMATES_TEST 送一串假的滑鼠動作
        readStatus(battery: true)
        watchPower()
        readWatchers()
        readBatteries()
        state.refreshMusic = { [weak self] in self?.readMusic() }
        state.focusSession = { [weak self] c in self?.focus(c) }
        state.relayout = { [weak self] in self?.publish(); self?.wake() }
        registerHotKey()
        var style = Config.shared.islandStyle, place = Config.shared.islandScreen
        ConfigStore.shared.onChange = { [weak self] in   // 設定卡改了：快捷鍵、截圖、剪貼簿跟著開關
            guard let self else { return }
            if !self.state.settingsUI.recording { self.registerHotKey() }
            if !Config.shared.matesOn, self.state.desk.roomInWindow { RoomWindow.shared.close() }   // 夥伴關掉：房間收回去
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
        state.openTerminal = { [weak self] d, app in
            guard PrivacySettings.requireAccessibility() else { return }
            let d = d ?? self?.screen.flatMap(NewTerminal.displayID) ?? CGMainDisplayID()
            self?.touchClose()
            self?.setExpanded(false)
            self?.terminalQueue.async {
                if let why = NewTerminal.open(on: d, with: app) { DispatchQueue.main.async { self?.say(why) } }
            }
        }
        state.openShortcut = { [weak self] url in
            guard FileManager.default.fileExists(atPath: url.path) else {
                self?.say(L("找不到「\(url.deletingPathExtension().lastPathComponent)」了，滑過去按 ✕ 可以拿掉", "“\(url.deletingPathExtension().lastPathComponent)” is gone. Hover it and press ✕ to remove it"))
                return
            }
            self?.touchClose()
            self?.setExpanded(false)
            // 終端機已經開著：在島的這個螢幕開一個新視窗（只切過去的話，視窗本來就在前面時看起來像沒反應）
            if let id = Bundle(url: url)?.bundleIdentifier, TerminalApp.find(id) != nil, AXIsProcessTrusted(),
               !NSRunningApplication.runningApplications(withBundleIdentifier: id).isEmpty, let d = self?.screen.flatMap(NewTerminal.displayID) {
                self?.terminalQueue.async {
                    if let why = NewTerminal.open(on: d, with: id, desktop: false) { DispatchQueue.main.async { self?.say(why) } }
                }
                return
            }
            Shortcuts.launch(url)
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
                    state.matesUI.reveal(c)
                    let batch = state.matesUI.revealAt
                    let best = picks.last { $0.rarity == "legend" } ?? picks.last
                    DispatchQueue.main.asyncAfter(deadline: .now() + state.matesUI.plan.celebration) {
                        guard state.matesUI.revealAt == batch, state.matesUI.page == .gacha, let best else { return }
                        state.matesUI.celebrate(Cheer(icon: best.id, title: best.name, sub: L("傳說・新夥伴！", "Legendary · new!"),
                                                      color: Color(hex: c.rarity[best.rarity]?.color ?? "#ffffff"), big: true))
                    }
                }
            }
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
        state.tabChanged = { [weak self] in self?.bodyNow() }
        CarryLayer.shared.island = self
        Tuck.shared.island = self
        // 島邊的角色可以抓起來拖：按下時滑鼠在哪一隻上就抓那隻，放開就放下（位置在 stepWalkers 跟著滑鼠）
        dragMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .leftMouseUp]) { [weak self] e in
            guard let self, let panel = self.panel, e.window === panel else { return e }
            if e.type == .leftMouseDown, !self.expanded, let id = self.parcelUnder { self.state.desk.openParcel(id); return nil }
            if e.type == .leftMouseDown, !self.expanded, let id = self.underMouse { self.dragID = id; return nil }
            if e.type == .leftMouseDown, self.pressIsland(e) { return nil }
            if e.type == .leftMouseUp, self.dragID != nil { self.dragID = nil; return nil }
            return e
        }
        // 編輯版面時點卡片外面（別的 App、桌面、房間視窗）＝編輯好了，不用按「完成」。只在編輯中聽
        editLink = state.layoutUI.$editing.removeDuplicates().sink { [weak self] on in self?.watchOutside(on) }
    }

    func watchOutside(_ on: Bool) {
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
        if orbOn { orb.restore() }
        guard let scr = orbOn ? orbScreen() : Self.pickScreen() else {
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
        let sz = CGSize(width: scr.frame.width, height: Self.size.height)
        // 拖曳模式：面板擺在圓球那裡（卡片從圓球那條黑的長出來），島就是那條黑的
        let hole = orbOn ? orb.bar : IslandTracker.hole(scr)
        let frame = orbOn ? orbPanelFrame(scr) : NSRect(x: scr.frame.minX, y: scr.frame.maxY - sz.height, width: sz.width, height: sz.height)

        if panel == nil {
            let p = IslandPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                                backing: .buffered, defer: false)
            p.floatOverIsland(level: Int(CGWindowLevelForKey(.mainMenuWindow)) + 3)
            p.contentView = FirstClickHost(rootView: IslandView(s: state, size: sz))
            p.releaseHold = { [weak self] at in self?.state.layoutUI.releaseHold(at: at) ?? false }
            p.dragged = { [weak self] at in self?.state.layoutUI.lift.moved(to: at) }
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
    var moving = false
    var swap: IslandSwap?
    func moveScreen() {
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
    func emerge() {
        state.crowd.tuckAt = 0
        state.crowd.emergeAt = CACurrentMediaTime()
        reveal.snap(0)
        reveal.target = 1
        publish()
        state.crowd.screen?.update()
        wake()
    }

    /// 現在黑的那塊（黑條，沒有就主島）在螢幕上的位置
    func blackRect(in p: NSWindow) -> CGRect {
        let g = state.geo, r = g.bar.width > 0 ? g.bar : g.island
        return CGRect(x: p.frame.minX + r.minX, y: p.frame.maxY - r.maxY, width: r.width, height: r.height)
    }

    // 要說的話排隊，一句一句來（升級＋成就常常一起到）；說在卡片的時間格上
    var sayQueue: [String] = []
    var saying = false              // 正在說一句，或說完停一下的那段
    var sayRetry: DispatchWorkItem?

    func say(_ raw: String) {
        let msg = raw.isEmpty ? L("嗨！", "Hi!") : raw
        if msg != state.message, !sayQueue.contains(msg), sayQueue.count < 5 { sayQueue.append(msg) }
        sayNext()
    }

    func sayNext() {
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

    func setExpanded(_ v: Bool) {
        // 正在拉截圖的框：什麼都不打開卡片（不然會被拍進去）；換螢幕途中也不打開（搬完會被收掉）
        guard v != expanded, !(v && (state.shot.picking || moving)) else { return }
        expanded = v
        if !v { state.musicShow.finish() }
        shrinkMouse = nil
        lastCard = .zero
        Hover.shared.clear()       // 開、收的那一下不算指著誰（收起來時畫面不一定會說滑鼠離開了）
        if v {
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
        if !v { ShortcutUI.shared.letGo(); closedAt = Date(); sticky = false; state.overMusic = false; state.settingsUI.recording = false; state.layoutUI.end(); (panel as? IslandPanel)?.endTyping() }
        open.target = v ? 1 : 0
        open.response = 0.42
        open.damping = v ? 0.72 : 1      // 打開彈一下，收回不彈（不然在 0 附近閃）
        if v { reveal.snap(0) }          // 打開時字馬上收掉（卡片從黑條長出來會蓋住）
        wake()
    }

    var screensAsleep = CGDisplayIsAsleep(CGMainDisplayID()) != 0
    var sleepNoticeAt = 0.0     // 上次收到螢幕睡著、醒來的通知
    /// 沒人看得到島：螢幕睡了，或鎖著、切到別的使用者（IslandSpace 把島藏起來了）
    var unseen: Bool { screensAsleep || IslandSpace.shared?.hidden == true }

    var musicShown = false, batteryCardShown = false      // 上一拍音樂格、電池格在不在畫面上（而且讀過了）
    /// 有沒有哪一頁放著這個元素
    func anyPage(_ e: String) -> Bool { state.pagesShown.contains { $0.items.contains(e) } }

    /// 照拍子讀的那些（ticks 一秒 30 拍）
    func reads() {
        if ticks % 30 == 0 { readStatus(battery: ticks % 600 == 0) }   // Claude 每秒、電池每 20 秒
        if ticks % 60 == 0 { readWatchers(); state.desk.read() }        // Unity、GPT／Gemini、麥克風、Deskmates 每 2 秒
        // 下面三個卡片收著＝沒人看，不讀
        // 那一格出現的那一拍馬上讀（上一次還在讀就下一拍再試）
        let battery = expanded && state.on("battery"), wasBattery = readingBatteries   // 電量：這頁有電池格才讀，每分鐘
        if battery && (!batteryCardShown || ticks % 1800 == 900) { readBatteries() }
        batteryCardShown = battery && (batteryCardShown || !wasBattery)
        let music = expanded && state.on("music"), wasMusic = readingMusic             // 歌：這頁有音樂格才讀，3 秒一次（進度條自己推）
        if music && (!musicShown || ticks % 90 == 15) { readMusic() }
        else if orbOn && !expanded && ticks % 90 == 15 { readMusic() }      // 拖曳模式：圓球那條放歌時多一格封面
        musicShown = music && (musicShown || !wasMusic)
        if expanded && ticks % 300 == 150 && anyPage("git") { state.git.refresh() }    // Git 分頁上的數字（GitWatch 自己一分鐘最多讀一次）
        if ticks % 30 == 0 && state.shot.recording { showBubble() }     // 島邊的錄影秒數
    }

    func poll() {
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
            if ticks % 10 == 0, !moving, !orbOn, peel == nil, Config.shared.islandScreen == "mouse", !expanded, let cur = screen,
               let to = Self.pickScreen(), to.frame != cur.frame { moveScreen(); return }
            if unseen {
                // 沒人看得到：不走路、不重畫（白白吃 CPU）。讀狀態那些照原本的拍子做：回來時是最新的
                reads()
                return
            }
            // 島換螢幕的那半秒什麼都不讀（新螢幕的島讀到一次就好）：每讀一次畫面要重排，動畫會頓一兩格
            let swapping = moving && readGen == generation
            // 拿著圓球走的時候不讀（放下來會排一次）：每讀一次島的畫面就要跟著重排，球會頓
            if ticks % (expanded ? 1 : 3) == 0, !swapping, !orb.carrying { readIsland() }    // 卡片開著時島一變就跟上，不然被長大的島蓋住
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
        if beat { roomTick(); if ticks % 4 == 0 { feedOrb() } }
        if now - undockAt > 0.05 { stepUndock(p) }      // 平常在 step（跟著螢幕更新）裡看；它沒在跑時這裡補
        orb.poll()
        if dragID != nil && NSEvent.pressedMouseButtons & 1 == 0 { dragID = nil }    // 在別的地方放開了
        let (lobe, under) = stepWalkers(dt, mouse: p)
        carryOut(p)
        stepUpdate(p, now: now, dt: dt)
        let talking = state.update.speaking, onTalk = talking && state.geo.bar.contains(p)      // 有新版本，島拉長了在說：島上的點擊給它，不給後面的小人
        underMouse = onTalk ? nil : under
        parcelUnder = expanded || onTalk ? nil : state.crowd.screen?.parcel(at: p)
        let onSystem = pieces.contains { $0.contains(p) }
        let drawn = CardLayout.current(state.geo).rect

        // 正在拖檔案：滑鼠按著、拖曳剪貼簿換了、裡面有檔案
        let pb = NSPasteboard(name: .drag), pressed = NSEvent.pressedMouseButtons & 1 != 0
        let fromDock = dockDrag.step(pressed: pressed, mouse: m)
        if !pressed {
            if let app = dockApp {
                dockApp = nil
                state.heldApp.drop()
                if expanded && card.contains(p) { state.config.update { $0.shortcuts = Shortcuts.adding([app], to: $0.shortcutList) } }
            }
            dragBase = pb.changeCount
            dragging = false
            dragTabbed = false
            if state.dropTarget { state.dropTarget = false }          // 拖到一半卡片收掉：沒有人說「離開了」，提示不能留著
            if state.dropShortcut { state.dropShortcut = false }
            if state.dropTray { state.dropTray = false }
        } else if !dragging, let app = fromDock, anyPage("shortcuts") {
            dragging = true
            dockApp = app
            state.dragApp = true
        } else if !dragging && pb.changeCount != dragBase {
            dragging = pb.types?.contains(.fileURL) ?? false      // 還沒放檔案進去（先清空、再放）：下一次再看
            if dragging {
                let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
                state.dragApp = Shortcuts.onlyApps(urls) && anyPage("shortcuts")      // 放開後才會用到，所以不在放開時清掉
            }
        }
        // 拖著檔案靠近島：島附近，加上螢幕最上面那一條、整張卡片那麼寬（直接往卡片的左右兩角拖也會打開）
        let approach = CGRect(x: island.midX - 220, y: 0, width: 440, height: island.maxY + 60).contains(p)
            || (p.y <= island.maxY + 12 && p.y >= -1 && p.x >= card.minX && p.x <= card.maxX)
        if let app = dockApp {      // 沒有系統的拖放告訴我們「進來了」：自己看
            let on = expanded && card.contains(p)
            if state.dropTarget != on { state.dropTarget = on }
            if (on || approach) && state.heldApp.icon == nil {      // 一到島邊就接過來：在卡片上才接的話，很快放開會來不及
                state.heldApp.take(app)
                DockDrag.giveBack()
            }
            state.heldApp.move(to: p, shown: on || approach)
        }
        if touchMode && (!expanded || (!sticky && hypot(m.x - touchMouse.x, m.y - touchMouse.y) > 2)) {
            endTouch()           // 游標動了＝改用滑鼠，回到滑鼠離開就收
        }
        placeTapPanel()
        // 滑鼠在看得到的島上（亮麥克風時比相機孔寬；多算旁邊 4 點，比系統早一點長）。
        // 卡片開著也算：滑鼠經過島再離開，卡片縮回來時島還大著，黑條要已經跟著大
        let wide = near
        let seenHalf = max(state.crowd.half, wide.width / 2)
        let seen = CGRect(x: wide.midX - seenHalf, y: island.minY - 1, width: seenHalf * 2, height: island.height + 1)
        if !orbOn, ([seen] + pieces).contains(where: { $0.insetBy(dx: -4, dy: -4).contains(p) }) { hoverUntil = now + 0.6 }
        // 開始拖檔案：島長大一點，看得出來可以放這裡（不整張打開，拖檔案多半是要去別的地方）
        let overIsland: CGFloat = dragging && !expanded && !orbOn ? 2 : now < hoverUntil ? 1 : 0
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
            if !touchMode && !card.contains(p) && !drawn.contains(p) && !(dragging && approach) && state.message == nil && pin == nil && !editing && !typing && shrinkMouse == nil {
                setExpanded(false)
            }
        } else if dragging && approach {
            setExpanded(true)    // 拖檔案到島上：打開托盤
        } else if lobe && !talking && !onSystem && dragID == nil && !state.shot.picking && undock == nil {      // 正在拉截圖的框：不打開（不然會被拍進去）
            setExpanded(true)    // 摸到島兩邊的電量、時間（摸到角色不打開，角色可以拖）
        }
        if expanded && dragging && approach && !dragTabbed {   // 拖檔案靠近島：切到托盤（卡片本來就開著也一樣）
            dragTabbed = true
            // 桌布那頁開著（上面沒有托盤）：留在這裡，放下來的影片才是加桌布
            // App 到捷徑那頁，其他的到托盤那頁。要去別頁：拖著停在分頁上
            if state.dragApp { withAnimation(Motion.fade) { state.show("shortcuts") } }
            else if !(state.on("wallpaper") && !state.on("tray")) { withAnimation(Motion.fade) { state.show("tray") } }
        }
        // 只有滑鼠在畫出來的卡片上才接點擊；卡片外、還有島和小泡泡本身（音樂暫停之類）穿透給底下
        // 用手點開的：整張面板都接（手指點哪裡事先不知道），面板裡卡片外面的地方由 IslandView 收
        // 卡片收著時，滑鼠指著島邊的角色（或正在拖）也接，才抓得起來
        // 島那條黑的按得下去（拉下來變圓球）；正在拉的時候一直接
        // 系統的島裡有東西（現在播放、麥克風…）時那幾塊是系統的，點擊留給它；只剩相機孔、或拖曳模式（島是我們自己的）就不用讓
        let sysClick = onSystem && !orbOn && pieces.count > 1
        let onBar = !expanded && !orbOn && !dragging && state.geo.bar.contains(p) && !sysClick
        panel.ignoresMouseEvents = touchMode ? false : !((expanded && drawn.contains(p) && !sysClick) || (!expanded && !dragging && (underMouse != nil || dragID != nil || parcelUnder != nil)) || onBar || undock != nil)
        wake()
    }

    var underMouse: String?
    var parcelUnder: String?        // 滑鼠指著島邊的包裹：島接手，點了打開
    var inRoom = false
    var shotSaid: String?
    var shotWork: DispatchWorkItem?
    func readIsland() {
        guard !reading, let scr = screen else { return }
        if orbOn {      // 拖曳模式：島＝圓球那條黑的
            readGen = generation
            apply(.items([]), hole: orb.bar)
            return
        }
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
    func apply(_ r: IslandRead, hole: CGRect) {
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
        // 有程式在用麥克風：系統畫的島比讀到的寬（讀到的常常只有相機孔），卡片和分頁也照寬的排，
        // 不然齒輪那顆會被島蓋住一半（收著那條黑的 near 本來就這樣算）
        if mic { group = group.union(CGRect(x: island.midX - Self.micIsland / 2, y: island.minY, width: Self.micIsland, height: island.height)) }
        // 沒給輔助使用：讀不到系統的島，只知道相機孔。島裡有東西（現在播放、麥克風）時系統會把它撐寬，
        // 分頁照相機孔排會被蓋住，所以當作島撐到最寬（含旁邊的小泡泡），分頁排在那外面、還是在黑色那排
        blind = false
        if case .untrusted = r, let scr = screen, IslandTracker.drawn(scr) == nil, island.width < Self.blindIsland {
            group = group.union(island.insetBy(dx: -(Self.blindIsland - island.width) / 2, dy: 0))
            blind = true
        }
        near = Self.near(island, pieces, mic: mic)
        SelfTest.geo("read", { () -> String in
            let kind: String
            switch r { case .failed: kind = "failed"; case .untrusted: kind = "untrusted"; case .items(let a): kind = "items\(a.count)" }
            let f = { (r: CGRect) in "\(Int(r.minX))..\(Int(r.maxX))" }
            return "\(kind) mic=\(mic) island=\(f(island)) group=\(f(group)) blind=\(blind) pieces=\(pieces.map(f))"
        }())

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

    var batteryPending = false      // 輪到讀電池時正在讀 Claude 狀態：讀完補讀
    var batteryShown = 0            // 現在顯示的是第幾次讀的：只收比它新的（舊的答案晚到不蓋掉新的）
    var powerSource: CFRunLoopSource?
    deinit { if let s = powerSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), s, .commonModes) } }    // 它手上的是沒抓住的 self
    /// 按著島、正在拉：每一格都要看手在哪
    var pulling: Bool { (undock.map { !$0.sent } ?? false) || (peel.map { !$0.gone } ?? false) }
    func wake() {
        if !settled || pulling { link?.isPaused = false }
    }

    @objc func step(_ l: CADisplayLink) {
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
        lobe.step(CGFloat(dt))
        Crowd.lobe = lobe.value
        if pulling, let panel {
            let m = NSEvent.mouseLocation
            stepUndock(CGPoint(x: m.x - panel.frame.minX, y: panel.frame.maxY - m.y))
        }
        publish()
        if orbOn { orb.covered(expanded || open.value > 0.03) }
        if carryFrom != nil && !expanded && open.value < 0.03 {      // 跟著圓球縮完了：島這層藏起來等放下
            carryFrom = nil
            panel?.alphaValue = 0
        }
        if settled && !pulling {
            l.isPaused = true
            lastFrame = 0
        }
    }

    /// 換頁時卡片的高度跟那一頁同一格換好。以前等下一次輪詢才長：夥伴頁（330 高）會先擠在一般頁的高（176）裡、
    /// 下半截被切掉，排夥伴頁讓主執行緒忙的那一下更久，看起來就是「先出一半、卡一下才全出」。跟輪詢時一樣直接換、不做動畫
    func bodyNow() {
        let h = roomBody
        guard h != lastRoomBody else { return }
        lastRoomBody = h
        var t = Transaction()
        t.disablesAnimations = true
        withTransaction(t) { publish() }
    }

    func publish() {
        let rect = { (e: [Spring]) in
            CGRect(x: e[0].value, y: e[1].value, width: e[2].value - e[0].value, height: e[3].value - e[1].value)
        }
        let isl = rect(edges)
        let lift = hover.value * Self.hoverLift
        // 主島加緊貼的小泡泡：左右兩邊另外平滑，上下跟主島
        let lo = min(seenEdges[0].value, isl.minX), hi = max(seenEdges[1].value, isl.maxX)
        let seen = CGRect(x: lo, y: isl.minY, width: hi - lo, height: isl.height)
        var g = IslandGeo(island: isl, group: rect(groupEdges), seen: seen, open: open.value,
                          bar: orbOn ? isl : Crowd.bar(island: seen, vis: state.crowd.half, lift: lift), reveal: reveal.value, lift: orbOn ? 0 : lift)
        g.orb = orbOn
        g.peeling = peel != nil
        g.clampW = orbOn ? (panel?.frame.width ?? 0) : 0
        if let c = carryFrom { let m = orb.ball.origin; g.carry = CGSize(width: m.x - c.x, height: c.y - m.y) }
        g.body = roomBody
        // 沒給輔助使用時（group 已當作島撐到最寬），分頁還是要在黑色那排，放不下就撐寬卡片
        let blind = !orbOn && self.blind
        let tabs = tabsWidth()
        let keep = state.layoutUI.lift.now == nil ? nil : cardBelow.target > 0.5      // 編輯中拿著一塊：分頁那排不搬
        let want = CardLayout.fit(island: g.island, group: g.group, bar: g.bar, tabs: tabs, stretch: blind, keepBelow: keep)
        if expanded {
            let tabsL = g.island.midX - want.half
            SelfTest.geo("tabs", "tab=\(state.tab) est=\(Int(tabs)) measured=\(state.tabsTight.map { Int($0.width) } ?? -1) island=\(Int(g.island.minX))..\(Int(g.island.maxX)) group=\(Int(g.group.minX))..\(Int(g.group.maxX)) space=\(Int(g.group.minX - 12 - tabsL - CardLayout.barPad)) below=\(want.below)")
        }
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
        g.drawn = orbOn ? nil : screen.flatMap(IslandTracker.drawn)
        if orbOn {
            // 圓球在螢幕下面、卡片放不下：卡片往上長（底邊停在面板裡）
            let natural = CardLayout.card(island: g.island, group: g.group, body: g.body, half: want.half, below: want.below ? 1 : 0, clampW: g.clampW)
            g.shift = max(0, min(natural.maxY + 8 - Self.size.height, natural.minY - 1))
        }
        if g != state.geo { state.geo = g }
        wake()
    }

    private static let tabFont = NSFont.ui(.body, true)
    private var tabsMemo: (key: String, width: CGFloat)?

    /// 分頁那排最擠的樣子（TabFit.tiny）多寬。放得進就在島左邊
    ///（ViewThatFits 會挑放得下最寬鬆的那排）。每顆圖示照它真的 SF Symbol 量（電池、房子比別的寬）：
    /// 估得太窄的話，剛開 app、還沒真的排過一次時，分頁會長進瀏海
    func tabsWidth() -> CGFloat {
        // 每一格都會叫到（publish）：分頁沒變就用上次算的
        let tight = state.tabsTight.flatMap { $0.key == state.tabsKey ? $0.width : nil }
        let key = "\(state.tabsKey)#\(tight.map { "\($0)" } ?? "")"
        if let m = tabsMemo, m.key == key { return m.width }
        var w = Self.tabsEstimate(state.pagesShown.map(\.items))
        // 真的排過一次就用量到的（同一組分頁）
        if let tight { w = max(w, ceil(tight) + 4) }
        tabsMemo = (key, w)
        return w
    }

    static func tabsEstimate(_ pages: [[String]]) -> CGFloat {
        let font = tabFont, pad = TabFit.tiny.pad * 2
        func icon(_ name: String) -> CGFloat { ceil(Glyphs.symbolWidth(name, font: font) ?? 18) }
        var w: CGFloat = 0
        for items in pages {
            let names = items.map { Element.spec($0).icon }
            let shown = names.prefix(names.count > 4 ? 3 : 4)
            var b = shown.map(icon).reduce(0, +) + CGFloat(max(0, shown.count - 1)) * 5 + pad
            if names.count > 4 { b += 5 + ceil(("+\(names.count - 3)" as NSString).size(withAttributes: [.font: font]).width) }
            if items.contains("mates") { b += icon("house.lodge.fill") + pad }      // 左邊接的「房間」
            w += b + TabFit.tiny.gap
        }
        return w + icon("gearshape.fill") + pad + 4      // 齒輪，再多留 4（比真的排出來寬 6 點左右）
    }
}
