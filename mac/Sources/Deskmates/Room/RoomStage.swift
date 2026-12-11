import AppKit
import DeskArt
import DeskCore
import IOSurface
import SwiftUI

// 房間（島自己的引擎，開在自己的視窗裡，RoomWindow.swift）：房子沒有框、直接浮在黑底上，像桌上的小模型。
// 一直在動（只有看得到房子時；一秒幾張看 RoomPlayer）；捏合、滾輪放大（整數倍，像素不糊），拖曳移動，
// 點兩下角色鏡頭彈過去跟著他，點兩下空的地方退回來。名牌和泡泡是 SwiftUI 疊上去的，不畫進圖裡。
// 「編輯」像照片 app：工具列從下面滑上來，零件橫的一排大圖，半透明的零件跟著滑鼠，點下去放，按「完成」收起來。

/// 房子的畫面，換時段（小時、天氣變了）時舊的那張 1 秒淡掉。
/// 圖不經 SwiftUI：引擎畫在螢幕直接拿去用的那種記憶體上（RoomSurfaces），這裡只把它交給 RoomScreen 那一層。
/// （經 SwiftUI 的 Image 的話，每一張系統都要在 CPU 上轉一次顏色，整個畫面也跟著重排，比畫房子本身還貴）
/// 一秒幾張看有沒有人在用：抓著角色、蓋房子時跟螢幕一樣快（120、144，跟手）；滑鼠在視窗上 30；
/// 沒人看著（視窗透明、只剩房子站在桌面上）20；人離開電腦 8（蓋房子到一半走開也是）。跟著房間視窗所在螢幕的節拍畫（換螢幕自己跟上），不會一頓一頓
final class RoomPlayer: ObservableObject {
    static let fps = 60.0                 // 沒有視窗可以跟節拍時（不該發生）用計時器，一秒叫幾次
    var busy: () -> Bool = { false }      // 抓著角色、蓋房子中
    var watched = true                    // 滑鼠在房間視窗上（RoomWindow 每 0.2 秒說一次）
    var onResize: ((CGSize) -> Void)?     // 圖的大小變了（像素）：房間視窗要跟著重新包
    weak var host: NSWindow?              // 房間視窗：跟它所在螢幕的節拍
    /// 一秒想畫幾張（抓著、蓋房子時＝螢幕最快的那麼快）
    private var rate: Double { away ? 8 : busy() ? Double(host?.screen?.maximumFramesPerSecond ?? 60) : watched ? 30 : 20 }   // 離開時 8：引擎一張最多推 0.25 秒，漏一張也不會變慢動作
    /// 人離開電腦了（鍵盤滑鼠 90 秒沒動）；每拍現問，回來第一下就變快
    private var away: Bool { Activity.idleSeconds > 90 }
    private var link: CADisplayLink?
    private var linkRate = 0.0
    private var lastDraw = 0.0
    @Published private(set) var ready = false             // 第一張畫出來了
    private weak var screen: RoomScreen?                  // 圖顯示在哪一層
    private var last: RoomPicture?                        // 最後一張（那一層晚一點才出現時先給它）
    /// 名牌和泡泡在哪（不是 Published：角色一走每張都變，只讓名牌那一層跟著重畫，整個房間的畫面不用）
    private(set) var tags: [RoomTag] = []
    let tagBox = RoomTags()
    @Published private(set) var pixels: CGSize = .zero    // 圖多少像素
    private(set) var zoom = 2
    private var timer: Timer?
    private weak var room: DeskRoom?
    private var shown = false
    private var lastBeat = 0.0
    private var light: String?

    private static var clock: Double { CFAbsoluteTimeGetCurrent() }

    deinit { stop() }

    /// 圖要顯示在這一層
    func attach(_ v: RoomScreen) {
        guard screen !== v else { return }
        screen = v
        if let last { v.show(last) }
    }

    func detach(_ v: RoomScreen) {
        v.clear()
        if screen === v { screen = nil }
    }

    /// 房子的視窗出現了
    func appear(_ room: DeskRoom) {
        self.room = room
        shown = true
        lastBeat = Self.clock
        start()
    }

    func disappear() {
        shown = false
        stop()
    }

    /// 房間還有人在看（RoomWindow 開著時每 0.2 秒叫一次 readRoomFrame）
    func beat() {
        lastBeat = Self.clock
        if shown { start() }
    }

    /// 卡片收起來、換分頁
    func leave() {
        lastBeat = 0
        stop()
    }

    private func start() {
        guard timer == nil, link == nil, room != nil else { return }
        tick()
        if let w = host {
            let l = w.displayLink(target: LinkTarget(self), selector: #selector(LinkTarget.step))
            l.add(to: .main, forMode: .common)
            link = l
            linkRate = 0
            pace()
        } else {
            let t = Timer(timeInterval: 1 / Self.fps, repeats: true) { [weak self] _ in self?.tick() }
            RunLoop.main.add(t, forMode: .common)
            timer = t
        }
    }

    private func stop() {
        timer?.invalidate()
        timer = nil
        link?.invalidate()
        link = nil
    }

    /// 節拍要多快（開始抓角色的下一拍就變快，放開就變慢）
    private func pace() {
        guard let link else { return }
        let r = rate
        guard r != linkRate else { return }
        linkRate = r
        let f = Float(r)
        link.preferredFrameRateRange = CAFrameRateRange(minimum: min(f, 30), maximum: f, preferred: f)
    }

    /// CADisplayLink 會抓住叫它的東西，中間隔一層，房間收掉時 RoomPlayer 才放得掉
    private final class LinkTarget: NSObject {
        weak var player: RoomPlayer?
        init(_ p: RoomPlayer) { player = p }
        @objc func step(_ l: CADisplayLink) {
            guard let player else { return l.invalidate() }
            player.tick()
        }
    }

    /// 畫一張（上一張還沒畫完就跳過這一拍）
    func tick() {
        let now = Self.clock
        guard shown, now - lastBeat < 1.5, let room else { return stop() }
        pace()
        guard now - lastDraw >= 0.75 / rate else { return }      // 還沒到下一張的時間（節拍會照螢幕取整，留寬一點，不會隔一拍才畫）
        lastDraw = now
        room.frame { [weak self] f in self?.show(f) }
    }

    private func show(_ f: DeskRoom.Frame) {
        let size = CGSize(width: f.width, height: f.height)
        let relit = last != nil && light != nil && light != f.light && size == pixels
        light = f.light
        if f.zoom != zoom { objectWillChange.send(); zoom = f.zoom }
        if size != pixels { pixels = size; screen?.endFade(); onResize?(size) }
        if let p = f.picture {
            if relit { screen?.crossfade() }      // 現在這張留在上面淡掉，新的在下面
            screen?.show(p)
            last = p
            if !ready { ready = true }
        }
        if f.tags != tags { tags = f.tags; tagBox.set(f.tags) }
    }
}

/// 房子那張圖的那一層：圖直接是它的內容（引擎給的那塊記憶體，螢幕拿去就用，不複製、不轉顏色）。
/// 四邊淡掉：飄到邊上的光點不會被切成一條直線（房子浮在黑底上，看得到圖的邊就破功）。
/// 放大時一格還是一格（不糊）。滑鼠不歸它管（穿過去，給 SwiftUI 的手勢）
final class RoomScreen: NSView {
    private let zoomer = CALayer(), inner = CALayer(), pic = CALayer(), old = CALayer()      // zoomer：換一級大小時縮放的那一層（step）
    private let fadeX = CAGradientLayer(), fadeY = CAGradientLayer()
    private var surface: IOSurface?        // 現在顯示的那塊：算在用，引擎不會寫它
    private var fading = 0

    override init(frame: NSRect) {
        super.init(frame: frame)
        let root = CALayer()
        layer = root
        wantsLayer = true
        let clear = CGColor(gray: 0, alpha: 0), solid = CGColor(gray: 0, alpha: 1)
        fadeX.colors = [clear, solid, solid, clear]
        fadeX.locations = [0, 0.05, 0.95, 1]
        fadeX.startPoint = CGPoint(x: 0, y: 0.5); fadeX.endPoint = CGPoint(x: 1, y: 0.5)
        fadeY.colors = [clear, solid, solid, clear]             // 從上到下（這裡 y 往上，所以從 1 到 0）
        fadeY.locations = [0, 0.05, 0.98, 1]
        fadeY.startPoint = CGPoint(x: 0.5, y: 1); fadeY.endPoint = CGPoint(x: 0.5, y: 0)
        zoomer.mask = fadeX
        inner.mask = fadeY
        root.addSublayer(zoomer)
        zoomer.addSublayer(inner)
        for l in [pic, old] {
            l.contentsGravity = .resize
            l.magnificationFilter = .nearest
            l.minificationFilter = .nearest
            inner.addSublayer(l)
        }
        old.opacity = 0
    }

    required init?(coder: NSCoder) { fatalError() }

    deinit { surface?.decrementUseCount() }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func setFrameSize(_ s: NSSize) { super.setFrameSize(s); place() }
    override func layout() { super.layout(); place() }
    private func place() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        zoomer.bounds = bounds
        zoomer.position = CGPoint(x: bounds.midX, y: bounds.midY)
        for l in [inner, pic, old, fadeX, fadeY] { l.frame = bounds }
        CATransaction.commit()
    }

    /// 房子換一級大小：這一層已經是新的大小，先照原本看起來的大小畫（ratio＝原本 ÷ 新的），0.3 秒變到新的，以中間為準。
    /// 上一段還沒變完就從它現在的樣子接著變。動畫是圖層自己跑的，跟新的大小同一次送出去，不會先跳一下
    func step(_ ratio: CGFloat) {
        let now = (zoomer.presentation()?.value(forKeyPath: "transform.scale") as? NSNumber).map { CGFloat($0.doubleValue) } ?? 1
        let from = now * ratio
        guard from > 0.2, from < 5, abs(from - 1) > 0.005 else { return }
        let a = CABasicAnimation(keyPath: "transform.scale")
        a.fromValue = from
        a.toValue = 1
        a.duration = EngineRoomView.stepTime
        a.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.3, 1)      // EngineRoomView.stepCurve 是同一條（名牌用）
        zoomer.add(a, forKey: "step")
    }

    func show(_ p: RoomPicture) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if let s = p.surface {
            s.incrementUseCount()
            pic.contents = s
            surface?.decrementUseCount()
            surface = s
        } else if let i = p.image {
            pic.contents = i
            surface?.decrementUseCount()
            surface = nil
        }
        CATransaction.commit()
    }

    /// 換時段：現在這張複製一份留在上面，1 秒淡掉（原本那塊記憶體引擎會再拿去畫）
    func crossfade() {
        guard let keep: Any = surface.flatMap({ RoomSurfaces.image($0) }) ?? (surface == nil ? pic.contents : nil) else { return }
        fading += 1
        let mine = fading
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        CATransaction.setCompletionBlock { [weak self] in if let self, self.fading == mine { self.old.contents = nil } }
        old.contents = keep
        let a = CABasicAnimation(keyPath: "opacity")
        a.fromValue = 1
        a.toValue = 0
        a.duration = 1
        a.timingFunction = CAMediaTimingFunction(name: .linear)
        old.add(a, forKey: "fade")
        CATransaction.commit()
    }

    func endFade() {
        fading += 1
        old.removeAllAnimations()
        old.contents = nil
    }

    /// 這一層不用了：放掉手上那塊
    func clear() {
        endFade()
        pic.contents = nil
        surface?.decrementUseCount()
        surface = nil
    }
}

/// RoomScreen 放進 SwiftUI 的畫面裡（SwiftUI 只管它多大、在哪；圖是 RoomPlayer 直接給的，換圖不會讓畫面重排）
private struct RoomScreenView: NSViewRepresentable {
    let player: RoomPlayer
    let unit: CGFloat           // 一格在畫面上幾點：變了＝換一級，這一層自己銜接（RoomScreen.step）
    let eased: Bool
    final class Coordinator { weak var player: RoomPlayer?; var unit: CGFloat = 0 }
    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeNSView(context: Context) -> RoomScreen {
        let v = RoomScreen(frame: .zero)
        context.coordinator.player = player
        player.attach(v)
        return v
    }
    func updateNSView(_ v: RoomScreen, context: Context) {
        let c = context.coordinator
        if eased, c.unit > 0, unit > 0, c.unit != unit { v.step(c.unit / unit) }
        c.unit = unit
    }
    static func dismantleNSView(_ v: RoomScreen, coordinator: Coordinator) {
        if let p = coordinator.player { p.detach(v) } else { v.clear() }
    }
}

/// 名牌和泡泡的位置（RoomPlayer.tagBox），只有名牌那一層看它
final class RoomTags: ObservableObject {
    @Published private(set) var list: [RoomTag] = []
    /// 有泡泡正在出來、換字或收掉：這段時間名牌那層跟著螢幕更新重畫
    @Published private(set) var popping = false
    /// 每個角色頭上那顆泡泡（收掉的會多留一下，淡出去）
    private(set) var lines: [String: BubbleLine] = [:]
    private var until = 0.0

    func set(_ tags: [RoomTag]) {
        let now = CACurrentMediaTime()
        var keep: [String: BubbleLine] = [:]
        for t in tags {
            let old = lines[t.id]
            if let text = t.bubble {
                if var l = old, l.gone == nil {
                    if l.text != text { l.change(text, now) }
                    if l.kind != t.bubbleKind { l.tint(t.bubbleKind, now) }
                    keep[t.id] = l
                } else {
                    keep[t.id] = BubbleLine(text, kind: t.bubbleKind, now)
                }
            } else if var l = old, now - (l.gone ?? now) < BubbleLine.outTime {
                if l.gone == nil { l.close(now) }
                keep[t.id] = l
            }
        }
        lines = keep
        list = tags
        let end = keep.values.map(\.settled).max() ?? 0
        guard end > now else { return }
        until = end
        if !popping { popping = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + (end - now) + 0.05) { [weak self] in
            guard let self, self.until == end else { return }
            self.lines = self.lines.filter { $0.value.gone == nil }
            self.popping = false
        }
    }
}

/// 一顆泡泡：字是什麼、每個字什麼時候彈出來。
/// 跟《怪物食光》的對話一樣：字一個接一個出來，每個字從小彈到比原本大一點再回來。
struct BubbleLine {
    static let charTime = 0.25, stagger = 0.025     // 一個字彈多久、跟下一個字差多久
    static let popTime = 0.2, lead = 0.06           // 泡泡自己彈多久、字晚泡泡多久出來
    static let sizeTime = 0.3                       // 框從舊的寬度（和顏色）換到新的要多久
    static let outTime = 0.3, charOut = 0.12      // 收掉：整顆多久、一個字縮掉多久
    static let font = NSFont.systemFont(ofSize: 11, weight: .medium)

    private(set) var text: String
    private(set) var kind: String
    private(set) var kindFrom: String
    private(set) var chars: [Character]
    private(set) var born: [Double]
    private(set) var width: Double          // 這句話多寬
    private(set) var widthFrom: Double      // 換句之前框多寬
    private(set) var sized: Double          // 什麼時候開始換寬度
    private(set) var tinted: Double         // 什麼時候開始換顏色
    let shown: Double
    private(set) var gone: Double?

    init(_ text: String, kind: String, _ now: Double) {
        self.text = text; self.kind = kind; kindFrom = kind; shown = now
        chars = Array(text)
        let step = Self.step(chars.count)
        born = chars.indices.map { now + Self.lead + Double($0) * step }
        width = Self.measure(text); widthFrom = 0; sized = now; tinted = now - Self.sizeTime      // 從一顆小圓長到整句寬
    }

    static func measure(_ text: String) -> Double {
        Double(ceil((text as NSString).size(withAttributes: [.font: font]).width))
    }

    /// 換一句：開頭一樣的字留著不動，後面不一樣的才重新彈出來（「思考中.」多一個點只彈那個點）
    mutating func change(_ new: String, _ now: Double) {
        let next = Array(new)
        var same = 0
        while same < min(chars.count, next.count), chars[same] == next[same] { same += 1 }
        let step = Self.step(next.count - same)
        born = Array(born.prefix(same)) + (same..<next.count).map { now + Double($0 - same) * step }
        widthFrom = wide(now); width = Self.measure(new); sized = now      // 從現在的寬度接過去（上一次還沒換完也不會跳）
        chars = next; text = new
    }

    /// 收掉：字從最後一個往前縮掉，框跟著收窄，最後整顆淡出
    mutating func close(_ now: Double) {
        gone = now
        widthFrom = wide(now); width = 0; sized = now
    }

    /// 收掉時第 i 個字什麼時候開始縮（最後一個字先走，整句在框收完前走完）
    private func leaves(_ i: Int, _ gone: Double) -> Double {
        let n = chars.count
        let step = n > 1 ? min(Self.stagger, (Self.outTime - Self.charOut) * 0.6 / Double(n - 1)) : 0
        return gone + Double(n - 1 - i) * step
    }

    /// 換顏色（等你批准是黃的、完成是綠的）
    mutating func tint(_ new: String, _ now: Double) {
        kindFrom = kind; kind = new; tinted = now
    }

    /// 框現在該留多寬給字：很快過去、過頭一點點再回來
    func wide(_ now: Double) -> Double {
        let t = min(1, max(0, (now - sized) / Self.sizeTime)), u = t - 1
        return max(0, widthFrom + (width - widthFrom) * (1 + 2.2 * u * u * u + 1.2 * u * u))
    }

    /// 新顏色蓋上去幾成
    func tintMix(_ now: Double) -> Double {
        let t = min(1, max(0, (now - tinted) / Self.sizeTime))
        return t * t * (3 - 2 * t)
    }

    /// 字很多時錯開得密一點，整句最多半秒出完
    private static func step(_ n: Int) -> Double { n > 1 ? min(stagger, 0.5 / Double(n)) : 0 }

    /// 什麼時候就不用再動了
    var settled: Double {
        if let gone { return gone + Self.outTime }
        return max(shown + Self.popTime, (born.last ?? 0) + Self.charTime, sized + Self.sizeTime, tinted + Self.sizeTime)
    }

    /// 從 from 倍很快彈到 peak 倍，再慢慢回到 1（怪物食光的 EaseOutElasticScale）
    static func bounce(_ t: Double, from: Double, peak: Double) -> Double {
        let t = min(1, max(0, t))
        if t < 0.4 { return from + (peak - from) * (1 - pow(1 - t / 0.4, 3)) }
        return peak + (1 - peak) * (1 - pow(1 - (t - 0.4) / 0.6, 2))
    }

    /// 第 i 個字現在多大、多透明
    func char(_ i: Int, _ now: Double) -> (scale: Double, alpha: Double) {
        let t = (now - born[i]) / Self.charTime
        var s = Self.bounce(t, from: 0.5, peak: 1.3), a = min(1, max(0, t * 3))
        if let gone {
            let o = min(1, max(0, (now - leaves(i, gone)) / Self.charOut))
            s *= 1 - 0.5 * o * o; a *= 1 - o
        }
        return (s, a)
    }

    /// 整顆泡泡現在多大、多透明（出來時彈一下，收掉時縮一點淡出去）
    func whole(_ now: Double) -> (scale: Double, alpha: Double) {
        let t = (now - shown) / Self.popTime
        var s = Self.bounce(t, from: 0.6, peak: 1.1), a = min(1, max(0, t * 3))
        if let gone {      // 框收窄的時候還在，後半段才縮一點、淡掉
            let o = min(1, max(0, ((now - gone) / Self.outTime - 0.45) / 0.55))
            s *= 1 - 0.25 * o * o; a *= 1 - o * o
        }
        return (s, a)
    }
}

/// 名牌和泡泡那一層：角色走動時只有這層重畫
private struct RoomTagLayer: View {
    @ObservedObject var tags: RoomTags
    let place: (Double, Double) -> CGPoint      // 圖上的一點在卡片的哪裡
    let box: CGSize
    let stageH: CGFloat

    var body: some View {
        TimelineView(.animation(paused: !tags.popping)) { _ in layer(CACurrentMediaTime()) }
    }

    private func layer(_ now: Double) -> some View {
        ZStack(alignment: .topLeading) {
            ForEach(tags.list, id: \.id) { t in
                let foot = place(t.x, t.bottom), head = place(t.x, t.top)
                if foot.x > -40 && foot.x < box.width + 40 && foot.y > 0 && head.y < stageH + 20 {
                    nameTag(t).position(x: foot.x, y: foot.y + 9)
                    if let l = tags.lines[t.id] { bubble(l, now).position(x: head.x, y: head.y - 10) }
                }
            }
        }
        .frame(width: box.width, height: box.height, alignment: .topLeading)
        .allowsHitTesting(false)
    }

    private func nameTag(_ t: RoomTag) -> some View {
        Text(t.name)
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(.white.opacity(t.user ? 1 : 0.85))
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 7)
            .padding(.vertical, 2.5)
            .background(.ultraThinMaterial, in: Capsule())
            .environment(\.colorScheme, .dark)
            .opacity(t.alpha)       // 跟著角色淡進淡出
    }

    private func bubble(_ l: BubbleLine, _ now: Double) -> some View {
        let w = l.whole(now), still = l.gone == nil && now >= l.settled
        // 沒有框：白字（等你＝黃、做完＝綠）外面一圈 1 點黑邊：黑字往八個方向各偏 1 點墊在底下。島邊（CrowdScreen）、Windows 同一個樣子
        let base = words(l, now, still: still)
            .font(.system(size: 12, weight: .bold))
            .lineLimit(1)
            .fixedSize()
        return ZStack(alignment: .leading) {
            ForEach(0..<8, id: \.self) { i in
                let a = Double(i) * .pi / 4
                base.foregroundStyle(.black).offset(x: cos(a).rounded(), y: sin(a).rounded())
            }
            base.foregroundStyle(Self.tint(l.kindFrom))
            base.foregroundStyle(Self.tint(l.kind)).opacity(l.tintMix(now))     // 換顏色 0.3 秒
        }
            .frame(width: still ? nil : l.wide(now), alignment: .leading)      // 換寬度的時候字靠左，超出去的先切掉
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .clipShape(Rectangle())
            .scaleEffect(w.scale, anchor: .bottom)      // 從頭上長出來
            .opacity(w.alpha)
    }

    private static func tint(_ kind: String) -> Color {
        kind == "alert" ? Palette.yellow : kind == "success" ? Palette.green : .white
    }

    /// 泡泡裡的字：還在彈的時候一個字一個字畫，都停了就是平常的一行字
    @ViewBuilder private func words(_ l: BubbleLine, _ now: Double, still: Bool) -> some View {
        if still || (l.gone == nil && now >= (l.born.last ?? 0) + BubbleLine.charTime) {
            Text(l.text)
        } else {
            HStack(spacing: 0) {
                ForEach(Array(l.chars.enumerated()), id: \.offset) { i, ch in
                    let c = l.char(i, now)
                    Text(String(ch)).scaleEffect(c.scale).opacity(c.alpha)
                }
            }
        }
    }
}

/// 房間分頁的鏡頭：放大幾倍、移到哪、跟著誰（只裝命令列工具時不能用 @State，放這裡）
final class RoomCamera: ObservableObject {
    @Published var scale: CGFloat = 1
    @Published var offset: CGSize = .zero
    @Published var follow: String?
    // 手勢進行中的狀態，不用重畫
    var pinchFrom: (scale: CGFloat, offset: CGSize, at: CGPoint)?
    var dragFrom: CGSize?
    var panned = false
    var carrying: String?        // 抓著哪個角色（拖曳中）
    var pointer: CGPoint?
    var box: CGSize = .zero
    var monitor: Any?
    // 換一級大小時名牌的銜接（EngineRoomView.tagGrow）：記住的那一級、這一段從多大開始、什麼時候開始
    var stepUnit: CGFloat = 0
    var stepFrom: CGFloat = 1
    var stepAt = Date.distantPast
    @Published var stepping = false
}

/// 零件、藍圖的小圖（引擎畫，一格一像素）
final class RoomThumbs: ObservableObject {
    @Published private(set) var images: [String: NSImage] = [:]
    private var asking: Set<String> = []

    func image(_ id: String, room: DeskRoom) -> NSImage? {
        if let i = images[id] { return i }
        guard !asking.contains(id) else { return nil }
        asking.insert(id)
        room.icon(id) { [weak self] cg in
            guard let self else { return }
            self.asking.remove(id)
            if let cg { self.images[id] = NSImage(cgImage: cg, size: CGSize(width: cg.width, height: cg.height)) }
        }
        return nil
    }
}

struct EngineRoomView: View {
    static let editBarH: CGFloat = 132
    static let maxScale: CGFloat = 4
    @ObservedObject var desk: DeskmatesLink
    @ObservedObject var ui: RoomUI
    @ObservedObject var player: RoomPlayer
    @ObservedObject var thumbs: RoomThumbs
    let room: DeskRoom
    @ObservedObject var cam: RoomCamera
    private var scale: CGFloat { get { cam.scale } nonmutating set { cam.scale = newValue } }
    private var offset: CGSize { get { cam.offset } nonmutating set { cam.offset = newValue } }
    private var pinchFrom: (scale: CGFloat, offset: CGSize, at: CGPoint)? { get { cam.pinchFrom } nonmutating set { cam.pinchFrom = newValue } }
    private var dragFrom: CGSize? { get { cam.dragFrom } nonmutating set { cam.dragFrom = newValue } }
    private var panned: Bool { get { cam.panned } nonmutating set { cam.panned = newValue } }
    private var follow: String? { get { cam.follow } nonmutating set { cam.follow = newValue } }
    private var pointer: CGPoint? { get { cam.pointer } nonmutating set { cam.pointer = newValue } }
    private var box: CGSize { get { cam.box } nonmutating set { cam.box = newValue } }
    private var monitor: Any? { get { cam.monitor } nonmutating set { cam.monitor = newValue } }

    private var dpr: CGFloat { CGFloat(room.dpr) }
    private var editing: Bool { desk.build?.editing == true }
    /// 圖多少像素（還沒畫出第一張時用引擎說的大小）
    private var pixels: CGSize {
        player.pixels == .zero ? (desk.roomSize.map { CGSize(width: $0.width * dpr, height: $0.height * dpr) } ?? .zero) : player.pixels
    }
    /// 一格畫幾個螢幕像素：RoomWindow 照視窗大小決定（引擎最多畫到 4；視窗比那樣還大時這裡再整格放大，不糊，房子四周不會空一大圈）
    private var level: CGFloat { CGFloat(ui.level > 0 ? ui.level : max(1, player.zoom)) }
    /// 圖的一個像素在畫面上幾點（鏡頭放大之前）。引擎的圖可能還是上一級的（晚一兩張才到），照它自己的倍數換算，房子大小只跟著 level 變
    private var ppx: CGFloat { level / CGFloat(max(1, player.zoom)) / dpr }
    /// 圖的一格在畫面上幾點（鏡頭放大之前）：只在換級時變
    private var unit: CGFloat { level / dpr }
    /// 換級時要不要銜接：從島下面長出來時、第一張還沒畫出來時不做
    private var stepEased: Bool { player.ready && !RoomWindow.shared.isGrowing }
    static let stepTime = 0.3
    /// 換級那 0.3 秒的曲線 cubic-bezier(0.2, 0.9, 0.3, 1)：時間過了幾成 → 變了幾成（房子的圖層動畫 RoomScreen.step 是同一條）
    static func stepCurve(_ t: Double) -> CGFloat {
        let t = min(1, max(0, t))
        func b(_ s: Double, _ p1: Double, _ p2: Double) -> Double { 3 * (1 - s) * (1 - s) * s * p1 + 3 * (1 - s) * s * s * p2 + s * s * s }
        var lo = 0.0, hi = 1.0
        for _ in 0..<24 { let m = (lo + hi) / 2; if b(m, 0.2, 0.3) < t { lo = m } else { hi = m } }
        return CGFloat(b((lo + hi) / 2, 0.9, 1))
    }
    /// 名牌這一刻離房子中間的距離要乘多少：換一級後的 0.3 秒從原本的位置變過去，跟房子那張圖一起
    private func tagGrow(_ now: Date) -> CGFloat {
        guard stepEased else { return 1 }
        let t = now.timeIntervalSince(cam.stepAt) / Self.stepTime
        let running = t < 1 ? 1 + (cam.stepFrom - 1) * (1 - Self.stepCurve(t)) : 1
        // 這一張才換級、還沒記下來（stepped 晚一步）：先照原本的大小，不會先跳到新的位置
        if cam.stepUnit > 0, cam.stepUnit != unit { return running * cam.stepUnit / unit }
        return running
    }
    /// 換了一級：記下名牌從多大開始變（上一段還沒變完就接著）
    private func stepped(to new: CGFloat) {
        let now = Date()
        let from = cam.stepUnit > 0 ? tagGrow(now) : 1
        cam.stepUnit = new
        guard abs(from - 1) > 0.005 else { return }
        cam.stepFrom = from
        cam.stepAt = now
        cam.stepping = true
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.stepTime + 0.05) { if cam.stepAt == now { cam.stepping = false } }
    }
    /// 房子幾點大（鏡頭放大之前）
    private var pic: CGSize { CGSize(width: pixels.width * ppx, height: pixels.height * ppx) }
    /// 看得到房子的那塊（編輯時下面讓給工具列）
    private var stage: CGSize { CGSize(width: box.width, height: max(0, box.height - (editing ? Self.editBarH : 0))) }

    var body: some View {
        GeometryReader { geo in
            let _ = cam.box = geo.size
            ZStack(alignment: .topLeading) {
                house
                // 換一級：房子那張圖自己銜接（RoomScreen.step）；名牌照同一條曲線跟著，從原本的位置變過去（變的那 0.3 秒每張重算）
                TimelineView(.animation(paused: !cam.stepping)) { t in tagLayer(grow: tagGrow(t.date)) }
                controls
                if let b = desk.build, b.editing {
                    VStack(spacing: 0) {
                        Spacer(minLength: 0)
                        editBar(b)
                    }
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .onChange(of: geo.size) { _, _ in
                settle(animated: false)
                followAlong(player.tags)      // 視窗變大變小、房子跟著換倍數：跟著的那個人留在中間
            }
        }
        .clipped()
        .animation(.spring(response: 0.38, dampingFraction: 0.86), value: editing)
        .onAppear {
            cam.stepUnit = unit
            player.appear(room)
            installScrollMonitor()
        }
        .onDisappear {
            player.disappear()
            if let m = monitor { NSEvent.removeMonitor(m); monitor = nil }
            ui.confirm = nil
        }
        .onReceive(player.tagBox.$list.removeDuplicates()) { tags in followAlong(tags) }
        .onChange(of: unit) { _, new in stepped(to: new) }
        .onChange(of: editing) { _, on in
            if on { follow = nil }
            settle(animated: true)
        }
        // 引擎換了架子（從房子裡拿起家具、選了方塊）：工具列跟著過去
        .onChange(of: desk.build?.tab) { _, t in
            guard let t, let b = desk.build, t != ui.shelf, ui.shelf != "house" else { return }
            if Self.buildShelves.contains(t) || Self.buildShelves.contains(ui.shelf) || b.tool != nil { ui.shelf = t }
        }
    }

    // ---- 房子 ----

    /// 房子中心在卡片的哪裡（對齊螢幕像素，不糊）
    private var center: CGPoint {
        let x = stage.width / 2 + offset.width, y = stage.height / 2 + offset.height
        return CGPoint(x: (x * dpr).rounded() / dpr, y: (y * dpr).rounded() / dpr)
    }

    private var house: some View {
        let w = pic.width * scale, h = pic.height * scale
        return ZStack {
            // 圖（邊淡掉、換時段的淡出都在 RoomScreen 那一層自己做）
            RoomScreenView(player: player, unit: unit, eased: stepEased)
                .frame(width: max(w, 1), height: max(h, 1))
                .allowsHitTesting(false)
            if !player.ready {
                Text(L("房間出來中…", "Setting up the room…")).font(.system(size: 13, design: .rounded)).foregroundStyle(.white.opacity(0.4))
            }
        }
        .frame(width: max(w, 1), height: max(h, 1))
        .position(center)
        .frame(width: box.width, height: box.height, alignment: .topLeading)
        .contentShape(Rectangle())
        .onContinuousHover { phase in
            switch phase {
            case .active(let p):
                pointer = p
                point(at: p)
                guard editing else { return }
                if let f = fraction(p), p.y < stage.height { desk.buildHover(x: f.x, y: f.y, shift: NSEvent.modifierFlags.contains(.shift)) } else { desk.buildLeave() }
            case .ended:
                pointer = nil
                if !held { arrow() }
                if editing { desk.buildLeave() }
            }
        }
        .gesture(dragOrClick)
        .simultaneousGesture(pinch)
        .simultaneousGesture(SpatialTapGesture(count: 2).onEnded { v in if !editing { doubleClick(v.location) } })
    }

    /// 卡片上的一點落在房子圖的哪裡（0…1），在圖外面＝nil
    private func fraction(_ p: CGPoint) -> CGPoint? {
        guard pic.width > 0, pic.height > 0 else { return nil }
        let c = center
        let fx = ((p.x - c.x) / scale + pic.width / 2) / pic.width
        let fy = ((p.y - c.y) / scale + pic.height / 2) / pic.height
        guard (0...1).contains(fx), (0...1).contains(fy) else { return nil }
        return CGPoint(x: fx, y: fy)
    }

    /// 同上，但在圖外面就貼到邊上（抓著角色拖出去時用）
    private func anywhere(_ p: CGPoint) -> (x: Double, y: Double) {
        guard pic.width > 0, pic.height > 0 else { return (0.5, 0.5) }
        let c = center
        let fx = ((p.x - c.x) / scale + pic.width / 2) / pic.width
        let fy = ((p.y - c.y) / scale + pic.height / 2) / pic.height
        return (Double(min(1, max(0, fx))), Double(min(1, max(0, fy))))
    }

    /// 圖上的一點（像素）現在在卡片的哪裡
    private func onCard(_ x: Double, _ y: Double) -> CGPoint {
        let c = center
        return CGPoint(x: c.x + (CGFloat(x) * ppx - pic.width / 2) * scale, y: c.y + (CGFloat(y) * ppx - pic.height / 2) * scale)
    }

    // ---- 手勢 ----

    /// 游標：拖著（移動畫面、抓著角色）是握住的手，指到抓得起來的角色是張開的手
    /// 正拖著（滑鼠還按著；拖曳被系統中斷時 dragFrom 會留著，所以也看按鍵）
    private var held: Bool { dragFrom != nil && panned && NSEvent.pressedMouseButtons & 1 != 0 }
    private func point(at p: CGPoint) {
        if held { NSCursor.closedHand.set(); ui.hand = true }
        else if !editing, hit(p) != nil { NSCursor.openHand.set(); ui.hand = true }
        else { arrow() }
    }
    /// 還給箭頭：只在游標是我們換成手的時候。每次滑鼠動都設箭頭的話，會把系統在視窗邊緣給的縮放箭頭蓋掉
    private func arrow() {
        guard ui.hand else { return }
        ui.hand = false
        NSCursor.arrow.set()
    }

    // 拖一段＝移動；沒怎麼動就放開＝點一下（編輯時放零件、拆東西）
    private var dragOrClick: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { v in
                if dragFrom == nil { dragFrom = offset; panned = false }
                if !panned && hypot(v.translation.width, v.translation.height) > 4 {
                    panned = true; follow = nil
                    // 從角色身上開始拖＝把他抓起來（不是移動畫面）
                    if !editing, let t = hit(v.startLocation) { cam.carrying = t.id; let f = anywhere(v.location); room.grab(t.id, f.x, f.y) }
                }
                if panned { NSCursor.closedHand.set(); ui.hand = true }
                if let id = cam.carrying { let f = anywhere(v.location); room.carry(id, f.x, f.y); return }
                guard panned, let s = dragFrom else { return }
                offset = clamp(CGSize(width: s.width + v.translation.width, height: s.height + v.translation.height), scale)
            }
            .onEnded { v in
                defer { dragFrom = nil; if pointer == nil { arrow() } else { point(at: v.location) } }     // 在外面放開：還給箭頭
                if let id = cam.carrying { cam.carrying = nil; let f = anywhere(v.location); room.drop(id, f.x, f.y); return }
                guard !panned, editing, v.location.y < stage.height, let f = fraction(v.location) else { return }
                desk.buildOp("click", ["x": Double(f.x), "y": Double(f.y), "shift": NSEvent.modifierFlags.contains(.shift)])
            }
    }

    private var pinch: some Gesture {
        MagnifyGesture()
            .onChanged { v in
                if pinchFrom == nil { pinchFrom = (scale, offset, v.startLocation); follow = nil }
                guard let p = pinchFrom else { return }
                zoom(to: min(Self.maxScale, max(1, p.scale * v.magnification)), from: p.scale, offset: p.offset, at: p.at, animated: false)
            }
            .onEnded { _ in
                guard let p = pinchFrom else { return }
                pinchFrom = nil
                // 停在整數倍（像素才清楚）：往哪邊捏就停哪邊的下一格，不會捏了一點又彈回原本那格
                let s = scale > p.scale + 0.03 ? scale.rounded(.up) : scale < p.scale - 0.03 ? scale.rounded(.down) : p.scale.rounded()
                zoom(to: min(Self.maxScale, max(1, s)), from: p.scale, offset: p.offset, at: p.at, animated: true)
            }
    }

    /// 放大縮小，手指（滑鼠）下面那點不動
    private func zoom(to s: CGFloat, from s0: CGFloat, offset o0: CGSize, at p: CGPoint, animated: Bool) {
        let ax = p.x - stage.width / 2, ay = p.y - stage.height / 2
        let k = s / s0
        let o = clamp(CGSize(width: ax - (ax - o0.width) * k, height: ay - (ay - o0.height) * k), s)
        if animated {
            withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { scale = s; offset = o }
        } else {
            scale = s; offset = o
        }
    }

    /// 房子不能拖到看不見：比畫面大的那一邊才能移，最多移到邊
    private func clamp(_ o: CGSize, _ s: CGFloat) -> CGSize {
        let mx = max(0, (pic.width * s - stage.width) / 2), my = max(0, (pic.height * s - stage.height) / 2)
        return CGSize(width: min(mx, max(-mx, o.width)), height: min(my, max(-my, o.height)))
    }

    private func settle(animated: Bool) {
        let o = clamp(offset, scale)
        guard o != offset else { return }
        if animated { withAnimation(.spring(response: 0.38, dampingFraction: 0.86)) { offset = o } } else { offset = o }
    }

    // 點兩下：點到角色＝鏡頭彈過去跟著他；點到空的地方＝退回來（已經是原大就放大一倍）
    private func doubleClick(_ p: CGPoint) {
        if let t = hit(p) {
            follow = t.id
            let s = min(Self.maxScale, max(3, scale + 1))
            withAnimation(.spring(response: 0.5, dampingFraction: 0.82)) { scale = s; offset = aim(t, s) }
        } else if scale > 1 {
            follow = nil
            withAnimation(.spring(response: 0.45, dampingFraction: 0.88)) { scale = 1; offset = clamp(.zero, 1) }
        } else {
            zoom(to: 2, from: 1, offset: offset, at: p, animated: true)
        }
    }

    /// 點到哪個角色（腳底到頭頂、左右半個身體寬）
    private func hit(_ p: CGPoint) -> RoomTag? {
        let half = 14 * CGFloat(player.zoom) * ppx * scale
        return player.tags
            .filter { t in
                let foot = onCard(t.x, t.bottom), head = onCard(t.x, t.top)
                return abs(p.x - foot.x) < half && p.y > head.y - 6 && p.y < foot.y + 6
            }
            .min { abs(onCard($0.x, $0.bottom).x - p.x) < abs(onCard($1.x, $1.bottom).x - p.x) }
    }

    /// 讓角色站在畫面中間的位移
    private func aim(_ t: RoomTag, _ s: CGFloat) -> CGSize {
        let mid = (t.top + t.bottom) / 2
        let dx = (CGFloat(t.x) * ppx - pic.width / 2) * s, dy = (CGFloat(mid) * ppx - pic.height / 2) * s
        return clamp(CGSize(width: -dx, height: -dy), s)
    }

    private func followAlong(_ tags: [RoomTag]) {
        guard let id = follow, pinchFrom == nil, dragFrom == nil else { return }
        guard let t = tags.first(where: { $0.id == id }) else { follow = nil; return }
        let o = aim(t, scale)
        guard hypot(o.width - offset.width, o.height - offset.height) > 0.5 else { return }
        withAnimation(.easeOut(duration: 0.3)) { offset = o }
    }

    // 滾輪：滑鼠滾輪一格放大或縮小一倍；觸控板兩指滑＝移動
    private func installScrollMonitor() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { e in
            guard let p = pointer, p.y < stage.height else { return e }
            if e.hasPreciseScrollingDeltas {
                guard scale > 1 || pic.height > stage.height || pic.width > stage.width else { return e }
                follow = nil
                offset = clamp(CGSize(width: offset.width + e.scrollingDeltaX, height: offset.height + e.scrollingDeltaY), scale)
            } else {
                guard e.scrollingDeltaY != 0 else { return e }
                let s = min(Self.maxScale, max(1, scale + (e.scrollingDeltaY > 0 ? 1 : -1)))
                guard s != scale else { return nil }
                follow = nil
                zoom(to: s, from: scale, offset: offset, at: p, animated: true)
            }
            return nil
        }
    }

    // ---- 名牌和泡泡 ----

    private func tagLayer(grow: CGFloat) -> some View {
        // 這裡的值（房子在哪、多大）拿到當下的：鏡頭一動整個畫面本來就會重畫，帶新的進去
        let c = center, k = ppx, p = pic, s = scale * grow
        return RoomTagLayer(tags: player.tagBox, place: { x, y in
            CGPoint(x: c.x + (CGFloat(x) * k - p.width / 2) * s, y: c.y + (CGFloat(y) * k - p.height / 2) * s)
        }, box: box, stageH: stage.height)
    }

    // ---- 上面的按鈕：平常一顆「編輯」；編輯時中間一行說明 ----

    private var controls: some View {
        HStack {
            if let b = desk.build, b.editing {
                Spacer()
                Text(hint(b))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.white.opacity(0.85))
                    .lineLimit(1)
                    .padding(.horizontal, 12)
                    .frame(height: 26)
                    .background(.ultraThinMaterial, in: Capsule())
                    .environment(\.colorScheme, .dark)
                    .animation(.easeInOut(duration: 0.2), value: hint(b))
                Spacer()
            } else {
                if scale > 1 {
                    pill(nil, "minus.magnifyingglass", strong: false) {
                        follow = nil
                        withAnimation(.spring(response: 0.45, dampingFraction: 0.88)) { scale = 1; offset = clamp(.zero, 1) }
                    }
                    .transition(.opacity)
                }
                Spacer()
                pill(L("編輯", "Edit"), nil, strong: false) { desk.buildOp("edit", ["on": true]) }
            }
        }
        .padding(.horizontal, 6)
        .padding(.top, 2)
        .frame(width: box.width)
        .animation(.easeInOut(duration: 0.2), value: scale > 1)
        .opacity(ui.chrome || editing ? 1 : 0)
        .allowsHitTesting(ui.chrome || editing)       // 看不到的按鈕不能按
        .animation(.easeInOut(duration: ui.chrome || editing ? 0.16 : 0.3), value: ui.chrome || editing)
    }

    private func hint(_ b: BuildState) -> String {
        if let n = b.note, !n.isEmpty { return n }
        if b.mode == "erase" { return L("指到的東西變紅，點一下拆掉，退一半金幣", "What you point at turns red. Click to remove it for half its coins back") }
        if ui.shelf == "house" { return L("點藍圖整間蓋好，地不夠的會幫你鋪", "Click a blueprint to build the whole house; any ground it needs is laid too") }
        if ui.shelf == "terrain" {
            let on = b.build?.blocks.first { $0.on }
            if on?.kind == "stairs" { return L("發綠光的格子可以放樓梯；沒有的話，先疊一塊方塊當高台", "Green tiles can take stairs. None? Stack a block first to climb to") }
            if on?.kind == "spiral" { return L("發綠光的格子可以放旋轉樓梯，一格就繞上去", "Green tiles can take a spiral stair: one tile winds up") }
            return on != nil ? L("點頂面往上疊，點側面往旁邊接，點空地往外鋪地", "Click a top to stack, a side to extend, bare ground to lay more land") : L("選一種方塊或樓梯，再點房子蓋上去", "Pick a block or stairs, then click the house to build")
        }
        if ui.shelf == "floor" || ui.shelf == "wall" {
            let list = ui.shelf == "floor" ? b.build?.floor : b.build?.wall
            let on = list?.contains(where: { $0.on }) == true
            // 牆一面一面蓋在地板的邊上
            if ui.shelf == "wall" && b.build?.wall.contains(where: { $0.on && $0.id == "rail" }) == true {
                return L("點地板的邊放欄杆，再點一次拆掉", "Click the edge of a floor to put up a railing; click it again to take it down")
            }
            if ui.shelf == "wall" {
                return on ? L("點地板的邊立一面牆；點同樣的牆拆掉，點別種牆換樣式", "Click the edge of a floor to put up a wall; click the same wall to take it down, another kind to repaint it")
                    : L("選一種牆或欄杆，再點地板的邊蓋上去", "Pick a wall or the railing, then click the edge of a floor to build it")
            }
            if !on { return L("選一種地板，再點房子的地板換上去", "Pick a floor, then click the house to lay it") }
            return L("點一格換一格；按住 Shift 點，整層一起換", "Click a tile to change it; Shift-click to change the whole storey")
        }
        return b.tool == nil ? L("選一樣下面的零件，再點房子放下去", "Pick a piece below, then click the house to place it") : L("點房子放下去，點房子裡的東西可以搬", "Click the house to place it. Click something in the house to move it")
    }

    // ---- 編輯工具列（從下面滑上來） ----

    /// 蓋房子本身的三層架子：方塊和樓梯、地板、牆
    static let buildShelves = ["terrain", "floor", "wall"]

    private func shelfName(_ s: BuildState.Shelf) -> String {
        let en = ["furniture": "Furniture", "lights": "Lights", "hang": "Wall decor", "yard": "Outdoor", "plants": "Plants"]
        return Lang.en ? en[s.id] ?? s.name : s.name
    }

    private func goShelf(_ id: String) {
        ui.shelf = id
        ui.confirm = nil
        desk.buildOp("shelf", ["id": id])
    }

    private func editBar(_ b: BuildState) -> some View {
        let shelf = b.shelves.first { $0.id == ui.shelf } ?? b.shelves.first
        let onPieces = !Self.buildShelves.contains(ui.shelf) && ui.shelf != "house"
        return VStack(spacing: 8) {
            HStack(spacing: 6) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) {
                        ForEach(b.shelves, id: \.id) { s in
                            chip(shelfName(s), on: onPieces && s.id == shelf?.id) { goShelf(s.id) }
                        }
                        if b.build != nil {
                            chip(L("方塊", "Blocks"), on: ui.shelf == "terrain") { goShelf("terrain") }
                            chip(L("地板", "Floors"), on: ui.shelf == "floor") { goShelf("floor") }
                            chip(L("牆", "Walls"), on: ui.shelf == "wall") { goShelf("wall") }
                        }
                        if b.house != nil {
                            chip(L("房子", "House"), on: ui.shelf == "house") { goShelf("house") }
                        }
                    }
                }
                Label("\(b.coins)", systemImage: "circle.fill").labelStyle(CoinLabel()).fixedSize()
                if b.tool != nil && b.mode != "erase" {
                    pill(nil, "arrow.triangle.2.circlepath", strong: false) { desk.buildOp("flip") }.help(L("轉向", "Turn"))
                }
                pill(nil, "trash", strong: b.mode == "erase") { desk.buildOp("erase", ["on": b.mode != "erase"]) }.help(L("拆除", "Remove"))
                Button { ui.confirm = nil; desk.buildOp("edit", ["on": false]) } label: {
                    Text(L("完成", "Done")).font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 14)
                        .frame(height: 26)
                        .background(Capsule().fill(Palette.accent))
                        .contentShape(Capsule())
                }
                .buttonStyle(PressScale())
                .keyboardShortcut(.defaultAction)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    if ui.shelf == "house", let h = b.house {
                        ForEach(h.plans, id: \.id) { p in planTile(p) }
                    } else if ui.shelf == "terrain", let k = b.build {
                        ForEach(k.blocks, id: \.id) { p in buildTile(p, b) }
                    } else if ui.shelf == "floor" || ui.shelf == "wall", let k = b.build {
                        ForEach(ui.shelf == "floor" ? k.floor : k.wall, id: \.id) { p in styleTile(p, b) }
                    } else {
                        ForEach(shelf?.items ?? [], id: \.type) { i in partTile(i, b) }
                    }
                }
                .padding(.horizontal, 2)
            }
            .frame(height: 86)
        }
        .padding(.horizontal, 8)
        .padding(.top, 10)
        .padding(.bottom, 6)
        .frame(width: box.width, height: Self.editBarH)
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(.black.opacity(0.38))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(.white.opacity(0.08))))
    }

    private func tile<Content: View>(on: Bool, dim: Bool = false, width: CGFloat = 76, help: String, _ action: @escaping () -> Void, @ViewBuilder _ content: () -> Content) -> some View {
        Button(action: action) {
            VStack(spacing: 3) { content() }
                .frame(width: width, height: 84)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(on ? Color.white.opacity(0.92) : Color.white.opacity(0.07)))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.white.opacity(on ? 0 : 0.06)))
                .opacity(dim ? 0.45 : 1)
                .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(PressScale())
        .help(help)
    }

    private func partTile(_ i: BuildState.Item, _ b: BuildState) -> some View {
        let on = b.tool?.type == i.type && b.mode != "erase"
        return tile(on: on, help: i.name, { ui.confirm = nil; desk.buildOp("pick", ["type": i.type]) }) {
            thumb("obj:\(i.type)", w: 64, h: 54)
            price(i.price, on: on)
        }
    }

    // 方塊、樓梯：點了之後點房子蓋上去
    private func buildTile(_ k: BuildState.Piece, _ b: BuildState) -> some View {
        let on = k.on && b.mode != "erase"
        return tile(on: on, dim: !k.have, help: k.have ? k.name : L("還沒解鎖「\(k.name)」，到招募抽抽看", "Not unlocked yet. Try Recruit"), {
            ui.confirm = nil; desk.buildOp("block", ["kind": k.kind, "id": k.id])
        }) {
            thumb("block:\(k.id)", w: 64, h: 54)
            price(k.price, on: on)
        }
    }

    // 地板：點了之後點房子的某一層換上去；牆：點了之後點地板的邊一面一面蓋
    private func styleTile(_ k: BuildState.Piece, _ b: BuildState) -> some View {
        let on = k.on && b.mode != "erase"
        return tile(on: on, dim: !k.have, help: k.have ? k.name : L("還沒解鎖「\(k.name)」，到招募抽抽看", "Not unlocked yet. Try Recruit"), {
            ui.confirm = nil; desk.buildOp("paint", ["key": k.kind, "id": k.id])
        }) {
            thumb("\(k.kind):\(k.id)", w: 64, h: 54)
            Text(k.name).font(.system(size: 11, weight: .semibold)).lineLimit(1)
                .foregroundStyle(on ? Color.black.opacity(0.7) : .white.opacity(0.8))
        }
    }

    // 藍圖：點一下問要付多少，再點一下「確定」整間蓋好（帶上看到的價錢，中間變了引擎會說新價錢）
    private func planTile(_ p: BuildState.Plan) -> some View {
        let ok = p.fits && p.missing == 0
        let asking = ui.confirm == p.id
        let line = asking ? (p.pay > 0 ? L("再點一下：付 \(p.pay)", "Click again: pay \(p.pay)") : p.pay < 0 ? L("再點一下：退 \(-p.pay)", "Click again: \(-p.pay) back") : L("再點一下蓋", "Click again to build"))
            : !p.fits ? L("要 \(p.need)×\(p.need) 的地", "Needs a \(p.need)×\(p.need) plot") : p.missing > 0 ? L("還缺 \(p.missing) 樣", "\(p.missing) missing") : p.on ? L("現在住這間", "Living here") : L("\(p.total) 金幣", "\(p.total) coins")
        return tile(on: p.on, dim: !ok, width: 112, help: p.desc, {
            if !ok { ui.confirm = nil; desk.buildOp("plan", ["id": p.id, "dry": true]); return }
            if asking { ui.confirm = nil; desk.buildOp("plan", ["id": p.id, "pay": p.pay]) } else { ui.confirm = p.id }
        }) {
            thumb("bp:\(p.id)", w: 100, h: 46, smooth: true)
            Text(p.name).font(.system(size: 11, weight: .semibold)).lineLimit(1)
                .foregroundStyle(p.on ? Color.black.opacity(0.75) : .white.opacity(0.9))
            Text(line).font(.system(size: 10, weight: .semibold)).monospacedDigit().lineLimit(1)
                .foregroundStyle(asking ? Palette.orange : p.on ? Color.black.opacity(0.5) : ok ? Palette.yellow : .white.opacity(0.5))
        }
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(asking ? Color.white.opacity(0.12) : .clear))
    }

    private func price(_ n: Int, on: Bool) -> some View {
        HStack(spacing: 3) {
            Image(systemName: "circle.fill").font(.system(size: 7)).foregroundStyle(Palette.yellow)
            Text("\(n)").font(.system(size: 11, weight: .semibold)).monospacedDigit()
                .foregroundStyle(on ? Color.black.opacity(0.65) : .white.opacity(0.85))
        }
    }

    /// 小圖：放大整數倍塞進格子（像素不糊）；太大的（整間房子）照比例縮
    private func thumb(_ id: String, w: CGFloat, h: CGFloat, smooth: Bool = false) -> some View {
        Group {
            if let img = thumbs.image(id, room: room) {
                let s = img.size, k0 = min(w / max(1, s.width), h / max(1, s.height))
                let k = k0 >= 1 && !smooth ? k0.rounded(.down) : k0
                Image(nsImage: img).resizable().interpolation(k >= 1 && !smooth ? .none : .medium)
                    .frame(width: s.width * k, height: s.height * k)
            } else {
                Color.clear
            }
        }
        .frame(width: w, height: h)
    }

    private func chip(_ title: String, on: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(on ? Color.black : .white.opacity(0.7))
                .padding(.horizontal, 11)
                .frame(height: 24)
                .background(Capsule().fill(on ? Color.white.opacity(0.92) : Color.white.opacity(0.08)))
                .contentShape(Capsule())
        }
        .buttonStyle(PressScale())
    }

    private func pill(_ title: String?, _ icon: String?, strong: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if let icon { Image(systemName: icon) }
                if let title { Text(title) }
            }
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(strong ? Color.black : .white.opacity(0.9))
            .padding(.horizontal, title == nil ? 8 : 13)
            .frame(minWidth: 26, minHeight: 26)
            .background(Capsule().fill(strong ? Color.white.opacity(0.92) : Color.white.opacity(0.13)))
            .contentShape(Capsule())
        }
        .buttonStyle(PressScale())
    }
}
