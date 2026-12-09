import AppKit
import SwiftUI

// 島兩邊走的角色那一層：每隻一個 CALayer，描好框的每格圖做一次存著，每一拍只改它在哪、朝哪、換哪張。
// 原本是 SwiftUI：走一步整排重排、每格圖每次都描四遍框，島自己就吃掉一顆核心的兩成。
// 位置、大小跟原本的 SwiftUI 一樣算（WalkingLayer.frame）；摸不摸得到也照那套，這層不接滑鼠
final class CrowdScreen: NSView {
    private let s: NotchState
    private let root = CALayer()
    private let talk = CALayer()                   // AI 說在做什麼的泡泡：在最上面
    private var parts: [String: Part] = [:]
    private var order: [String] = []
    private var scale: CGFloat = 2
    private var outlined: [ObjectIdentifier: (NSImage, CGImage)] = [:]   // 留著 NSImage：編號才不會被別張重用
    private var bubbles: [String: CGImage] = [:]
    private var badges: [Bool: CGImage] = [:]
    private var buns: [Bool: CGImage] = [:]
    private var pull: (m: CGFloat, to: CGPoint)?   // 這一次 update 裡：大家被吸往哪、吸了多少

    private final class Part {
        let sprite = CALayer(), badge = CALayer(), bubble = CALayer()
        var all: [CALayer] { [sprite, badge, bubble] }
    }

    init(s: NotchState) {
        self.s = s
        super.init(frame: .zero)
        layer = root
        wantsLayer = true
        Self.setUp(talk)
        root.addSublayer(talk)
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
        outlined = [:]; bubbles = [:]; badges = [:]; buns = [:]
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
        let alpha = Float(max(0, 1 - g.open * 4))
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        if root.opacity != alpha { root.opacity = alpha }
        guard alpha > 0 else { return }
        let crowd = s.crowd, art = s.art, now = Date(), t = now.timeIntervalSinceReferenceDate
        let bun = s.bunSize, resting = art.resting(at: now)
        let half = max(crowd.half, g.seen.width / 2) + Crowd.cover(g.seen)
        var seen = Set<String>()
        var list = crowd.walkers.filter { seen.insert($0.id).inserted }
        // 島剛換到這台螢幕：大家從島中間（躲在島後面）往外彈到原本的位置，近的先出來，衝過頭一點再回來
        let since = CACurrentMediaTime() - crowd.emergeAt
        if since < 0.6 {
            let rank = list.indices.sorted { abs(list[$0].x) < abs(list[$1].x) }
            for (n, i) in rank.enumerated() {
                let e = CGFloat(min(max((since - 0.045 * Double(n)) / 0.3, 0), 1)), c: CGFloat = 1.6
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

        for c in list {
            guard let p = parts[c.id] else { continue }
            guard WalkingLayer.shown(c, half: half, bun: bun) else { p.all.forEach(hide); continue }
            let f = WalkingLayer.frame(c, island: g.seen, bun: bun)
            let o = CGPoint(x: px(f.minX), y: px(f.minY)), dy: CGFloat = c.mode == .startle ? -5 : 0
            var badge: Bool?
            var badgeAt: (CGFloat, CGFloat) -> CGPoint = { _, _ in .zero }    // 記號圖多大 → 左上角在哪
            if c.mate {
                if let sheet = s.desk.sheets[c.mateID] {
                    // 身體（sheet.figure）對進 f 的底部中間，轉身照身體翻
                    let fig = sheet.figure, sz = sheet.size
                    let left = c.dir < 0 ? sz.width - fig.maxX : fig.minX
                    let img = sheet.frame(WalkingLayer.matePose(c), at: t)
                    put(p.sprite, outline(img), CGRect(x: o.x - left, y: o.y + f.height - fig.maxY - 1 + dy, width: sz.width + 2, height: sz.height + 2), flip: c.dir)
                    badge = !c.ai ? nil : c.state == .waiting ? true : c.mode == .cheer ? false : nil
                    badgeAt = { _, _ in CGPoint(x: o.x + (f.width - MateBadge.size.width) / 2, y: o.y + f.height - fig.height - MateBadge.size.height - 2 + dy) }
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
                badge = c.knight ? nil : c.state == .waiting ? true : c.mode == .cheer ? false : nil
                badgeAt = { w, h in CGPoint(x: o.x + (bun.width - w) / 2, y: o.y + f.height - h - bun.height - 2 + dy) }
            }
            if let b = badge, let img = badgeImage(b) {
                let w = CGFloat(img.width) / scale, h = CGFloat(img.height) / scale, at = badgeAt(w, h)
                put(p.badge, img, CGRect(x: at.x, y: at.y, width: w, height: h), fade: 2)
            } else {
                hide(p.badge)
            }
            if pull == nil, c.knight || c.id == "mate:user", let b = crowd.bubble { bubble(p.bubble, b, f, g) } else { hide(p.bubble) }
        }
        if pull == nil, let say = crowd.talk, let c = list.first(where: { $0.id == say.id }), WalkingLayer.shown(c, half: half, bun: bun) {
            bubble(talk, say.text, WalkingLayer.frame(c, island: g.seen, bun: bun), g)
        } else {
            hide(talk)
        }
    }

    // 換人、換順序：前面的畫在後面；每隻的泡泡在它自己上面，AI 說話的泡泡最上面
    private func reorder(_ ids: [String]) {
        for (id, p) in parts where !ids.contains(id) {
            p.all.forEach { $0.removeFromSuperlayer() }
            parts[id] = nil
        }
        var subs: [CALayer] = []
        for id in ids {
            let p = parts[id] ?? {
                let n = Part()
                n.all.forEach(Self.setUp)
                parts[id] = n
                return n
            }()
            subs += p.all
        }
        root.sublayers = subs + [talk]
        order = ids
    }

    // 小騎士旁邊的對話框，放在離島遠的那一邊；走到螢幕邊邊時換到另一邊
    private func bubble(_ l: CALayer, _ text: String, _ f: CGRect, _ g: IslandGeo) {
        var left = f.midX < g.seen.midX
        if left && f.minX - 164 < 2 { left = false } else if !left && f.maxX + 164 > bounds.width - 2 { left = true }
        guard let img = bubbleImage(text) else { return hide(l) }
        let w = CGFloat(img.width) / scale, h = CGFloat(img.height) / scale     // 四邊多留 1 點給外框
        let x0 = px(left ? f.minX - 164 : f.maxX + 4), y0 = px(max(f.minY + 2, g.island.minY + 7))   // 高的角色頂到螢幕外面時，泡泡不跟著出去
        let x = left ? x0 + 160 - (w - 2) : x0
        put(l, img, CGRect(x: x - 1, y: y0 - 1, width: w, height: h))
    }

    private func hide(_ l: CALayer) { if !l.isHidden { l.isHidden = true } }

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

    private func badgeImage(_ waiting: Bool) -> CGImage? {
        if let hit = badges[waiting] { return hit }
        let img = render(MateBadge(waiting: waiting))
        badges[waiting] = img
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
        let img = render(Text(text)
            .font(.system(size: 11, weight: .bold, design: .rounded))
            .foregroundStyle(.white)
            .lineLimit(1)
            .frame(maxWidth: 146)      // 不超過 160 點寬：靠螢幕邊時換邊才算得準
            .padding(.horizontal, 7)
            .frame(height: 18)
            .background(Capsule().fill(Critter.dark).overlay(Capsule().stroke(.white.opacity(0.5), lineWidth: 1)))
            .padding(1))
        if bubbles.count > 60 { bubbles = [:] }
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
