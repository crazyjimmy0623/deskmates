import AppKit
import SwiftUI
import Combine

// 拖曳模式（Windows 的 orb.js、orb-motion.js 搬過來）：島可以從頂部拉下來變成一顆黑色水滴，放在螢幕哪裡都行。
// 放著時是一條扁的黑條（時間，在放歌時右邊多封面和跳動的小條），上面站著一隻夥伴；滑到上面停一下長出卡片，
// 點一下開關。按住拖：黑條縮回球裡變成圓的水滴，跟著滑鼠（彈簧，快拉會落後一點、急停會衝過頭），順著方向拉長、
// 夥伴跳一下、往後仰；放手會再滑一段、壓扁一下，黑條再長出來。拖到螢幕頂端中間（出現虛線的槽）放手：吸上去變回島。
//
// 視窗 312 × 90（點），球的 48 方格在 (132, 38)；只有黑條、球、夥伴接滑鼠，其他地方穿透（每格看滑鼠在哪）

/// 圓球畫成什麼樣子（每格由 OrbController 算好）
struct OrbShape: Equatable {
    var spread: CGFloat = 1        // 黑條長出來多少（0 沒有、1 整條，彈簧會稍微超過）
    var flat: CGFloat = 1          // 球壓扁成黑條的高（0 圓、1 扁）
    var half: CGFloat = 40         // 黑條半寬
    var hover: CGFloat = 0         // 指著：球大一點
    var press: CGFloat = 0         // 按著：往下壓一點
    var dock: CGSize? = nil        // 吸回頂部：攤成這麼大的膠囊
    // 拖著的變形：位移、順著方向拉長、落地壓扁
    var ox: CGFloat = 0, oy: CGFloat = 0
    var mag: CGFloat = 0, ang: CGFloat = 0
    var squash: CGFloat = 0
    // 夥伴：跳、落後、往後仰
    var mx: CGFloat = 0, my: CGFloat = 0, lean: CGFloat = 0
    var words: Bool = true         // 上面的字看不看得到
    var hidden = false             // 卡片打開了（卡片從這條長出來，這裡先藏起來）
}

/// 站在球上的那隻
struct OrbMate: Equatable {
    let image: NSImage
    let size: CGSize
    let feet: CGFloat          // 圖裡腳底離圖底多少點（站在黑條上要往下移這麼多）
    let key: String
    static func == (a: OrbMate, b: OrbMate) -> Bool { a.key == b.key }
}

final class OrbLook: ObservableObject {
    @Published var shape = OrbShape()
    @Published var mate: OrbMate?
    @Published var playing = false
    @Published var art: NSImage?
    @Published var wait = false        // 有 AI 在等你：黑條描一圈琥珀色
    @Published var low = false         // 電量低：右邊一個小紅點
    @Published var alert = false
    @Published var update: UpdateSay?  // 有新版本：時間旁邊的小圖示（IslandUpdate.swift）
}

enum OrbGeo {
    static let size = CGSize(width: 312, height: 90)
    static let ball: CGFloat = 48
    static let ballOrigin = CGPoint(x: 132, y: 38)     // 視窗左上原點
    static let cx: CGFloat = 156                       // 球的中線
    static let barY: CGFloat = 47, barH: CGFloat = 30  // 黑條
    static let cy: CGFloat = 62                        // 球心（放著時＝黑條的中線）
    static let mid: CGFloat = 8, pad: CGFloat = 12     // 黑條：中線到字、字到兩端
    static let songW: CGFloat = 18 + 6 + 16            // 封面＋跳動的小條
    static let ringW: CGFloat = 14 + 6                 // 有新版本的小圖示
    static let font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .semibold)
}

/// 圓球的畫面：黑色的部分畫在同一層（模糊再切銳利，球和黑條接起來像同一灘水），字、夥伴畫在上面
struct OrbView: View {
    @ObservedObject var look: OrbLook
    @ObservedObject var pomodoro: Pomodoro

    var body: some View {
        let s = look.shape
        ZStack(alignment: .topLeading) {
            goo(s)
            words(s)
            mate(s)
        }
        .frame(width: OrbGeo.size.width, height: OrbGeo.size.height, alignment: .topLeading)
        .opacity(s.hidden ? 0 : 1)
        .animation(.easeOut(duration: s.hidden ? 0.11 : 0.07), value: s.hidden)
    }

    /// 球加黑條：一層模糊再切銳利（黏在一起的水）
    private func goo(_ s: OrbShape) -> some View {
        Canvas { ctx, _ in
            ctx.addFilter(.alphaThreshold(min: 0.5, color: .black))
            ctx.addFilter(.blur(radius: 3.6))
            ctx.drawLayer { l in
                // 黑條：從中間往兩邊長，長的途中扁一點（彈出來的果凍）
                let sx = max(0, s.spread)
                if sx > 0.01 && s.dock == nil {
                    let w = (s.half * 2 + 8) * sx, h = OrbGeo.barH * (1 + (1 - min(1, sx)) * 0.12 - max(0, sx - 1) * 1.6)
                    let r = CGRect(x: OrbGeo.cx - w / 2, y: OrbGeo.cy - h / 2, width: w, height: h)
                    l.fill(Path(roundedRect: r, cornerRadius: min(h, w) / 2, style: .continuous), with: .color(.black))
                }
                // 球（拖著時跟著拉長、壓扁）
                var t = CGAffineTransform(translationX: OrbGeo.cx + s.ox, y: OrbGeo.cy + s.oy)
                t = t.rotated(by: s.ang).scaledBy(x: 1 + s.mag, y: 1 - s.mag * 0.65).rotated(by: -s.ang)
                t = t.scaledBy(x: 1 + s.squash, y: 1 - s.squash)
                l.transform = t
                if let d = s.dock {
                    let r = CGRect(x: -d.width / 2, y: -d.height / 2, width: d.width, height: d.height)
                    l.fill(Path(roundedRect: r, cornerRadius: d.height / 2, style: .continuous), with: .color(.black))
                } else {
                    let k = 1 + 0.1 * s.hover - 0.04 * s.press
                    let w = 40 * k, h = 40 * k * (1 - 0.25 * s.flat) * (1 - 0.06 * s.press)
                    l.fill(Path(ellipseIn: CGRect(x: -w / 2, y: -h / 2, width: w, height: h)), with: .color(.black))
                }
            }
        }
        .frame(width: OrbGeo.size.width, height: OrbGeo.size.height)
        .overlay(alignment: .topLeading) {
            // 有 AI 在等你、島叫你：黑條（或水滴）內緣一圈琥珀色
            let on = look.wait || look.alert
            let r = s.spread > 0.5 && s.dock == nil ? CGRect(x: OrbGeo.cx - s.half, y: OrbGeo.barY, width: s.half * 2, height: OrbGeo.barH)
                                                     : CGRect(x: OrbGeo.cx - 20 + s.ox, y: OrbGeo.cy - 20 + s.oy, width: 40, height: 40)
            Capsule().strokeBorder(Color(red: 1, green: 0.71, blue: 0.28), lineWidth: 1.5)
                .shadow(color: Color(red: 1, green: 0.71, blue: 0.28).opacity(0.6), radius: 4)
                .frame(width: r.width, height: r.height)
                .offset(x: r.minX, y: r.minY)
                .opacity(on ? 1 : 0)
                .animation(.easeInOut(duration: 0.24), value: on)
            if look.low && s.dock == nil {
                Circle().fill(Color(red: 1, green: 0.37, blue: 0.34)).frame(width: 6, height: 6)
                    .offset(x: s.spread > 0.5 ? OrbGeo.cx + s.half - 9 : OrbGeo.cx + 12 + s.ox, y: OrbGeo.cy + 6 + s.oy)
            }
        }
        .allowsHitTesting(false)
    }

    /// 黑條上的字：時間（番茄鐘在跑時是倒數），放歌時右邊是封面和跳動的小條
    private func words(_ s: OrbShape) -> some View {
        let half = s.half
        return ZStack(alignment: .topLeading) {
            if look.playing {
                BarClock(p: pomodoro)
                    .frame(width: half - OrbGeo.mid, height: OrbGeo.barH)
                    .offset(x: OrbGeo.cx - half, y: OrbGeo.barY)
                HStack(spacing: 6) {
                    if let a = look.art {
                        Image(nsImage: a).resizable().aspectRatio(contentMode: .fill)
                            .frame(width: 18, height: 18).clipShape(Circle())
                    }
                    LevelBars()
                    ring
                }
                .frame(width: half - OrbGeo.mid, height: OrbGeo.barH)
                .offset(x: OrbGeo.cx + OrbGeo.mid, y: OrbGeo.barY)
            } else {
                HStack(spacing: 6) { BarClock(p: pomodoro); ring }
                    .frame(width: half * 2, height: OrbGeo.barH)
                    .offset(x: OrbGeo.cx - half, y: OrbGeo.barY)
            }
        }
        .font(.ui(.body, true).monospacedDigit())
        .foregroundStyle(.white)
        .lineLimit(1)
        .opacity(s.words ? 1 : 0)
        .animation(s.words ? .easeOut(duration: 0.22).delay(0.3) : .easeOut(duration: 0.09), value: s.words)
        .allowsHitTesting(false)
    }

    @ViewBuilder private var ring: some View {
        if let say = look.update { UpdateRing(say: say, size: 14).transition(.scale.combined(with: .opacity)) }
    }

    /// 站在球上（放著時站在黑條上）的夥伴：拿起來跳一下，拖著往後仰
    @ViewBuilder private func mate(_ s: OrbShape) -> some View {
        if let m = look.mate, s.dock == nil {
            let feet = OrbGeo.barY + (1 - s.flat) * (OrbGeo.cy - 20 - OrbGeo.barY) + 1
            Image(nsImage: m.image).resizable().interpolation(.none)
                .frame(width: m.size.width, height: m.size.height)
                .rotationEffect(.degrees(s.lean), anchor: .bottom)
                .offset(x: OrbGeo.cx - m.size.width / 2 + s.ox + s.mx,
                        y: feet - m.size.height + m.feet + s.oy + s.my + 22 * s.squash * 0.9)
                .allowsHitTesting(false)
        }
    }
}

/// 放歌時的四條小音量
private struct LevelBars: View {
    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 20)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            HStack(alignment: .bottom, spacing: 2) {
                ForEach(0..<4, id: \.self) { i in
                    let p = [0.9, 0.64, 0.78, 0.56][i], d = [0, -0.2, -0.42, -0.09][i]
                    let k = 0.25 + 0.75 * (0.5 + 0.5 * sin((t - d) / p * .pi))
                    RoundedRectangle(cornerRadius: 1).fill(Palette.on)
                        .frame(width: 2.5, height: 12 * k)
                }
            }
            .frame(height: 12, alignment: .bottom)
        }
    }
}

/// 圓球的視窗：滑鼠按下記起來，拖、放開、點一下都由 OrbController 每格看滑鼠判斷
final class OrbHost: NSHostingView<OrbView> {
    var onDown: (NSEvent) -> Void = { _ in }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    // 裡面的畫面都不接滑鼠（allowsHitTesting(false)），SwiftUI 會說「這裡沒東西」、點擊就被丟掉：整塊自己接
    // （滑鼠不在球、黑條、夥伴上時，視窗本身就不收滑鼠：OrbController.poll）
    override func hitTest(_ point: NSPoint) -> NSView? { self }
    override func mouseDown(with e: NSEvent) { onDown(e) }
    override func mouseDragged(with e: NSEvent) {}
    override func mouseUp(with e: NSEvent) {}
}

/// 螢幕頂端那條虛線的槽：拿著水滴靠近時淡淡出現，在範圍裡放手就吸回去（亮主題色）
/// 樣子跟要吸回去的那條一樣：膠囊，或瀏海（有瀏海的螢幕、或選了「瀏海」：貼著頂端，只有下面兩角圓，上緣在螢幕外）
struct DockSlot: View {
    @ObservedObject var box: DockSlotBox
    var body: some View {
        let on = box.active
        Group {
            if box.notch {
                outline(UnevenRoundedRectangle(cornerRadii: .init(topLeading: 0, bottomLeading: 12, bottomTrailing: 12, topTrailing: 0), style: .continuous), on)
                    .frame(width: box.size.width, height: box.size.height + 2)
                    .offset(y: -1)
            } else {
                outline(Capsule(), on)
                    .frame(width: box.size.width, height: box.size.height)
            }
        }
            .scaleEffect(on ? 1.04 : 0.9 + 0.08 * box.near, anchor: box.notch ? .top : .center)
            .opacity(on ? 1 : box.near * 0.85)
            .animation(.spring(response: 0.28, dampingFraction: 0.6), value: on)
            .animation(.easeOut(duration: 0.16), value: box.near)
            .frame(width: box.size.width + 40, height: box.size.height + 30)
    }

    private func outline<S: InsettableShape>(_ s: S, _ on: Bool) -> some View {
        s.strokeBorder(on ? Palette.accent.opacity(0.95) : Palette.label2, style: StrokeStyle(lineWidth: 1.5, dash: on ? [] : [5, 4]))
            .background(s.fill(Color.black.opacity(on ? 0.6 : 0.3)))
            .shadow(color: on ? Palette.accent.opacity(0.5) : .clear, radius: 9)
    }
}

final class DockSlotBox: ObservableObject {
    @Published var near: CGFloat = 0
    @Published var active = false
    @Published var size = CGSize(width: 220, height: 34)
    @Published var notch = false        // 瀏海的樣子（貼著頂端）
}

/// 把圓球放到哪：存在這台電腦（螢幕的編號＋在可用範圍裡的比例），換解析度、接別的螢幕也找得回來
struct OrbSpot: Codable {
    var display: UInt32
    var x: Double
    var y: Double
}

final class OrbController {
    let look = OrbLook()
    var panel: NSPanel?
    private var link: CADisplayLink?
    private var lastT: CFTimeInterval = 0
    private let slot = DockSlotBox()
    private var slotPanel: NSPanel?

    // 跟島講的話
    var onToggle: () -> Void = {}                 // 點一下：開關卡片
    var onHover: () -> Void = {}                  // 指著停一下：長出卡片
    var onPress: () -> Void = {}                  // 按下去（卡片在長也先收）
    var onMoved: () -> Void = {}                  // 放下來了（卡片要改從新的地方長）
    var onDock: (CGFloat) -> Void = { _ in }                   // 吸回頂部了：變回島
    var dockScreen: () -> NSScreen? = { nil }     // 島在哪個螢幕（吸回去的槽在那台的頂端中間）
    var dockNotch: () -> Bool = { false }         // 吸回去的那條是瀏海的樣子（貼著頂端）：槽也畫成那樣
    var dockSlot: () -> CGRect? = { nil }         // 島原本那條黑的（螢幕座標）：槽畫成它的大小、吸到那裡

    // 拖：視窗跟著滑鼠走（彈簧），按下的那一點一直在手下
    private var press: (at: CGPoint, offset: CGPoint)?     // 按下去還沒拖（螢幕座標、按在球左上的哪裡）
    private(set) var carrying = false
    private var grabbed = false                  // 從島上拉下來的：按鈕按在島的面板上，放開要自己看
    private var offset = CGPoint.zero            // 手抓著球的哪一點（離球左上）
    private var pos = CGPoint.zero, vel = CGPoint.zero, target = CGPoint.zero   // 球左上（螢幕座標，左下原點）
    private var armed = false                    // 離開過頂端的範圍了（從島拉下來一開始就在範圍裡，要先出去過才會吸）
    private var docking: (from: CGPoint, to: CGPoint, t0: CFTimeInterval, T: Double, asked: Bool)?
    // 水滴的變形
    private var sim = (vx: 0.0, vy: 0.0, wx: 0.0, wy: 0.0)
    private var d = (x: 0.0, y: 0.0, vx: 0.0, vy: 0.0)       // 拉長（沿著動的方向）
    private var o = (x: 0.0, y: 0.0, vx: 0.0, vy: 0.0)       // 落後的位移
    private var q = (x: 0.0, vx: 0.0)                        // 落地壓扁
    private var m = (x: 0.0, y: 0.0, vx: 0.0, vy: 0.0)       // 夥伴：落後、跳
    private var spread = Spring(1, response: 0.42, damping: 0.5)
    private var flat = Spring(1, response: 0.3, damping: 0.7)
    private var hoverS = Spring(0, response: 0.2, damping: 0.6)
    private var pressS = Spring(0, response: 0.14, damping: 0.8)
    private var spreadAt: CFTimeInterval = 0     // 放下後黑條等一下才長出來
    private var inside = false                   // 滑鼠在球、黑條、夥伴上
    private var hoverWork: DispatchWorkItem?
    private var quietUntil: CFTimeInterval = 0   // 剛放下：滑鼠本來就在上面，不算指過來
    private var half: CGFloat = 40
    private var timeText = ""
    private var lastPlaying = false

    static let spotKey = "orbSpot"

    /// 圓球現在看得到。視窗本身一直放在畫面上（收起來時是透明的、不接滑鼠）：從島上扯下來那一格只要搬過去、
    /// 變不透明，不用現在才叫系統把視窗放上去（那要十幾毫秒，球會在手下頓一下）
    private(set) var visible = false
    private var frac = CGPoint.zero              // 視窗只能放在整數點上：剩下不到一點的由畫面補（慢慢拖才不會一格一格跳）

    // ---- 視窗 ----

    func makePanel(pomodoro: Pomodoro) {
        guard panel == nil else { return }
        let p = NSPanel(contentRect: NSRect(origin: .zero, size: OrbGeo.size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.floatOverIsland(level: Int(CGWindowLevelForKey(.mainMenuWindow)) + 2, clicks: false)
        p.ignoresMouseEvents = true
        let host = OrbHost(rootView: OrbView(look: look, pomodoro: pomodoro))
        host.onDown = { [weak self] e in self?.mouseDown(e) }
        p.contentView = host
        panel = p
        let l = host.displayLink(target: self, selector: #selector(frame(_:)))
        l.isPaused = true
        l.add(to: .main, forMode: .common)
        link = l
        park()
        DispatchQueue.main.async { [weak self] in self?.makeSlot() }     // dockScreen 要等島接好才問得到
    }

    /// 收起來：透明、不接滑鼠，留在畫面上等下次用（已經是水滴的樣子，一拿出來就是）
    private func park() {
        guard let p = panel else { return }
        visible = false
        p.alphaValue = 0
        p.ignoresMouseEvents = true
        look.shape.dock = nil
        look.shape.hidden = false
        spread.snap(0)
        flat.snap(0)
        look.shape.spread = 0
        look.shape.flat = 0
        look.shape.words = false
        if !p.isVisible {
            p.orderFrontRegardless()
            IslandSpace.shared?.adopt(p)
        }
    }

    /// 拿出來
    private func reveal() {
        guard let p = panel else { return }
        visible = true
        p.alphaValue = 1
        if !p.isVisible {
            p.orderFrontRegardless()
            IslandSpace.shared?.adopt(p)
        }
    }

    /// 球的方格現在在螢幕的哪（左下原點）
    var ball: CGRect {
        guard let f = panel?.frame else { return .zero }
        return CGRect(x: f.minX + OrbGeo.ballOrigin.x, y: f.maxY - OrbGeo.ballOrigin.y - OrbGeo.ball, width: OrbGeo.ball, height: OrbGeo.ball)
    }

    /// 放著時那條黑的（卡片從這裡長出來；螢幕座標）
    var bar: CGRect {
        let b = ball
        return CGRect(x: b.midX - half, y: b.midY - OrbGeo.barH / 2, width: half * 2, height: OrbGeo.barH)
    }

    private func place(_ x: CGFloat, _ y: CGFloat) {
        guard let p = panel else { return }
        let ex = x - OrbGeo.ballOrigin.x, ey = y + OrbGeo.ball + OrbGeo.ballOrigin.y - OrbGeo.size.height
        let o = CGPoint(x: ex.rounded(), y: ey.rounded())
        frac = CGPoint(x: ex - o.x, y: ey - o.y)
        if p.frame.origin != o { p.setFrameOrigin(o) }
    }

    /// 存起來的位置（沒有＝主螢幕右邊中間）
    static func savedSpot() -> (NSScreen, CGPoint)? {
        let all = NSScreen.screens
        guard let main = all.first else { return nil }
        var spot: OrbSpot?
        if let d = UserDefaults.standard.data(forKey: spotKey) { spot = try? JSONDecoder().decode(OrbSpot.self, from: d) }
        let scr = all.first { $0.displayID == spot?.display } ?? main
        let a = scr.visibleFrame, n = OrbGeo.ball
        let w = max(0, a.width - n), h = max(0, a.height - n)
        let fx = spot.map { CGFloat($0.x) } ?? (w - 12) / max(1, w), fy = spot.map { CGFloat($0.y) } ?? 0.5
        return (scr, CGPoint(x: a.minX + min(max(0, fx), 1) * w, y: a.maxY - n - min(max(0, fy), 1) * h))
    }

    private func save() {
        let b = ball
        guard let scr = NSScreen.screens.first(where: { $0.frame.contains(CGPoint(x: b.midX, y: b.midY)) }) ?? NSScreen.screens.first, let id = scr.displayID else { return }
        let a = scr.visibleFrame, n = OrbGeo.ball
        let s = OrbSpot(display: id, x: Double((b.minX - a.minX) / max(1, a.width - n)), y: Double((a.maxY - n - b.minY) / max(1, a.height - n)))
        if let d = try? JSONEncoder().encode(s) { UserDefaults.standard.set(d, forKey: Self.spotKey) }
    }

    /// 放回存著的地方（螢幕換了、開機）：放著時整條黑的都在螢幕裡
    func restore() {
        guard !carrying, docking == nil, let (scr, p) = Self.savedSpot() else { return }
        let a = scr.visibleFrame, reach: CGFloat = half - OrbGeo.ball / 2 + 4
        let x = a.width > OrbGeo.ball + 2 * reach ? min(max(p.x, a.minX + reach), a.maxX - OrbGeo.ball - reach) : p.x
        place(x, p.y)
    }

    func show() {
        guard panel != nil else { return }
        look.shape.hidden = false
        if !visible {
            restore()
            spread.snap(1)
            flat.snap(1)
            reveal()
        }
        wake()
    }

    func hide() {
        hoverWork?.cancel()
        carrying = false
        press = nil
        docking = nil
        park()
        hideSlot()
    }

    private func wake() { link?.isPaused = false }

    // ---- 島給的東西：時間的寬、歌、夥伴、等你、電量 ----

    func update(time: String, playing: Bool, art: NSImage?, mate: OrbMate?, wait: Bool, low: Bool, say: UpdateSay?) {
        let ring = say != nil, rings = ring != (look.update != nil)
        if look.update != say { withAnimation(Motion.glide) { look.update = say } }
        if look.playing != playing { look.playing = playing }
        if look.art !== art { look.art = art }
        if look.mate != mate { look.mate = mate }
        if look.wait != wait { look.wait = wait }
        if look.low != low { look.low = low }
        if time != timeText || playing != lastPlaying || rings {
            timeText = time
            lastPlaying = playing
            let tw = ceil((time as NSString).size(withAttributes: [.font: OrbGeo.font]).width) + 4
            let more = ring ? OrbGeo.ringW : 0
            let h = playing ? OrbGeo.mid + max(tw, OrbGeo.songW + more) + OrbGeo.pad : max(30, (tw + more) / 2 + OrbGeo.pad + 2)
            if abs(h - half) > 0.5 {
                half = h
                if visible, !carrying, docking == nil {       // 黑條變寬：整條還是要在螢幕裡
                    let was = panel?.frame.origin
                    restore()
                    if panel?.frame.origin != was { onMoved() }
                }
                wake()
            }
        }
    }

    func flash() {
        look.alert = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) { [weak self] in self?.look.alert = false }
    }

    /// 卡片打開了：這條藏起來（卡片從它的形狀長出來），收回去後再出來
    func covered(_ on: Bool) {
        let on = on && !carrying && docking == nil      // 拿在手上（卡片還在後面收）：不藏
        if look.shape.hidden != on { look.shape.hidden = on; wake() }
        if !on { quietUntil = CACurrentMediaTime() + 0.6 }
    }

    // ---- 滑鼠 ----

    /// 滑鼠在球、黑條、夥伴上嗎（螢幕座標）
    private func hit(_ m: CGPoint) -> Bool {
        guard let f = panel?.frame, visible else { return false }
        let p = CGPoint(x: m.x - f.minX, y: f.maxY - m.y)
        let c = CGPoint(x: OrbGeo.cx, y: OrbGeo.cy)
        if hypot(p.x - c.x, p.y - c.y) <= OrbGeo.ball / 2 { return true }
        if spread.value > 0.5, CGRect(x: OrbGeo.cx - half, y: OrbGeo.barY, width: half * 2, height: OrbGeo.barH).insetBy(dx: -1, dy: -1).contains(p) { return true }
        if let mt = look.mate {
            let feet = OrbGeo.barY + (1 - flat.value) * (OrbGeo.cy - 20 - OrbGeo.barY) + 1
            let r = CGRect(x: OrbGeo.cx - mt.size.width / 2, y: feet - mt.size.height + mt.feet, width: mt.size.width, height: mt.size.height - mt.feet)
            if r.insetBy(dx: -1, dy: -1).contains(p) { return true }
        }
        return false
    }

    /// 島每格叫一次（60 次／秒）：滑鼠在不在上面（接不接點擊）、指著停一下就長出卡片
    func poll() {
        guard let p = panel, visible, docking == nil else { return }
        let mouse = NSEvent.mouseLocation
        let on = hit(mouse) && !look.shape.hidden
        let busy = carrying || press != nil
        p.ignoresMouseEvents = !(on || busy)
        if on != inside {
            inside = on
            hoverS.target = on && !carrying ? 1 : 0
            wake()
            hoverWork?.cancel()
            if on && !busy && NSEvent.pressedMouseButtons & 1 == 0 && CACurrentMediaTime() > quietUntil {
                // 指著停一下才長（直接按下去拖的不會先閃出卡片）
                let w = DispatchWorkItem { [weak self] in
                    guard let self, self.inside, self.press == nil, !self.carrying else { return }
                    self.onHover()
                }
                hoverWork = w
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.18, execute: w)
            }
        }
    }

    private func mouseDown(_ e: NSEvent) {
        guard !carrying, docking == nil else { return }
        hoverWork?.cancel()
        let at = NSEvent.mouseLocation, b = ball
        press = (at, CGPoint(x: at.x - b.minX, y: at.y - b.minY))
        pressS.target = 1
        onPress()
        wake()
    }

    /// 從島上拉下來：水滴已經在手下（at＝螢幕上的球心），跟著滑鼠，放開就放下
    func grab(at c: CGPoint) {
        guard panel != nil else { return }
        place(c.x - OrbGeo.ball / 2, c.y - OrbGeo.ball / 2)
        look.shape.hidden = false
        look.shape.dock = nil
        reveal()
        let m0 = NSEvent.mouseLocation, b = ball
        offset = CGPoint(x: m0.x - b.minX, y: m0.y - b.minY)
        grabbed = true
        startCarry()
        armed = false
        // 剛扯斷：瘦長、一路彈回圓的，往上吸一點再掉下來，夥伴被拋起來
        spread.snap(0)
        flat.snap(0)
        d = (0, 0, 0, 0)
        o = (0, -5, 0, 0)
        q = (-0.2, -0.6)
        m.vy -= 120
    }

    /// 卡片開著時從島的位置拉走（拖曳模式裡）：直接帶著走
    func carryFromCard() {
        let m0 = NSEvent.mouseLocation, b = ball
        offset = CGPoint(x: min(max(m0.x - b.minX, 0), OrbGeo.ball), y: min(max(m0.y - b.minY, 0), OrbGeo.ball))
        grabbed = true
        covered(false)
        startCarry()
    }

    private func startCarry() {
        press = nil
        carrying = true
        pos = ball.origin
        vel = .zero
        target = pos
        armed = false
        lastT = 0
        hoverWork?.cancel()
        pressS.target = 0
        hoverS.target = 0
        spread.target = 0
        spread.response = 0.28
        spread.damping = 1
        flat.target = 0
        m.vy -= 90          // 拿起來：夥伴跳一下
        let ms = NSEvent.mouseLocation
        sim.wx = ms.x; sim.wy = ms.y
        wake()
    }

    private func endCarry() {
        carrying = false
        grabbed = false
        // 放在頂端的範圍裡，或往那裡丟：吸上去變回島
        let ahead = CGPoint(x: pos.x + vel.x * 0.12, y: pos.y + vel.y * 0.12)
        if armed, [target, pos, ahead].contains(where: dockZone) { dock(); return }
        hideSlot()
        // 放下：視窗直接到滑鼠那裡，還差的那段、還有多快，由水滴自己滑過去（衝過頭再回來）
        let flingX = pos.x - target.x, flingY = pos.y - target.y
        place(target.x, target.y)
        o.x = Double(min(max(flingX, -120), 120))
        o.y = Double(min(max(-flingY, -30), 4))
        o.vx = Double(min(max(vel.x, -1500), 1500))
        o.vy = Double(min(max(-vel.y, -1500), 1500))
        let (sx, sy) = Self.clampLen(Double(vel.x) / 900, Double(-vel.y) / 900, 0.34)
        d.x = sx; d.y = sy
        q.vx += min(2.5, Double(hypot(vel.x, vel.y)) / 900) + 2.2      // 落地壓扁（停得越急越扁）
        m.vy -= 70
        quietUntil = CACurrentMediaTime() + 1.5
        flat.target = 1
        spread.response = 0.42
        spread.damping = 0.5
        spreadAt = CACurrentMediaTime() + 0.15
        save()
        restore()
        onMoved()
        wake()
    }

    // ---- 吸回頂部 ----

    /// 島那台螢幕的頂端中間：球心在這裡面放手就變回島
    private func dockZone(_ p: CGPoint) -> Bool {
        guard let scr = dockScreen() else { return false }
        let a = scr.visibleFrame, n = OrbGeo.ball
        return a.maxY - (p.y + n / 2) <= 70 && abs(p.x + n / 2 - a.midX) <= 260
    }

    /// 槽在哪（螢幕座標）
    private func slotRect(_ scr: NSScreen) -> CGRect {
        if let r = dockSlot(), r.width > 0 { return r }
        return CGRect(x: scr.frame.midX - 110, y: scr.frame.maxY - 34, width: 220, height: 34)
    }

    /// 拖著時：越靠近頂端中間，槽越清楚；進了範圍就被吸過去一點
    private func dockPull(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
        guard let scr = dockScreen() else { hideSlot(); return CGPoint(x: x, y: y) }
        let n = OrbGeo.ball, cx = x + n / 2, cy = y + n / 2
        let a = scr.visibleFrame, s = slotRect(scr)
        let to = CGPoint(x: s.midX - n / 2, y: s.midY - n / 2)
        let dx = abs(cx - a.midX), dy = a.maxY - cy
        let inZone = dy <= 70 && dx <= 260
        if !inZone { armed = true }
        let near = max(0, min(1, 1 - (dy - 70) / 330)) * max(0, min(1, 1 - (dx - 260) / 420))
        let active = inZone && armed
        showSlot(s, near: near, active: active)
        guard armed else { return CGPoint(x: x, y: y) }
        let k = active ? 0.62 : 0.1 * near * near
        return CGPoint(x: x + (to.x - x) * k, y: y + (to.y - y) * k)
    }

    private func showSlot(_ bar: CGRect, near: CGFloat, active: Bool) {
        if near < 0.02 && !active { hideSlot(); return }
        makeSlot()
        guard let p = slotPanel else { return }
        let notch = dockNotch()
        var r = bar
        if notch, let top = dockScreen()?.frame.maxY { r.size.height = top - r.minY }     // 瀏海：一路貼到螢幕頂端
        let size = CGSize(width: max(160, r.width), height: max(30, r.height))
        if slot.size != size { slot.size = size }
        if slot.notch != notch { slot.notch = notch }
        let f = NSRect(x: r.midX - size.width / 2 - 20, y: r.midY - size.height / 2 - 15, width: size.width + 40, height: size.height + 30)
        if p.frame != f { p.setFrame(f, display: false) }
        if abs(slot.near - near) > 0.02 { slot.near = near }
        if slot.active != active {
            slot.active = active
            if active { NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now) }
        }
        if !p.isVisible { p.orderFrontRegardless(); IslandSpace.shared?.adopt(p); panel?.orderFrontRegardless() }
    }

    /// 槽的視窗先做好、放在畫面上（沒靠近時是透明的）：第一次拖到頂端才做的話，球會在手下頓幾格
    private func makeSlot() {
        guard slotPanel == nil else { return }
        let p = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 260, height: 64), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.floatOverIsland(level: Int(CGWindowLevelForKey(.mainMenuWindow)) + 1)
        p.contentView = NSHostingView(rootView: DockSlot(box: slot))
        slotPanel = p
        if let scr = dockScreen() ?? NSScreen.screens.first {
            p.setFrameOrigin(CGPoint(x: scr.frame.midX - 130, y: scr.frame.maxY - 64))
        }
        p.orderFrontRegardless()
        IslandSpace.shared?.adopt(p)
    }

    private func hideSlot() {
        guard slotPanel != nil else { return }
        if slot.near != 0 { slot.near = 0 }
        if slot.active { slot.active = false }
    }

    /// 放在頂端：水滴滑上去、攤成黑條的樣子，島在途中就出來接
    private func dock() {
        guard let scr = dockScreen() else { return }
        let s = slotRect(scr), n = OrbGeo.ball
        let from = pos, to = CGPoint(x: s.midX - n / 2, y: s.midY - n / 2)
        showSlot(s, near: 1, active: true)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.42) { [weak self] in
            guard let self, !carrying, docking == nil else { return }
            hideSlot()
        }
        let far = hypot(to.x - from.x, to.y - from.y)
        docking = (from, to, CACurrentMediaTime(), Double(max(50, min(100, far * 0.9))) / 1000, false)
        // 吸上去：順著往上的方向拉長，丟過來的那股勁不要了
        d = (0, 0.3, 0, 0)
        o.vx = 0; o.vy = 0
        look.shape.dock = CGSize(width: 58, height: 34)
        spread.snap(0)
        wake()
    }

    // ---- 每一格 ----

    static func clampLen(_ x: Double, _ y: Double, _ mx: Double) -> (Double, Double) {
        let l = hypot(x, y)
        return l > mx ? (x * mx / l, y * mx / l) : (x, y)
    }

    private static func spring(_ v: inout Double, _ vv: inout Double, _ target: Double, _ k: Double, _ c: Double, _ h: Double) {
        vv += (-k * (v - target) - c * vv) * h
        v += vv * h
    }

    @objc private func frame(_ l: CADisplayLink) {
        let dt = lastT == 0 ? 1.0 / 60 : min(0.05, l.timestamp - lastT)
        lastT = l.timestamp
        let now = CACurrentMediaTime()
        let mouse = NSEvent.mouseLocation
        let down = NSEvent.pressedMouseButtons & 1 != 0

        // 按著還沒拖：動了 3 點就拿起來；放開＝點一下
        if let p = press {
            if !down {
                press = nil
                pressS.target = 0
                if hit(mouse) { onToggle() }
            } else if max(abs(mouse.x - p.at.x), abs(mouse.y - p.at.y)) >= 3 {
                offset = p.offset
                grabbed = false
                startCarry()
            }
        }

        // 吸回頂部的那一段：越來越快地滑上去，走到三分之一島就出來
        if let dk = docking {
            let t = min(1, (now - dk.t0) / dk.T), e = t * t
            place(dk.from.x + (dk.to.x - dk.from.x) * e, dk.from.y + (dk.to.y - dk.from.y) * e)
            if !dk.asked && t >= 0.35 { docking?.asked = true; onDock(dk.from.x < dk.to.x ? -1 : 1) }
            if t >= 1 {
                docking = nil
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
                    guard let self, self.docking == nil, !self.carrying else { return }
                    self.park()
                }
            }
        }

        // 拖著：球左上跟著（滑鼠 − 抓的那一點），中間一條稍微不夠阻尼的彈簧（快拉落後一點、急停衝過頭）
        if carrying {
            if !down { step(mouse, dt: dt); endCarry() } else { step(mouse, dt: dt) }
        }

        // 水滴的變形（orb.js tick）
        let moving = carrying
        if dt > 0 {
            let f = moving ? 0.35 : 1
            sim.vx += ((moving ? (Double(mouse.x) - sim.wx) / dt : 0) - sim.vx) * f
            sim.vy += ((moving ? (sim.wy - Double(mouse.y)) / dt : 0) - sim.vy) * f      // 畫面座標往下為正
        }
        sim.wx = Double(mouse.x); sim.wy = Double(mouse.y)
        let (tx, ty) = moving ? Self.clampLen(sim.vx / 900, sim.vy / 900, 0.34) : (0, 0)
        let resp = moving ? 0.2 : 0.42, damp = moving ? 0.42 : 0.28
        let k = pow(2 * .pi / resp, 2), c = 4 * .pi * damp / resp
        // 一個 struct 的兩個欄位不能同時 inout（獨佔存取）：先拿出來，算完放回去
        var d = self.d, o = self.o, q = self.q, m = self.m
        var left = dt
        while left > 1e-6 {
            let h = min(1.0 / 240, left)
            Self.spring(&d.x, &d.vx, tx, k, c, h); Self.spring(&d.y, &d.vy, ty, k, c, h)
            let ko = moving ? k : pow(2 * .pi / 0.24, 2), co = moving ? c : 4 * .pi * 0.55 / 0.24
            Self.spring(&o.x, &o.vx, 0, ko, co, h); Self.spring(&o.y, &o.vy, 0, ko, co, h)
            Self.spring(&q.x, &q.vx, 0, pow(2 * .pi / 0.34, 2), 4 * .pi * 0.3 / 0.34, h)
            Self.spring(&m.y, &m.vy, moving ? -3 : 0, pow(2 * .pi / 0.38, 2), 4 * .pi * 0.42 / 0.38, h)
            Self.spring(&m.x, &m.vx, moving ? max(-9, min(9, -sim.vx * 0.008)) : 0, pow(2 * .pi / 0.3, 2), 4 * .pi * 0.35 / 0.3, h)
            left -= h
        }
        self.d = d; self.o = o; self.q = q; self.m = m
        if !carrying && docking == nil && look.shape.dock == nil {
            if now >= spreadAt { spread.target = 1 }
        }
        spread.step(CGFloat(dt)); flat.step(CGFloat(dt)); hoverS.step(CGFloat(dt)); pressS.step(CGFloat(dt))

        var s = look.shape
        let mag = min(0.36, hypot(d.x, d.y))
        s.mag = CGFloat(mag)
        s.ang = CGFloat(atan2(d.y, d.x))
        let moved = carrying || docking != nil
        s.ox = CGFloat(o.x) + (moved ? frac.x : 0); s.oy = CGFloat(o.y) - (moved ? frac.y : 0)
        s.squash = CGFloat(max(-0.2, min(0.2, q.x)))
        s.mx = CGFloat(m.x); s.my = CGFloat(m.y)
        s.lean = CGFloat(max(-14, min(14, m.x * 2.2)))
        s.spread = spread.value
        s.flat = flat.value
        s.half = half
        s.hover = hoverS.value
        s.press = pressS.value
        s.words = !carrying && docking == nil && s.dock == nil && spread.value > 0.6
        if s != look.shape { look.shape = s }

        let still = abs(m.y) + abs(m.vy) + abs(m.x) + abs(m.vx) + abs(d.x) + abs(d.y) + abs(d.vx) + abs(d.vy) + abs(o.x) + abs(o.y) + abs(q.x) + abs(q.vx) < 0.002
        if !carrying && press == nil && docking == nil && still && spread.settled && flat.settled && hoverS.settled && pressS.settled {
            l.isPaused = true
            lastT = 0
        }
    }

    /// 拖著的一格：彈簧追到（滑鼠 − 抓的那一點），靠近頂端被吸過去
    private func step(_ mouse: CGPoint, dt: Double) {
        let scr = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.screens.first
        let a = scr?.frame ?? .zero, n = OrbGeo.ball
        let x0 = min(max(mouse.x - offset.x, a.minX - n / 2), a.maxX - n / 2)
        let y0 = min(max(mouse.y - offset.y, a.minY - n / 2), a.maxY - n / 2)
        target = dockPull(x0, y0)
        let k: Double = pow(2 * .pi / 0.13, 2), c: Double = 4 * .pi * 0.62 / 0.13
        var px = Double(pos.x), py = Double(pos.y), vx = Double(vel.x), vy = Double(vel.y)
        let tx = Double(target.x), ty = Double(target.y)
        var left = dt
        while left > 1e-6 {
            let h = min(1.0 / 240, left)
            vx += (-k * (px - tx) - c * vx) * h
            vy += (-k * (py - ty) - c * vy) * h
            px += vx * h
            py += vy * h
            left -= h
        }
        pos = CGPoint(x: px, y: py)
        vel = CGPoint(x: vx, y: vy)
        place(pos.x, pos.y)
    }
}

extension NSScreen {
    var displayID: UInt32? { (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value }
}
