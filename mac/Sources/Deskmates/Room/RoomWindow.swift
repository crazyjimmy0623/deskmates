import AppKit
import SwiftUI

// 房子自己的視窗：卡片上那排的「房間」（RoomPage.swift 的 RoomTabButton）點一下，房子從島下面長出來。玻璃底。
// 視窗可以拉大小，房子照視窗重新縮放；編輯工具列在視窗下面。

final class RoomWindow: NSObject, NSWindowDelegate {
    static let shared = RoomWindow()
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

    var isOpen: Bool { window != nil }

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
        w.minSize = Self.minSize
        // 全螢幕的 App 上面也開得出來（島在那裡也點得到）；自己不進全螢幕，綠燈是放大到整個桌面
        w.collectionBehavior = [.fullScreenAuxiliary]
        w.delegate = self
        desk.roomPlayer.host = w        // 房子跟著這個視窗所在的螢幕的節拍畫
        w.contentView = NSHostingView(rootView: RoomWindowView(desk: desk, ui: ui) { [weak self] size, editing in
            self?.fit(size, editing: editing)
        })
        window = w
        recalled = false

        // 從島下面長出來：先是島下面的一小塊，再長到上次的大小和位置
        let end = Self.savedFrame() ?? Self.defaultFrame(screen)
        let start = NSRect(x: screen.frame.midX - 180, y: screen.frame.maxY - 44 - 130, width: 360, height: 130)
        w.setFrame(start, display: false)
        w.alphaValue = 0
        w.orderFrontRegardless()
        growing = true
        beats = 0
        opened += 1
        let mine = opened
        NSAnimationContext.runAnimationGroup({ c in
            c.duration = 0.32
            c.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.3, 1)
            w.animator().setFrame(end, display: true)
            w.animator().alphaValue = 1
        }, completionHandler: { [weak self] in if self?.opened == mine { self?.growing = false } })

        let t = Timer(timeInterval: 0.2, repeats: true) { [weak self] _ in self?.beat() }
        RunLoop.main.add(t, forMode: .common)
        timer = t

        // 蓋房子時點視窗外面（別的 App、桌面、島）＝蓋好了，不用按「完成」
        let outside: (NSEvent) -> Void = { [weak self] e in
            let at = e.window.map { $0.convertPoint(toScreen: e.locationInWindow) } ?? e.locationInWindow   // 按下那一刻的位置
            guard let self, let w = self.window, let desk = self.desk, desk.build?.editing == true,
                  !(NSMouseInRect(at, w.frame, false) && NSWindow.windowNumber(at: at, belowWindowWithWindowNumber: 0) == w.windowNumber) else { return }
            self.ui?.confirm = nil
            desk.buildOp("edit", ["on": false])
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
        if !growing, !w.isZoomed { UserDefaults.standard.set(NSStringFromRect(w.frame), forKey: Self.frameKey) }
        window = nil
        w.delegate = nil
        growing = false
        timer?.invalidate()
        timer = nil
        clickMonitors.forEach { NSEvent.removeMonitor($0) }
        clickMonitors = []
        fitWork?.cancel()
        // 舊畫面馬上拆掉（它的 onDisappear 不能晚到、落在重開的視窗上），剩黑色的空視窗淡出
        w.contentView = nil
        desk?.closeRoom()
        desk?.roomInWindow = false
        desk?.roomPlayer.watched = true
        desk?.roomPlayer.onResize = nil
        desk?.roomPlayer.host = nil
        if w.isMiniaturized { w.close(); return }      // 在 Dock 裡的直接拿掉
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
        let inside = NSMouseInRect(at, w.frame, false)
            && (hovering || NSWindow.windowNumber(at: at, belowWindowWithWindowNumber: 0) == w.windowNumber)
        let busy = desk?.build?.editing == true || growing || Date() < showUntil
        if inside || busy { setChrome(true) } else if NSEvent.pressedMouseButtons == 0 { setChrome(false) }
    }

    private func setChrome(_ on: Bool) {
        guard let w = window, let ui, ui.chrome != on || w.hasShadow != on else { return }
        if ui.chrome != on { ui.chrome = on }
        desk?.roomPlayer.watched = on      // 沒人看著時畫慢一點
        w.hasShadow = on        // 透明時不留影子（影子照房子的形狀算，人走了影子還留在原地）
        NSAnimationContext.runAnimationGroup { c in
            c.duration = on ? 0.16 : 0.3
            for b in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] { w.standardWindowButton(b)?.animator().alphaValue = on ? 1 : 0 }
        }
    }

    static let minSize = NSSize(width: 280, height: 220)
    /// 放房子的那一塊（RoomWindowView 扣掉紅綠燈那條和四邊之後）裡，房子以外再留多少：左右各 4；上面的按鈕、腳下的名牌 30（編輯時下面是工具列）
    private static func chrome(editing: Bool) -> CGSize { CGSize(width: 8, height: editing ? EngineRoomView.editBarH + 24 : 30) }
    /// 視窗比放房子的那一塊大多少（RoomWindowView 的 padding）
    private static let frameExtra = CGSize(width: RoomWindowView.side * 2, height: RoomWindowView.titleBar + RoomWindowView.side)

    /// 剛好包住這張房子的視窗多大（多 1 點，算倍數時不會剛好差一點掉一級）；編輯時工具列至少要 520 寬
    private static func hugSize(_ pic: CGSize, editing: Bool) -> NSSize {
        let c = chrome(editing: editing)
        return NSSize(width: max(editing ? 520 : minSize.width, ceil(pic.width) + c.width + frameExtra.width + 1),
                      height: max(minSize.height, ceil(pic.height) + c.height + frameExtra.height + 1))
    }

    /// 視窗多大房子就照著縮放（整數倍）；算好之後視窗縮到剛好包住房子，邊不會離房子一大圈
    private func fit(_ size: CGSize, editing: Bool) {
        var size = size
        // 進、出編輯：視窗直接換成「包住現在這張房子」的大小（多、少一條工具列；上緣不動），房子不用為了讓位縮一級
        if let last = lastFit, last.1 != editing, let w = window, let pic = desk?.roomSize, pic.width > 0, !growing, !w.isZoomed, !w.inLiveResize {
            var target = Self.hugSize(pic, editing: editing)
            let v = w.screen?.visibleFrame
            if let v { target = NSSize(width: min(target.width, v.width), height: min(target.height, v.height)) }   // 螢幕放不下就到螢幕那麼大（房子會縮一級）
            var f = w.frame
            f.origin.y += f.height - target.height
            f.origin.x += ((f.width - target.width) / 2).rounded()
            f.size = target
            if let v, f.minY < v.minY { f.origin.y = v.minY }       // 下面沒位子就往上長
            w.setFrame(f, display: true)
            size = CGSize(width: w.frame.width - Self.frameExtra.width, height: w.frame.height - Self.frameExtra.height)   // 視窗真的變成的大小
        }
        lastFit = (size, editing)
        ask(size, editing: editing, force: false)
    }

    /// 問引擎這個空間房子多大，答案回來視窗縮到包住它。答案只認這個視窗最後問的那一次
    private func ask(_ size: CGSize, editing: Bool, force: Bool) {
        fitWork?.cancel()
        asked += 1
        let mine = asked, win = opened
        let work = DispatchWorkItem { [weak self] in
            guard let self, let w = self.window else { return }
            // 引擎自己會再扣一條舊工具列的高度，先加回去
            let c = Self.chrome(editing: editing)
            self.desk?.fitRoom(maxW: max(200, size.width - c.width), maxH: max(140, size.height - c.height + 34), dpr: w.backingScaleFactor, force: force) { [weak self] pic in
                guard let self, mine == self.asked, win == self.opened else { return }
                self.hug(pic)
            }
        }
        fitWork = work
        // 長出來的動畫中等它長完；平常拉大小時馬上算，房子即時跟著變
        if growing { DispatchQueue.main.asyncAfter(deadline: .now() + 0.36, execute: work) } else { work.perform() }
    }
    private var lastFit: (CGSize, Bool)?
    private var asked = 0

    /// 房子的圖大小變了，卻不是剛剛量的那個大小（換了地、蓋了藍圖，房子自己變大變小）：照現在的視窗重量一次、重新包
    private func pictureChanged(_ px: CGSize) {
        guard let w = window, let f = lastFit, let s = desk?.roomSize else { return }
        let k = w.backingScaleFactor
        if abs(s.width * k - px.width) > 1 || abs(s.height * k - px.height) > 1 { ask(f.0, editing: f.1, force: true) }
    }

    /// 視窗縮到剛好包住房子。正在拉大小時不動，放開才縮；放大到整個桌面的不縮
    private func hug(_ pic: CGSize) {
        guard let w = window, let editing = lastFit?.1, !growing, !w.inLiveResize, !w.isZoomed, !w.isMiniaturized, pic.width > 0 else { return }
        let size = Self.hugSize(pic, editing: editing), f = w.frame
        guard abs(f.width - size.width) > 1 || abs(f.height - size.height) > 1 else { return }
        // 房子在視窗正中間：以中間為準縮，房子留在原地。一步到位（慢慢縮的話，中間的大小會讓房子多算好幾次）
        w.setFrame(NSRect(x: (f.midX - size.width / 2).rounded(), y: (f.midY - size.height / 2).rounded(), width: size.width, height: size.height), display: true)
    }

    func windowWillStartLiveResize(_ notification: Notification) {
        guard let w = window, let pic = desk?.roomSize, let z = desk?.roomPlayer.zoom else { return }
        resizeFrom = (w.frame.size, pic, z)
    }
    private var resizeFrom: (frame: CGSize, pic: CGSize, zoom: Int)?

    /// 拉完大小放開：照最後的大小再問一次（最後那次可能還在算），答案回來視窗縮到包住房子。
    /// 往大拉卻不夠放下一級：直接跳下一級（螢幕放得下的話），不然放開又縮回原本那麼大
    func windowDidEndLiveResize(_ notification: Notification) {
        guard var f = lastFit else { return }
        defer { resizeFrom = nil }
        // 以開始拉的那一刻為準（拉的途中已經大一級的，就照拉到的大小，不再多跳）
        if let from = resizeFrom, let w = window, from.zoom > 0, from.pic.width > 0, (desk?.roomPlayer.zoom ?? 0) <= from.zoom,
           w.frame.width > from.frame.width + 2 || w.frame.height > from.frame.height + 2 {
            let up = CGFloat(from.zoom + 1) / CGFloat(from.zoom)
            let need = Self.hugSize(CGSize(width: ceil(from.pic.width * up), height: ceil(from.pic.height * up)), editing: f.1)
            let cur = CGSize(width: w.frame.width - Self.frameExtra.width, height: w.frame.height - Self.frameExtra.height)
            let wantW = need.width - Self.frameExtra.width, wantH = need.height - Self.frameExtra.height
            if let v = w.screen?.visibleFrame, need.width <= v.width, need.height <= v.height, cur.width < wantW || cur.height < wantH {
                f.0 = CGSize(width: max(cur.width, wantW), height: max(cur.height, wantH))
                lastFit = f
            }
        }
        ask(f.0, editing: f.1, force: false)
    }

    /// 從 Dock 拿回來：先看得到一下
    func windowDidDeminiaturize(_ notification: Notification) {
        showUntil = Date().addingTimeInterval(1.6)
        setChrome(true)
    }

    /// 拖到另一個螢幕（解析度不一樣）：房子重新算
    func windowDidChangeBackingProperties(_ notification: Notification) {
        if let f = lastFit { fit(f.0, editing: f.1) }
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
    let fit: (CGSize, Bool) -> Void
    private var editing: Bool { desk.build?.editing == true }

    var body: some View {
        let shown = ui.chrome || editing
        ZStack {
            // 系統的玻璃：透出底下的桌面，再壓一點暗，房子和字才看得清楚。滑鼠不在視窗上時整個透明（RoomWindow.hover）
            #if compiler(>=6.2)
            if #available(macOS 26, *) { RoomGlass(shown: shown) } else { RoomBlur(shown: shown) }
            #else
            RoomBlur(shown: shown)
            #endif
            Color.black.opacity(shown ? 0.16 : 0)
                .animation(.easeInOut(duration: shown ? 0.16 : 0.3), value: shown)
            if let d = desk.engine {
                GeometryReader { geo in
                    EngineRoomView(desk: desk, ui: ui, player: desk.roomPlayer, thumbs: desk.roomThumbs, room: d.room, cam: desk.roomCamera)
                        .onAppear { fit(geo.size, editing) }
                        .onChange(of: geo.size) { _, s in fit(s, editing) }
                        .onChange(of: editing) { _, on in fit(geo.size, on) }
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
