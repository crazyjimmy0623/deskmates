import AppKit
import Carbon.HIToolbox
import ApplicationServices
import IOKit.ps
import SwiftUI
import UniformTypeIdentifiers
import Combine

// IslandController 的觸控、快捷鍵、兩指捲動調音量
extension IslandController {
    // MARK: 觸控

    // 一塊透明的小視窗，點一下就叫 action（手指一定收，mouse＝滑鼠也收）
    static func overlay(level: Int, mouse: Bool, _ action: @escaping () -> Void) -> NSPanel {
        let p = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 10, height: 10), styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        p.floatOverIsland(level: level, clicks: true)
        p.contentView = TapView(mouse: mouse, action)
        return p
    }

    // 接手指的那塊放在島兩邊那條（電量、時間）上：從螢幕頂到島底下一點，至少 36 點高（觸控的目標大小）
    func placeTapPanel() {
        guard let panel, let tap = tapPanel else { return }
        let gi = state.geo.seen
        guard !expanded, !orbOn, !state.update.speaking, Crowd.cover(gi) > 0, gi.width > 0 else {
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

    func registerHotKey() {
        let spec = Config.shared.hotkeySpec
        if hotKey != nil && spec == hotKeySpec { return }   // 沒換就不重來（別的設定改了也會叫到這裡）
        hotKey = nil   // 先放掉舊的，同一組才註冊得回去
        hotKey = HotKey(spec) { [weak self] in self?.toggleByKey() }
        hotKeySpec = spec
    }

    // 錄快捷鍵：先放掉現在的（按同一組也錄得到），下一個有修飾鍵的組合就是新的；Esc 取消
    func recordHotKey(_ on: Bool) {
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

    /// 房子視窗的解鎖路線上按了升級禮物：卡片打開（滑鼠不在島上也不收，跟快捷鍵一樣）、停在夥伴的招募頁
    func openGift() { openMates(.gacha) }

    /// 房間裡在角色身上按右鍵選了「換角色…」（ActorMenu）：停在換裝頁，選好的是他
    func openWardrobe(_ target: String) {
        openMates(.wardrobe) { $0.target = target }
    }

    private func openMates(_ page: MatesUI.Page, _ set: (MatesUI) -> Void = { _ in }) {
        if moving || !Config.shared.matesOn { return }
        if !expanded { touchOpen(sticky: true) }
        set(state.matesUI)
        state.matesUI.page = page
        state.show("mates")
    }

    // 快捷鍵：開著就收，收著就打開（滑鼠不在島上也不會自己收）
    func toggleByKey() {
        if moving { return }      // 正在換螢幕：等搬完
        // 跟著滑鼠：還沒搬過去（每 1/3 秒才看一次）就先搬，卡片才開在滑鼠那台
        if !expanded, !orbOn, Config.shared.islandScreen == "mouse", let cur = screen, let to = Self.pickScreen(), to.frame != cur.frame { layout() }
        if expanded {
            touchClose()
            setExpanded(false)
        } else {
            touchOpen(sticky: true)
        }
    }

    /// App 又被打開一次：跟按快捷鍵打開一樣；已經開著就留著，不收
    func comeUp() {
        if !expanded { toggleByKey() }
    }

    // 音樂小卡上兩指滑：上下調音量、左右切歌
    func musicScroll(_ e: NSEvent) {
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
    func focus(_ c: ClaudeSession) {
        touchClose()
        setExpanded(false)
        let tty = c.tty, app = c.app
        mediaQueue.async { SessionFocus.run(tty: tty, app: app) }
    }

    func touchOpen(sticky keep: Bool = false) {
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

    func touchClose() {
        if touchMode { setExpanded(false) }
        endTouch()
    }

    func endTouch() {
        touchMode = false
        sticky = false
        if state.touchMode { state.touchMode = false }
        dismissPanel?.orderOut(nil)
        mouseMonitors.forEach { NSEvent.removeMonitor($0) }
        mouseMonitors = []
    }
}
