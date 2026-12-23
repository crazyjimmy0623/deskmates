import AppKit
import DeskCore
import SwiftUI

// 島兩邊走的角色那一層：每隻一個 CALayer，描好框的每格圖做一次存著，每一拍只改它在哪、朝哪、換哪張。
// 原本是 SwiftUI：走一步整排重排、每格圖每次都描四遍框，島自己就吃掉一顆核心的兩成。
// 位置、大小跟原本的 SwiftUI 一樣算（WalkingLayer.frame）；摸不摸得到也照那套，這層不接滑鼠
final class CrowdScreen: NSView {
    private let s: NotchState
    private let root = CALayer()
    private let talk = CALayer()                   // AI 說在做什麼的泡泡：在最上面
    private let gainBox = CALayer()                // 頭旁邊冒出來的收入（Gain.swift）：在大家前面
    private let walletClip = CALayer(), walletPill = CALayer()   // 島下面冒出來的那一滴（你的金幣，數字往上滾）
    private var purse = (from: 0, to: 0, t0: 0.0, t1: 0.0, until: 0.0, shown: -1, x: CGFloat(0))
    private var walletImages: [Int: CGImage] = [:]
    private var coinImage: CGImage?
    private var gainLayers: [Int: CALayer] = [:]
    private var critterLayers: [String: CALayer] = [:]
    /// 包裹在畫面的哪裡（WalkingLayer.frame 的座標）：滑鼠在上面時島接手，點了打開（IslandController）
    private(set) var parcelRects: [String: CGRect] = [:]
    private var gainImages: [String: CGImage] = [:]
    private var parts: [String: Part] = [:]
    private var order: [String] = []
    private var scale: CGFloat = 2
    private var outlined: [ObjectIdentifier: (NSImage, CGImage)] = [:]   // 留著 NSImage：編號才不會被別張重用
    private var bubbles: [String: CGImage] = [:]
    private var badges: [MateBadge.Mark: CGImage] = [:]
    private var buns: [Bool: CGImage] = [:]
    private var pull: (m: CGFloat, to: CGPoint)?   // 這一次 update 裡：大家被吸往哪、吸了多少
    private var tilts: [TiltKey: (src: NSImage, img: NSImage, at: CGPoint)] = [:]   // 歪著畫的每格圖（倒下、掛著晃）
    private var tints: [ObjectIdentifier: (NSImage, CGImage)] = [:]                 // 殘影：整張塗成角色的主色
    private var trails: [String: [Ghost]] = [:]
    private var ghosts: [CALayer] = []
    private var away: CGFloat = 0                  // 房間視窗開著：大家淡掉（0…1，0.2 秒）
    private var awayAt: CFTimeInterval = 0
    private var inside: CGFloat = 1                // 這一隻畫多濃（WalkingLayer.seen：整隻走進島裡才淡）

    private struct TiltKey: Hashable { let img: ObjectIdentifier; let flip: Bool; let step, px, py: Int }
    private struct Ghost { let rect: CGRect; let img: CGImage; let flip: CGFloat; let t: CFTimeInterval }

    private final class Part {
        let sprite = CALayer(), badge = CALayer(), bubble = CALayer(), bar = CALayer(), barFill = CALayer(), barTip = CALayer()
        var all: [CALayer] { [sprite, badge, bubble, bar] }
    }

    init(s: NotchState) {
        self.s = s
        super.init(frame: .zero)
        layer = root
        wantsLayer = true
        Self.setUp(talk)
        talk.zPosition = 20
        root.addSublayer(talk)
        gainBox.zPosition = 25
        root.addSublayer(gainBox)
        walletClip.masksToBounds = true
        walletClip.isHidden = true
        walletClip.addSublayer(walletPill)
        walletPill.anchorPoint = .zero
        gainBox.addSublayer(walletClip)
        s.crowd.screen = self
    }

    required init?(coder: NSCoder) { fatalError() }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func setFrameSize(_ n: NSSize) { super.setFrameSize(n); update() }

    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); rescale() }
    override func viewDidChangeBackingProperties() { super.viewDidChangeBackingProperties(); rescale() }

    /// 螢幕的倍數（2＝Retina）：圖照它做，換螢幕就重做
    private func rescale() {
        guard let k = window?.backingScaleFactor else { return }
        guard k != scale else { return }
        scale = k
        outlined = [:]; captions = [:]; bubbles = [:]; badges = [:]; buns = [:]; tilts = [:]; gainImages = [:]
        update()
    }

    private static func setUp(_ l: CALayer) {
        l.contentsGravity = .resize
        l.magnificationFilter = .nearest
        l.minificationFilter = .nearest
        l.isHidden = true
    }

    /// 照現在的角色、島的位置擺一次（IslandController 每拍叫；沒變的不動）
    func update() {
        let g = s.geo
        // 夥伴關掉時島邊沒有人：0.2 秒淡掉，打開再淡回來（房間開著時，放進房間的人不在島的名單上，其他人照常在）
        let tick = CACurrentMediaTime(), gone: CGFloat = !Config.shared.matesOn ? 1 : 0
        if away != gone { away = gone > away ? min(1, away + CGFloat(min(tick - awayAt, 0.1)) / 0.2) : max(0, away - CGFloat(min(tick - awayAt, 0.1)) / 0.2) }
        awayAt = tick
        let alpha = Float(max(0, 1 - g.open * 2) * (1 - away))     // 卡片打開到一半前慢慢淡掉，收起來時慢慢淡回來
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        if root.opacity != alpha { root.opacity = alpha }
        guard alpha > 0 else { return }
        let crowd = s.crowd, art = s.art, now = Date(), t = now.timeIntervalSinceReferenceDate
        let bun = s.bunSize, resting = art.resting(at: now), clock = CACurrentMediaTime()
        let half = max(crowd.half, g.seen.width / 2) + Crowd.cover(g.seen)
        var seen = Set<String>()
        var list = crowd.walkers.filter { seen.insert($0.id).inserted }
        // 島剛換到這台螢幕：大家從島中間（躲在島後面）往外彈到原本的位置，近的先出來，衝過頭一點再回來
        let since = CACurrentMediaTime() - crowd.emergeAt
        if since < 0.6 {
            let rank = list.indices.sorted { abs(list[$0].x) < abs(list[$1].x) }
            for (n, i) in rank.enumerated() {
                let e = CGFloat(min(max((since - 0.045 * Double(n)) / 0.3, 0), 1)), c: CGFloat = 1.6
                if list[i].air { continue }
                list[i].x *= 1 + (c + 1) * pow(e - 1, 3) + c * pow(e - 1, 2)
            }
        }
        // 島要換螢幕：大家先滑回島後面躲起來，越滑越快
        if crowd.tuckAt > 0 {
            let e = CGFloat(min(max((CACurrentMediaTime() - crowd.tuckAt) / IslandSwap.tuck, 0), 1))
            for i in list.indices { list[i].x *= 1 - e * e }
        }
        let ids = list.map(\.id)
        if ids != order { reorder(ids) }
        // 島被拉下來：大家往水滴那邊去、變小變淡（Windows 的 suckMates）；太早放手就跟著黑條回來
        pull = crowd.suck.map { (m: pow(PeelLayer.ease($0.k), 1.4), to: CGPoint(x: $0.x, y: $0.y)) }
        if let m = pull?.m, m <= 0 { pull = nil }
        defer { pull = nil }
        // 小人自己喊的（被甩、落地、撞到）
        let quip = crowd.quip.flatMap { clock < $0.until ? Crowd.Talk(id: $0.id, text: $0.text) : nil }
        var mine: CGRect?           // 你旁邊的泡泡在哪：AI 的不蓋在上面

        for c in list {
            guard let p = parts[c.id] else { continue }
            // 畫在島前面：碰到島照常畫，整隻走進島裡才越走越淡，出來時淡進來，不是被島切掉
            inside = WalkingLayer.seen(c, half: half, bun: bun)
            guard inside > 0 else { p.all.forEach(hide); continue }
            let z: CGFloat = c.up ? 10 : 0          // 抓著、在飛的畫在大家前面
            if p.sprite.zPosition != z { p.sprite.zPosition = z }
            let f = WalkingLayer.frame(c, island: g.seen, bun: bun)
            let o = CGPoint(x: px(f.minX), y: px(f.minY)), dy: CGFloat = c.mode == .startle ? -5 : 0
            var badge: MateBadge.Mark?
            var badgeAt: (CGFloat, CGFloat) -> CGPoint = { _, _ in .zero }    // 記號圖多大 → 左上角在哪
            if c.mate {
                if let sheet = s.desk.sheets[c.mateID] {
                    // 身體（sheet.figure）對進 f 的底部中間，轉身照身體翻
                    let fig = sheet.figure, sz = sheet.size
                    let left = c.dir < 0 ? sz.width - fig.maxX : fig.minX
                    var pose = WalkingLayer.matePose(c)
                    let special = c.air ? "throw" : c.knockUntil != 0 ? (clock < c.knockUntil ? "fall" : "rise") : c.mode == .hop ? "jump" : ""
                    if sheet.has(special) { pose = special }
                    else if special.isEmpty, pose == "rest", sheet.has("dance"), s.music?.playing == true { pose = "dance" }
                    // 跟著你打字：按一下換一顆鍵亮（InputPulse），不照時間跑
                    let img = pose == "keys" ? sheet.frame(pose, index: InputPulse.shared.count) : sheet.frame(pose, at: t)
                    let cell = CGPoint(x: o.x - left, y: o.y + f.height - fig.maxY - 1 + dy)      // 那一格（四邊多 1 點框）的左上角
                    var pic = img, at = CGRect(x: cell.x, y: cell.y, width: sz.width + 2, height: sz.height + 2), flip = c.dir
                    // 倒下、掛在手下面晃：整格像素轉好的圖（不旋轉圖層）。身體那格在這張圖的 (15, 8) 起，朝左時是 (21, 8)
                    if !sheet.has(pose), let tl = c.tilt, let turned = tilted(img, flip: c.dir < 0, step: tl.step, px: (c.dir < 0 ? 21 : 15) + tl.px, py: 8 + tl.py) {
                        pic = turned.img
                        at = CGRect(x: cell.x + turned.at.x, y: cell.y + turned.at.y, width: pic.size.width + 2, height: pic.size.height + 2)
                        flip = 1
                    }
                    put(p.sprite, outline(pic), at, flip: flip)
                    leaveTrail(c, pic, at, flip, clock)
                    // AI：等你＝「!」、做完＝勾；你自己：升級禮物還沒領＝禮物，每三秒跳一下
                    badge = c.ai ? (c.state == .waiting ? .bang : c.mode == .cheer ? .check : nil)
                        : c.id == "mate:user" && (s.desk.growth?.gifts ?? 0) > 0 ? .gift : nil
                    let beat = CGFloat(t.truncatingRemainder(dividingBy: 3))
                    let hop: CGFloat = badge == .gift && beat < 0.3 ? -3 * sin(beat / 0.3 * .pi) : 0
                    badgeAt = { _, _ in CGPoint(x: o.x + (f.width - MateBadge.size.width) / 2, y: o.y + f.height - fig.height - MateBadge.size.height - 2 + dy + hop) }
                } else {
                    hide(p.sprite)
                }
            } else {
                // 小騎士（沒有角色圖就畫邦邦）：圖對齊 bun 那格的底部中間；Claude／GPT／Gemini 的頭上留記號
                if let idle = art.idle {
                    let walking = c.mode == .walk && !resting
                    let img = ((walking ? art.walk : nil) ?? art.island(at: now) ?? idle).frame(at: t), sz = img.size
                    put(p.sprite, outline(img), CGRect(x: o.x + (bun.width - sz.width) / 2 - 1, y: o.y + f.height - sz.height - 1 + dy, width: sz.width + 2, height: sz.height + 2), flip: c.dir)
                } else {
                    let bob = sin(t * 6) * 30 * 0.04, blink = t.truncatingRemainder(dividingBy: 3.2) < 0.14
                    put(p.sprite, bunImage(blink), CGRect(x: o.x + (bun.width - 30) / 2, y: o.y + f.height - 30 + bob + dy, width: 30, height: 30), flip: c.dir)
                }
                badge = c.knight ? nil : c.state == .waiting ? .bang : c.mode == .cheer ? .check : nil
                badgeAt = { w, h in CGPoint(x: o.x + (bun.width - w) / 2, y: o.y + f.height - h - bun.height - 2 + dy) }
            }
            if let b = badge, let img = badgeImage(b) {
                let w = CGFloat(img.width) / scale, h = CGFloat(img.height) / scale, at = badgeAt(w, h)
                put(p.badge, img, CGRect(x: at.x, y: at.y, width: w, height: h), fade: 2)
            } else {
                hide(p.badge)
            }
            let me = c.knight || c.id == "mate:user", here = WalkingLayer.shown(c, half: half, bun: bun)
            if pull == nil, me, let b = Crowd.yours(quip: here && quip?.id == c.id ? quip?.text : nil, note: crowd.bubble,
                                                   say: here && !c.knight ? s.desk.yourLine : nil, compiling: crowd.compiling) {
                mine = bubble(p.bubble, b, f, g)
            } else {
                hide(p.bubble)
            }
            // 你：腳下到下一枚金幣的條（頭上是螢幕頂端）；抓著、在飛、倒下、你離開了不畫
            if c.id == "mate:user", pull == nil, let fill = s.desk.gains.fill, !c.up, !c.air, c.knockUntil == 0 {
                let sz = EarnBar.size, y = o.y + f.height + 2 + dy
                p.bar.isHidden = false
                p.bar.bounds = CGRect(origin: .zero, size: sz)
                p.bar.position = CGPoint(x: px(o.x + f.width / 2), y: px(bounds.height - y - sz.height / 2))
                p.barFill.frame = CGRect(x: 0, y: 0, width: sz.width * CGFloat(fill), height: sz.height)
                p.barTip.frame = CGRect(x: max(0, sz.width * CGFloat(fill) - 3), y: 0, width: 3, height: sz.height)
                p.barTip.opacity = InputPulse.shared.typing(within: 0.16) ? 1 : 0
                let near = crowd.mouse.map { abs($0.x - f.midX) < 90 && abs($0.y - f.midY) < 80 } ?? false
                p.bar.opacity = Float((near || InputPulse.shared.typing() ? 1 : 0.55) * inside)
            } else {
                hide(p.bar)
            }
        }
        gains(list, half: half, bun: bun, g: g, clock: clock)
        stepWallet(g, clock: clock)
        critters(list, half: half, bun: bun, g: g)
        inside = 1
        drawTrails(clock, alive: Set(ids))
        let me = list.first { $0.knight || $0.id == "mate:user" }?.id
        if pull == nil, let say = Crowd.theirs(quip: quip, talk: crowd.talk, me: me), let c = list.first(where: { $0.id == say.id }), WalkingLayer.shown(c, half: half, bun: bun) {
            bubble(talk, say.text, WalkingLayer.frame(c, island: g.seen, bun: bun), g, clear: mine)
        } else {
            hide(talk)
        }
    }

    // 換人、換順序：前面的畫在後面；每隻的泡泡在它自己上面，AI 說話的泡泡最上面
    private func reorder(_ ids: [String]) {
        for (id, p) in parts where !ids.contains(id) {
            captions.removeValue(forKey: ObjectIdentifier(p.bubble))
            p.all.forEach { $0.removeFromSuperlayer() }
            parts[id] = nil
        }
        var subs: [CALayer] = []
        for id in ids {
            let p = parts[id] ?? {
                let n = Part()
                n.all.forEach(Self.setUp)
                n.bubble.zPosition = 20
                // 你腳下的條：深底、黃色填滿（EarnBar 同一個樣子）
                n.bar.cornerRadius = EarnBar.size.height / 2
                n.bar.masksToBounds = true
                n.bar.backgroundColor = NSColor.black.withAlphaComponent(0.55).cgColor
                n.bar.borderColor = NSColor.white.withAlphaComponent(0.3).cgColor
                n.bar.borderWidth = 0.5
                n.barFill.backgroundColor = NSColor(Palette.yellow).cgColor
                n.barFill.anchorPoint = .zero
                n.bar.addSublayer(n.barFill)
                // 你按一下，條的前端閃白一下（Windows mates.css .earnbar.tick）
                n.barTip.backgroundColor = NSColor.white.cgColor
                n.barTip.anchorPoint = .zero
                n.barTip.opacity = 0
                n.bar.addSublayer(n.barTip)
                parts[id] = n
                return n
            }()
            subs += p.all
        }
        root.sublayers = subs + ghosts + [talk, gainBox]
        order = ids
    }

    // 小騎士旁邊的對話框，放在離島遠的那一邊；走到螢幕邊邊時換到另一邊
    private struct Caption {
        let text: String
        let maxWidth, width, height: CGFloat
    }
    private var captions: [ObjectIdentifier: Caption] = [:]

    /// clear：已經有泡泡的地方，不蓋上去。回它在哪
    @discardableResult private func bubble(_ l: CALayer, _ text: String, _ f: CGRect, _ g: IslandGeo, clear: CGRect? = nil) -> CGRect? {
        let key = ObjectIdentifier(l)
        let maxWidth = min(410, max(80, bounds.width * 0.45))
        if l.isHidden || captions[key]?.text != text || captions[key]?.maxWidth != maxWidth {
            let previous = l.isHidden ? [] : Array(captions[key]?.text ?? "")
            let chars = Array(text)
            let same = zip(previous, chars).prefix(while: { $0 == $1 }).count
            let old = l.sublayers ?? []
            let now = l.convertTime(CACurrentMediaTime(), from: nil)
            let reduced = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            var x: CGFloat = 0, y: CGFloat = 0, width: CGFloat = 0
            var layers: [CALayer] = []
            for (index, char) in chars.enumerated() {
                guard let image = bubbleImage(String(char)) else { continue }
                let w = CGFloat(image.width) / scale
                let advance = max(3, w - 2)
                if x + advance > maxWidth { y += 17; x = 0 }
                let reused = index < same && index < old.count
                let glyph = reused ? old[index] : CALayer()
                glyph.contents = image
                glyph.frame = CGRect(x: x, y: -y, width: w, height: CGFloat(image.height) / scale)
                layers.append(glyph)
                if !reused && !reduced {
                    let pop = CAKeyframeAnimation(keyPath: "transform.scale")
                    pop.values = [0.01, 1.18, 1]
                    pop.keyTimes = [0, 0.64, 1]
                    pop.duration = BubbleLine.charTime
                    pop.beginTime = now + Double(index - same) * BubbleLine.stagger
                    pop.fillMode = .backwards
                    glyph.add(pop, forKey: "pop")
                }
                x += advance
                width = max(x, width)
            }
            for child in layers { child.position.y += y }
            l.sublayers = layers
            captions[key] = Caption(text: text, maxWidth: maxWidth, width: width + 2, height: y + 20)
        }
        guard let c = captions[key] else { return nil }
        let r = Self.beside(f, CGSize(width: c.width, height: c.height), middle: g.seen.midX, top: g.island.minY + 7, in: bounds.size, clear: clear)
        l.bounds = CGRect(x: 0, y: 0, width: c.width, height: c.height)
        l.position = CGPoint(x: px(r.midX), y: px(bounds.height - r.midY))
        l.opacity = Float(inside)
        l.isHidden = false
        return r
    }

    /// 泡泡放在 f 旁邊的哪裡（面板座標）；會碰到 clear（你旁邊那個）就往下讓一行
    static func beside(_ f: CGRect, _ size: CGSize, middle: CGFloat, top: CGFloat, in box: CGSize, clear: CGRect?) -> CGRect {
        var left = f.midX < middle
        if f.minX < size.width + 6 { left = false }
        if f.maxX + size.width + 6 > box.width { left = true }
        let x = min(box.width - size.width - 2, max(2, left ? f.minX - size.width - 4 : f.maxX + 4))
        var r = CGRect(origin: CGPoint(x: x, y: min(box.height - size.height, max(f.minY + 2, top))), size: size)
        if let clear, r.intersects(clear) { r.origin.y = min(box.height - size.height, clear.maxY) }
        return r
    }

    private func hide(_ l: CALayer) { if !l.isHidden { l.isHidden = true } }

    /// 賺到的（Gains.pops）：那一隻頭旁邊、離島遠的那一邊冒出來，往上飄、淡掉（GainLabel.motion）。同一隻一次兩個，後面那個低一行
    /// （上面是螢幕頂端）。看不到那一隻（走進島裡了）就不冒
    private func gains(_ list: [Walker], half: CGFloat, bun: CGSize, g: IslandGeo, clock: CFTimeInterval) {
        let pops = s.desk.gains.pops
        for (id, l) in gainLayers where !pops.contains(where: { $0.id == id }) {
            l.removeFromSuperlayer()
            gainLayers[id] = nil
        }
        for p in pops where gainLayers[p.id] == nil {
            let l = CALayer()
            gainLayers[p.id] = l
            guard clock - p.at < 0.3, pull == nil, let c = list.first(where: { $0.mate && $0.mateID == p.actor }),
                  WalkingLayer.shown(c, half: half, bun: bun), let img = gainImage(p) else { continue }
            let f = WalkingLayer.frame(c, island: g.seen, bun: bun)
            let w = CGFloat(img.width) / scale, h = CGFloat(img.height) / scale
            let left = f.midX < g.seen.midX
            let k = CGFloat(pops.filter { $0.actor == p.actor && $0.id < p.id && p.at - $0.at < 0.7 }.count)
            let x = left ? f.minX - w - 2 : f.maxX + 2
            let y = max(f.minY + 2, g.island.minY + 4) + 16 * k
            l.contents = img
            l.contentsScale = scale
            l.bounds = CGRect(x: 0, y: 0, width: w, height: h)
            l.anchorPoint = CGPoint(x: left ? 1 : 0, y: 0.5)
            l.position = CGPoint(x: px(left ? x + w : x), y: px(bounds.height - y - h / 2))
            l.opacity = 0
            gainBox.addSublayer(l)
            if p.coins > 0 { coinsIn(p.coins, from: CGPoint(x: f.midX, y: y + h / 2), left: left, g: g, clock: clock) }
            guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { l.opacity = 1; continue }
            let steps = stride(from: 0.0, through: 1.0, by: 0.05).map { ($0, GainLabel.motion($0)) }
            let rise = CAKeyframeAnimation(keyPath: "position.y")
            rise.values = steps.map { l.position.y - $0.1.dy }
            let grow = CAKeyframeAnimation(keyPath: "transform.scale")
            grow.values = steps.map { $0.1.scale }
            let fade = CAKeyframeAnimation(keyPath: "opacity")
            fade.values = steps.map { $0.1.alpha }
            let all = CAAnimationGroup()
            all.animations = [rise, grow, fade]
            all.duration = Gains.life
            all.fillMode = .forwards
            all.isRemovedOnCompletion = false
            l.add(all, forKey: "gain")
        }
    }

    // MARK: 金幣飛進島、島下面的那一滴（Windows isle.js coinsIn／stepWallet）

    /// 收入裡的金幣（最多 5 枚）一枚接一枚從那隻身上跳進島靠牠那一端；島那一端下面冒出一滴，
    /// 你的金幣從原本的數往上滾到新的總數，最後一枚進去一下子之後再縮回去
    private func coinsIn(_ coins: Int, from p0: CGPoint, left: Bool, g: IslandGeo, clock: CFTimeInterval) {
        let n = min(5, coins), bar = g.bar.width > 0 ? g.bar : g.seen
        let x1 = bar.midX + (left ? -1 : 1) * (bar.width / 2 - 40), y1 = bar.midY
        if coinImage == nil { coinImage = render(CoinDot()) }
        if let img = coinImage, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            let w = CGFloat(img.width) / scale, h = CGFloat(img.height) / scale
            let a = CGPoint(x: px(p0.x), y: px(bounds.height - p0.y)), b = CGPoint(x: px(x1), y: px(bounds.height - y1))
            for i in 0..<n {
                let l = CALayer()
                l.contents = img
                l.contentsScale = scale
                l.bounds = CGRect(x: 0, y: 0, width: w, height: h)
                l.position = b
                l.opacity = 0
                gainBox.addSublayer(l)
                let path = CGMutablePath()
                path.move(to: a)
                path.addQuadCurve(to: b, control: CGPoint(x: (a.x + b.x) / 2, y: max(a.y, b.y) + 22))
                let move = CAKeyframeAnimation(keyPath: "position")
                move.path = path
                move.timingFunction = CAMediaTimingFunction(controlPoints: 0.3, 0, 0.6, 1)
                let grow = CAKeyframeAnimation(keyPath: "transform.scale")
                grow.values = [0.6, 1.1, 0.7]
                grow.keyTimes = [0, 0.35, 1]
                let fade = CAKeyframeAnimation(keyPath: "opacity")
                fade.values = [1, 1, 0]
                fade.keyTimes = [0, 0.85, 1]
                let all = CAAnimationGroup()
                all.animations = [move, grow, fade]
                all.duration = 0.52
                all.beginTime = CACurrentMediaTime() + 0.22 + 0.09 * Double(i)
                all.fillMode = .both
                all.isRemovedOnCompletion = false
                l.add(all, forKey: "fly")
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.22 + 0.09 * Double(i) + 0.6) { l.removeFromSuperlayer() }
            }
        }
        let total = s.desk.growth?.coins ?? 0
        purse.from = clock < purse.until ? Int(purseValue(clock).rounded()) : max(0, total - coins)
        purse.to = total
        purse.t0 = clock + 0.22 + 0.52
        purse.t1 = purse.t0 + Double(n - 1) * 0.09 + 0.2
        purse.until = purse.t1 + 1.6
        purse.x = x1
    }

    private func purseValue(_ now: CFTimeInterval) -> Double {
        let k = min(1, max(0, (now - purse.t0) / max(0.001, purse.t1 - purse.t0)))
        return Double(purse.from) + Double(purse.to - purse.from) * k
    }

    /// 每拍：第一枚進去時那一滴從島下面滑出來，數字跟著滾；最後一枚進去一下子之後滑回去
    private func stepWallet(_ g: IslandGeo, clock: CFTimeInterval) {
        let k = clock >= purse.t0 && clock < purse.until ? min(1, (clock - purse.t0) / 0.28, (purse.until - clock) / 0.28) : 0
        walletClip.isHidden = k <= 0
        guard k > 0 else { return }
        // 總數可能比金幣晚一點到（progress 在 coins 之後）：滾到它
        if let c = s.desk.growth?.coins, c > purse.to, clock < purse.t1 { purse.to = c }
        let v = Int(purseValue(clock).rounded())
        if v != purse.shown || walletPill.contents == nil {
            purse.shown = v
            if walletImages[v] == nil { if walletImages.count > 40 { walletImages = [:] }; walletImages[v] = render(WalletLabel(coins: v)) }
            walletPill.contents = walletImages[v]
            walletPill.contentsScale = scale
        }
        guard let img = walletImages[v] else { return }
        let w = CGFloat(img.width) / scale, h = CGFloat(img.height) / scale, top = (g.bar.width > 0 ? g.bar : g.seen).maxY
        walletClip.frame = CGRect(x: px(purse.x - w / 2), y: px(bounds.height - top - h), width: w, height: h)
        let e = 1 - pow(1 - k, 3)
        walletPill.frame = CGRect(x: 0, y: h * (1 - e), width: w, height: h)
    }

    /// 滑鼠指著的包裹
    func parcel(at p: CGPoint) -> String? { parcelRects.first { $0.value.insetBy(dx: -3, dy: -3).contains(p) }?.key }

    /// 小人打的 bug、掉下來的包裹（Critters）：bug 跟在那隻面朝的那一邊（島邊的角色沒有打的動作，看起來是在追它），腳在動；
    /// 包裹落在你旁邊的地上、離島遠的那一邊，第一次畫的地方就不動了。大小照那隻身高的六成
    private func critters(_ list: [Walker], half: CGFloat, bun: CGSize, g: IslandGeo) {
        let c = s.desk.critters, now = Date()
        var live = Set<String>(), rects: [String: CGRect] = [:]
        let unit = max(1, Int((scale * 2).rounded()))
        func layer(_ id: String) -> CALayer {
            if let l = critterLayers[id] { return l }
            let l = CALayer()
            Self.setUp(l)
            l.zPosition = 8
            gainBox.addSublayer(l)
            critterLayers[id] = l
            return l
        }
        let me = list.first { $0.id == "mate:user" }
        for b in c.bugs where b.until > now && pull == nil {
            guard let w = list.first(where: { $0.mate && $0.mateID == b.actor }), WalkingLayer.shown(w, half: half, bun: bun), !w.up, !w.air else { continue }
            let f = WalkingLayer.frame(w, island: g.seen, bun: bun), side: CGFloat = w.dir < 0 ? -1 : 1
            let size = (f.height * 0.62).rounded()
            let frame = Int(now.timeIntervalSinceReferenceDate * 5) % 2
            guard let img = Critters.image("bug", frame: frame, facing: side > 0 ? -1 : 1, unit: unit) else { continue }
            let l = layer(b.id)
            l.contents = img
            l.isHidden = false
            l.frame = CGRect(x: px(side > 0 ? f.maxX + 1 : f.minX - size - 1), y: px(bounds.height - f.maxY), width: size, height: size)
            live.insert(b.id)
        }
        for p in c.parcels where pull == nil {
            guard let w = list.first(where: { $0.mate && $0.mateID == p.actor }) ?? me, let img = Critters.image("chest", frame: 0, facing: 1, unit: unit) else { continue }
            let f = WalkingLayer.frame(w, island: g.seen, bun: bun)
            let bw = (f.height * 0.62).rounded(), bh = (bw * 0.75).rounded()
            let at: CGFloat
            if let x = p.island { at = x } else {
                let side: CGFloat = f.midX < g.seen.midX ? -1 : 1
                at = WalkingLayer.shown(w, half: half, bun: bun) ? f.midX - g.seen.midX + side * (f.width / 2 + bw * 1.6) : side * (half + bw)
                DispatchQueue.main.async { c.pin(p.id, island: at) }
            }
            let r = CGRect(x: px(g.seen.midX + at - bw / 2), y: px(f.maxY - bh), width: bw, height: bh)
            let l = layer(p.id)
            l.contents = img
            l.isHidden = false
            // 還沒打開：偶爾跳一下、亮一圈金光，叫人來點（Critters.beckon）
            let glow = Critters.beckon(CACurrentMediaTime() - p.born - 1.2)
            let hop = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : (3 * glow).rounded()
            l.shadowColor = CGColor(red: 1, green: 210 / 255, blue: 63 / 255, alpha: 1)
            l.shadowOffset = .zero
            l.shadowRadius = 3
            l.shadowOpacity = Float(0.9 * glow)
            l.frame = CGRect(x: r.minX, y: bounds.height - r.maxY + hop, width: r.width, height: r.height)
            live.insert(p.id)
            rects[p.id] = r
        }
        for (id, l) in critterLayers where !live.contains(id) {
            l.removeFromSuperlayer()
            critterLayers[id] = nil
        }
        parcelRects = rects
    }

    private func gainImage(_ p: Gains.Pop) -> CGImage? {
        let key = "\(p.coins > 0)|\(p.amount)|\(p.why)"
        if let hit = gainImages[key] { return hit }
        let img = render(GainLabel(pop: p))
        if gainImages.count > 64 { gainImages = [:] }
        gainImages[key] = img
        return img
    }

    // MARK: 歪著畫、殘影（docs/mac-sync.md 第 1、3.6 節）

    /// 一格圖繞 (px, py) 轉 step 度（順時針）。px、py 是那格裡的像素，已經照臉朝的方向（flip＝朝左）。
    /// 在圖原本的解析度轉，每個像素取最近的原像素，之後才整數倍放大，所以還是一格一格的像素、沒有斜的糊邊
    /// （Windows 的 Common.drawMiniTilted）。回傳轉好的圖（裁到有東西的範圍）、和它的左上角在原本那格的哪裡
    private func tilted(_ img: NSImage, flip: Bool, step: Int, px: Int, py: Int) -> (img: NSImage, at: CGPoint)? {
        let key = TiltKey(img: ObjectIdentifier(img), flip: flip, step: step, px: px, py: py)
        if let hit = tilts[key] { return (hit.img, hit.at) }
        let w = Int(img.size.width), h = Int(img.size.height)
        guard w > 0, h > 0, let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil), let cs = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        // 原圖的像素（第一列是最上面那列）
        var src = [UInt32](repeating: 0, count: w * h)
        let drawn = src.withUnsafeMutableBytes { buf -> Bool in
            guard let ctx = CGContext(data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: cs,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.interpolationQuality = .none
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard drawn else { return nil }
        // 轉完最遠到哪：支點到四個角最遠的那個
        let reach = [(0, 0), (w, 0), (0, h), (w, h)].map { hypot(Double($0.0 - px), Double($0.1 - py)) }.max() ?? 0
        let R = Int(reach.rounded(.up)) + 1, D = R * 2
        var out = [UInt32](repeating: 0, count: D * D)
        let th = Double(step) * .pi / 180, co = cos(th), si = sin(th)
        var x0 = D, y0 = D, x1 = -1, y1 = -1
        for j in 0..<D {
            let dy = Double(j - R) + 0.5
            for i in 0..<D {
                let dx = Double(i - R) + 0.5
                let sx = Int((co * dx + si * dy + Double(px)).rounded(.down)), sy = Int((-si * dx + co * dy + Double(py)).rounded(.down))
                guard sx >= 0, sx < w, sy >= 0, sy < h else { continue }
                let v = src[sy * w + (flip ? w - 1 - sx : sx)]
                guard v != 0 else { continue }
                out[j * D + i] = v
                x0 = min(x0, i); x1 = max(x1, i); y0 = min(y0, j); y1 = max(y1, j)
            }
        }
        guard x1 >= x0 else { return nil }
        let cw = x1 - x0 + 1, ch = y1 - y0 + 1
        var crop = [UInt32](repeating: 0, count: cw * ch)
        for j in 0..<ch { for i in 0..<cw { crop[j * cw + i] = out[(y0 + j) * D + x0 + i] } }
        let data = crop.withUnsafeBufferPointer { Data(buffer: $0) }
        guard let prov = CGDataProvider(data: data as CFData),
              let res = CGImage(width: cw, height: ch, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: cw * 4, space: cs,
                                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue), provider: prov,
                                decode: nil, shouldInterpolate: false, intent: .defaultIntent) else { return nil }
        let made = NSImage(cgImage: res, size: CGSize(width: cw, height: ch))
        let at = CGPoint(x: px - R + x0, y: py - R + y0)
        if tilts.count > 240 { tilts = [:] }
        tilts[key] = (img, made, at)
        return (made, at)
    }

    /// 一張圖整張塗成這隻的主色（殘影用）
    private func tinted(_ img: NSImage, _ c: Walker) -> CGImage? {
        let key = ObjectIdentifier(img)
        if let hit = tints[key] { return hit.1 }
        let w = Int(img.size.width), h = Int(img.size.height)
        // 主色跟角色身上那個顏色同一個：look 的第三段是色相（Cast.lookKey）
        let look = s.desk.mates.first { $0.id == c.mateID }?.look.split(separator: "|", omittingEmptySubsequences: false) ?? []
        let hue = look.count > 2 ? Int(look[2]) ?? 210 : 210
        guard w > 0, h > 0, let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil), let cs = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: cs,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.interpolationQuality = .none
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        ctx.setBlendMode(.sourceIn)
        ctx.setFillColor(Self.hsl(Double(hue), 0.65, 0.55))
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        guard let done = ctx.makeImage() else { return nil }
        if tints.count > 240 { tints = [:] }
        tints[key] = (img, done)
        return done
    }

    private static func hsl(_ h: Double, _ s: Double, _ l: Double) -> CGColor {
        let a = s * min(l, 1 - l)
        func f(_ n: Double) -> CGFloat {
            let k = (n + h / 30).truncatingRemainder(dividingBy: 12)
            return CGFloat(l - a * max(-1, min(k - 3, 9 - k, 1)))
        }
        return CGColor(srgbRed: f(0), green: f(8), blue: f(4), alpha: 1)
    }

    /// 抓著、在飛、在滑、正在倒，而且動得快：每 0.03 秒在原地留一張殘影（at＝含 1 點框的範圍）
    private func leaveTrail(_ c: Walker, _ pic: NSImage, _ at: CGRect, _ flip: CGFloat, _ now: CFTimeInterval) {
        var list = trails[c.id] ?? []
        let fast = hypot(c.vx, c.vy) > 280 || abs(c.slide) > 280 || (c.fall != 0 && abs(c.fallV) > 200) || (c.up && abs(c.angV) > 400)
        if (c.up || c.fall != 0 || c.slide != 0) && fast && (list.last.map { now - $0.t >= Trail.every } ?? true), let img = tinted(pic, c) {
            list.append(Ghost(rect: at.insetBy(dx: 1, dy: 1), img: img, flip: flip, t: now))
            if list.count > Trail.keep { list.removeFirst() }
        }
        if !list.isEmpty || trails[c.id] != nil { trails[c.id] = list.isEmpty ? nil : list }
    }

    /// 殘影：越舊越淡（0.26 秒沒了），畫在站著的人前面、抓著的人後面；最新那張就是本人現在的位置，不畫
    private func drawTrails(_ now: CFTimeInterval, alive: Set<String>) {
        guard !trails.isEmpty || ghosts.contains(where: { !$0.isHidden }) else { return }
        var n = 0
        for id in Array(trails.keys) {
            let list = alive.contains(id) && pull == nil ? (trails[id] ?? []).filter { now - $0.t <= Trail.life } : []
            trails[id] = list.isEmpty ? nil : list
            for g in list.dropLast() {
                let k = 1 - (now - g.t) / Trail.life
                guard k > 0 else { continue }
                if n == ghosts.count {
                    let l = CALayer()
                    Self.setUp(l)
                    l.zPosition = 5
                    root.insertSublayer(l, below: talk)
                    ghosts.append(l)
                }
                put(ghosts[n], g.img, g.rect, flip: g.flip)
                ghosts[n].opacity = Float(0.5 * k * k)
                n += 1
            }
        }
        for l in ghosts[n...] { hide(l) }
    }

    /// 擺一張圖（r 是面板座標，y 往下；這層 y 往上）。flip＝-1 左右翻
    /// fade＝被吸走時淡多快（頭上的記號比身體先不見）
    private func put(_ l: CALayer, _ img: CGImage?, _ r: CGRect, flip: CGFloat = 1, fade: CGFloat = 1.15) {
        guard let img else { return hide(l) }
        if l.isHidden { l.isHidden = false }
        if (l.contents as AnyObject?) !== img { l.contents = img }
        let size = CGSize(width: r.width, height: r.height)
        var at = CGPoint(x: snap(r.minX) + size.width / 2, y: bounds.height - snap(r.minY) - size.height / 2)
        var k: CGFloat = 1, alpha: Float = 1
        if let pull {
            at.x += (pull.to.x - at.x) * pull.m
            at.y += (bounds.height - pull.to.y - at.y) * pull.m
            k = 1 - 0.7 * pull.m
            alpha = Float(max(0, 1 - pull.m * fade))
        }
        alpha *= Float(inside)
        if l.bounds.size != size { l.bounds = CGRect(origin: .zero, size: size) }
        if l.position != at { l.position = at }
        let sx = flip < 0 ? -k : k
        if l.transform.m11 != sx || l.transform.m22 != k { l.transform = sx == 1 && k == 1 ? CATransform3DIdentity : CATransform3DMakeScale(sx, k, 1) }
        if l.opacity != alpha { l.opacity = alpha }
    }

    private func px(_ v: CGFloat) -> CGFloat { (v * 2).rounded() / 2 }        // 對齊螢幕像素，格子邊不糊
    private func snap(_ v: CGFloat) -> CGFloat { (v * scale).rounded() / scale }

    // 一格圖描好 1 點深色外框（白色角色在亮的視窗上也看得到），照螢幕的倍數放大、不糊
    private func outline(_ img: NSImage) -> CGImage? {
        let key = ObjectIdentifier(img)
        if let hit = outlined[key] { return hit.1 }
        guard let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let w = img.size.width, h = img.size.height, k = scale
        guard w > 0, h > 0, let cs = CGColorSpace(name: CGColorSpace.sRGB),
              let shade = CGContext(data: nil, width: Int((w * k).rounded()), height: Int((h * k).rounded()), bitsPerComponent: 8, bytesPerRow: 0,
                                    space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let out = CGContext(data: nil, width: Int(((w + 2) * k).rounded()), height: Int(((h + 2) * k).rounded()), bitsPerComponent: 8, bytesPerRow: 0,
                                  space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        // 影子：圖的形狀塗成深色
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
        if outlined.count > 400 { outlined = [:] }
        outlined[key] = (img, done)
        return done
    }

    private func render<V: View>(_ v: V) -> CGImage? {
        let r = ImageRenderer(content: v)
        r.scale = scale
        return r.cgImage
    }

    private func badgeImage(_ mark: MateBadge.Mark) -> CGImage? {
        if let hit = badges[mark] { return hit }
        let img = render(MateBadge(mark: mark))
        badges[mark] = img
        return img
    }

    private func bunImage(_ blink: Bool) -> CGImage? {
        if let hit = buns[blink] { return hit }
        let img = render(Bunbun(awake: true, size: 30).drawn(blink: blink).frame(width: 30, height: 30))
        buns[blink] = img
        return img
    }

    private func bubbleImage(_ text: String) -> CGImage? {
        if let hit = bubbles[text] { return hit }
        // 沒有框：白字、外面一圈 1 點黑邊（黑字往八個方向各偏 1 點墊在底下）。Windows isle.css .bub 同一個樣子
        let word = { (c: Color) in
            Glyphs.text(text).font(.ui(.body, true)).foregroundStyle(c).lineLimit(1)
        }
        let img = render(ZStack {
            ForEach(0..<8, id: \.self) { i in
                let a = Double(i) * .pi / 4
                word(.black).offset(x: (cos(a) * 1).rounded(), y: (sin(a) * 1).rounded())
            }
            word(.white)
        }
            .fixedSize()
            .frame(height: 18)
            .padding(1))
        if bubbles.count > 512 { bubbles = [:] }
        bubbles[text] = img
        return img
    }
}

/// CrowdScreen 放進島的畫面裡（島的位置變了 SwiftUI 叫一次；角色走路、換格是 IslandController 每拍直接叫）
struct CrowdScreenView: NSViewRepresentable {
    let s: NotchState
    let g: IslandGeo
    func makeNSView(context: Context) -> CrowdScreen { CrowdScreen(s: s) }
    func updateNSView(_ v: CrowdScreen, context: Context) { v.update() }
}
