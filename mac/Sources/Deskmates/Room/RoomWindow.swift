import AppKit
import DeskArt
import SwiftUI

// 房子自己的視窗：卡片上那排的「房間」（RoomPage.swift 的 RoomTabButton）點一下，房子從島下面長出來。玻璃底。
// 視窗可以拉大小，房子照視窗重新縮放；編輯工具列在視窗下面。

final class RoomWindow: NSObject, NSWindowDelegate {
    /// 從紅綠燈那條下面拉下來的那一塊：編輯工具列、解鎖路線（點左上的等級）、時間天氣（點「編輯」旁邊的雲）。編輯工具列高一點（EngineRoomView.editBarH、sideBarH）；
    /// 拉下來時視窗往上多長那麼高（下緣不動，房子在螢幕上不動），也至少 520 寬
    enum Bar: Equatable {
        case none, edit, route, sky
        var height: CGFloat { self == .none ? 0 : self == .edit ? EngineRoomView.editBarH : EngineRoomView.sideBarH }
        var minWidth: CGFloat { self == .none ? RoomWindow.minSize.width : 520 }
    }

    static let shared = RoomWindow()

    /// 螢幕上這一點在房間視窗裡（開著、沒縮到 Dock）
    func contains(_ p: CGPoint) -> Bool {
        guard let w = window, w.isVisible, !w.isMiniaturized else { return false }
        return w.frame.contains(p)
    }

    /// 螢幕上一點離視窗多遠（點；在視窗上 0，沒開 nil）
    func distance(_ p: CGPoint) -> CGFloat? {
        guard let w = window, w.isVisible, !w.isMiniaturized else { return nil }
        let r = w.frame
        return hypot(max(r.minX - p.x, 0, p.x - r.maxX), max(r.minY - p.y, 0, p.y - r.maxY))
    }

    /// 螢幕上的一點落在房子圖的哪裡（0…1，圖外面貼到邊上）：從島上帶進來的角色放這裡
    func roomPoint(_ p: CGPoint) -> (x: Double, y: Double)? {
        guard contains(p), let w = window, let cam = desk?.roomCamera, let to = cam.toRoom else { return nil }
        let local = CGPoint(x: p.x - w.frame.minX - cam.origin.x, y: w.frame.maxY - p.y - cam.origin.y)
        return to(local)
    }

    /// 房子圖上的一點（像素）在螢幕的哪；視窗沒開 nil
    func screenPoint(_ x: Double, _ y: Double) -> CGPoint? {
        guard let w = window, w.isVisible, let cam = desk?.roomCamera, let from = cam.fromRoom else { return nil }
        let v = from(x, y)
        return CGPoint(x: w.frame.minX + cam.origin.x + v.x, y: w.frame.maxY - cam.origin.y - v.y)
    }

    /// 房子畫好了、視窗長完了：飛進來的人可以出發
    var settled: Bool { window?.isVisible == true && !growing && desk?.roomPlayer.ready == true && (desk?.roomCamera.picture.width ?? 0) > 0 }
    private static let frameKey = "roomWindowFrame"
    private var window: NSWindow?
    private weak var desk: DeskmatesLink?
    private var timer: Timer?
    private var beats = 0
    private var fitWork: DispatchWorkItem?
    private var growing = false
    private var opened = 0
    private var recalled = false        // 視窗看不到時點過一次「房間」叫它過來了
    private weak var ui: RoomUI?
    private var hideWork: DispatchWorkItem?
    private var hovering = false                  // 畫面說滑鼠在上面
    private var showUntil = Date.distantPast      // 剛開出來先看得到一下，知道視窗在哪
    private var clickMonitors: [Any] = []         // 蓋房子時點視窗外面＝蓋好了

    private weak var edges: RoomEdges?
    /// 視窗現在看得到（玻璃、紅綠燈都在）：邊線外面那幾點這時才給縮放游標（RoomEdges）
    var chromeShown: Bool { ui?.chrome == true }
    var buttonFrame: CGRect? { ui?.buttonFrame }      // 卡片上的房間按鈕在螢幕的哪（卡片收著時 nil）
    /// 正從島下面長出來（房子這時不做換一級的銜接，RoomStage）
    var isGrowing: Bool { growing }

    /// 島上的「房間」：點一下顯示，再點一下收起來
    func toggle(desk: DeskmatesLink, ui: RoomUI) {
        guard let w = window else { return open(desk: desk, ui: ui) }
        // 看得到才是收起來。看不到（在別的桌面、另一個全螢幕的 App 那邊、被別的視窗整個蓋住、縮在 Dock）＝叫到眼前
        let seen = !w.isMiniaturized && w.isOnActiveSpace && w.occlusionState.contains(.visible)
        if seen || recalled {       // 叫過一次還是看不到：收掉，下一次點是重新開一個在這裡
            close()
        } else {
            recalled = true
            open(desk: desk, ui: ui)
        }
    }

    func open(desk: DeskmatesLink, ui: RoomUI) {
        if let w = window {
            if w.isMiniaturized { w.deminiaturize(nil) }      // 縮到 Dock 裡的：拿回來
            else if !w.isOnActiveSpace { w.orderOut(nil) }    // 在別的桌面：先收掉，再叫出來就會出現在現在這個桌面
            w.orderFrontRegardless()
            showUntil = Date().addingTimeInterval(1.6)        // 叫回來也先看得到一下，知道它在哪
            setChrome(true)
            return
        }
        // 開在滑鼠所在的螢幕（剛點了島上的按鈕，就是島那個螢幕）
        let mouse = NSEvent.mouseLocation
        guard desk.engine != nil, let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main ?? NSScreen.screens.first else { return }
        self.desk = desk
        self.ui = ui
        ui.chrome = true
        desk.roomPlayer.watched = true
        desk.roomPlayer.onResize = { [weak self] px in self?.pictureChanged(px) }
        showUntil = Date().addingTimeInterval(1.6)
        desk.roomInWindow = true

        // 像控制中心的面板：點它不搶焦點；玻璃的樣子固定在清透那種（RoomPanel）
        let w = RoomPanel(contentRect: .zero, styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView, .nonactivatingPanel],
                          backing: .buffered, defer: false)
        w.hidesOnDeactivate = false
        w.isFloatingPanel = false
        w.becomesKeyOnlyIfNeeded = true
        w.title = L("房間", "Room")
        w.titleVisibility = .hidden
        w.titlebarAppearsTransparent = true
        w.isReleasedWhenClosed = false
        w.backgroundColor = .clear      // 底是玻璃（RoomWindowView）
        w.isOpaque = false
        w.hasShadow = true
        w.appearance = NSAppearance(named: .darkAqua)
        w.minSize = .zero
        // 全螢幕的 App 上面也開得出來（島在那裡也點得到）；自己不進全螢幕，綠燈是放大到整個桌面
        w.collectionBehavior = [.fullScreenAuxiliary]
        w.delegate = self
        desk.roomPlayer.host = w        // 房子跟著這個視窗所在的螢幕的節拍畫
        growing = true          // 先設好：畫面一出來就量的那幾次等長完再算
        beats = 0
        opened += 1
        let mine = opened
        // 房子的畫面，上面蓋一圈拉大小的邊（RoomEdges：系統只在 App 是作用中時才給邊上的縮放游標，這個視窗不搶焦點，所以自己來）
        let rim = RoomEdges()
        edges = rim
        let page = NSHostingView(rootView: RoomWindowView(desk: desk, ui: ui) { [weak self] size, bar in
            self?.fit(size, bar: bar)
        })
        let holder = NSView()
        for v in [page, rim] {
            v.frame = holder.bounds
            v.autoresizingMask = [.width, .height]
            holder.addSubview(v)
        }
        w.contentView = holder
        window = w
        recalled = false

        // 從房間按鈕展開，沒有可見按鈕時才從螢幕上方開始。
        // 長之前先照那個大小量好房子，直接長到剛好包住它（不會長完才換一級、視窗再縮一次）
        let want = Self.savedFrame() ?? Self.defaultFrame(screen)
        let start = ui.buttonFrame ?? NSRect(x: screen.frame.midX - 180, y: screen.frame.maxY - 44 - 130, width: 360, height: 130)
        w.setFrame(start, display: false)
        w.alphaValue = 0
        var grown = false
        let grow: (NSRect) -> Void = { [weak self] end in
            guard !grown, let self, self.opened == mine, self.window === w else { return }
            grown = true
            w.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup({ c in
                c.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : 0.32
                c.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.3, 1)
                w.animator().setFrame(end, display: true)
                w.animator().alphaValue = 1
            }, completionHandler: { [weak self] in if self?.opened == mine { w.minSize = Self.minSize; self?.growing = false } })
        }
        let bar: Bar = desk.build?.editing == true ? .edit : ui.routeOpen ? .route : ui.skyOpen ? .sky : .none
        ui.barShown = bar
        ui.barK = bar == .none ? 0 : 1
        ui.barTrack = nil
        let room = Self.content(want.size)
        let c = Self.chrome(bar)
        // 記住的位置在哪個螢幕就照那個螢幕算（不一定是滑鼠這個）
        let home = NSScreen.screens.first { $0.frame.contains(NSPoint(x: want.midX, y: want.midY)) } ?? screen
        let dpr = home.backingScaleFactor
        desk.fitRoom(maxW: max(200, room.width - c.width), maxH: max(140, room.height - c.height), dpr: dpr) { [weak self] pic in
            guard let self, let ui = self.ui else { return grow(want) }
            let l = Self.level(pic, zoom: desk.roomZoom, in: room, bar: bar, dpr: dpr)
            ui.level = l
            var size = Self.hugSize(Self.shown(pic, zoom: desk.roomZoom, level: l), bar: bar)
            let v = home.visibleFrame
            size = NSSize(width: min(size.width, v.width), height: min(size.height, v.height))
            var end = NSRect(x: (want.midX - size.width / 2).rounded(), y: (want.midY - size.height / 2).rounded(), width: size.width, height: size.height)
            end.origin.x = min(max(end.minX, v.minX), v.maxX - end.width)
            end.origin.y = min(max(end.minY, v.minY), v.maxY - end.height)
            grow(end)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { grow(want) }     // 引擎沒回話：照原本的大小長

        let t = Timer(timeInterval: 0.2, repeats: true) { [weak self] _ in self?.beat() }
        RunLoop.main.add(t, forMode: .common)
        timer = t

        // 蓋房子時點視窗外面（別的 App、桌面、島）＝蓋好了，不用按「完成」；看路線、時間天氣時＝收起來
        let outside: (NSEvent) -> Void = { [weak self] e in
            let at = e.window.map { $0.convertPoint(toScreen: e.locationInWindow) } ?? e.locationInWindow   // 按下那一刻的位置
            guard let self, let w = self.window, let desk = self.desk, let ui = self.ui, desk.build?.editing == true || ui.routeOpen || ui.skyOpen,
                  !(NSMouseInRect(at, w.frame, false) && NSWindow.windowNumber(at: at, belowWindowWithWindowNumber: 0) == w.windowNumber) else { return }
            ui.confirm = nil
            if ui.routeOpen { ui.routeOpen = false }
            if ui.skyOpen { ui.skyOpen = false }
            if desk.build?.editing == true { desk.buildOp("edit", ["on": false]) }
        }
        let kinds: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        if let g = NSEvent.addGlobalMonitorForEvents(matching: kinds, handler: outside) { clickMonitors.append(g) }
        if let l = NSEvent.addLocalMonitorForEvents(matching: kinds, handler: { outside($0); return $0 }) { clickMonitors.append(l) }
    }

    func close() {
        guard let w = window else { return }
        recalled = false
        hideWork?.cancel()
        hideWork = nil
        hovering = false
        hugged += 1
        hugging = false
        dragging = false
        resizeFrom = nil
        if !growing, !w.isZoomed { UserDefaults.standard.set(NSStringFromRect(w.frame), forKey: Self.frameKey) }
        if let desk { CarryLayer.shared.roomClosing(desk) }     // 房子裡的人飛回島上：視窗還在時才量得到他們站在哪（screenPoint）
        window = nil
        w.delegate = nil
        growing = false
        timer?.invalidate()
        timer = nil
        clickMonitors.forEach { NSEvent.removeMonitor($0) }
        clickMonitors = []
        fitWork?.cancel()
        // 舊畫面馬上拆掉（它的 onDisappear 不能晚到、落在重開的視窗上）：拆之前留一張房子現在的樣子，
        // 縮回島上（房間按鈕看得到時縮回按鈕，打開時是從那裡長出來的）；沒有圖時剩下的空視窗淡出
        let snap = w.isMiniaturized || !w.isVisible ? nil : desk?.roomPlayer.snapshot()
        if let snap {
            // 人剛剛被拿出去自己飛了：重畫一張沒有他們的（畫不出來才用畫面上那張）
            let inner = w.contentRect(forFrameRect: w.frame)
            Tuck.shared.run(desk?.engine?.room.pictureNow() ?? snap.image, from: snap.rect, clip: inner, to: ui?.buttonFrame, smooth: false)
        }
        w.contentView = nil
        desk?.closeRoom()
        desk?.roomInWindow = false
        desk?.roomPlayer.onResize = nil
        desk?.roomPlayer.host = nil
        if w.isMiniaturized { w.close(); return }      // 在 Dock 裡的直接拿掉
        if snap != nil { w.alphaValue = 0; w.orderOut(nil); return }      // 換成縮回去的那張了
        NSAnimationContext.runAnimationGroup({ c in
            c.duration = 0.16
            w.animator().alphaValue = 0
        }, completionHandler: { w.orderOut(nil) })
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard sender === window else { return false }
        close()
        return false
    }

    /// 視窗看得到的時候房子才一直畫；金幣、蓋房子的狀態一秒對一次
    private func beat() {
        guard let w = window, let desk else { return }
        guard desk.engine != nil else { return close() }      // 引擎放手了（舊的 Deskmates 回來）
        guard w.occlusionState.contains(.visible), !w.isMiniaturized else { return }
        recalled = false
        desk.readRoomFrame()
        syncChrome()
        beats += 1
        if beats % 5 == 0 { desk.buildOp("state") }
    }

    // ---- 滑鼠不在視窗上：玻璃、紅綠燈、按鈕、影子全部透明，只剩房子站在桌面上；滑過來才看得到視窗 ----

    /// 畫面說滑鼠進來、出去了（進來馬上亮；出去等一下，確定真的不在上面才暗）
    func hover(_ inside: Bool) {
        hovering = inside
        hideWork?.cancel()
        hideWork = nil
        if inside { return setChrome(true) }
        let work = DispatchWorkItem { [weak self] in self?.hideWork = nil; self?.syncChrome() }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: work)
    }

    /// 該不該看得到：滑鼠在視窗上、正在蓋房子、滑鼠按著（拖視窗、拉大小、抓著角色）、剛開出來
    private func syncChrome() {
        guard let w = window, hideWork == nil, !w.isMiniaturized else { return }
        // 在上面＝滑鼠在視窗的框裡，而且那一點最上面的視窗是它（被別的視窗蓋住的地方不算）或畫面自己說在上面
        let at = NSEvent.mouseLocation
        // 滑鼠在邊線外面那幾點、游標是縮放箭頭時也算（正要抓邊，視窗不能這時淡掉）
        let inside = (NSMouseInRect(at, w.frame, false)
            && (hovering || NSWindow.windowNumber(at: at, belowWindowWithWindowNumber: 0) == w.windowNumber))
            || edges?.holding == true
        let busy = desk?.build?.editing == true || ui?.routeOpen == true || ui?.skyOpen == true || growing || Date() < showUntil
        if inside || busy { setChrome(true) } else if NSEvent.pressedMouseButtons == 0 { setChrome(false) }
    }

    private func setChrome(_ on: Bool) {
        guard let w = window, let ui, ui.chrome != on || w.hasShadow != on else { return }
        if ui.chrome != on { ui.chrome = on }
        desk?.roomPlayer.watched = on      // 選了暫停的時候，滑鼠在上面還是會動
        w.hasShadow = on        // 透明時不留影子（影子照房子的形狀算，人走了影子還留在原地）
        NSAnimationContext.runAnimationGroup { c in
            c.duration = on ? 0.16 : 0.3
            for b in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] { w.standardWindowButton(b)?.animator().alphaValue = on ? 1 : 0 }
        }
    }

    static let minSize = NSSize(width: 280, height: 220)
    /// 放房子的那一塊（RoomWindowView 扣掉紅綠燈那條和四邊之後）裡，房子以外再留多少：左右各 4；上面的按鈕、腳下的名牌 30；
    /// 上面拉下一塊時再多那一塊的高（視窗剛好多長那麼高，房子不用動）
    private static func chrome(_ bar: Bar) -> CGSize { CGSize(width: 8, height: 30 + bar.height) }
    /// 視窗比放房子的那一塊大多少（RoomWindowView 的 padding）
    private static let frameExtra = CGSize(width: RoomWindowView.side * 2, height: RoomWindowView.titleBar + RoomWindowView.side)

    /// 剛好包住這張房子的視窗多大（多 1 點，算倍數時不會剛好差一點掉一級）；上面拉下一塊時至少要 520 寬
    private static func hugSize(_ pic: CGSize, bar: Bar) -> NSSize {
        let c = chrome(bar)
        return NSSize(width: max(bar.minWidth, ceil(pic.width) + c.width + frameExtra.width + 1),
                      height: max(minSize.height, ceil(pic.height) + c.height + frameExtra.height + 1))
    }

    /// 視窗多大房子就照著縮放（整數倍）；算好之後視窗縮到剛好包住房子，邊不會離房子一大圈
    private func fit(_ size: CGSize, bar: Bar) {
        // 視窗正慢慢縮到包住房子：中間的大小不問引擎（問了房子會跟著換級，又要重包一次），縮完再問
        if hugging, lastFit?.1 == bar { return }
        // 上面那一塊拉下來、收起來、換一塊（路線和時間天氣互換：同樣高，只換畫的那塊）
        if let last = lastFit, last.1 != bar, let ui {
            if bar != .none {
                // 換成不一樣高的那塊：從原本拉下來的高度接著，房子不會跳一下
                let was = ui.barShown.height
                ui.barShown = bar
                if was > 0, was != bar.height { ui.barTrack = nil; ui.barK *= was / bar.height }
            }
            if last.1.height != bar.height {
                let down = bar != .none
                if slide(bar, down: down) { return }
                // 視窗不能跟著動（放大到整個桌面、正在拉邊、正在長出來）：那一塊自己拉下來，房子讓位
                ui.barTrack = nil
                withAnimation(.timingCurve(0.2, 0.9, 0.3, 1, duration: 0.3)) { ui.barK = down ? 1 : 0 }
            }
        }
        lastFit = (size, bar)
        ask(size, bar: bar, force: false)
    }

    /// 上面那一塊拉下來（收起來）：視窗換成「包住現在這張房子再多（少）那一塊」的大小，下緣不動往上長（往下縮），
    /// 0.3 秒、跟包住房子同一條曲線；那一塊照視窗現在多高拉下來（RoomUI.barTrack），房子在螢幕上一直不動、不用為了讓位縮一級。
    /// 上面沒位子就往下長（房子跟著往下）。視窗不能動＝false
    private func slide(_ bar: Bar, down: Bool) -> Bool {
        guard let w = window, let ui, let pic = shownNow, pic.width > 0, !growing, !w.isZoomed, !resizing(w) else { return false }
        var target = Self.hugSize(pic, bar: bar)
        let v = w.screen?.visibleFrame
        if let v { target = NSSize(width: min(target.width, v.width), height: min(target.height, v.height)) }   // 螢幕放不下就到螢幕那麼大（房子會縮一級）
        let from = w.frame
        var f = from
        f.origin.x += ((f.width - target.width) / 2).rounded()
        f.size = target
        if let v { f.origin.y = min(max(f.origin.y, v.minY), v.maxY - f.height) }
        let h0 = Self.content(from.size).height, h1 = Self.content(target).height
        guard abs(h1 - h0) > 1 else { return false }
        ui.barTrack = RoomUI.BarTrack(from: h0, to: h1, k0: ui.barAt(h0), k1: down ? 1 : 0)
        ui.barK = down ? 1 : 0
        lastFit = (Self.content(target), bar)
        hugged += 1
        let mine = hugged
        hugging = true
        NSAnimationContext.runAnimationGroup({ c in
            c.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : 0.3
            c.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.3, 1)
            w.animator().setFrame(f, display: true)
        }, completionHandler: { [weak self] in
            guard let self, self.hugged == mine else { return }
            self.hugging = false
            self.ui?.barTrack = nil
            guard let w = self.window, let b = self.lastFit?.1 else { return }
            self.fit(Self.content(w.frame.size), bar: b)
        })
        return true
    }

    /// 問引擎這個空間房子多大，答案回來視窗縮到包住它。答案只認這個視窗最後問的那一次
    private func ask(_ size: CGSize, bar: Bar, force: Bool) {
        fitWork?.cancel()
        asked += 1
        let mine = asked, win = opened
        let work = DispatchWorkItem { [weak self] in
            guard let self, let w = self.window else { return }
            let c = Self.chrome(bar)
            let dpr = w.backingScaleFactor
            self.desk?.fitRoom(maxW: max(200, size.width - c.width), maxH: max(140, size.height - c.height), dpr: dpr, force: force) { [weak self] pic in
                guard let self, mine == self.asked, win == self.opened, let desk = self.desk else { return }
                let l = Self.level(pic, zoom: desk.roomZoom, in: size, bar: bar, dpr: dpr)
                if self.ui?.level != l { self.ui?.level = l }
                self.hug(Self.shown(pic, zoom: desk.roomZoom, level: l))
            }
        }
        fitWork = work
        // 長出來的動畫中等它長完；平常拉大小時馬上算，房子即時跟著變
        if growing { DispatchQueue.main.asyncAfter(deadline: .now() + 0.36, execute: work) } else { work.perform() }
    }
    private var lastFit: (CGSize, Bar)?
    private var asked = 0

    /// 視窗多大時，裡面放房子的那塊多大
    private static func content(_ frame: CGSize) -> CGSize { CGSize(width: frame.width - frameExtra.width, height: frame.height - frameExtra.height) }
    /// 這麼大的地方，房子一格畫幾個螢幕像素：半級使用上一個較大的整數畫面縮小，超過 4 則整格放大（扣掉 chrome）
    private static func level(_ pic: CGSize, zoom: Int, in room: CGSize, bar: Bar, dpr: CGFloat) -> CGFloat {
        let z = CGFloat(max(1, zoom)), c = chrome(bar)
        let tw = pic.width * dpr / z, th = pic.height * dpr / z      // 一格一像素時多大
        guard tw > 0, th > 0 else { return z }
        let fit = min((room.width - c.width) * dpr / tw, (room.height - c.height) * dpr / th)
        return CGFloat(RoomEngine.displayScale(fitting: Double(fit)))
    }
    /// 引擎的圖（zoom 那一級）照 level 畫出來多大（點）
    private static func shown(_ pic: CGSize, zoom: Int, level: CGFloat) -> CGSize {
        let k = CGFloat(level) / CGFloat(max(1, zoom))
        return CGSize(width: pic.width * k, height: pic.height * k)
    }
    /// 房子現在畫多大（點）
    private var shownNow: CGSize? {
        guard let desk, let pic = desk.roomSize else { return nil }
        return Self.shown(pic, zoom: desk.roomZoom, level: ui?.level ?? CGFloat(desk.roomZoom))
    }

    /// 房子的圖大小變了，卻不是剛剛量的那個大小（換了地、蓋了藍圖，房子自己變大變小）：照現在的視窗重量一次、重新包
    private func pictureChanged(_ px: CGSize) {
        guard let w = window, let f = lastFit, let s = desk?.roomSize else { return }
        let k = w.backingScaleFactor
        if abs(s.width * k - px.width) > 1 || abs(s.height * k - px.height) > 1 { ask(f.0, bar: f.1, force: true) }
    }

    /// 視窗縮到剛好包住房子。正在拉大小時不動，放開才縮；放大到整個桌面的不縮
    private func hug(_ pic: CGSize) {
        guard let w = window, let bar = lastFit?.1, !growing, !resizing(w), !w.isZoomed, !w.isMiniaturized, pic.width > 0 else { return }
        let size = Self.hugSize(pic, bar: bar), f = w.frame
        guard abs(f.width - size.width) > 1 || abs(f.height - size.height) > 1 else { return }
        // 房子在視窗正中間：以中間為準縮，房子留在原地。0.3 秒縮過去，途中的大小不重算房子（fit 看 hugging），縮完照最後的大小問一次
        let to = NSRect(x: (f.midX - size.width / 2).rounded(), y: (f.midY - size.height / 2).rounded(), width: size.width, height: size.height)
        ui?.barTrack = nil          // 上面那一塊拉到一半被換掉：停在拉好（收好）的樣子
        hugged += 1
        let mine = hugged
        hugging = true
        NSAnimationContext.runAnimationGroup({ c in
            c.duration = 0.3
            c.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.3, 1)
            w.animator().setFrame(to, display: true)
        }, completionHandler: { [weak self] in
            guard let self, self.hugged == mine else { return }
            self.hugging = false
            guard let w = self.window, let e = self.lastFit?.1 else { return }
            self.fit(Self.content(w.frame.size), bar: e)
        })
    }
    private var hugging = false
    private var hugged = 0

    /// 有人正在拉大小：系統的（拉到它自己管的那一圈）或 RoomEdges 的。
    /// 不看 w.inLiveResize：視窗自己用動畫改大小（長出來、包住房子）時它也是 true
    private func resizing(_ w: NSWindow) -> Bool { dragging }
    private var dragging = false
    /// RoomEdges 開始、放開拉大小：跟系統的一樣處理
    func handResize(_ on: Bool) { if on { dragBegan() } else if dragging { dragEnded() } }

    // 系統說開始、結束拉大小。視窗自己用動畫改大小（從島下面長出來、縮放到包住房子）時系統也會這樣說：
    // 滑鼠沒按著的不算。算進去的話，「自己長大」會被當成「有人往大拉」，放開跳一級、跳完又長大、再跳一級，一路跳到螢幕放不下
    func windowWillStartLiveResize(_ notification: Notification) {
        guard NSEvent.pressedMouseButtons & 1 != 0 else { return }
        dragBegan()
    }
    func windowDidEndLiveResize(_ notification: Notification) {
        if dragging { dragEnded() }
    }

    private func dragBegan() {
        guard !dragging, let w = window else { return }
        dragging = true
        if hugging {        // 縮到一半又抓住邊：停在現在的大小，照手拉的
            hugged += 1
            hugging = false
            ui?.barTrack = nil
            NSAnimationContext.runAnimationGroup { c in c.duration = 0; w.animator().setFrame(w.frame, display: true) }
        }
        guard let pic = shownNow, let l = ui?.level, l > 0 else { return }
        resizeFrom = (w.frame.size, pic, l)
    }
    private var resizeFrom: (frame: CGSize, pic: CGSize, level: CGFloat)?

    /// 拉完大小放開：照最後的大小再問一次（最後那次可能還在算），答案回來視窗縮到包住房子。
    /// 往大拉卻不夠放下一級：直接跳下一級（螢幕放得下的話），不然放開又縮回原本那麼大
    private func dragEnded() {
        dragging = false
        guard var f = lastFit else { return }
        defer { resizeFrom = nil }
        // 以開始拉的那一刻為準（拉的途中已經大一級的，就照拉到的大小，不再多跳）
        if let from = resizeFrom, let w = window, from.pic.width > 0, (ui?.level ?? 0) <= from.level,
           w.frame.width > from.frame.width + 2 || w.frame.height > from.frame.height + 2 {
            let up = (from.level + (from.level < 4 ? 0.5 : 1)) / from.level
            let need = Self.hugSize(CGSize(width: ceil(from.pic.width * up), height: ceil(from.pic.height * up)), bar: f.1)
            let cur = Self.content(w.frame.size)
            let wantW = need.width - Self.frameExtra.width, wantH = need.height - Self.frameExtra.height
            if let v = w.screen?.visibleFrame, need.width <= v.width, need.height <= v.height, cur.width < wantW || cur.height < wantH {
                f.0 = CGSize(width: max(cur.width, wantW), height: max(cur.height, wantH))
                lastFit = f
            }
        }
        ask(f.0, bar: f.1, force: false)
    }

    /// 從 Dock 拿回來：先看得到一下
    func windowDidDeminiaturize(_ notification: Notification) {
        showUntil = Date().addingTimeInterval(1.6)
        setChrome(true)
    }

    /// 拖到另一個螢幕（解析度不一樣）：房子重新算
    func windowDidChangeBackingProperties(_ notification: Notification) {
        if let f = lastFit { fit(f.0, bar: f.1) }
    }

    private static func savedFrame() -> NSRect? {
        guard let s = UserDefaults.standard.string(forKey: frameKey) else { return nil }
        let r = NSRectFromString(s)
        // 上面那一條（拖視窗、紅綠燈）要整條在某個螢幕裡，拔掉螢幕後才不會開在搆不到的地方
        let bar = NSRect(x: r.minX, y: r.maxY - 40, width: r.width, height: 40)
        guard r.width >= minSize.width, r.height >= minSize.height, NSScreen.screens.contains(where: { $0.visibleFrame.contains(bar) }) else { return nil }
        return r
    }

    private static func defaultFrame(_ screen: NSScreen) -> NSRect {
        let v = screen.visibleFrame
        let w = min(960, v.width - 80), h = min(720, v.height - 80)
        return NSRect(x: v.midX - w / 2, y: v.midY - h / 2, width: w, height: h)
    }
}

/// 不搶焦點，但樣子一直是「作用中」：液態玻璃在不是作用中的視窗裡會變成霧的，紅綠燈會變灰
final class RoomPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    @objc func hasKeyAppearance() -> Bool { true }
    @objc func hasMainAppearance() -> Bool { true }
}

struct RoomWindowView: View {
    static let titleBar: CGFloat = 28
    static let side: CGFloat = 4
    @ObservedObject var desk: DeskmatesLink
    @ObservedObject var ui: RoomUI
    @ObservedObject private var config = ConfigStore.shared      // 卡片背景（清透／霧面／深色）：房子的視窗跟著
    let fit: (CGSize, RoomWindow.Bar) -> Void
    private var editing: Bool { desk.build?.editing == true }
    private var bar: RoomWindow.Bar { editing ? .edit : ui.routeOpen ? .route : ui.skyOpen ? .sky : .none }

    var body: some View {
        let shown = ui.chrome || editing
        ZStack {
            // 系統的玻璃：透出底下的桌面，再壓一點暗，房子和字才看得清楚。滑鼠不在視窗上時整個透明（RoomWindow.hover）
            #if compiler(>=6.2)
            if #available(macOS 26, *) { RoomGlass(shown: shown) } else { RoomBlur(shown: shown) }
            #else
            RoomBlur(shown: shown)
            #endif
            Color.black.opacity(shown ? CardBackdrop.tint(config.c.cardBack) : 0)
                .animation(.easeInOut(duration: shown ? 0.16 : 0.3), value: shown)
            if let d = desk.engine {
                GeometryReader { geo in
                    EngineRoomView(desk: desk, ui: ui, player: desk.roomPlayer, thumbs: desk.roomThumbs, room: d.room, cam: desk.roomCamera)
                        .onAppear { fit(geo.size, bar) }
                        .onChange(of: geo.size) { _, s in fit(s, bar) }
                        .onChange(of: bar) { _, b in fit(geo.size, b) }
                }
                .padding(.top, Self.titleBar)       // 紅綠燈那一條留給拖視窗
                .padding(.horizontal, Self.side)
                .padding(.bottom, Self.side)
            }
        }
        .ignoresSafeArea()
        .onHover { RoomWindow.shared.hover($0) }
    }
}

#if compiler(>=6.2)      // 舊的 SDK（Xcode 15／16）沒有這個類別，整段不編
/// macOS 26 的液態玻璃
@available(macOS 26, *)
private struct RoomGlass: NSViewRepresentable {
    let shown: Bool
    func makeNSView(context: Context) -> NSGlassEffectView {
        let v = NSGlassEffectView()
        v.style = .clear        // 控制中心那種：清透、邊緣折光（底下不能墊不透明的東西）
        v.appearance = NSAppearance(named: .darkAqua)
        return v
    }
    func updateNSView(_ v: NSGlassEffectView, context: Context) { fadeChrome(v, shown) }
}
#endif

/// 玻璃淡進淡出（系統的玻璃是視窗伺服器畫的，要改它自己的 alphaValue 才會跟著透明）
private func fadeChrome(_ v: NSView, _ shown: Bool) {
    let a: CGFloat = shown ? 1 : 0
    guard v.alphaValue != a else { return }
    NSAnimationContext.runAnimationGroup { c in
        c.duration = shown ? 0.16 : 0.3
        v.animator().alphaValue = a
    }
}

private struct RoomBlur: NSViewRepresentable {
    let shown: Bool
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = .hudWindow
        v.blendingMode = .behindWindow
        v.state = .active
        v.appearance = NSAppearance(named: .darkAqua)
        return v
    }
    func updateNSView(_ v: NSVisualEffectView, context: Context) { fadeChrome(v, shown) }
}

/// 視窗邊上那一圈的縮放游標，和內側那幾點的拉大小。
/// 系統自己的縮放游標只給作用中的 App；房間視窗點了不搶焦點、Deskmates 不會變成作用中，所以這裡自己換：
/// 邊線內側 5 點（角落沿邊 14 點）到外面 4 點。外面那幾點系統還是算這個視窗的，在那裡拖是系統在拉大小；
/// 內側系統沒接走的拖曳這裡自己拉，所以游標出現的地方一定拉得動。其他地方滑鼠穿過去給房子的畫面
final class RoomEdges: NSView {
    static let inside: CGFloat = 5, outside: CGFloat = 4, corner: CGFloat = 14
    private var shown = false           // 游標現在是這裡換的縮放箭頭
    private var monitors: [Any] = []
    private var again: DispatchWorkItem?

    /// 不是作用中的 App 換游標，系統平常不理（別的 App 在作用中、它的視窗在底下時）。跟系統說這個 App 在背景也要換得動
    private static let background: Void = {
        let c = _CGSDefaultConnection()
        _ = CGSSetConnectionProperty(c, c, "SetsCursorInBackground" as CFString, kCFBooleanTrue)
    }()

    private struct Side: OptionSet { let rawValue: Int; static let left = Side(rawValue: 1), right = Side(rawValue: 2), bottom = Side(rawValue: 4), top = Side(rawValue: 8) }

    /// 游標現在是這裡的縮放箭頭（滑鼠在邊上）：視窗這時不淡掉（RoomWindow.syncChrome）
    var holding: Bool { shown && !side(NSEvent.mouseLocation).isEmpty }

    /// 螢幕上這一點在視窗的哪一邊：貼著一邊（內側 inside、外面 outside 以內）；貼著一邊又離角落 corner 以內＝那個角
    private func side(_ p: NSPoint) -> Side {
        guard let w = window, w.isVisible, !w.isZoomed, !w.isMiniaturized else { return [] }
        let f = w.frame, i = Self.inside, c = Self.corner
        guard f.insetBy(dx: -Self.outside, dy: -Self.outside).contains(p) else { return [] }
        if !f.contains(p), !RoomWindow.shared.chromeShown { return [] }      // 視窗透明著（只剩房子）時，外面那幾點不算
        let nearL = p.x < f.minX + i, nearR = p.x >= f.maxX - i, nearB = p.y < f.minY + i, nearT = p.y >= f.maxY - i
        let endL = p.x < f.minX + c, endR = p.x >= f.maxX - c, endB = p.y < f.minY + c, endT = p.y >= f.maxY - c
        let alongV = nearL || nearR, alongH = nearB || nearT
        var s: Side = []
        if nearL || (alongH && endL) { s.insert(.left) }
        if nearR || (alongH && endR) { s.insert(.right) }
        if nearB || (alongV && endB) { s.insert(.bottom) }
        if nearT || (alongV && endT) { s.insert(.top) }
        return s
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let w = window, let sv = superview else { return nil }
        return side(w.convertPoint(toScreen: sv.convert(point, to: nil))).isEmpty ? nil : self
    }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }

    // 滑鼠動了就看一次：在視窗裡的靠 tracking area（App 才收得到 mouseMoved），在邊線外面的靠全域的
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }
    override func mouseMoved(with e: NSEvent) { track() }
    override func mouseExited(with e: NSEvent) { track() }
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        monitors.forEach { NSEvent.removeMonitor($0) }
        monitors = []
        again?.cancel()
        guard window != nil else { return }
        _ = Self.background
        if let g = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved], handler: { [weak self] _ in self?.track() }) { monitors.append(g) }
        if let l = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved], handler: { [weak self] e in self?.track(); return e }) { monitors.append(l) }
    }
    deinit { monitors.forEach { NSEvent.removeMonitor($0) } }

    private func track() { point(side(NSEvent.mouseLocation)) }

    private func point(_ s: Side) {
        again?.cancel()
        again = nil
        guard let c = cursor(s) else {
            if shown { shown = false; NSCursor.arrow.set() }     // 只還自己換過的，不蓋掉房子換的手
            return
        }
        c.set()
        shown = true
        // 作用中的 App 有時晚一步把游標蓋回去：滑鼠停在邊上時再設一次
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.shown, self.side(NSEvent.mouseLocation) == s else { return }
            c.set()
        }
        again = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08, execute: work)
    }

    private func cursor(_ s: Side) -> NSCursor? {
        guard !s.isEmpty else { return nil }
        if #available(macOS 15, *) {
            let p: NSCursor.FrameResizePosition
            switch (s.contains(.left), s.contains(.right), s.contains(.bottom), s.contains(.top)) {
            case (true, _, _, true): p = .topLeft
            case (_, true, _, true): p = .topRight
            case (true, _, true, _): p = .bottomLeft
            case (_, true, true, _): p = .bottomRight
            case (true, _, _, _): p = .left
            case (_, true, _, _): p = .right
            case (_, _, true, _): p = .bottom
            default: p = .top
            }
            return NSCursor.frameResize(position: p, directions: .all)
        }
        return s.contains(.left) || s.contains(.right) ? .resizeLeftRight : .resizeUpDown
    }

    override func mouseDown(with e: NSEvent) {
        guard let w = window else { return }
        let from = NSEvent.mouseLocation
        let s = side(from)
        guard !s.isEmpty else { return }
        let start = w.frame, min = w.minSize
        let top = (w.screen ?? NSScreen.main)?.visibleFrame.maxY ?? .greatestFiniteMagnitude
        RoomWindow.shared.handResize(true)
        defer { RoomWindow.shared.handResize(false); track() }
        while let ev = w.nextEvent(matching: [.leftMouseDragged, .leftMouseUp], until: .distantFuture, inMode: .eventTracking, dequeue: true), ev.type == .leftMouseDragged {
            let p = NSEvent.mouseLocation
            let dx = (p.x - from.x).rounded(), dy = (p.y - from.y).rounded()
            var f = start
            if s.contains(.right) { f.size.width = max(min.width, start.width + dx) }
            if s.contains(.left) { f.size.width = max(min.width, start.width - dx); f.origin.x = start.maxX - f.width }
            if s.contains(.top) { f.size.height = max(min.height, Swift.min(start.height + dy, top - start.minY)) }      // 上緣不跑到選單列底下
            if s.contains(.bottom) { f.size.height = max(min.height, start.height - dy); f.origin.y = start.maxY - f.height }
            cursor(s)?.set()
            if f != w.frame { w.setFrame(f, display: true) }
        }
    }
}

// 系統的視窗伺服器連線（沒有公開的 API；SetsCursorInBackground 只有從這裡設）
@_silgen_name("_CGSDefaultConnection") private func _CGSDefaultConnection() -> Int32
@_silgen_name("CGSSetConnectionProperty") private func CGSSetConnectionProperty(_ cid: Int32, _ target: Int32, _ key: CFString, _ value: CFTypeRef) -> Int32
