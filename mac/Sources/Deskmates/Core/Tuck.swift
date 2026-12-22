import AppKit
import QuartzCore

// 視窗關掉時不要一下子不見：拿它關掉那一刻的樣子（一張圖），從原本的地方縮回島上、在島底下淡掉
// （房間打開是從島長出來，這是反過來）。房間視窗（RoomWindow.close）、匯入角色（CharacterCreator）走這裡。
// 圖蓋在一塊點不到、蓋住整個螢幕的透明面板上，比島（mainMenu + 3）低一層，所以最後是鑽進島底下。

final class Tuck {
    static let shared = Tuck()
    weak var island: IslandController?
    private var panels: [NSPanel] = []

    /// 收回去的地方：島（浮球模式是球）；都沒有時螢幕上方中間
    func home(on screen: NSScreen?) -> CGRect {
        if let r = island?.homeRect, r.width > 1, r.height > 1 { return r }
        let s = (screen ?? NSScreen.main)?.frame ?? .zero
        return CGRect(x: s.midX - 90, y: s.maxY - 32, width: 180, height: 32)
    }

    /// contents：CALayer.contents 收的（CGImage、IOSurface）；from：圖在螢幕的哪；clip：只露出這塊（視窗的範圍，
    /// 鏡頭放大時圖比視窗大）；to：縮到哪（nil＝島）；corner：圓角（視窗的）；smooth: false＝像素圖放大不糊。
    /// 動畫完叫 done（IOSurface 記著在用的，這時才放）
    func run(_ contents: Any, from: CGRect, clip: CGRect? = nil, to: CGRect? = nil, corner: CGFloat = 0, smooth: Bool = true,
              done: (() -> Void)? = nil) {
        let shown = clip.map { from.intersection($0) } ?? from
        guard shown.width > 1, shown.height > 1,
              let scr = NSScreen.screens.max(by: { $0.frame.intersection(shown).width * $0.frame.intersection(shown).height
                                                    < $1.frame.intersection(shown).width * $1.frame.intersection(shown).height }) ?? NSScreen.main
        else { done?(); return }
        let end = to ?? home(on: scr)
        let p = NSPanel(contentRect: scr.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.floatOverIsland(level: Int(CGWindowLevelForKey(.mainMenuWindow)) + 2)
        p.isReleasedWhenClosed = false
        let v = NSView(frame: CGRect(origin: .zero, size: scr.frame.size))
        v.wantsLayer = true
        p.contentView = v
        guard let root = v.layer else { done?(); return }

        // 外面一層是露出來的那塊（裁掉視窗外面），裡面是整張圖；縮放、移動、淡掉都做在外面那層
        let box = CALayer(), pic = CALayer()
        box.frame = shown.offsetBy(dx: -scr.frame.minX, dy: -scr.frame.minY)
        box.masksToBounds = true
        box.cornerRadius = corner
        pic.frame = from.offsetBy(dx: -shown.minX, dy: -shown.minY)
        pic.contents = contents
        pic.contentsGravity = .resize
        pic.contentsScale = scr.backingScaleFactor
        if !smooth { pic.magnificationFilter = .nearest }
        pic.minificationFilter = .trilinear
        box.addSublayer(pic)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        root.addSublayer(box)
        CATransaction.commit()
        p.orderFrontRegardless()
        panels.append(p)

        // 縮到跟島差不多寬（不放大），中心對到島的中心
        let k = min(1, max(0.04, end.width * 0.9 / shown.width))
        let to = CGPoint(x: end.midX - scr.frame.minX, y: end.midY - scr.frame.minY)
        let reduce = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let time = reduce ? 0.18 : 0.34
        let finish = { [weak self, weak p] in
            p?.orderOut(nil)
            self?.panels.removeAll { $0 === p }
            done?()
        }
        CATransaction.begin()
        CATransaction.setCompletionBlock(finish)
        let ease = CAMediaTimingFunction(controlPoints: 0.5, 0, 0.75, 0.25)       // 越來越快，像被吸回去（打開那條反過來）
        if !reduce {
            let move = CABasicAnimation(keyPath: "position")
            move.fromValue = box.position
            move.toValue = to
            let size = CABasicAnimation(keyPath: "transform")
            size.fromValue = CATransform3DIdentity
            size.toValue = CATransform3DMakeScale(k, k, 1)
            for a in [move, size] { a.timingFunction = ease }
            let fade = CAKeyframeAnimation(keyPath: "opacity")
            fade.values = [1, 1, 0]
            fade.keyTimes = [0, 0.45, 1]
            let g = CAAnimationGroup()
            g.animations = [move, size, fade]
            g.duration = time
            box.add(g, forKey: "tuck")
        } else {
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = 1
            fade.toValue = 0
            fade.duration = time
            box.add(fade, forKey: "tuck")
        }
        CATransaction.setDisableActions(true)
        box.opacity = 0
        if !reduce { box.position = to; box.transform = CATransform3DMakeScale(k, k, 1) }
        CATransaction.commit()
    }

    /// 一般視窗的樣子：圓角的視窗底色、標題列那條，內容的圖貼在內容的地方（標題列的字和紅綠燈縮得很快，看不出來）
    static func framed(_ content: CGImage, window w: NSWindow) -> CGImage? {
        let frame = w.frame, inner = w.contentRect(forFrameRect: frame)
        let k = w.backingScaleFactor
        let W = Int((frame.width * k).rounded()), H = Int((frame.height * k).rounded())
        guard W > 0, H > 0, let cs = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: 0, space: cs,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.scaleBy(x: k, y: k)
        var bg = NSColor.windowBackgroundColor.cgColor
        w.effectiveAppearance.performAsCurrentDrawingAppearance { bg = NSColor.windowBackgroundColor.cgColor }
        ctx.setFillColor(bg)
        ctx.fill(CGRect(origin: .zero, size: frame.size))
        ctx.draw(content, in: CGRect(x: inner.minX - frame.minX, y: inner.minY - frame.minY, width: inner.width, height: inner.height))
        return ctx.makeImage()
    }
}
