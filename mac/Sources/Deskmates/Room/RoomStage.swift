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
/// 一秒幾張看設定的「效能」：平常（預設 60：很多人放在副螢幕上看，滑鼠不在上面也要順）；用電池（低電量模式也算）、
/// 有 App 全螢幕、5 分鐘沒動時各有各的（預設 30、60、30，也可以暫停；全螢幕的終端機很常見，寫程式時不該變慢），
/// 同時有好幾種就用最低的；抓著角色、蓋房子時跟螢幕
/// 一樣快（120、144，跟手；5 分鐘沒動時不算，蓋房子到一半走開）。暫停時滑鼠移到房間上先用 30 動。跟著房間視窗所在螢幕的節拍畫（換螢幕自己跟上），不會一頓一頓
final class RoomPlayer: ObservableObject {
    static let fps = 60.0                 // 沒有視窗可以跟節拍時（不該發生）用計時器，一秒叫幾次
    var busy: () -> Bool = { false }      // 抓著角色、蓋房子中
    var onResize: ((CGSize) -> Void)?     // 圖的大小變了（像素）：房間視窗要跟著重新包
    weak var host: NSWindow?              // 房間視窗：跟它所在螢幕的節拍
    /// 一秒想畫幾張（抓著、蓋房子時＝螢幕最快的那麼快）
    var watched = true                    // 滑鼠在房間視窗上（RoomWindow.setChrome）：暫停時也先動起來
    private var rate: Double {      // Windows 一樣（room.js fps）
        let full = Double(host?.screen?.maximumFramesPerSecond ?? 60), c = Config.shared
        func fps(_ pick: String?, _ usual: String) -> Double {
            let p = pick ?? usual
            return p == "max" ? full : Double(p) ?? 60
        }
        readSystem()
        var limits: [Double] = []
        if saving { limits.append(fps(c.roomFpsBattery, "30")) }
        if fullApp { limits.append(fps(c.roomFpsFull, "60")) }
        if away { limits.append(fps(c.roomFpsAway, "30")) } else if busy() { return full }
        let r = limits.min() ?? fps(c.roomFps, "60")
        return r == 0 && watched ? 30 : r
    }
    /// 用電池或低電量模式、最前面的 App 全螢幕（5 秒問一次就好，每拍都問系統太貴）
    private var saving = false, fullApp = false, systemAt = -10.0
    private func readSystem() {
        let now = Self.clock
        guard now - systemAt > 5 else { return }
        systemAt = now
        saving = ProcessInfo.processInfo.isLowPowerModeEnabled || Battery.onBattery
        fullApp = Self.frontFullScreen()
    }

    /// 最前面的 App 有視窗蓋滿一整個螢幕（全螢幕的遊戲、影片）。只看視窗的位置大小，不用螢幕錄影的權限
    private static func frontFullScreen() -> Bool {
        guard let app = NSWorkspace.shared.frontmostApplication, app.processIdentifier != getpid(),
              let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]
        else { return false }
        // 螢幕換成視窗清單用的座標（左上角是原點）
        let top = NSScreen.screens.first?.frame.maxY ?? 0
        let screens = NSScreen.screens.map { CGRect(x: $0.frame.minX, y: top - $0.frame.maxY, width: $0.frame.width, height: $0.frame.height) }
        return list.contains { w in
            guard w[kCGWindowOwnerPID as String] as? pid_t == app.processIdentifier, w[kCGWindowLayer as String] as? Int == 0,
                  let d = w[kCGWindowBounds as String] as? NSDictionary, let b = CGRect(dictionaryRepresentation: d) else { return false }
            return screens.contains(b)
        }
    }
    /// 人離開電腦了（鍵盤滑鼠 5 分鐘沒動）；每拍現問，回來第一下就變快
    private var away: Bool { Activity.idleSeconds > 300 }
    private var link: CADisplayLink?
    private var linkRate = 0.0
    private var lastDraw = 0.0
    @Published private(set) var ready = false             // 第一張畫出來了
    private weak var screen: RoomScreen?                  // 圖顯示在哪一層
    /// 畫面上這張和它在螢幕的哪（RoomScreen.snapshot）
    func snapshot() -> (image: Any, rect: CGRect)? { screen?.snapshot() }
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
        lastDraw = 0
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
            pace(rate)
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
        room?.rest()        // 沒人看了：過半分鐘把畫圖用的記憶體還回去（馬上又打開就照用）
    }

    /// 節拍要多快（開始抓角色的下一拍就變快，放開就變慢；暫停時一秒 4 拍，看什麼時候該動）
    private func pace(_ r: Double) {
        guard let link, r != linkRate else { return }
        linkRate = r
        let f = Float(max(r, 4))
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
        let r = rate
        pace(r)
        // 還沒到下一張的時間（節拍會照螢幕取整，留寬一點，不會隔一拍才畫）；暫停時只畫打開時那一張
        guard r > 0 ? now - lastDraw >= 0.75 / r : lastDraw == 0 else { return }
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

    /// 現在這張圖（複製一份，原本那塊引擎會再拿去畫）和它在螢幕的哪：關房間時縮回島上（Tuck）
    func snapshot() -> (image: Any, rect: CGRect)? {
        guard let window, let root = layer,
              let keep: Any = surface.flatMap({ RoomSurfaces.image($0) }) ?? (surface == nil ? pic.contents : nil) else { return nil }
        let r = root.convert(pic.bounds, from: pic)
        return (keep, window.convertToScreen(convert(r, to: nil)))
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
    static let font = NSFont.ui(.body, true)        // 跟畫出來的字一樣（bubble 的 .ui(.body, true)）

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
        Glyphs.width(text, font: font)       // emoji 換成符號的寬度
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

/// 包裹那一層（點得到，其他地方點下去是房子的）：落在地上（從上面 18 點彈下來），滑鼠指上去亮一點、一圈金光；
/// 點了蓋子彈開（鼓一下），停一下再放大淡掉（Windows room.js drawParcel：同樣的時間）
private struct ParcelLayer: View {
    @ObservedObject var critters: Critters
    let place: (CGFloat, CGFloat) -> CGPoint     // 房子的細像素在卡片的哪裡
    let top: CGFloat
    let unit: CGFloat
    let open: (String) -> Void

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(critters.parcels.filter { $0.room != nil && !opened($0.id) }, id: \.id) { p in
                let at = place(p.room!.x, p.room!.y)
                if at.y - 12 * unit > top, let pic = Critters.roomPic("parcel") {
                    ParcelButton(spot: Hover.shared.spot("parcel:\(p.id)"), id: p.id, img: pic.img, size: Self.size(pic, unit), unit: unit, born: p.born, open: open)
                        .position(Self.center(pic, at, unit))
                        .transition(.asymmetric(insertion: .offset(y: -18).combined(with: .opacity), removal: .identity))
                }
            }
            if !critters.opened.isEmpty {
                TimelineView(.animation) { _ in
                    let now = CACurrentMediaTime()
                    ForEach(critters.opened, id: \.id) { o in
                        let at = place(o.room.x, o.room.y), m = Self.look(now - o.at)
                        if m.alpha > 0, at.y - 12 * unit > top, let pic = Critters.roomPic("parcel", open: true) {
                            let size = Self.size(pic, unit)
                            Image(decorative: pic.img, scale: 1).interpolation(.none).resizable()
                                .frame(width: size.width, height: size.height)
                                .scaleEffect(m.scale, anchor: UnitPoint(x: pic.ax / pic.w, y: min(1, (pic.ay + 8) / pic.h)))
                                .opacity(m.alpha)
                                .position(Self.center(pic, at, unit))
                        }
                    }
                }
                .allowsHitTesting(false)
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.6), value: critters.parcels.map(\.id))
    }

    private func opened(_ id: String) -> Bool { critters.opened.contains { $0.id == id } }

    /// 斜角的箱子（一格細像素＝unit/2 點）：多大、中心在哪，站的那格中間（at）在它的原點下面 8 格
    static func size(_ pic: Critters.RoomPic, _ unit: CGFloat) -> CGSize { CGSize(width: pic.w * unit / 2, height: pic.h * unit / 2) }
    static func center(_ pic: Critters.RoomPic, _ at: CGPoint, _ unit: CGFloat) -> CGPoint {
        CGPoint(x: at.x + (pic.w / 2 - pic.ax) * unit / 2, y: at.y + (pic.h / 2 - pic.ay - 8) * unit / 2)
    }

    /// 打開了幾秒：多大、多濃（room.js parcelLook）。0.24 秒鼓到 1.18 倍再回來，0.9 秒起 0.35 秒放大到 1.3 倍淡掉
    static func look(_ age: Double) -> (scale: CGFloat, alpha: Double) {
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { return (1, age < 0.9 ? 1 : 0) }
        if age < 0.24 { return (1 + 0.18 * sin(.pi * age / 0.24), 1) }
        if age < 0.9 { return (1, 1) }
        let k = min(1, (age - 0.9) / 0.35)
        return (1 + 0.3 * (1 - (1 - k) * (1 - k)), 1 - k)
    }
}

/// 一個還關著的包裹：滑鼠指上去亮一點、一圈金光（島上的 isle.css .critter.chest:hover：亮 1.18 倍、4 點的金色光暈）
private struct ParcelButton: View {
    @ObservedObject var spot: HoverSpot
    let id: String
    let img: CGImage
    let size: CGSize
    let unit: CGFloat
    let born: CFTimeInterval
    let open: (String) -> Void
    static let glow = Color(red: 1, green: 210 / 255, blue: 63 / 255)

    var body: some View {
        Button { Hover.shared.set("parcel:\(id)", false); open(id) } label: {
            // 還沒打開：偶爾跳一下、亮一圈金光，叫人來點（Critters.beckon；滑鼠在上面時就是亮著）
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: spot.lit)) { _ in
                let g = spot.lit ? 0 : Critters.beckon(CACurrentMediaTime() - born - 1.25)
                let still = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
                Image(decorative: img, scale: 1).interpolation(.none).resizable()
                    .frame(width: size.width, height: size.height)
                    .brightness(spot.lit ? 0.09 : 0.12 * g)
                    .shadow(color: Self.glow.opacity(spot.lit ? 0.7 : 0.85 * g), radius: 4)
                    .offset(y: still ? 0 : -(2 * g).rounded() * unit / 2)
            }
            .contentShape(Rectangle())
            .animation(Motion.fade, value: spot.lit)
        }
        .buttonStyle(PressScale())
        .onHover { Hover.shared.set("parcel:\(id)", $0) }
        .help(L("打開包裹", "Open the parcel"))
    }
}

/// 包裹打開後：「+5 金幣 包裹」從箱子上冒出來，最多 5 枚金幣一枚接一枚跳到左上 Lv 旁邊的金幣（島上 CrowdScreen coinsIn 的時間：
/// 0.22 秒後開始、每枚隔 0.09 秒、飛 0.52 秒）。在按鈕上面一層，金幣落在金幣上才看得到（Windows room/window.js coinsUp）
private struct ParcelFlyLayer: View {
    @ObservedObject var critters: Critters
    let place: (CGFloat, CGFloat) -> CGPoint
    let top: CGFloat
    let unit: CGFloat
    let coin: CGPoint?          // 左上那枚金幣在哪（看不到時 nil：只冒「+5」）

    static let start = 0.22, gap = 0.09, fly = 0.52

    var body: some View {
        if critters.opened.isEmpty { Color.clear.frame(width: 0, height: 0) } else {
            TimelineView(.animation) { _ in
                let now = CACurrentMediaTime()
                ZStack(alignment: .topLeading) {
                    Color.clear
                    ForEach(critters.opened, id: \.id) { o in
                        let at = place(o.room.x, o.room.y), from = CGPoint(x: at.x, y: at.y - 8 * unit)
                        if at.y - 12 * unit > top {
                            let t = (now - o.at) / Gains.life
                            if t < 1 {
                                let m = GainLabel.motion(t)
                                GainLabel(pop: Gains.Pop(id: 0, actor: o.actor, coins: o.coins, xp: 0, source: "chest", at: o.at))
                                    .scaleEffect(m.scale).opacity(m.alpha)
                                    .position(x: from.x, y: from.y - 18 + m.dy)
                            }
                            if let coin, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                                ForEach(0..<min(5, o.coins), id: \.self) { i in
                                    let k = (now - o.at - Self.start - Self.gap * Double(i)) / Self.fly
                                    if k >= 0 && k < 1 {
                                        let f = Self.hop(k, from, coin)
                                        CoinDot().scaleEffect(f.scale).opacity(f.alpha).position(f.at)
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .allowsHitTesting(false)
        }
    }

    /// 一枚金幣飛到 k（0…1）：沿著比兩端高 22 點的弧線（cubic-bezier(0.3, 0, 0.6, 1)），0.6 → 1.1 → 0.7 倍，最後一成半淡掉
    static func hop(_ k: Double, _ a: CGPoint, _ b: CGPoint) -> (at: CGPoint, scale: CGFloat, alpha: Double) {
        let e = CGFloat(ease(k)), u = 1 - e
        let c = CGPoint(x: (a.x + b.x) / 2, y: min(a.y, b.y) - 22)
        let p = CGPoint(x: u * u * a.x + 2 * u * e * c.x + e * e * b.x, y: u * u * a.y + 2 * u * e * c.y + e * e * b.y)
        let s = k < 0.35 ? 0.6 + 0.5 * k / 0.35 : 1.1 - 0.4 * (k - 0.35) / 0.65
        return (p, CGFloat(s), k < 0.85 ? 1 : (1 - k) / 0.15)
    }

    /// cubic-bezier(0.3, 0, 0.6, 1)：時間過了幾成 → 走了幾成
    static func ease(_ t: Double) -> Double {
        func b(_ s: Double, _ p1: Double, _ p2: Double) -> Double { 3 * (1 - s) * (1 - s) * s * p1 + 3 * (1 - s) * s * s * p2 + s * s * s }
        var lo = 0.0, hi = 1.0
        for _ in 0..<20 { let m = (lo + hi) / 2; if b(m, 0.3, 0.6) < t { lo = m } else { hi = m } }
        return b((lo + hi) / 2, 0, 1)
    }
}

/// 左上 Lv 旁邊的金幣：包裹的金幣落進來時，數字從原本的一路滾到新的，每落一枚金幣圈彈一下（Windows window.js purse、.rw-lvcoin.bump）
private struct ParcelCoins: View {
    @ObservedObject var critters: Critters
    let coins: Int
    let bonus: Int

    var body: some View {
        if let o = critters.opened.last {
            TimelineView(.animation) { _ in face(o, CACurrentMediaTime()) }
        } else {
            face(nil, 0)
        }
    }

    private func face(_ o: Critters.Opened?, _ now: Double) -> some View {
        var shown = coins, bump: CGFloat = 1
        if let o, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            let n = min(5, o.coins), F = ParcelFlyLayer.self
            let t0 = o.at + F.start + F.fly, t1 = t0 + Double(max(0, n - 1)) * F.gap + 0.2
            if now < t1 { shown = o.from + Int((Double(o.to - o.from) * min(1, max(0, (now - t0) / (t1 - t0)))).rounded()) }
            // 每枚落下的那一刻起 0.24 秒：0.4 的地方最大 1.35 倍
            for i in 0..<n {
                let k = (now - (t0 + Double(i) * F.gap)) / 0.24
                if k >= 0 && k < 1 { bump = max(bump, 1 + 0.35 * (k < 0.4 ? k / 0.4 : (1 - k) / 0.6)) }
            }
        }
        return HStack(spacing: 4) {
            CoinRing(points: bonus)
                .scaleEffect(bump)
                .background(GeometryReader { g in
                    let f = g.frame(in: .named(EngineRoomView.space))
                    Color.clear.preference(key: CoinSpot.self, value: CGPoint(x: f.midX, y: f.midY))
                })
            Text("\(shown)").font(.ui(.body, true)).monospacedDigit().foregroundStyle(Palette.label)
        }
        .fixedSize()
    }
}

/// 左上那枚金幣在房間視窗的哪（ParcelFlyLayer 的金幣飛過去）
private struct CoinSpot: PreferenceKey {
    static var defaultValue: CGPoint? = nil
    static func reduce(value: inout CGPoint?, nextValue: () -> CGPoint?) { value = nextValue() ?? value }
}

/// 名牌和泡泡那一層：角色走動時只有這層重畫
private struct RoomTagLayer: View {
    @ObservedObject var tags: RoomTags
    @ObservedObject var gains: Gains            // 頭上冒出來的收入、你到下一枚金幣的條（Gain.swift）
    @ObservedObject var critters: Critters      // 正在打的 bug
    let place: (Double, Double) -> CGPoint      // 圖上的一點在卡片的哪裡
    let box: CGSize
    let top: CGFloat            // 上面那一塊拉下來到哪（名牌、泡泡不畫在它上面）
    let near: Bool              // 滑鼠在視窗上：條清楚
    let unit: CGFloat           // 角色的一個像素在畫面上幾點（bug 照這個大小）

    var body: some View {
        TimelineView(.animation(paused: !tags.popping && gains.pops.isEmpty)) { _ in layer(CACurrentMediaTime()) }
    }

    private func layer(_ now: Double) -> some View {
        ZStack(alignment: .topLeading) {
            ForEach(tags.list, id: \.id) { t in
                let foot = place(t.x, t.bottom), head = place(t.x, t.top)
                if foot.x > -40 && foot.x < box.width + 40 && foot.y > top && head.y < box.height + 20 {
                    nameTag(t).position(x: foot.x, y: foot.y + 9)
                    if let l = tags.lines[t.id] { bubble(l, now).position(x: head.x, y: head.y - 10) }
                    // 你：頭上到下一枚金幣的條（說話時泡泡在那裡，先不畫）
                    else if t.user, let f = gains.fill { EarnBar(fill: f, near: near).position(x: head.x, y: head.y - 8) }
                    // 賺到的：從頭上冒出來往上飄；同一隻一次兩個，後面那個高一行。包裹的從箱子冒出來（ParcelFlyLayer），這裡不畫
                    let boxed = critters.opened.contains { $0.actor == t.id } || critters.parcels.contains { $0.actor == t.id && $0.room != nil }
                    let mine = gains.pops.filter { $0.actor == t.id && now - $0.at < Gains.life && !(boxed && $0.source == "chest") }
                    ForEach(Array(mine.enumerated()), id: \.element.id) { k, p in
                        let m = GainLabel.motion((now - p.at) / Gains.life)
                        GainLabel(pop: p).scaleEffect(m.scale).opacity(m.alpha).position(x: head.x, y: head.y - 26 - 16 * CGFloat(k) + m.dy)
                    }
                }
            }
        }
        .frame(width: box.width, height: box.height, alignment: .topLeading)
        .allowsHitTesting(false)
    }

    private func nameTag(_ t: RoomTag) -> some View {
        HStack(spacing: 3) {
            if t.user { Image(systemName: "star.fill").font(.system(size: 8, weight: .bold)) }     // 你的：前面一顆星
            Text(t.name)
        }
            .font(.ui(.small, true))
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
            .font(.ui(.body, true))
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
            Glyphs.text(l.text)
        } else {
            HStack(spacing: 0) {
                ForEach(Array(l.chars.enumerated()), id: \.offset) { i, ch in
                    let c = l.char(i, now)
                    Glyphs.text(String(ch)).scaleEffect(c.scale).opacity(c.alpha)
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
    var menuMonitor: Any?
    // 換一級大小時名牌的銜接（EngineRoomView.tagGrow）：記住的那一級、這一段從多大開始、什麼時候開始
    var stepUnit: CGFloat = 0
    var stepFrom: CGFloat = 1
    var stepAt = Date.distantPast
    @Published var stepping = false
    /// 左上 Lv 旁邊那枚金幣在視窗的哪（包裹的金幣飛過去；ParcelCoins 量到就記下，不用重畫）
    var coinSpot: CGPoint?
    /// 從島上帶進來的角色放在哪（CarryLayer）：房間畫面左上角在視窗的哪（左上為原點），畫面上一點 → 房子圖的哪（0…1）
    var origin: CGPoint = .zero
    var toRoom: ((CGPoint) -> (x: Double, y: Double))?
    /// 反過來：房子圖上的一點（像素）在畫面的哪；圖多少像素
    var fromRoom: ((Double, Double) -> CGPoint)?
    var picture: CGSize = .zero
    /// 房子的一個美術像素現在在畫面上幾點（鏡頭放大也算）：手上那隻在房間上面時照這個大小
    var artPoint: CGFloat = 2
    /// 抓著的角色拖出視窗了（CarryLayer 接手）；接手後這一次拖曳剩下的都不管（不移動畫面）
    var onCarryOut: ((String) -> Void)?
    var handed = false
}

/// 零件、藍圖的小圖（引擎畫，一格一像素；四周的空白切掉，小東西才不會縮在一大格中間）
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
            // 天氣是整張風景，不切
            if let cg = id.hasPrefix("sky:") ? cg : cg.map(Self.trimmed) { self.images[id] = NSImage(cgImage: cg, size: CGSize(width: cg.width, height: cg.height)) }
        }
        return nil
    }

    /// 只留有畫東西的那一塊（整張空的就照原樣）。Windows 是 window.js trimmed
    static func trimmed(_ cg: CGImage) -> CGImage {
        let w = cg.width, h = cg.height
        guard w > 0, h > 0, let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return cg }
        c.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let px = c.data?.assumingMemoryBound(to: UInt8.self) else { return cg }
        var x0 = w, y0 = h, x1 = -1, y1 = -1
        for y in 0..<h { for x in 0..<w where px[(y * w + x) * 4 + 3] > 8 { x0 = min(x0, x); x1 = max(x1, x); y0 = min(y0, y); y1 = max(y1, y) } }
        guard x1 >= x0 else { return cg }
        return cg.cropping(to: CGRect(x: x0, y: y0, width: x1 - x0 + 1, height: y1 - y0 + 1)) ?? cg
    }
}

struct EngineRoomView: View {
    /// 上面拉下來的那一塊多高：編輯工具列高一點（東西的圖要看得清楚），解鎖路線、時間天氣一樣高
    static let editBarH: CGFloat = 160
    static let sideBarH: CGFloat = 132
    /// 上面拉下來的三條（編輯、路線、時間天氣）的底：黑 0.38、細白邊。Windows 是 window.css .rw-edit, .rw-route, .rw-skybar
    static var barGround: some View {
        RoundedRectangle(cornerRadius: Radius.plate, style: .continuous).fill(.black.opacity(0.38))
            .overlay(RoundedRectangle(cornerRadius: Radius.plate, style: .continuous).strokeBorder(Palette.sep))
    }
    static let maxScale: CGFloat = 4
    /// 房間視窗裡的座標（包裹的金幣飛到左上那枚金幣：CoinSpot）
    static let space = "roomStage"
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
    /// 上面拉下來的解鎖路線開著（編輯時讓給工具列）
    private var routing: Bool { ui.routeOpen && !editing }
    /// 上面那一塊現在拉下來幾點（視窗跟著長高時照視窗現在多高算，RoomUI.barAt）
    private var inset: CGFloat { ui.barShown == .none ? 0 : (ui.barShown.height * ui.barAt(box.height)).rounded() }
    /// 圖多少像素（還沒畫出第一張時用引擎說的大小）
    private var pixels: CGSize {
        player.pixels == .zero ? (desk.roomSize.map { CGSize(width: $0.width * dpr, height: $0.height * dpr) } ?? .zero) : player.pixels
    }
    /// 一格畫幾個螢幕像素：RoomWindow 照視窗大小決定（引擎最多畫到 4；視窗比那樣還大時這裡再整格放大，不糊，房子四周不會空一大圈）
    private var level: CGFloat { ui.level > 0 ? ui.level : CGFloat(max(1, player.zoom)) }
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
    /// 看得到房子的那塊：上面那一塊下面（從 inset 開始）
    private var stage: CGSize { CGSize(width: box.width, height: max(0, box.height - inset)) }

    var body: some View {
        GeometryReader { geo in
            let _ = cam.box = geo.size
            let _ = cam.origin = geo.frame(in: .global).origin
            let _ = cam.artPoint = unit * scale
            let _ = cam.toRoom = { [self] p in anywhere(p) }
            let _ = cam.fromRoom = { [self] x, y in onCard(x, y) }
            let _ = cam.picture = pixels
            ZStack(alignment: .topLeading) {
                house
                // 換一級：房子那張圖自己銜接（RoomScreen.step）；名牌照同一條曲線跟著，從原本的位置變過去（變的那 0.3 秒每張重算）
                TimelineView(.animation(paused: !cam.stepping)) { t in tagLayer(grow: tagGrow(t.date)) }
                parcelLayer
                controls.offset(y: inset)
                parcelFlyLayer
                // 上面那一塊從紅綠燈那條下面拉下來（視窗同時往上長，房子不動）
                if inset > 0.5 {
                    Group {
                        if ui.barShown == .edit, let b = desk.build { editBar(b) } else if ui.barShown == .route { routeBar } else if ui.barShown == .sky { skyBar }
                    }
                    .offset(y: inset - ui.barShown.height)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .coordinateSpace(name: Self.space)
            .onPreferenceChange(CoinSpot.self) { cam.coinSpot = $0 }
            .onChange(of: geo.size) { _, _ in
                settle(animated: false)
                followAlong(player.tags)      // 視窗變大變小、房子跟著換倍數：跟著的那個人留在中間
            }
        }
        .clipped()
        .onAppear {
            cam.stepUnit = unit
            player.appear(room)
            installScrollMonitor()
            installMenuMonitor()
        }
        .onDisappear {
            player.disappear()
            if let m = monitor { NSEvent.removeMonitor(m); monitor = nil }
            if let m = cam.menuMonitor { NSEvent.removeMonitor(m); cam.menuMonitor = nil }
            ui.confirm = nil
            ui.routeOpen = false
            ui.skyOpen = false
        }
        .onReceive(player.tagBox.$list.removeDuplicates()) { tags in followAlong(tags); pinParcels(tags) }
        .onReceive(desk.critters.$parcels) { _ in pinParcels(player.tagBox.list) }
        .onChange(of: unit) { _, new in stepped(to: new) }
        .onChange(of: editing) { _, on in
            if on { follow = nil; ui.routeOpen = false; ui.skyOpen = false }
            settle(animated: true)
        }
        .onChange(of: routing) { _, _ in settle(animated: true) }
        .onChange(of: ui.skyOpen) { _, _ in settle(animated: true) }
        // 引擎換了架子（從房子裡拿起家具、選了方塊）：工具列跟著過去
        .onChange(of: desk.build?.tab) { _, t in
            guard let t, let b = desk.build, t != ui.shelf, ui.shelf != "house" else { return }
            if Self.buildShelves.contains(t) || Self.buildShelves.contains(ui.shelf) || b.tool != nil { ui.shelf = t }
        }
    }

    // ---- 房子 ----

    /// 房子中心在卡片的哪裡（對齊螢幕像素，不糊）
    private var center: CGPoint {
        let x = stage.width / 2 + offset.width, y = inset + stage.height / 2 + offset.height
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
                Text(L("房間出來中…", "Setting up the room…")).font(.ui(.body)).foregroundStyle(Palette.label3)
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
                if let f = fraction(p), p.y > inset { desk.buildHover(x: f.x, y: f.y, shift: NSEvent.modifierFlags.contains(.shift)) } else { desk.buildLeave() }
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
                if cam.handed { return }
                if dragFrom == nil { dragFrom = offset; panned = false }
                if !panned && hypot(v.translation.width, v.translation.height) > 4 {
                    panned = true; follow = nil
                    // 從角色身上開始拖＝把他抓起來（不是移動畫面）
                    if !editing, let t = hit(v.startLocation) { cam.carrying = t.id; let f = anywhere(v.location); room.grab(t.id, f.x, f.y) }
                }
                if panned { NSCursor.closedHand.set(); ui.hand = true }
                if let id = cam.carrying {
                    // 拖出視窗：交給手上那層（CarryLayer），房子裡馬上沒有他，放在哪決定進房間還是回島上
                    let out = v.location.x < 0 || v.location.y < 0 || v.location.x > box.width || v.location.y > box.height
                    if out, let hand = cam.onCarryOut { cam.carrying = nil; cam.handed = true; room.lift(id); hand(id); return }
                    let f = anywhere(v.location); room.carry(id, f.x, f.y); return
                }
                guard panned, let s = dragFrom else { return }
                offset = clamp(CGSize(width: s.width + v.translation.width, height: s.height + v.translation.height), scale)
            }
            .onEnded { v in
                defer { dragFrom = nil; if pointer == nil { arrow() } else { point(at: v.location) } }     // 在外面放開：還給箭頭
                if cam.handed { cam.handed = false; return }
                if let id = cam.carrying { cam.carrying = nil; let f = anywhere(v.location); room.drop(id, f.x, f.y); return }
                guard !panned, editing, v.location.y > inset, let f = fraction(v.location) else { return }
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
        let ax = p.x - stage.width / 2, ay = p.y - inset - stage.height / 2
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
            guard let p = pointer, p.y > inset else { return e }
            if WheelSideways.row(under: e) != nil { return e }      // 指著工具列那幾排：滾輪捲它，不縮放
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

    // 右鍵（或按著 Control 點）：指到的那個角色的選單（ActorMenu）。蓋房子時沒有；點到包裹、空的地方照舊。
    // SwiftUI 的 contextMenu 不知道按在哪一點上，所以自己收；位置照這一下的，滑鼠還沒動過也對
    private func installMenuMonitor() {
        guard cam.menuMonitor == nil else { return }
        cam.menuMonitor = NSEvent.addLocalMonitorForEvents(matching: [.rightMouseDown, .leftMouseDown]) { e in
            guard e.type == .rightMouseDown || e.modifierFlags.contains(.control), let w = e.window, w === player.host,
                  !editing, cam.carrying == nil else { return e }
            let p = CGPoint(x: e.locationInWindow.x - cam.origin.x, y: w.frame.height - e.locationInWindow.y - cam.origin.y)     // RoomWindow.roomPoint 同一套
            guard p.y > inset, Hover.shared.key?.hasPrefix("parcel:") != true, let t = hit(p) else { return e }
            arrow()
            ActorMenu.show(for: t.id, desk: desk)
            return nil
        }
    }

    // ---- 名牌和泡泡 ----

    private func tagLayer(grow: CGFloat) -> some View {
        // 這裡的值（房子在哪、多大）拿到當下的：鏡頭一動整個畫面本來就會重畫，帶新的進去
        let c = center, k = ppx, p = pic, s = scale * grow
        return RoomTagLayer(tags: player.tagBox, gains: desk.gains, critters: desk.critters, place: { x, y in
            CGPoint(x: c.x + (CGFloat(x) * k - p.width / 2) * s, y: c.y + (CGFloat(y) * k - p.height / 2) * s)
        }, box: box, top: inset, near: ui.chrome, unit: k * 2 * CGFloat(max(1, player.zoom)) * s)
    }

    // ---- 包裹（Fx）：落在那隻右邊的地上，點了打開 ----

    /// 還沒落地的包裹：釘在那隻（不在房間裡的話是你）右邊 18 個角色像素，存成房子的細像素（換倍數也在原地）
    /// 包裹放在主人附近一格空地，前面沒有東西擋（RoomEngine.parcelSpot；room.js onFx 'chest'）
    private func pinParcels(_ tags: [RoomTag]) {
        guard !tags.isEmpty, let room = DeskmatesLink.engine?.room else { return }
        let critters = desk.critters, keep = Set(critters.parcels.map(\.id))
        for p in critters.parcels where p.room == nil && !critters.pinning.contains(p.id) {
            critters.pinning.insert(p.id)
            room.parcelSpot(p.id, near: p.actor, keep: keep) { at in
                critters.pinning.remove(p.id)
                if let at { critters.pin(p.id, room: CGPoint(x: at.x, y: at.y)) }
            }
        }
    }

    /// 包裹打開後冒出來的「+5」和跳到左上的金幣（按鈕看得到時才飛）
    private var parcelFlyLayer: some View {
        let c = center, k = ppx, p = pic, s = scale, z = CGFloat(max(1, player.zoom))
        return ParcelFlyLayer(critters: desk.critters, place: { x, y in
            CGPoint(x: c.x + (x * z * k - p.width / 2) * s, y: c.y + (y * z * k - p.height / 2) * s)
        }, top: inset, unit: k * 2 * z * s, coin: ui.chrome && !editing && Config.shared.matesOn && desk.growth != nil ? cam.coinSpot : nil)
        .frame(width: box.width, height: box.height, alignment: .topLeading)
        .opacity(editing ? 0 : 1)
        .allowsHitTesting(false)
    }

    private var parcelLayer: some View {
        let c = center, k = ppx, p = pic, s = scale, z = CGFloat(max(1, player.zoom))
        return ParcelLayer(critters: desk.critters, place: { x, y in
            CGPoint(x: c.x + (x * z * k - p.width / 2) * s, y: c.y + (y * z * k - p.height / 2) * s)
        }, top: inset, unit: k * 2 * z * s) { id in desk.openParcel(id) }
        .frame(width: box.width, height: box.height, alignment: .topLeading)
        .opacity(editing ? 0 : 1)
        .allowsHitTesting(!editing)
    }

    // ---- 上面的按鈕：平常一顆「編輯」；編輯時中間一行說明 ----

    private var controls: some View {
        HStack {
            if let b = desk.build, b.editing {
                Spacer()
                Text(hint(b))
                    .font(.ui(.body))
                    .foregroundStyle(Palette.label)
                    .lineLimit(1)
                    .padding(.horizontal, 12)
                    .frame(height: 26)
                    .background(.ultraThinMaterial, in: Capsule())
                    .environment(\.colorScheme, .dark)
                    .animation(.easeInOut(duration: 0.2), value: hint(b))
                Spacer()
            } else {
                if Config.shared.matesOn, let g = desk.growth { levelChip(g) }
                if scale > 1 {
                    pill(nil, "minus.magnifyingglass", strong: false) {
                        follow = nil
                        withAnimation(.spring(response: 0.45, dampingFraction: 0.88)) { scale = 1; offset = clamp(.zero, 1) }
                    }
                    .transition(.opacity)
                }
                Spacer()
                skyPill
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

    // ---- 「編輯」旁邊的雲：房子的時間和天氣，從上面拉下一排（Windows 的 room/window.js skyBar） ----

    static let times: [(id: String, zh: String, en: String, icon: String)] = [("clock", "跟著時鐘", "Clock", "clock.fill"), ("day", "白天", "Day", "sun.max.fill"),
                                                                            ("dusk", "傍晚", "Dusk", "sun.horizon.fill"), ("night", "夜晚", "Night", "moon.stars.fill")]
    static let skies: [(id: String, zh: String, en: String, icon: String)] = [("auto", "隨季節", "Seasons", "calendar"), ("clear", "晴天", "Clear", "sun.max.fill"),
                                                                            ("rain", "下雨", "Rain", "cloud.rain.fill"), ("snow", "下雪", "Snow", "snowflake"),
                                                                            ("petals", "櫻花", "Petals", "camera.macro"), ("leaves", "落葉", "Leaves", "leaf.fill")]
    /// 招募抽到的天氣（Windows 的 window.js PULLED）
    static let pulled: [(id: String, zh: String, en: String)] = [("fireflies", "螢火蟲", "Fireflies"), ("aurora", "極光", "Aurora"), ("fireworks", "煙火", "Fireworks"), ("fullmoon", "滿月", "Full Moon"), ("bats", "蝙蝠", "Bats"), ("meteors", "流星雨", "Meteor Shower"), ("lanterns", "天燈夜", "Lantern Night"), ("milkyway", "銀河", "Milky Way"), ("ufo", "幽浮", "UFO")]

    /// 點了從上面拉下時間天氣，再點收起來（開著時亮一圈，跟等級一樣）；跟路線一次只開一個
    private var skyPill: some View {
        Button {
            if !ui.skyOpen { ui.routeOpen = false }
            ui.skyOpen.toggle()
        } label: {
            Image(systemName: "cloud.sun")
                .pill(iconOnly: true)
                .overlay(Capsule().strokeBorder(Palette.label3.opacity(ui.skyOpen ? 1 : 0), lineWidth: 1))
        }
        .buttonStyle(PressScale())
        .help(L("時間和天氣", "Time and weather"))
    }

    /// 時間天氣：跟編輯工具列同一種底，一排往旁邊捲，先「時間」再「天氣」。每格一個 SF Symbol 和名字（Windows 照同一個符號畫）
    private var skyBar: some View {
        let now = desk.roomSky
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .bottom, spacing: 10) {
                skyGroup(L("時間", "Time")) {
                    ForEach(Self.times, id: \.id) { o in
                        skyTile(L(o.zh, o.en), o.icon, on: now.time == o.id) { desk.setRoomSky(time: o.id) }
                    }
                }
                Rectangle().fill(Palette.fill).frame(width: 1, height: 64).padding(.bottom, 10)
                skyGroup(L("天氣", "Weather")) {
                    ForEach(Self.skies, id: \.id) { o in
                        skyTile(L(o.zh, o.en), o.icon, on: now.weather == o.id) { desk.setRoomSky(weather: o.id) }
                    }
                }
                Rectangle().fill(Palette.fill).frame(width: 1, height: 64).padding(.bottom, 10)
                // 招募抽到的天氣：跟編輯工具列的東西一樣是像素小圖，還沒抽到的淡淡的
                skyGroup(L("特別天氣", "Special")) {
                    ForEach(Self.pulled, id: \.id) { o in
                        let have = desk.collection?.item("sky:\(o.id)")?.owned ?? false
                        tile(on: have && now.weather == o.id, dim: !have,
                             help: have ? L(o.zh, o.en) : L("還沒解鎖「\(o.zh)」，到招募抽抽看", "Not unlocked yet: \(o.en). Try Recruit"), {
                            if have { desk.setRoomSky(weather: o.id) }
                        }) {
                            thumb("sky:\(o.id)", w: 60, h: 52)
                            Text(L(o.zh, o.en)).font(.ui(.small, true)).lineLimit(1).foregroundStyle(Palette.label)
                        }
                    }
                }
            }
            .padding(.horizontal, 2)
        }
        .padding(.horizontal, 8)
        .padding(.top, 10)
        .padding(.bottom, 6)
        .frame(width: box.width, height: Self.sideBarH)
        .background(Self.barGround)
    }

    private func skyGroup<Content: View>(_ title: String, @ViewBuilder _ tiles: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.ui(.small, true)).foregroundStyle(Palette.label2).padding(.leading, 4)
            HStack(spacing: 6) { tiles() }
        }
    }

    private func skyTile(_ name: String, _ icon: String, on: Bool, _ action: @escaping () -> Void) -> some View {
        tile(on: on, help: name, action) {
            Image(systemName: icon)
                .font(.system(size: 22, weight: .medium))
                .foregroundStyle(Palette.label)
                .frame(width: 60, height: 44)
            Text(name).font(.ui(.small, true)).lineLimit(1).foregroundStyle(Palette.label)
        }
    }

    /// 左上：等級、到下一級的經驗條、金幣（跟「編輯」一起，滑鼠在房子上才出現）。點了下面滑上解鎖路線，再點收起來
    private func levelChip(_ g: DeskmatesLink.Growth) -> some View {
        Button {
            if !ui.routeOpen { ui.routeUI.stage = nil; ui.skyOpen = false }
            ui.routeOpen.toggle()
        } label: { levelChipBody(g) }
            .buttonStyle(PressScale())
    }

    /// 解鎖路線（從上面拉下來，跟編輯工具列同一種底，一排往旁邊捲）。升級禮物要到島上的招募頁抽
    private var routeBar: some View {
        RouteView(desk: desk, ui: ui.routeUI, icons: DeskIcons.shared, narrow: true) {
            NotificationCenter.default.post(name: .deskOpenGift, object: nil)
        }
        .padding(.horizontal, 8)
        .padding(.top, 10)
        .padding(.bottom, 6)
        .frame(width: box.width, height: Self.sideBarH)
        .background(Self.barGround)
    }

    private func levelChipBody(_ g: DeskmatesLink.Growth) -> some View {
        HStack(spacing: 6) {
            Text("Lv \(g.level)").font(.ui(.body, true)).foregroundStyle(Palette.label)
            XPBar(fill: g.fill, width: 44, height: 5)
            ParcelCoins(critters: desk.critters, coins: g.coins, bonus: g.bonus)
        }
        .padding(.horizontal, 12)
        .frame(height: 26)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(Palette.label3.opacity(ui.routeOpen ? 1 : 0), lineWidth: 1))      // 路線開著：亮一圈，再點收起來
        .environment(\.colorScheme, .dark)
        .help(g.next.map { L("還差 \(g.left) 經驗升級，下一站「\($0)」。點開看路線、怎麼賺", "\(g.left) XP to the next level. Next stop: \($0). Click for the route and ways to earn") } ?? L("還差 \(g.left) 經驗升級。點開看路線、怎麼賺", "\(g.left) XP to the next level. Click for the route and ways to earn"))
    }

    /// 鋪地時：地現在最大多大、幾級可以再大
    private var landNote: String {
        guard let g = desk.growth else { return "" }
        if let at = g.landAt, let to = g.landTo {
            return L("（地最大 \(g.land)×\(g.land)，Lv\(at) 可擴到 \(to)×\(to)）", " (the plot is \(g.land)×\(g.land) at most; at Lv\(at) it can grow to \(to)×\(to))")
        }
        return L("（地最大 \(g.land)×\(g.land)）", " (the plot is \(g.land)×\(g.land) at most)")
    }

    private func hint(_ b: BuildState) -> String {
        if let n = b.note, !n.isEmpty { return n }
        if b.mode == "erase" { return L("指到的東西變紅，點一下拆掉，退一半金幣", "What you point at turns red. Click to remove it for half its coins back") }
        if ui.shelf == "house" { return L("點藍圖整間蓋好，地不夠的會幫你鋪", "Click a blueprint to build the whole house; any ground it needs is laid too") }
        if ui.shelf == "terrain" {
            let on = b.build?.blocks.first { $0.on }
            if on?.kind == "stairs" { return L("發綠光的格子可以放樓梯；沒有的話，先疊一塊方塊當高台", "Green tiles can take stairs. None? Stack a block first to climb to") }
            if on?.kind == "spiral" { return L("發綠光的格子可以放旋轉樓梯，一格就繞上去", "Green tiles can take a spiral stair: one tile winds up") }
            return on != nil ? L("點頂面往上疊，點側面往旁邊接，點空地往外鋪地", "Click a top to stack, a side to extend, bare ground to lay more land") + landNote : L("選一種方塊或樓梯，再點房子蓋上去", "Pick a block or stairs, then click the house to build")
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
        return b.tool == nil ? L("選一樣零件，再點房子放下去", "Pick a piece, then click the house to place it") : L("點房子放下去，點房子裡的東西可以搬", "Click the house to place it. Click something in the house to move it")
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
                    Text(L("完成", "Done")).pill(.primary)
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
            .frame(height: 114)
        }
        .padding(.horizontal, 8)
        .padding(.top, 10)
        .padding(.bottom, 6)
        .frame(width: box.width, height: Self.editBarH)
        .background(Self.barGround)
    }

    private func tile<Content: View>(on: Bool, dim: Bool = false, width: CGFloat = 76, height: CGFloat = 84, help: String, _ action: @escaping () -> Void, @ViewBuilder _ content: () -> Content) -> some View {
        Button(action: action) {
            VStack(spacing: 3) { content() }
                .frame(width: width, height: height)
                .tileLook(on: on)
                .opacity(dim ? 0.45 : 1)
        }
        .buttonStyle(PressScale())
        .help(help)
    }

    /// 編輯工具列一格多大（Windows 是 window.js PIECE、window.css .rw-edit .rw-tile）
    static let pieceW: CGFloat = 96, pieceH: CGFloat = 112

    private func partTile(_ i: BuildState.Item, _ b: BuildState) -> some View {
        let on = b.tool?.type == i.type && b.mode != "erase"
        return tile(on: on, width: Self.pieceW, height: Self.pieceH, help: i.name, { ui.confirm = nil; desk.buildOp("pick", ["type": i.type]) }) {
            thumb("obj:\(i.type)", w: 84, h: 84)
            price(i.price, on: on)
        }
    }

    // 方塊、樓梯：點了之後點房子蓋上去
    private func buildTile(_ k: BuildState.Piece, _ b: BuildState) -> some View {
        let on = k.on && b.mode != "erase"
        return tile(on: on, dim: !k.have, width: Self.pieceW, height: Self.pieceH, help: k.have ? k.name : L("還沒解鎖「\(k.name)」，到招募抽抽看", "Not unlocked yet. Try Recruit"), {
            ui.confirm = nil; desk.buildOp("block", ["kind": k.kind, "id": k.id])
        }) {
            thumb("block:\(k.id)", w: 84, h: 84)
            price(k.price, on: on)
        }
    }

    // 地板：點了之後點房子的某一層換上去；牆：點了之後點地板的邊一面一面蓋
    private func styleTile(_ k: BuildState.Piece, _ b: BuildState) -> some View {
        let on = k.on && b.mode != "erase"
        return tile(on: on, dim: !k.have, width: Self.pieceW, height: Self.pieceH, help: k.have ? k.name : L("還沒解鎖「\(k.name)」，到招募抽抽看", "Not unlocked yet. Try Recruit"), {
            ui.confirm = nil; desk.buildOp("paint", ["key": k.kind, "id": k.id])
        }) {
            thumb("\(k.kind):\(k.id)", w: 84, h: 84)
            Text(k.name).font(.ui(.small, true)).lineLimit(1).foregroundStyle(Palette.label)
        }
    }

    // 藍圖：點一下問要付多少，再點一下「確定」整間蓋好（帶上看到的價錢，中間變了引擎會說新價錢）
    private func planTile(_ p: BuildState.Plan) -> some View {
        let ok = p.fits && p.missing == 0
        let asking = ui.confirm == p.id
        let line = asking ? (p.pay > 0 ? L("再點一下：付 \(p.pay)", "Click again: pay \(p.pay)") : p.pay < 0 ? L("再點一下：退 \(-p.pay)", "Click again: \(-p.pay) back") : L("再點一下蓋", "Click again to build"))
            : !p.fits ? L("要 \(p.need)×\(p.need) 的地", "Needs a \(p.need)×\(p.need) plot") : p.missing > 0 ? L("還缺 \(p.missing) 樣", "\(p.missing) missing") : p.on ? L("現在住這間", "Living here") : L("\(p.total) 金幣", "\(p.total) coins")
        return tile(on: p.on, dim: !ok, width: 140, height: Self.pieceH, help: p.desc, {
            if !ok { ui.confirm = nil; desk.buildOp("plan", ["id": p.id, "dry": true]); return }
            if asking { ui.confirm = nil; desk.buildOp("plan", ["id": p.id, "pay": p.pay]) } else { ui.confirm = p.id }
        }) {
            thumb("bp:\(p.id)", w: 128, h: 68, smooth: true)
            Text(p.name).font(.ui(.small, true)).lineLimit(1)
                .foregroundStyle(Palette.label)
            Text(line).font(.ui(.small, true)).monospacedDigit().lineLimit(1)
                .foregroundStyle(asking ? Palette.orange : ok && !p.on ? Palette.yellow : Palette.label2)
        }
        .background(RoundedRectangle(cornerRadius: Radius.tile, style: .continuous).fill(asking ? Palette.fill : .clear))
    }

    private func price(_ n: Int, on: Bool) -> some View {
        HStack(spacing: 3) {
            Image(systemName: "circle.fill").font(.system(size: 7)).foregroundStyle(Palette.yellow)
            Text("\(n)").font(.ui(.small, true)).monospacedDigit()
                .foregroundStyle(Palette.label)
        }
    }

    /// 小圖：放大塞進格子，一格畫整數個螢幕像素（不糊），最多 3 倍（小杯子不會比沙發還大）；太大的（整間房子）照比例縮
    private func thumb(_ id: String, w: CGFloat, h: CGFloat, smooth: Bool = false) -> some View {
        Group {
            if let img = thumbs.image(id, room: room) {
                let s = img.size, k0 = min(w / max(1, s.width), h / max(1, s.height))
                let k = k0 >= 1 && !smooth ? min(3, (k0 * dpr).rounded(.down) / dpr) : k0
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
            Text(title).pill(on: on)
        }
        .buttonStyle(PressScale())
    }

    private func pill(_ title: String?, _ icon: String?, strong: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if let icon { Image(systemName: icon) }
                if let title { Text(title) }
            }
            .pill(strong ? .chosen : .action, iconOnly: title == nil)
        }
        .buttonStyle(PressScale())
    }
}

