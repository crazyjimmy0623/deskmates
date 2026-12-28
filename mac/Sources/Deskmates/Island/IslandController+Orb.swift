import AppKit
import SwiftUI

// 拖曳模式（Orb.swift 是圓球本身）：島從頂部拉下來 → 扯斷變成水滴 → 放在哪都行；拖回頂部中間 → 吸回去變回島。
// 拉的時候：島那條黑的往手指那邊收窄、垂下來，下面吊著一顆水滴，脖子越拉越細；拉夠遠就斷，
// 水滴換成圓球的視窗（早就建好，一斷就在手下），剩下那截縮回頂端。拉不夠就放手：彈回島。
// 卡片打開時從島的位置一拉就走（不用扯）。

/// 拉長的那團怎麼畫（面板座標）
struct PeelDraw: Equatable {
    var k: CGFloat              // 拉了多少（0…1，1＝快斷了）
    var bx: CGFloat, by: CGFloat   // 吊著的那顆在哪
    var px: CGFloat             // 手指在哪（島往這邊偏）
    var mid: CGFloat            // 島的中線
    var top: CGFloat, h: CGFloat, half: CGFloat   // 島那條黑的
    var barScale: CGFloat = 1   // 斷了以後剩下的那截縮回去
    var blob = true             // 有沒有吊著的那顆
    var notch = false           // 瀏海的樣子（有瀏海的螢幕、或選了瀏海）：貼著頂端、只有下面兩角圓，收窄也不會變成一顆圓
}

final class PeelBox: ObservableObject {
    @Published var draw: PeelDraw?
}

/// 拉長的那團：島那條收窄、一串越來越細的圓接到下面那顆水滴
struct PeelLayer: View {
    @ObservedObject var box: PeelBox
    let mid: CGFloat            // 島的中線（面板座標）：只畫它左右 reach、往下 depth 的那一塊，不是整張面板每格重畫

    static let reach: CGFloat = 520, depth: CGFloat = 300
    static func ease(_ t: CGFloat) -> CGFloat { t <= 0 ? 0 : t >= 1 ? 1 : 1 - pow(1 - t, 3) }

    var body: some View {
        let left = mid - Self.reach
        Canvas { ctx, _ in
            guard var d = box.draw else { return }
            d.bx -= left; d.px -= left; d.mid -= left
            let e = Self.ease(d.k)
            // 拉著時整條往水滴那邊收：快斷的時候比水滴寬不了多少
            let w = (2 * d.half - (2 * d.half - 64) * e) * d.barScale
            let h = d.h + 4 * e
            let mx = d.mid + (d.px - d.mid) * 0.3 * e
            let top = d.notch ? 0 : d.top, hh = d.notch ? d.top + h : h      // 瀏海：從螢幕頂端畫下來
            if w > 2 {
                let r = CGRect(x: mx - w / 2, y: top, width: w, height: hh * min(1, d.barScale * 1.6))
                if d.notch {
                    let c = min(12, w / 2, r.height)
                    ctx.fill(UnevenRoundedRectangle(cornerRadii: .init(topLeading: 0, bottomLeading: c, bottomTrailing: c, topTrailing: 0), style: .continuous).path(in: r), with: .color(.black))
                } else {
                    ctx.fill(Path(roundedRect: r, cornerRadius: min(h / 2, w / 2), style: .continuous), with: .color(.black))
                }
            }
            // 脖子：從島底下到水滴，一串圓，離開島那裡粗、中間最細，最後是圓圓的那顆
            let ax = mx + (d.bx - mx) * 0.25, ay = top + hh - 9
            let len = hypot(d.bx - ax, d.by - ay)
            guard len >= 1 else { return }
            let rTop = (26 - 10 * e) * min(1, d.barScale * 1.4), rMid = 15 - 11 * e, rEnd = d.blob ? 13 + 9 * e : rMid
            let n = max(10, Int(ceil(len / 1.5)))
            let qx = ax, qy = (ay + d.by) / 2      // 往下垂，不是直直一條
            for i in 0...n {
                let t = CGFloat(i) / CGFloat(n), u = 1 - t
                let x = u * u * ax + 2 * u * t * qx + t * t * d.bx, y = u * u * ay + 2 * u * t * qy + t * t * d.by
                let r = rMid + (rTop - rMid) * pow(u, 3) + (rEnd - rMid) * pow(t, 4)
                if r <= 0.3 { continue }
                ctx.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)), with: .color(.black))
            }
        }
        .frame(width: Self.reach * 2, height: Self.depth)
        .offset(x: left)
        .allowsHitTesting(false)
    }
}

extension IslandController {
    static let orbKey = "orbMode"
    static let peelTear: CGFloat = 74

    struct Peel {
        var x0, y0: CGFloat
        var px, py: CGFloat
        var k: CGFloat = 0
        var mid: CGFloat
        var bar: CGRect
        var torn: CFTimeInterval? = nil
        var back: CFTimeInterval? = nil
        var kBack: CGFloat = 0
        var gone = false            // 扯斷後剩下那截已經縮完了（島這邊什麼都不畫，等圓球放下來才換模式）
    }

    struct Undock {
        var x, y: CGFloat          // 按下去的地方（面板座標）
        var open: Bool             // 從打開的卡片上拉
        var sent = false           // 已經變成圓球了（之後圓球自己看放開）
    }

    func setUpOrb() {
        orb.makePanel(pomodoro: state.pomodoro)
        orb.onHover = { [weak self] in
            guard let self, self.orbOn, !self.expanded, !self.state.shot.picking, Config.shared.orbTrigger != "click" else { return }
            self.setExpanded(true)
        }
        orb.onToggle = { [weak self] in
            guard let self else { return }
            if self.expanded { self.touchClose(); self.setExpanded(false) } else { self.touchOpen(sticky: true) }
        }
        orb.onMoved = { [weak self] in
            guard let self else { return }
            if self.peel?.torn != nil { self.finishTear(); return }      // 剛扯下來就放手：這時才換模式（裡面會排版）
            self.carryFrom = nil
            if self.orbOn { self.layout(); self.publish() }
            self.panel?.alphaValue = 1
        }
        orb.onDock = { [weak self] side in
            guard let self else { return }
            if Config.shared.matesOn, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                state.crowd.dockSide = side
            }
            leaveOrb()
        }
        orb.dockScreen = { Self.pickScreen() }
        orb.dockNotch = { Self.pickScreen().map { IslandTracker.drawn($0) != .island } ?? false }   // 有瀏海的螢幕（nil）或選了瀏海
        orb.dockSlot = { [weak self] in
            guard let self, let scr = Self.pickScreen() else { return nil }
            if self.lastBar.width > 0, scr.frame.contains(CGPoint(x: self.lastBar.midX, y: self.lastBar.midY)) { return self.lastBar }
            let h = IslandTracker.hole(scr)
            let w = max(h.width + 100, 220)
            return CGRect(x: h.midX - w / 2, y: h.minY - 4, width: w, height: h.height + 4)
        }
        if orbOn {
            state.orbMode = true
            orb.show()
        }
    }

    /// 圓球在哪台螢幕
    func orbScreen() -> NSScreen? {
        let b = orb.ball
        return NSScreen.screens.first { $0.frame.contains(CGPoint(x: b.midX, y: b.midY)) } ?? NSScreen.screens.first
    }

    /// 拖曳模式的面板：跟螢幕一樣寬，上緣在圓球那條黑的上面一點（卡片從那裡往下長；太下面就整塊往上挪）
    func orbPanelFrame(_ scr: NSScreen) -> NSRect {
        let b = orb.bar, H = Self.size.height
        let top = min(scr.frame.maxY, max(b.maxY + 8, scr.visibleFrame.minY + H))
        return NSRect(x: scr.frame.minX, y: top - H, width: scr.frame.width, height: H)
    }

    // ---- 按在島上：拉下來 ----

    /// 島的面板收到按下（還沒交給畫面）：按在島那條黑的、或打開的卡片上島的位置 → 等著看要不要拉下來
    func pressIsland(_ e: NSEvent) -> Bool {
        guard let panel, undock == nil, peel == nil, !state.layoutUI.editing else { return false }
        let m = NSEvent.mouseLocation
        let p = CGPoint(x: m.x - panel.frame.minX, y: panel.frame.maxY - m.y)
        let g = state.geo
        if !expanded {
            guard !orbOn, g.bar.contains(p), !sysPiece(p), !onUpdateKeys(p) else { return false }
            undock = Undock(x: p.x, y: p.y, open: false)
            wake()
            return true
        }
        // 島那條黑的（沒瀏海的螢幕畫出來的那條比相機孔寬很多），卡片頂端那一截上面沒有按鈕。
        // 卡片還在長也算（滑到島上馬上按下去拉，不用等它開完）
        let top = g.bar.union(g.island).insetBy(dx: -6, dy: -4).offsetBy(dx: 0, dy: -g.shift)
        // 手下是分頁之類的按鈕（滑鼠指著會亮的那些）：那是在按它，不是拉島
        guard top.contains(p), !sysPiece(p), Hover.shared.key == nil else { return false }
        undock = Undock(x: p.x, y: p.y, open: true)
        wake()
        return true
    }

    /// 這一點是系統的島裡的東西嗎（現在播放之類：點擊留給系統）。只剩相機孔時不算，拖曳模式沒有系統的島
    func sysPiece(_ p: CGPoint) -> Bool { !orbOn && pieces.count > 1 && pieces.contains { $0.contains(p) } }

    /// 每格（跟著螢幕更新的那個鐘，不是一秒 60 次的那個：拉長的那團才跟得上手）：按著島在拉嗎
    func stepUndock(_ p: CGPoint) {
        undockAt = CACurrentMediaTime()
        stepPeel()
        guard var u = undock else { return }
        if NSEvent.pressedMouseButtons & 1 == 0 {
            undock = nil
            if u.sent { return }
            if peel != nil, peel?.torn == nil { peelBack() }
            else if !u.open && !orbOn { setExpanded(true) }      // 點一下（沒拉）：打開卡片
            return
        }
        if u.sent { return }
        if peel == nil {
            if hypot(p.x - u.x, p.y - u.y) < (u.open ? 10 : 6) { return }
            if u.open {
                touchClose()
                setExpanded(false)
                if orbOn {
                    // 拖曳模式（卡片是從圓球長出來的，沒有頂端那條可以扯）：直接帶著走
                    // 卡片很快縮回圓球，縮的途中整片跟著手走（不留在原地縮）；縮完島這層先藏起來
                    // （島那條黑的還在原地），放下、排好版再出來（finishCarry）
                    open.response = 0.16
                    carryFrom = orb.ball.origin
                    wake()
                    u.sent = true
                    undock = u
                    orb.carryFromCard()
                    return
                }
                open.response = 0.2      // 被拉走：卡片很快收回黑條，黑條接著被拉長
            }
            // 拉長，夠遠才斷
            let bar = state.geo.bar
            peel = Peel(x0: u.x, y0: u.y, px: p.x, py: p.y, mid: bar.midX, bar: bar)
            publish()
        }
        guard var pl = peel, pl.torn == nil else { return }
        pl.px = p.x; pl.py = p.y
        let pull = hypot((p.x - pl.x0) * 0.55, max(0, p.y - pl.y0))
        pl.k = min(1, pull / Self.peelTear)
        peel = pl
        if pl.k >= 1 && p.y >= pl.bar.maxY + 26 { tear() }
    }

    /// 扯斷了：水滴換成圓球的視窗（早就在畫面上等著，這一格只是搬到手下），跟著手走。
    /// 島這邊把剩下那截縮回頂端，然後什麼都不畫；等圓球放下來才真的換成拖曳模式、把面板搬去圓球那裡（finishTear）：
    /// 搬面板、重排畫面要花好幾毫秒，拿在手上的時候做，球會頓一下
    private func tear() {
        guard var pl = peel, let panel else { return }
        pl.torn = CACurrentMediaTime()
        peel = pl
        undock?.sent = true
        lastBar = CGRect(x: panel.frame.minX + pl.bar.minX, y: panel.frame.maxY - pl.bar.maxY, width: pl.bar.width, height: pl.bar.height)
        orbMateKey = ""
        feedOrb()
        orb.grab(at: NSEvent.mouseLocation)
        NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)     // 斷掉那一下，手指在觸控板上感覺得到
    }

    /// 扯下來的圓球放下了：正式換成拖曳模式
    func finishTear() {
        guard peel?.torn != nil else { return }
        clearTorn()
        orbOn = true
        UserDefaults.standard.set(true, forKey: Self.orbKey)
        state.orbMode = true
        layout()
    }

    /// 扯斷的那團收掉（換模式、或直接丟回頂端）
    private func clearTorn() {
        peel = nil
        if state.peelBox.draw != nil { state.peelBox.draw = nil }
        state.crowd.suck = nil
        open.snap(0)
    }

    private func peelBack() {
        guard var pl = peel else { return }
        pl.back = CACurrentMediaTime()
        pl.kBack = pl.k
        peel = pl
    }

    /// 畫拉長的那團（每格）
    func stepPeel() {
        guard let pl = peel else {
            if state.peelBox.draw != nil { state.peelBox.draw = nil }
            return
        }
        let now = CACurrentMediaTime()
        let b = pl.bar
        var d = PeelDraw(k: pl.k, bx: pl.px, by: pl.py, px: pl.px, mid: pl.mid, top: b.minY, h: b.height, half: b.width / 2,
                         notch: Self.pickScreen().map { IslandTracker.drawn($0) != .island } ?? false)
        var done = false
        var suck: Crowd.Suck? = Crowd.Suck(k: pl.k, x: pl.px, y: pl.py)
        if let t0 = pl.torn {
            // 斷了：水滴是圓球了；剩下那截往上縮回頂端、沒了
            let t = CGFloat((now - t0) / 0.15), e = PeelLayer.ease(t)
            let mx = pl.mid + (pl.px - pl.mid) * 0.3
            d.k = 1
            d.bx = mx + (pl.px - mx) * 0.25 * (1 - e)
            d.by = b.maxY + (pl.py - b.maxY) * 0.45 * pow(1 - e, 2)
            d.barScale = 1 - e
            d.blob = false
            suck = Crowd.Suck(k: 1, x: pl.px, y: pl.py)
            if t >= 1 && open.value < 0.02 {
                if !pl.gone {
                    peel?.gone = true
                    state.peelBox.draw = nil
                }
                return
            }
        } else if let t0 = pl.back {
            // 太早放手：彈回島裡，稍微過頭一點
            let t = CGFloat((now - t0) / 0.42)
            let s = exp(-5 * t) * cos(9 * t)
            let f = max(0, s)
            d.k = max(0, pl.kBack * max(-0.12, s))
            d.bx = pl.x0 + (pl.px - pl.x0) * f
            d.by = pl.y0 + (pl.py - pl.y0) * f
            suck = Crowd.Suck(k: d.k, x: d.bx, y: d.by)
            done = t >= 1
        }
        if done {
            peel = nil
            state.peelBox.draw = nil
            state.crowd.suck = nil
            state.crowd.screen?.update()
            publish()
            return
        }
        if d != state.peelBox.draw { state.peelBox.draw = d }
        // 島邊的小人跟著被吸進水滴（CrowdScreen），不是斷掉那一格突然不見
        if suck != state.crowd.suck {
            state.crowd.suck = suck
            state.crowd.screen?.update()
        }
        if !state.geo.peeling { publish() }
    }

    // ---- 換模式 ----

    /// 吸回頂部：變回島（從島後面長出來）
    func leaveOrb() {
        if peel?.torn != nil, !orbOn {
            // 剛扯下來還沒放下就丟回頂端：從沒換過模式，島直接長回來
            clearTorn()          // 圓球自己滑上去、收起來（OrbController.dock）
            setExpanded(false)
            emerge()
            return
        }
        guard orbOn else { return }
        orbOn = false
        UserDefaults.standard.set(false, forKey: Self.orbKey)
        state.orbMode = false
        setExpanded(false)
        layout()
        panel?.alphaValue = 1
        emerge()
    }

    // ---- 圓球上顯示的：時間、歌、站著的那隻、等你、電量 ----

    /// 幾點幾分（不要上午、下午）。格式器做一次要好幾毫秒，拖著圓球時每 0.13 秒做一次會讓它一頓一頓的
    static let orbClock: DateFormatter = {
        let f = DateFormatter()
        f.setLocalizedDateFormatFromTemplate("hmm")
        return f
    }()

    func feedOrb() {
        guard orbOn || peel?.torn != nil else { return }
        let p = state.pomodoro
        let time: String
        if p.running {
            time = "⏱ " + Pomodoro.text(p.left())
        } else {
            let f = Self.orbClock
            time = f.string(from: Date()).replacingOccurrences(of: f.amSymbol, with: "").replacingOccurrences(of: f.pmSymbol, with: "").trimmingCharacters(in: .whitespaces)
        }
        let playing = state.music?.playing == true
        let wait = state.sessions.contains { $0.state == .waiting } || state.desk.everyone.contains { $0.ai && $0.state == "wait" }
        let low = state.battery.map { !$0.charging && $0.percent <= 20 } ?? false
        orb.update(time: time, playing: playing, art: playing ? state.artwork : nil, mate: orbMate(), wait: wait, low: low, say: UpdateSay.now(UpdateCheck.shared))
        // 有新版本：時間旁邊一個小圖示，第一次看到時亮一下、出個聲（按鍵在卡片右上角）；剛更新好的打勾停 8 秒
        let u = UpdateCheck.shared, say = UpdateSay.now(u)
        guard orb.visible, let say else { return }
        if case .done = say {
            if orbDoneAt == 0 { orbDoneAt = CACurrentMediaTime() } else if CACurrentMediaTime() - orbDoneAt > 8 { u.shownUpdated() }
        } else if u.fresh {
            u.announced()
            orb.flash()
            NSSound(named: "Pop")?.play()
        }
    }

    /// 站在圓球上的：在等你的 AI，不然在做事的 AI，不然你
    func orbMate() -> OrbMate? {
        guard Config.shared.matesOn else { return nil }     // 夥伴關掉：圓球上不站人
        let t = CACurrentMediaTime()
        let desk = state.desk
        guard desk.active else { return nil }
        let live = desk.mates.filter { $0.state != "leaving" && desk.sheets[$0.id] != nil }
        let ai = live.filter(\.ai)
        guard let a = ai.first(where: { $0.state == "wait" }) ?? ai.first(where: { $0.state == "work" }) ?? live.first(where: { $0.kind == "user" }) ?? live.first,
              let sheet = desk.sheets[a.id] else { return nil }
        let pose = a.state == "wait" ? "wait" : a.state == "done" ? "done" : a.state == "sleep" ? "sleep" : "rest"
        let img = sheet.frame(pose, at: t)
        let key = "\(a.id)|\(pose)|\(ObjectIdentifier(img).hashValue)"
        return OrbMate(image: img, size: sheet.size, feet: sheet.size.height - sheet.figure.maxY, key: key)
    }
}
