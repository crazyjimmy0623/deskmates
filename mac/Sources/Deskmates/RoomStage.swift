import AppKit
import DeskArt
import DeskCore
import SwiftUI

// 房間（島自己的引擎，開在自己的視窗裡，RoomWindow.swift）：房子沒有框、直接浮在黑底上，像桌上的小模型。
// 一直在動（只有看得到房子時；一秒幾張看 RoomPlayer）；捏合、滾輪放大（整數倍，像素不糊），拖曳移動，
// 點兩下角色鏡頭彈過去跟著他，點兩下空的地方退回來。名牌和泡泡是 SwiftUI 疊上去的，不畫進圖裡。
// 「編輯」像照片 app：工具列從下面滑上來，零件橫的一排大圖，半透明的零件跟著滑鼠，點下去放，按「完成」收起來。

/// 房子的畫面，換時段（小時、天氣變了）時舊的那張 1 秒淡掉。
/// 一秒幾張看有沒有人在用：抓著角色、蓋房子時跟螢幕一樣快（120、144，跟手）；滑鼠在視窗上 30；
/// 沒人看著（視窗透明、只剩房子站在桌面上）20。跟著房間視窗所在螢幕的節拍畫（換螢幕自己跟上），不會一頓一頓
final class RoomPlayer: ObservableObject {
    static let fps = 60.0                 // 沒有視窗可以跟節拍時（不該發生）用計時器，一秒叫幾次
    var busy: () -> Bool = { false }      // 抓著角色、蓋房子中
    var watched = true                    // 滑鼠在房間視窗上（RoomWindow 每 0.2 秒說一次）
    var onResize: ((CGSize) -> Void)?     // 圖的大小變了（像素）：房間視窗要跟著重新包
    weak var host: NSWindow?              // 房間視窗：跟它所在螢幕的節拍
    /// 一秒想畫幾張（抓著、蓋房子時＝螢幕最快的那麼快）
    private var rate: Double { busy() ? Double(host?.screen?.maximumFramesPerSecond ?? 60) : watched ? 30 : 20 }
    private var link: CADisplayLink?
    private var linkRate = 0.0
    private var lastDraw = 0.0
    @Published private(set) var image: CGImage?
    @Published private(set) var fadeFrom: CGImage?        // 換光線前的那張，淡出中
    @Published private(set) var fade: Double = 0          // 舊的那張還看得到多少（1→0）
    @Published private(set) var tags: [RoomTag] = []
    @Published private(set) var pixels: CGSize = .zero    // 圖多少像素
    private(set) var zoom = 2
    private var timer: Timer?
    private weak var room: DeskRoom?
    private var shown = false
    private var lastBeat = 0.0
    private var light: String?
    private var fadeStart = 0.0
    // 量速度：最近的畫一張要多久（ms）
    private(set) var drawMs: [Double] = []
    private(set) var shownCount = 0

    private static var clock: Double { CFAbsoluteTimeGetCurrent() }

    deinit { stop() }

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

    /// 島說房間分頁還開著（Island 開著房間分頁時一秒叫好幾次 readRoomFrame）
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
        let now = Self.clock
        let size = CGSize(width: f.width, height: f.height)
        if let old = image, let l = light, l != f.light, size == pixels {
            fadeFrom = old
            fadeStart = now
        }
        light = f.light
        zoom = f.zoom
        if size != pixels { pixels = size; fadeFrom = nil; onResize?(size) }
        if fadeFrom != nil {
            fade = max(0, 1 - (now - fadeStart) / 1.0)
            if fade == 0 { fadeFrom = nil }
        }
        image = f.image
        if f.tags != tags { tags = f.tags }
        shownCount += 1
        drawMs.append(f.ms)
        if drawMs.count > 300 { drawMs.removeFirst(drawMs.count - 300) }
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
}

/// 零件、土地、藍圖的小圖（引擎畫，一格一像素）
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
    /// 圖的一個像素在畫面上幾點（鏡頭放大之前）。引擎最多畫到一格 4 個螢幕像素；視窗比那樣還大時，
    /// 這裡再整格放大到塞得下的最大（一格還是整數個螢幕像素，不糊），房子四周不會空一大圈
    private var ppx: CGFloat {
        let z = CGFloat(max(1, player.zoom)), p = pixels
        guard p.width > 0, p.height > 0, stage.width > 0, stage.height > 0 else { return 1 / dpr }
        let k = floor(min((stage.width - 8) * dpr / (p.width / z), (stage.height - 8) * dpr / (p.height / z)))
        return max(z, k) / z / dpr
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
                tagLayer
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
            player.appear(room)
            installScrollMonitor()
        }
        .onDisappear {
            player.disappear()
            if let m = monitor { NSEvent.removeMonitor(m); monitor = nil }
            ui.confirm = nil
        }
        .onChange(of: player.tags) { _, tags in followAlong(tags) }
        .onChange(of: editing) { _, on in
            if on { follow = nil }
            settle(animated: true)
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
            if let img = player.image {
                Image(decorative: img, scale: 1).resizable().interpolation(.none)
                    .frame(width: w, height: h)
                if let old = player.fadeFrom {
                    Image(decorative: old, scale: 1).resizable().interpolation(.none)
                        .frame(width: w, height: h)
                        .opacity(player.fade)
                }
            } else {
                Text(L("房間出來中…", "Setting up the room…")).font(.system(size: 13, design: .rounded)).foregroundStyle(.white.opacity(0.4))
            }
        }
        .frame(width: max(w, 1), height: max(h, 1))
        // 圖的邊淡掉：飄到邊上的光點不會被切成一條直線（房子浮在黑底上，看得到圖的邊就破功）
        .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.05),
                                     .init(color: .black, location: 0.95), .init(color: .clear, location: 1)], startPoint: .leading, endPoint: .trailing))
        .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.05),
                                     .init(color: .black, location: 0.98), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom))
        .position(center)
        .frame(width: box.width, height: box.height, alignment: .topLeading)
        .contentShape(Rectangle())
        .onContinuousHover { phase in
            switch phase {
            case .active(let p):
                pointer = p
                point(at: p)
                guard editing else { return }
                if let f = fraction(p), p.y < stage.height { desk.buildHover(x: f.x, y: f.y) } else { desk.buildLeave() }
            case .ended:
                pointer = nil
                if !held { NSCursor.arrow.set() }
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
        if held { NSCursor.closedHand.set() }
        else if !editing, hit(p) != nil { NSCursor.openHand.set() }
        else { NSCursor.arrow.set() }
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
                if panned { NSCursor.closedHand.set() }
                if let id = cam.carrying { let f = anywhere(v.location); room.carry(id, f.x, f.y); return }
                guard panned, let s = dragFrom else { return }
                offset = clamp(CGSize(width: s.width + v.translation.width, height: s.height + v.translation.height), scale)
            }
            .onEnded { v in
                defer { dragFrom = nil; if pointer == nil { NSCursor.arrow.set() } else { point(at: v.location) } }     // 在外面放開：還給箭頭
                if let id = cam.carrying { cam.carrying = nil; let f = anywhere(v.location); room.drop(id, f.x, f.y); return }
                guard !panned, editing, v.location.y < stage.height, let f = fraction(v.location) else { return }
                desk.buildOp("click", ["x": Double(f.x), "y": Double(f.y)])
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
                zoom(to: scale.rounded(), from: p.scale, offset: p.offset, at: p.at, animated: true)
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

    private var tagLayer: some View {
        ZStack(alignment: .topLeading) {
            ForEach(player.tags, id: \.id) { t in
                let foot = onCard(t.x, t.bottom), head = onCard(t.x, t.top)
                if foot.x > -40 && foot.x < box.width + 40 && foot.y > 0 && head.y < stage.height + 20 {
                    nameTag(t).position(x: foot.x, y: foot.y + 9)
                    if let b = t.bubble { bubble(b, kind: t.bubbleKind).position(x: head.x, y: head.y - 10) }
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
    }

    private func bubble(_ text: String, kind: String) -> some View {
        let tint: Color = kind == "alert" ? Palette.yellow : kind == "success" ? Palette.green : .white
        return Text(text)
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(.black.opacity(0.85))
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(Capsule().fill(tint.opacity(0.94)))
            .shadow(color: .black.opacity(0.35), radius: 4, y: 1)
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
        if ui.shelf == "house" { return L("換大一點的地，或點藍圖整間蓋好", "Pick a bigger plot, or click a blueprint to build the whole house") }
        return b.tool == nil ? L("選一樣下面的零件，再點房子放下去", "Pick a piece below, then click the house to place it") : L("點房子放下去，點房子裡的東西可以搬", "Click the house to place it. Click something in the house to move it")
    }

    // ---- 編輯工具列（從下面滑上來） ----

    private func editBar(_ b: BuildState) -> some View {
        let shelf = b.shelves.first { $0.id == ui.shelf } ?? b.shelves.first
        return VStack(spacing: 8) {
            HStack(spacing: 6) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) {
                        ForEach(b.shelves, id: \.id) { s in
                            chip(s.name, on: s.id == shelf?.id && ui.shelf != "house") { ui.shelf = s.id; ui.confirm = nil }
                        }
                        if b.house != nil {
                            chip(L("房子", "House"), on: ui.shelf == "house") { ui.shelf = "house"; ui.confirm = nil }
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
                        ForEach(h.lands, id: \.n) { l in landTile(l) }
                        ForEach(h.plans, id: \.id) { p in planTile(p) }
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

    private func landTile(_ l: BuildState.Land) -> some View {
        tile(on: l.on, dim: !l.have, help: l.have ? L("換成 \(l.n)×\(l.n) 的地", "Switch to a \(l.n)×\(l.n) plot") : L("還沒解鎖，到招募抽抽看", "Not unlocked yet. Try Recruit"), { ui.confirm = nil; desk.buildOp("land", ["n": l.n]) }) {
            thumb("land:\(l.n)", w: 64, h: 54)
            Text("\(l.n)×\(l.n)").font(.system(size: 11, weight: .semibold)).monospacedDigit()
                .foregroundStyle(l.on ? Color.black.opacity(0.7) : .white.opacity(0.8))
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
