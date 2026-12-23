import SwiftUI

// 編輯版面時拿在手上的那一塊元素，或整頁（拖分頁）。跟 iPhone 主畫面一樣，拖著時就看得到放下後的樣子：
// 停在別的分頁上一下就切過去、其他格讓位；停在兩顆分頁中間（或「＋」）就在那裡先變成新的一頁；拖到下面就先拿掉。拖到別處就跟著換，放開才存。
// 整頁也一樣：停在別的分頁上＝整頁併過去，停在兩顆中間＝換順序。整頁拖到下面不會拿掉。
// 手上那塊畫在卡片最上面、跟頁面分開：切頁時原本那一格會不見，掛在它身上的手勢也就斷了，
// 所以拿起來之後滑鼠走到哪、什麼時候放開，由面板直接告訴這裡（IslandPanel.sendEvent）。
// 手在哪裡算什麼，在 CardBody+Editing.swift（lifted）

struct Lifted: Equatable {
    enum Target: Equatable {
        case page(Int, Int?)        // 哪一頁、排在第幾個前面（nil＝最後面）
        case fresh(Int?)            // 自己變成新的一頁，排在哪一頁前面（nil＝最後面）
        case off                    // 拿掉（回到下面那排）
    }
    let items: [String]             // 一塊，或整頁的每一塊
    let base: [LayoutPage]          // 拿起來之前的版面
    let fresh: Int                  // 變成新的一頁時用的號碼（整頁的：它自己的號碼）
    var from: Int? = nil            // 拿的是整頁：拿起來時看著的那一頁
    var seat: Int? = nil            // 拿的是整頁：它的分頁現在排在誰前面（併進別頁時，空的那顆留在這裡）
    let grab: UnitPoint             // 手抓在那一塊的哪裡
    var target: Target
    var full = false                // 手上畫整塊（在這一頁上面時）；不然畫成一顆小的，不擋住底下
    var landing = false             // 放開了，正滑進它的位置
    var whole: Bool { from != nil }
    /// 整頁正要併進別的一頁
    var joining: Bool { if whole, case .page = target { return true }; return false }
}

extension PageOps {
    /// 拿著 held 停在 target 時整份版面的樣子。拿空了的那頁先留著：分頁不會在手底下跑掉，放開才收
    static func lift(_ held: [String], to target: Lifted.Target, fresh: Int, base: [LayoutPage], visible: (String) -> Bool) -> [LayoutPage] {
        var out = base.map { LayoutPage(id: $0.id, items: $0.items.filter { !held.contains($0) }) }
        if case .fresh(let before) = target {
            out.removeAll { $0.id == fresh }      // 整頁的：原本那顆搬過去
            out.insert(LayoutPage(id: fresh, items: held), at: before.flatMap { b in out.firstIndex { $0.id == b } } ?? out.count)
        }
        guard case .page(let id, let slot) = target else { return out }
        guard let i = out.firstIndex(where: { $0.id == id }) else { return base }
        let shown = out[i].items.filter(visible)
        if let slot, slot < shown.count, let at = out[i].items.firstIndex(of: shown[slot]) { out[i].items.insert(contentsOf: held, at: at) }
        else { out[i].items += held }
        return out
    }
}

extension PageOps {
    enum TabSpot: Equatable { case on(Int), between(Int?) }

    /// 手在分頁那排的 x：在一顆分頁上（併進去），還是兩顆中間（自己變成新的一頁，排在誰前面，nil＝最後面）。
    /// 一顆的左右兩邊也算中間，不然縫太小對不準。已經變出來的那一頁（fresh）整顆都算它自己，手不動就不會跳來跳去
    static func tabSpot(_ x: CGFloat, _ tabs: [(id: Int, frame: CGRect)], fresh: Int) -> TabSpot {
        for (i, t) in tabs.enumerated() {
            if t.id == fresh {
                if x >= t.frame.minX - 3 && x <= t.frame.maxX + 3 { return .on(fresh) }
                continue
            }
            let edge = min(10, t.frame.width * 0.22)
            if x < t.frame.minX + edge { return .between(t.id) }
            if x <= t.frame.maxX - edge { return .on(t.id) }
            if x <= t.frame.maxX + 3 { return .between(tabs[(i + 1)...].first { $0.id != fresh }?.id) }
        }
        return .between(nil)
    }
}

/// 手現在在哪（畫面座標）。滑鼠每動一下都變，只有手上那塊在看
final class Ghost: ObservableObject {
    @Published var at: CGPoint = .zero
}

final class LiftUI: ObservableObject {
    @Published private(set) var now: Lifted?
    @Published private(set) var draft: [LayoutPage]?      // 放開會變成的版面：拿著的時候畫面照這份
    let ghost = Ghost()
    private var track: (CGPoint) -> Void = { _ in }
    private var land: () -> Void = {}
    private var dwell: (key: String, work: DispatchWorkItem)?
    /// 分頁換過樣子後會自己挪位置（多了圖示、換了選著的那顆）。手還在這段裡就算停在同一個地方，不會手沒動卻對到隔壁
    private(set) var grip: (spot: PageOps.TabSpot, over: ClosedRange<CGFloat>)?
    private(set) var tabWidths: [Int: CGFloat] = [:]      // 拿起來時每顆分頁多寬：拿空了的那顆照樣留這麼寬
    static let dwellTime = 0.22               // 停在分頁上多久切過去：只是經過的不切

    var holding: Bool { now != nil && now?.landing != true }

    func pick(_ l: Lifted, at: CGPoint, tabs: [Int: CGFloat] = [:], track: @escaping (CGPoint) -> Void, land: @escaping () -> Void) {
        guard now == nil else { return }
        self.track = track
        self.land = land
        ghost.at = at
        tabWidths = tabs
        draft = l.base
        now = l
        track(at)
    }

    func moved(to at: CGPoint) {
        guard holding else { return }
        ghost.at = at
        track(at)
    }

    func place(_ target: Lifted.Target, _ pages: [LayoutPage]) {
        now?.target = target
        if case .fresh(let before) = target { now?.seat = before }
        if draft != pages { draft = pages }
    }
    func setGrip(_ spot: PageOps.TabSpot?, _ over: ClosedRange<CGFloat> = 0...0) { grip = spot.map { ($0, over) } }
    func setFull(_ on: Bool) { if let n = now, n.full != on { now?.full = on } }

    /// 停在同一個地方一下才做；換了地方（nil＝不等了）就取消前一個
    func wait(_ key: String?, _ go: @escaping () -> Void = {}) {
        guard dwell?.key != key else { return }
        dwell?.work.cancel()
        dwell = nil
        guard let key else { return }
        let w = DispatchWorkItem { [weak self] in
            self?.dwell = nil
            go()
        }
        dwell = (key, w)
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.dwellTime, execute: w)
    }

    /// 放開。停在分頁上、還沒切過去就放開的，現在就過去
    func release() {
        guard holding else { return }
        if let w = dwell?.work {
            w.perform()
            w.cancel()
        }
        land()
    }

    /// 版面存好了，手上那塊滑進它的位置（slot 回 nil：拿掉的，直接淡掉）
    func settle(into slot: @escaping () -> CGRect?) {
        guard now != nil else { return }
        draft = nil
        now?.landing = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.04) { [weak self] in      // 等新的一頁排好才知道位置
            guard let self, let l = self.now, l.landing else { return }
            guard let r = slot() else { return withAnimation(Motion.fade) { self.clear() } }
            withAnimation(Motion.snap) {
                if !l.whole { self.now?.full = true }
                self.ghost.at = CGPoint(x: r.minX + l.grab.x * r.width, y: r.minY + l.grab.y * r.height)
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.26) { [weak self] in
                guard self?.now?.landing == true else { return }
                withAnimation(.easeOut(duration: 0.1)) { self?.clear() }
            }
        }
    }

    func clear() {
        dwell?.work.cancel()
        dwell = nil
        track = { _ in }
        land = {}
        grip = nil
        if now != nil { now = nil }
        if draft != nil { draft = nil }
    }
}

/// 手上那塊（整頁的只畫一顆小的，上面是那一頁有什麼）
struct GhostBlock<C: View>: View {
    @ObservedObject var ghost: Ghost
    let lifted: Lifted
    let shown: [String]       // 拿著的裡面看得到的
    let size: CGSize          // 放下後那一格的大小
    let content: C

    var body: some View {
        GeometryReader { g in
            let o = g.frame(in: .global).origin, at = CGPoint(x: ghost.at.x - o.x, y: ghost.at.y - o.y)
            ZStack(alignment: .topLeading) {
                if lifted.full {
                    content.frame(width: size.width, height: size.height)
                        .background(RoundedRectangle(cornerRadius: Radius.plate, style: .continuous).fill(Color(white: 0.15)).opacity(lifted.landing ? 0 : 1))      // 平常的底是透的，疊在別格上會糊在一起
                        .shadow(color: .black.opacity(lifted.landing ? 0 : 0.45), radius: 14, y: 6)
                        .scaleEffect(lifted.landing ? 1 : 1.03, anchor: lifted.grab)
                        .transition(.opacity.combined(with: .scale(scale: 0.35, anchor: lifted.grab)))
                        .offset(x: at.x - lifted.grab.x * size.width, y: at.y - lifted.grab.y * size.height)
                } else {
                    HStack(spacing: 5) {
                        ForEach(shown, id: \.self) { Image(systemName: Element.info($0).icon) }
                        if shown.count == 1 { Text(Element.info(shown[0]).title).lineLimit(1) }
                    }
                    .pill(.chosen)
                    .fixedSize()
                    .shadow(color: .black.opacity(0.45), radius: 8, y: 3)
                    .transition(.opacity.combined(with: .scale(scale: 0.6)))
                    .position(x: at.x, y: at.y + 28 - 22 * min(max((at.y - 40) / 80, 0), 1))      // 在分頁那排時掛在手下面，看得到分頁怎麼讓開
                }
            }
            .animation(Motion.snap, value: lifted.full)
        }
        .allowsHitTesting(false)
    }
}

/// 放下後會在的位置：一圈虛線。手上是一顆小的時，裡面淡淡地畫出那一塊；手上就是整塊時只留空位
struct LandingSpot: ViewModifier {
    let on: Bool
    var empty = false
    func body(content: Content) -> some View {
        content
            .opacity(on ? (empty ? 0 : 0.4) : 1)
            .overlay {
                if on {
                    RoundedRectangle(cornerRadius: Radius.plate, style: .continuous)
                        .strokeBorder(Palette.accent.opacity(0.85), style: StrokeStyle(lineWidth: 2, dash: [7, 5]))
                }
            }
    }
}
