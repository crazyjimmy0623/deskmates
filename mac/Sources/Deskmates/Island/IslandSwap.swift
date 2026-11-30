import AppKit
import ApplicationServices
import IOKit.ps
import SwiftUI
import UniformTypeIdentifiers
import Combine

/// 島換螢幕：這邊收起來、那邊長出來，中間沒有東西在螢幕之間跑。
/// 躲：島兩邊的小人先滑回島後面（CrowdScreen 照 Crowd.tuckAt 做）
/// → 蓋：在原地疊一塊一樣的黑（看不出來），等它真的上了畫面，才把真的島收掉、搬到新螢幕。
///   搬島很花時間（整個畫面重排），這時畫面上只有一塊不動的黑；等搬完、每一格又準時了才開始動，不然一動就頓
/// → 換：舊螢幕的黑往中間縮到不見，新螢幕的黑同時從一個點長出來、寬度彈一下、邊邊甩出幾顆小水珠；
///   最後一格直接換成真的島（不交叉淡換，淡換會有半透明的灰）。
/// 每台螢幕各一張透明視窗，視窗不動、只改形狀（搬視窗會頓），跟著螢幕更新的節拍畫
final class IslandSwap: NSObject {
    private enum Phase { case tuck, cover, calm, swap, done }
    static let tuck: CFTimeInterval = 0.1          // 小人躲回島後面要多久
    private var wins: [(NSPanel, CAShapeLayer)] = []
    private let from: CGRect
    private let to: () -> CGRect?
    private var link: CADisplayLink?
    private var phase = Phase.tuck
    private let fromPin: CGFloat
    private var toPin: CGFloat = 1
    // 這一段走了多久、過了幾格：一格最多算 1/40 秒（慢一格就慢一點，不跳一大段）
    private var phaseTime: CGFloat = 0, lastTick: CFTimeInterval = 0, frames = 0, steady = 0
    private var drips: [(side: CGFloat, v: CGPoint, r: CGFloat)] = []
    private var prepare: () -> Void = {}
    private var ready: () -> Bool = { true }
    private var landed: () -> Void = {}
    private var finish: () -> Void = {}
    private var ended = false
    private var log: [String] = []                  // 除錯（DESKMATES_FLIGHT）：每一格隔多久

    init(from: CGRect, level: Int, to: @escaping () -> CGRect?) {
        self.from = from
        self.to = to
        fromPin = Self.pin(from)
        super.init()
        // 更新最快的那台排第一個：節拍跟它走。只蓋螢幕上面那一段就夠
        for scr in NSScreen.screens.sorted(by: { $0.maximumFramesPerSecond > $1.maximumFramesPerSecond }) {
            let f = scr.frame, h = min(f.height, 640)
            let w = NSPanel(contentRect: NSRect(x: f.minX, y: f.maxY - h, width: f.width, height: h),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            w.level = NSWindow.Level(rawValue: level)
            w.collectionBehavior = [.canJoinAllSpaces, .transient, .fullScreenAuxiliary, .ignoresCycle]
            w.isOpaque = false
            w.backgroundColor = .clear
            w.hasShadow = false
            w.ignoresMouseEvents = true
            let v = NSView(frame: NSRect(x: 0, y: 0, width: f.width, height: h))
            v.wantsLayer = true
            let s = CAShapeLayer()
            s.fillColor = NSColor.black.cgColor
            s.actions = ["path": NSNull()]
            v.layer?.addSublayer(s)
            w.contentView = v
            wins.append((w, s))
        }
    }

    /// prepare＝把真的島收掉、搬到新螢幕（疊上去的黑上了畫面才叫）；ready＝新螢幕的島讀到了沒；landed＝長好了，真的島出來
    func run(prepare: @escaping () -> Void, ready: @escaping () -> Bool, landed: @escaping () -> Void, done: @escaping () -> Void) {
        self.prepare = prepare
        self.ready = ready
        self.landed = landed
        finish = done
        for (w, _) in wins { w.orderFrontRegardless() }      // 先空的：小人躲好了才蓋上黑
        guard let v = wins.first?.0.contentView else { prepare(); return end() }
        let l = v.displayLink(target: self, selector: #selector(frame(_:)))
        l.add(to: .main, forMode: .common)
        link = l
        // 螢幕中途拔掉、重排，節拍可能就不來了：最久 3 秒一定收掉（島不會卡在看不到）
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in self?.end() }
    }

    @objc private func frame(_ l: CADisplayLink) {
        let now = CACurrentMediaTime(), gap = lastTick > 0 ? now - lastTick : 0
        lastTick = now
        phaseTime += CGFloat(min(gap, 1.0 / 40))
        frames += 1
        if SelfTest.flight { log.append("\(phase):\(String(format: "%.1f", gap * 1000))") }
        let k = phaseTime
        switch phase {
        case .tuck:
            guard k >= CGFloat(Self.tuck) else { return }
            draw([Self.pill(from)])
            next(.cover)
        case .cover:
            guard frames >= 3 else { return }       // 疊上去的黑真的上了畫面，才收掉真的島
            prepare()
            if SelfTest.flight { log.append("prepare:\(String(format: "%.1f", (CACurrentMediaTime() - now) * 1000))") }
            next(.calm)
        case .calm:
            guard let target = to() else { return end() }
            // 搬完島後畫面還會忙幾格、新螢幕的島也要讀一下：等島讀到、連著三格都準時（或等太久）才開始
            steady = gap < (l.targetTimestamp - l.timestamp) * 1.5 ? steady + 1 : 0
            guard (ready() && steady >= 3) || k > 0.35 else { return }
            toPin = Self.pin(target)
            splash(target)
            next(.swap)
        case .swap:
            guard let target = to() else { return end() }
            var shapes: [CGPath] = []
            // 舊的：往中間縮成一個點再不見，越縮越快
            let e = min(k / 0.16, 1), s = 1 - e * e, ow = from.width * s
            if ow > 1 { shapes.append(Self.pill(from, w: ow, h: min(from.height * (0.6 + 0.4 * s), ow), pin: fromPin)) }
            // 新的：晚一點點開始（兩邊疊著），先冒出一個點，寬度用彈簧撐開、衝過頭一點再回來；窄的時候高一點、撐過頭時扁一點
            let t = k - 0.06
            if t > 0 {
                let W = target.width, H = target.height, grow = Self.smooth(t / 0.07)
                let w = max(W + Self.spring(H - W, 0, t, hz: 4.6, damp: 0.6), H)
                let h = H * min(max(pow(W / w, 0.3), 0.8), 1.2)
                let shape = CGMutablePath(), bw = w * grow, bh = h * grow, rad = min(bw, bh) / 2
                let y = target.minY + target.height * toPin - bh * toPin
                shape.addRoundedRect(in: CGRect(x: target.midX - bw / 2, y: y, width: bw, height: bh), cornerWidth: rad, cornerHeight: rad)
                for d in drips {                // 撐開的邊甩出幾顆小水珠：往下掉一點又被吸回去，邊飛邊變小
                    let r = d.r * pow(max(0, 1 - t / 0.26), 0.6)
                    guard r > 0.5, grow >= 1 else { continue }
                    let c = CGPoint(x: target.midX + d.side * (bw / 2 + r) + d.v.x * t, y: target.midY + d.v.y * t + 2600 * t * t / 2)
                    shape.addEllipse(in: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2))    // 跟島同一個方向畫的，疊到也不會挖洞
                }
                shapes.append(shape)
                if t >= 0.3 {
                    draw([Self.pill(target)])
                    landed()                    // 真的島出來；這塊再多蓋三格才收（真的島第一次畫出來可能晚一兩格，兩個都是全黑，疊著看不出來）
                    return next(.done)
                }
            }
            draw(shapes)
        case .done:
            if frames >= 3 { end() }
        }
    }

    private func next(_ ph: Phase) { phase = ph; phaseTime = 0; frames = 0; steady = 0; lastTick = CACurrentMediaTime() }

    /// 小水珠：兩邊各兩顆，大小、快慢不一樣（大小照島的面積）
    private func splash(_ target: CGRect) {
        let R = max(8, sqrt(target.width * target.height / .pi))
        let spec: [(size: CGFloat, out: CGFloat, down: CGFloat)] = [(0.154, 190, 130), (0.091, 310, 190), (0.126, 150, 100), (0.077, 270, 210)]
        drips = spec.enumerated().map { i, s in
            let side: CGFloat = i % 2 == 0 ? 1 : -1, j = CGFloat.random(in: 0.85...1.15)
            return (side, CGPoint(x: side * s.out * j, y: -s.down * j), R * s.size)
        }
    }

    /// 彈簧離終點多遠：從 x0、速度 v0 放開，t 秒後（hz 晃多快，damp 越大停越快）
    private static func spring(_ x0: CGFloat, _ v0: CGFloat, _ t: CGFloat, hz: CGFloat, damp: CGFloat) -> CGFloat {
        let w = 2 * .pi * hz, wd = w * sqrt(1 - damp * damp)
        return exp(-damp * w * t) * (x0 * cos(wd * t) + (v0 + damp * w * x0) / wd * sin(wd * t))
    }

    /// 0→1，兩頭都是慢慢的
    private static func smooth(_ x: CGFloat) -> CGFloat {
        let e = min(max(x, 0), 1)
        return e * e * (3 - 2 * e)
    }

    private func end() {
        guard !ended else { return }
        ended = true
        withExtendedLifetime(self) {      // 停掉節拍、外面把它放掉時，這一段還沒跑完
            link?.invalidate()
            link = nil
            for (w, _) in wins { w.orderOut(nil) }
            wins = []
            if SelfTest.flight { SelfTest.note("deskmates-flight.log", log.joined(separator: " ")) }
            let f = finish
            finish = {}
            f()
        }
    }

    /// 這塊貼著螢幕頂（瀏海那種）＝1：縮放時頂邊不動；浮著的膠囊＝0.5：從中間縮放
    private static func pin(_ r: CGRect) -> CGFloat {
        let c = CGPoint(x: r.midX, y: r.midY)
        guard let top = NSScreen.screens.first(where: { $0.frame.insetBy(dx: -2, dy: -2).contains(c) })?.frame.maxY else { return 0.5 }
        return r.maxY > top - 2 ? 1 : 0.5
    }

    /// 這塊縮放成 w×h 的膠囊
    private static func pill(_ r: CGRect, w: CGFloat, h: CGFloat, pin: CGFloat) -> CGPath {
        pill(CGRect(x: r.midX - w / 2, y: r.minY + r.height * pin - h * pin, width: w, height: h))
    }

    /// 膠囊（圓角是短邊的一半）
    private static func pill(_ r: CGRect) -> CGPath {
        let rad = min(r.height, r.width) / 2
        return CGPath(roundedRect: r, cornerWidth: rad, cornerHeight: rad, transform: nil)
    }

    /// 形狀用螢幕座標算（兩台螢幕各一塊），每台只畫落在自己身上的。圖層只開形狀那麼大（整張螢幕寬的圖層每格重畫很吃力）
    private func draw(_ paths: [CGPath]) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let boxes = paths.map { $0.boundingBoxOfPath.insetBy(dx: -3, dy: -3).integral }
        for (w, s) in wins {
            let area = CGRect(origin: .zero, size: w.frame.size)
            let mine = paths.indices.filter { boxes[$0].offsetBy(dx: -w.frame.minX, dy: -w.frame.minY).intersects(area) }
            guard !mine.isEmpty else { s.isHidden = true; continue }
            let box = mine.reduce(CGRect.null) { $0.union(boxes[$1]) }
            s.isHidden = false
            s.frame = box.offsetBy(dx: -w.frame.minX, dy: -w.frame.minY)
            let t = CGAffineTransform(translationX: -box.minX, y: -box.minY), all = CGMutablePath()
            for i in mine { all.addPath(paths[i], transform: t) }
            s.path = all
        }
        CATransaction.commit()
    }

    deinit {
        link?.invalidate()
        for (w, _) in wins { w.orderOut(nil) }
    }
}
