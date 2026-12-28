import AppKit
import DeskArt
import QuartzCore

// 在島和房間視窗之間、在空中的角色（Windows 是 src/main/carry.js 和 src/renderer/room/carry.js）：每個螢幕一塊蓋滿、點不到的透明面板，飛到哪台就畫在哪台。
// ・抓著的拖出原本那邊：掛在滑鼠下面晃，在房間視窗上面時是房間裡的大小，越靠近島越接近島上的大小（heldK）。
//   放手在房間視窗裡＝從手上掉到下面最近的格子（DeskRoom.arrive）；其他地方＝飛回島邊站好。
// ・打開房間：大家從島邊站的地方起飛，等房間長好就飛進去落地。關掉房間：從房間裡的位置飛回島邊，左右各半排開。
//   卡片開著、浮球時島邊沒人站：從房間按鈕（球）裡長大飛出來，回去時越飛越小、鑽進去。
// 誰在房間由 Desk.place 記下；在空中的兩邊都不算（Desk.carried）。換手時兩邊一起畫一下下，中間不會空一格（landed）

final class CarryLayer {
    static let shared = CarryLayer()
    enum From { case island, room }

    weak var island: IslandController?
    private weak var desk: DeskmatesLink?
    private var panels: [CGDirectDisplayID: NSPanel] = [:]      // 一個視窗跨不了兩台螢幕，所以一台一塊
    private var timer: Timer?
    private var fliers: [Flier] = []
    private var last = 0.0
    private var opening: Double?               // 房間打開、等它長好的那一刻起
    private var outlined: [ObjectIdentifier: (NSImage, CGImage)] = [:]

    private final class Flier {
        let id: String
        let sheet: MateSheet
        let sprite = CALayer()
        var dir: CGFloat
        var k: CGFloat                         // 島上大小的幾倍（在房間上面時跟房子一樣大）
        var hand: CGPoint                      // 手在螢幕的哪（頭頂下面 Walker.hold 點）
        var deg = 0.0
        var swing = Swing()
        var held = false                       // 在滑鼠手上
        var waiting = false                    // 站在起飛的地方等房間長好
        var toRoom = false                     // 正飛進房間
        var inside = false                     // 在島裡面，飛出來才看得到
        var landed: Double?                    // 回到島邊的那一刻：等島畫出他才拿掉
        var seen = 0                           // 島畫著他幾格了
        var stand = "rest"                     // 站著的樣子（睡著的是 sleep，跟島上一樣）
        var flight: Flight?
        init(_ id: String, _ sheet: MateSheet, dir: CGFloat, k: CGFloat, hand: CGPoint) {
            self.id = id; self.sheet = sheet; self.dir = dir < 0 ? -1 : 1; self.k = k; self.hand = hand
        }
    }

    private struct Flight {
        let from: CGPoint, to: CGPoint, k0: CGFloat, k1: CGFloat, deg0: Double, t0: Double, time: Double, arc: CGFloat
        let out: Bool, into: Bool               // 從島裡出來（淡進來）、鑽進島裡（淡出）
        let land: () -> Void
    }

    /// 房子裡多大（島上的幾倍）：角色一個像素島上是 2 點，房子裡是 2 個房子像素（room.js drawView u = 2z），
    /// 一個房子像素 artPoint 點，所以是 artPoint 倍（以前除了 2，飛進去只長到一半，落地才突然變兩倍）
    private var roomK: CGFloat { desk?.roomCamera.artPoint ?? 2 }
    private var now: Double { CACurrentMediaTime() }

    // MARK: 抓著的

    /// 拖出島或房間視窗：交到手上。swing＝島上晃到一半的單擺（接著晃，不會一下子站直）
    func lift(_ id: String, sheet: MateSheet?, dir: CGFloat, desk: DeskmatesLink, from: From, swing: Swing? = nil) {
        self.desk = desk
        for f in fliers where f.held { desk.place(f.id, inRoom: false); remove(f) }
        guard let sheet else { desk.place(id, inRoom: from == .room); return }     // 沒有圖：放回原本那邊
        let at = NSEvent.mouseLocation
        let f = Flier(id, sheet, dir: dir, k: from == .room ? roomK : 1, hand: at)
        f.held = true
        if var s = swing { s.x = Double(at.x); f.swing = s; f.deg = s.a * 180 / .pi }
        desk.lift(id)
        add(f)
    }

    private func letGo(_ f: Flier) {
        f.held = false
        guard let desk else { return remove(f) }
        if desk.roomInWindow, let p = RoomWindow.shared.roomPoint(f.hand) {
            desk.place(f.id, inRoom: true)
            desk.engine?.room.arrive(f.id, x: p.x, y: p.y)
            return linger(f)
        }
        toIsland(f, island?.landing(near: f.hand, width: f.sheet.figure.width + 2), delay: 0) { [weak self] in self?.desk?.place(f.id, inRoom: false) }
    }

    /// 飛回島邊站好；spot 是 nil（卡片開著、浮球）就鑽進島裡，later＝卡片收起來時站哪
    private func toIsland(_ f: Flier, _ spot: (x: CGFloat, feet: CGPoint)?, later: CGFloat? = nil, delay: Double, _ done: @escaping () -> Void) {
        if let spot {
            let to = handOver(spot.feet, f.sheet, 1)
            f.dir = to.x < f.hand.x ? -1 : 1
            fly(f, to: to, k1: 1, delay: delay) { [weak self] in
                self?.island?.land(f.id, x: spot.x, dir: f.dir)
                done()
                f.landed = self?.now
            }
        } else if Config.shared.matesOn, let p = island?.insideSpot {
            fly(f, to: middleAt(p, f.sheet, Self.tiny), k1: Self.tiny, delay: delay, into: true) { [weak self] in
                if let later { self?.island?.land(f.id, x: later) }
                done()
                self?.remove(f)
            }
        } else {
            remove(f)
            done()
        }
    }
    private static let tiny: CGFloat = 0.3         // 在島裡面時多小

    // MARK: 開、關房間

    /// 房間打開：大家從島上起飛（先抓起來，房間才不會在門口多一個），等房間長好就飛進去
    func roomOpening(_ desk: DeskmatesLink) {
        self.desk = desk
        guard let e = desk.engine else { return }
        let asleep = Set(desk.mates.filter { $0.state == "sleep" }.map(\.id))
        let ids = e.gather()
        e.lift(ids)
        e.roomOpen = true
        for id in ids {
            guard let sheet = desk.sheet(for: id), let island else { e.land(id); continue }
            let f: Flier
            if let spot = island.takeOff(id) {
                f = Flier(id, sheet, dir: spot.dir, k: 1, hand: handOver(spot.feet, sheet, 1))
            } else if let p = island.insideSpot {
                f = Flier(id, sheet, dir: 1, k: Self.tiny, hand: middleAt(p, sheet, Self.tiny))
                f.inside = true
            } else { e.land(id); continue }
            if asleep.contains(id) { f.stand = "sleep" }
            f.waiting = true
            add(f)
        }
        opening = now
    }

    private func launch() {
        // 照站的左右順序飛，路線不會交叉；人多時七個一排
        let waiting = fliers.filter(\.waiting).sorted { $0.hand.x < $1.hand.x }
        let late = min(0.07, 0.5 / Double(max(1, waiting.count)))
        for (i, f) in waiting.enumerated() {
            f.waiting = false
            let (fx, fy) = Self.roomSpot(i, of: waiting.count)
            guard let pic = desk?.roomCamera.picture, pic.width > 0,
                  let to = RoomWindow.shared.screenPoint(fx * pic.width, fy * pic.height) else { remove(f); desk?.engine?.land(f.id); continue }
            f.toRoom = true
            fly(f, to: to, k1: roomK, delay: Double(i) * late, out: f.inside) { [weak self] in
                self?.desk?.engine?.land(f.id)
                self?.desk?.engine?.room.arrive(f.id, x: fx, y: fy)
                self?.linger(f)
            }
        }
    }
    /// n 個人飛進房間，第 i 個（由左到右）從畫面的哪裡放下來（0…1）
    static func roomSpot(_ i: Int, of n: Int) -> (Double, Double) {
        let rows = (n + 6) / 7, row = i % rows, inRow = (n - row + rows - 1) / rows
        return (0.5 + (Double(i / rows) - Double(inRow - 1) / 2) * 0.09, 0.62 - Double(row) * 0.1)
    }

    /// 房間關掉（畫面拆掉前叫）：房子裡的人從站的地方飛回島邊；還在飛進去的掉頭
    func roomClosing(_ desk: DeskmatesLink) {
        self.desk = desk
        guard let e = desk.engine, e.roomOpen else { return }
        let ids = e.actors.list().map(\.id).filter { e.inRoom($0) }
        let tags = desk.roomPlayer.tags, k0 = roomK
        var starts: [String: CGPoint] = [:]
        for t in tags where ids.contains(t.id) { starts[t.id] = RoomWindow.shared.screenPoint(t.x, t.bottom) }
        let middle = RoomWindow.shared.screenPoint(Double(desk.roomCamera.picture.width / 2), Double(desk.roomCamera.picture.height * 0.6))
        for id in ids { e.room.lift(id) }       // 房子裡馬上沒有他（不淡出）
        e.lift(ids)
        e.roomOpen = false
        opening = nil
        var back: [Flier] = []
        for f in fliers where f.waiting || f.toRoom {
            if f.waiting, f.inside { remove(f); e.land(f.id); continue }      // 還沒從島裡出來：不用出來了
            f.waiting = false; f.toRoom = false; f.flight = nil
            back.append(f)
        }
        for id in ids {
            guard let sheet = desk.sheet(for: id), let feet = starts[id] ?? middle else { e.land(id); continue }
            let f = Flier(id, sheet, dir: 1, k: k0, hand: handOver(feet, sheet, k0))
            add(f)
            back.append(f)
        }
        // 左邊一半的人站島的左邊，右邊一半站右邊，越旁邊的站越外面
        back.sort { $0.hand.x < $1.hand.x }
        let late = min(0.05, 0.35 / Double(max(1, back.count)))
        for (n, f) in back.enumerated() { home(f, index: Self.side(n, of: back.count), delay: Double(n) * late) }
    }
    /// n 個人由左到右的第 i 個，回到島邊是第幾個位子（IslandController.landingX：偶數在右、奇數在左，越大越外面）
    static func side(_ i: Int, of n: Int) -> Int {
        let left = n / 2
        return i < left ? 2 * (left - 1 - i) + 1 : 2 * (i - left)
    }

    private func home(_ f: Flier, index i: Int, delay: Double) {
        if desk?.engine?.actors.list().first(where: { $0.id == f.id })?.state == "sleep" { f.stand = "sleep" }
        let spot = island?.landing(index: i, width: f.sheet.figure.width + 2), open = island?.expanded == true
        toIsland(f, open ? nil : spot, later: spot?.x, delay: delay) { [weak self] in self?.desk?.engine?.land(f.id) }
    }

    // MARK: 飛、畫

    /// 抓著的多大：在房間視窗上是房間的大小，到島邊剛好回到島上的大小，中間照離兩邊多遠慢慢變（不會一出視窗就變）。
    /// 島收著：離視窗 240 點變完
    private func heldK(_ p: CGPoint) -> CGFloat {
        guard desk?.roomInWindow == true, let dr = RoomWindow.shared.distance(p) else { return 1 }
        if dr <= 0 { return roomK }
        let t = island?.islandDistance(p).map { dr / (dr + $0) } ?? min(1, dr / 240)
        return roomK + (1 - roomK) * t
    }

    /// 站著時手在哪：腳底往上（身體高 − Walker.hold）× k
    private func handOver(_ feet: CGPoint, _ sheet: MateSheet, _ k: CGFloat) -> CGPoint {
        CGPoint(x: feet.x, y: feet.y + (sheet.figure.height - Walker.hold) * k)
    }

    /// 身體中間在 p 時手在哪
    private func middleAt(_ p: CGPoint, _ sheet: MateSheet, _ k: CGFloat) -> CGPoint {
        CGPoint(x: p.x, y: p.y + (sheet.figure.height / 2 - Walker.hold) * k)
    }

    private func fly(_ f: Flier, to: CGPoint, k1: CGFloat, delay: Double, out: Bool = false, into: Bool = false, land: @escaping () -> Void) {
        let d = hypot(to.x - f.hand.x, to.y - f.hand.y)
        f.flight = Flight(from: f.hand, to: to, k0: f.k, k1: k1, deg0: f.deg, t0: now + delay,
                          time: 0.42 + min(0.3, Double(d) / 2400), arc: min(56, d * 0.14), out: out, into: into, land: land)
    }

    private func tick() {
        let t = now, dt = min(0.05, max(0.001, t - last))
        last = t
        if let t0 = opening, fliers.contains(where: \.waiting), RoomWindow.shared.settled || t - t0 > 3 { opening = nil; launch() }
        for f in fliers {
            if f.held {
                f.hand = NSEvent.mouseLocation
                if NSEvent.pressedMouseButtons & 1 == 0 { letGo(f); continue }
                f.k += (heldK(f.hand) - f.k) * min(1, CGFloat(dt) * 14)
                f.deg = f.swing.step(Double(f.hand.x), dt)
                draw(f, "dangle", t)
            } else if let fl = f.flight {
                let u = min(1, max(0, (t - fl.t0) / fl.time)), e = CGFloat(1 - pow(1 - u, 3))
                f.hand = CGPoint(x: fl.from.x + (fl.to.x - fl.from.x) * e, y: fl.from.y + (fl.to.y - fl.from.y) * e + fl.arc * sin(.pi * e))
                f.k = fl.k0 + (fl.k1 - fl.k0) * e
                f.deg = fl.deg0 * Double(1 - e)
                draw(f, "dangle", t, alpha: min(fl.out ? u / 0.18 : 1, fl.into ? (1 - u) / 0.3 : 1))
                if u >= 1 { f.flight = nil; fl.land() }
            } else if f.waiting {
                if !f.inside { draw(f, f.stand, t) }
            } else if let l = f.landed {
                draw(f, f.stand, t)
                if island?.stands(f.id) == true { f.seen += 1 }
                if f.seen > 3 || t - l > 0.6 { remove(f) }
            }
        }
        if fliers.isEmpty { stop() }
    }

    private func add(_ f: Flier) {
        f.sprite.contentsGravity = .resize
        f.sprite.magnificationFilter = .nearest
        f.sprite.minificationFilter = .nearest
        f.sprite.isHidden = true
        fliers.append(f)
        if timer == nil {
            last = now
            let t = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in self?.tick() }
            RunLoop.main.add(t, forMode: .common)
            timer = t
        }
        tick()
    }

    /// 落在房間：再留幾格，等房子的下一張圖畫出他才拿掉，中間不會空一下
    private func linger(_ f: Flier) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self] in self?.remove(f) }
    }

    private func remove(_ f: Flier) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        f.sprite.removeFromSuperlayer()
        CATransaction.commit()
        fliers.removeAll { $0 === f }
    }

    /// p 那台螢幕的面板（螢幕中間的縫裡：最近的那台）
    private func panel(at p: CGPoint) -> NSPanel? {
        func gap(_ r: CGRect) -> CGFloat { hypot(max(r.minX - p.x, p.x - r.maxX, 0), max(r.minY - p.y, p.y - r.maxY, 0)) }
        guard let scr = NSScreen.screens.min(by: { gap($0.frame) < gap($1.frame) }), let id = NewTerminal.displayID(scr) else { return nil }
        let w = panels[id] ?? {
            let w = NSPanel(contentRect: scr.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            w.floatOverIsland(level: Int(CGWindowLevelForKey(.mainMenuWindow)) + 4)
            w.isReleasedWhenClosed = false
            let v = NSView(frame: CGRect(origin: .zero, size: scr.frame.size))
            v.wantsLayer = true
            w.contentView = v
            panels[id] = w
            return w
        }()
        if w.frame != scr.frame { w.setFrame(scr.frame, display: false) }
        if !w.isVisible { w.orderFrontRegardless() }
        return w
    }

    private func stop() {
        timer?.invalidate()
        timer = nil
        opening = nil
        panels.values.forEach { $0.orderOut(nil) }
        if outlined.count > 60 { outlined = [:] }
    }

    /// 掛在手下面：頭頂在手上面 Walker.hold 點（跟島上抓著一樣），繞手轉 deg 度（順時針為正），k 倍大
    private func draw(_ f: Flier, _ pose: String, _ t: Double, alpha: Double = 1) {
        // 動作從哪一格開始是跟島上同一張圖一起記的（MateSheet.playback），所以時間也要用同一種
        guard let p = panel(at: f.hand), let pic = outline(f.sheet.frame(pose, at: Date().timeIntervalSinceReferenceDate), scale: p.backingScaleFactor) else { return }
        let w = f.sheet.size.width + 2, h = f.sheet.size.height + 2
        let hx = 1 + f.sheet.figure.midX, hy = 1 + f.sheet.figure.minY + Walker.hold      // 從圖的左上量
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let s = f.sprite
        if let l = p.contentView?.layer, s.superlayer !== l { l.addSublayer(s) }       // 飛到另一台螢幕
        if (s.contents as AnyObject?) !== pic { s.contents = pic }
        s.bounds = CGRect(x: 0, y: 0, width: w, height: h)
        s.anchorPoint = CGPoint(x: hx / w, y: 1 - hy / h)
        s.position = CGPoint(x: f.hand.x - p.frame.minX, y: f.hand.y - p.frame.minY)
        s.transform = CATransform3DConcat(CATransform3DMakeScale(f.dir * f.k, f.k, 1), CATransform3DMakeRotation(-CGFloat(f.deg) * .pi / 180, 0, 0, 1))
        s.opacity = Float(max(0, alpha))
        s.isHidden = false
        CATransaction.commit()
    }

    /// 一格圖描 1 點深色外框，跟島上畫的一樣（CrowdScreen.outline）
    private func outline(_ img: NSImage, scale k: CGFloat) -> CGImage? {
        let key = ObjectIdentifier(img)
        if let hit = outlined[key] { return hit.1 }
        guard let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let w = img.size.width, h = img.size.height
        guard w > 0, h > 0, let cs = CGColorSpace(name: CGColorSpace.sRGB),
              let shade = CGContext(data: nil, width: Int((w * k).rounded()), height: Int((h * k).rounded()), bitsPerComponent: 8, bytesPerRow: 0,
                                    space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let out = CGContext(data: nil, width: Int(((w + 2) * k).rounded()), height: Int(((h + 2) * k).rounded()), bitsPerComponent: 8, bytesPerRow: 0,
                                  space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        shade.interpolationQuality = .none
        shade.scaleBy(x: k, y: k)
        shade.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        shade.setBlendMode(.sourceIn)
        shade.setFillColor(Critter.darkCG)
        shade.fill(CGRect(x: 0, y: 0, width: w, height: h))
        guard let dark = shade.makeImage() else { return nil }
        out.interpolationQuality = .none
        out.scaleBy(x: k, y: k)
        for (dx, dy) in [(-1, 0), (1, 0), (0, -1), (0, 1)] as [(CGFloat, CGFloat)] {
            out.draw(dark, in: CGRect(x: 1 + dx, y: 1 + dy, width: w, height: h))
        }
        out.draw(cg, in: CGRect(x: 1, y: 1, width: w, height: h))
        guard let done = out.makeImage() else { return nil }
        outlined[key] = (img, done)
        return done
    }
}
