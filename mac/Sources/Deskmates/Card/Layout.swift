import SwiftUI

// 版面：卡片是一頁一頁的（上面那排一頁一顆分頁），每一頁放幾個元素（音樂、時鐘、電量、AI、托盤、截圖、桌布、番茄鐘、Git、夥伴）。
// 頁面只是空盒子，沒有哪一頁比較特別；每個元素只放在一個地方，照它拿到的寬度決定畫大的還是小的樣子（CardBody.swift 的 element）。
// 像系統的主畫面：長按分頁或元素進編輯（不用放開，接著就能拖），全部開始抖，左上角一顆紅色的叉拿掉；
// 元素拖著左右排、拖到別的分頁上＝搬去那一頁、拖到分頁那排空的地方＝自己變成新的一頁、拖到下面＝拿掉；
// 分頁拖著排順序、拖下來＝整頁併進現在這一頁；還沒放上去的在下面那排，點一下或拖上去；按「完成」結束。
// 存在設定檔的 layout（Config.swift 的 Config.pageLists、ConfigStore.setLayout）。

struct LayoutPage: Identifiable, Equatable {
    let id: Int               // 這次打開期間不變的號碼（設定檔裡不存）
    var items: [String]
}

enum Element {
    static let gap: CGFloat = 12
    static let tall: CGFloat = 330      // 有夥伴的那一頁要這麼高（誰、角色、配件三排）

    /// 每個能放的元素一列：名字、圖示、標題、最少要多寬、卡片照內容長時想要多寬（比最少寬一點，看起來不擠）、有多的寬會不會長大。
    /// 加一個元素：這裡加一列，CardBody.element 加它的畫面
    struct Spec {
        let id: String
        let icon: String
        let title: () -> String
        let min: CGFloat
        let pref: CGFloat
        var grows = false
    }
    static let specs: [Spec] = [
        Spec(id: "music", icon: "music.note", title: { L("音樂", "Music") }, min: 300, pref: 300),
        Spec(id: "clock", icon: "clock.fill", title: { L("時鐘", "Clock") }, min: 240, pref: 240),
        Spec(id: "battery", icon: "battery.75percent", title: { L("電量", "Battery") }, min: 180, pref: 180),
        Spec(id: "ai", icon: "sparkle", title: { "AI" }, min: 250, pref: 280, grows: true),
        Spec(id: "tray", icon: "tray.full.fill", title: { L("托盤", "Tray") }, min: 240, pref: 320, grows: true),
        Spec(id: "shot", icon: "camera.viewfinder", title: { L("截圖", "Screenshot") }, min: 250, pref: 260),
        Spec(id: "wallpaper", icon: "photo.on.rectangle", title: { L("桌布", "Wallpaper") }, min: 250, pref: 300),
        Spec(id: "pomodoro", icon: "timer", title: { L("番茄鐘", "Pomodoro") }, min: 190, pref: 190),
        Spec(id: "git", icon: "arrow.triangle.branch", title: { "Git" }, min: 300, pref: 340, grows: true),
        Spec(id: "mates", icon: "person.2.fill", title: { L("夥伴", "Mates") }, min: 520, pref: 520, grows: true),
    ]
    private static let byID = Dictionary(uniqueKeysWithValues: specs.map { ($0.id, $0) })
    static func spec(_ n: String) -> Spec { byID[n] ?? byID["clock"]! }

    static func info(_ n: String) -> (icon: String, title: String) { let s = spec(n); return (s.icon, s.title()) }
    /// 最少要多寬
    static func min(_ n: String) -> CGFloat { spec(n).min }
    /// 卡片照內容長時，每個元素想要多寬
    static func pref(_ n: String) -> CGFloat { spec(n).pref }

    /// 一頁照想要的寬排要多寬（卡片照這個長）
    static func natural(_ items: [String]) -> CGFloat {
        items.reduce(0) { $0 + pref($1) } + gap * CGFloat(Swift.max(0, items.count - 1))
    }

    static let spare = ["wallpaper", "clock", "pomodoro", "battery", "music"]          // 一頁裡沒有會長大的：照這個順序挑一個吃掉剩下的寬

    static func need(_ items: [String]) -> CGFloat {
        items.reduce(0) { $0 + min($1) } + gap * CGFloat(Swift.max(0, items.count - 1))
    }

    /// 放不下的從後面拿掉（設定檔手寫太多個時；編輯時放不下的本來就不給放）
    static func fitting(_ items: [String], _ avail: CGFloat) -> [String] {
        var out = items
        while out.count > 1 && need(out) > avail { out.removeLast() }
        return out
    }

    static func height(_ items: [String]) -> CGFloat { items.contains("mates") ? tall : CardLayout.body }

    /// 這一頁每個元素實際多寬
    static func widths(_ items: [String], _ avail: CGFloat) -> [String: CGFloat] {
        var w = Dictionary(items.map { ($0, min($0)) }, uniquingKeysWith: { a, _ in a })
        var left = avail - need(items)
        guard left > 0 else { return w }
        var growers = items.filter { spec($0).grows }      // 有多的寬就長大（好幾個就平分）
        if growers.isEmpty, let s = spare.first(where: { items.contains($0) }) { growers = [s] }
        if items.contains("clock"), !growers.contains("clock"), left >= 90 { w["clock"] = 330; left -= 90 }     // 時鐘：放得下就寬一點
        // 像倒水：先把窄的補到跟寬的一樣，再大家一起長
        growers.sort { min($0) < min($1) }
        var g = growers.map { min($0) }
        for i in g.indices {
            let next = i + 1 < g.count ? g[i + 1] : .infinity
            let room = (next - g[i]) * CGFloat(i + 1)
            if room >= left {
                for j in 0...i { g[j] += left / CGFloat(i + 1) }
                break
            }
            for j in 0...i { g[j] = next }
            left -= room
        }
        for (n, v) in zip(growers, g) { w[n] = v }
        return w
    }
}

/// 改版面：都是「整份頁面清單進、新的清單出」。看不到的（Deskmates 沒接手時的夥伴）留在原位
enum PageOps {
    /// 把看得到的那幾個照 order 重排，看不到的不動
    static func reorder<T: Equatable>(_ all: [T], shown: [T], to order: [T]) -> [T] {
        var it = order.makeIterator()
        return all.map { shown.contains($0) ? (it.next() ?? $0) : $0 }
    }

    static func remove(_ e: String, from pages: [LayoutPage]) -> [LayoutPage] {
        pages.map { LayoutPage(id: $0.id, items: $0.items.filter { $0 != e }) }.filter { !$0.items.isEmpty }
    }

    /// 放進某一頁，排在那一頁看得到的第 slot 個前面（nil＝最後面）
    static func put(_ e: String, in id: Int, at slot: Int?, pages: [LayoutPage], visible: (String) -> Bool) -> [LayoutPage] {
        var out = pages.map { LayoutPage(id: $0.id, items: $0.items.filter { $0 != e }) }
        guard let i = out.firstIndex(where: { $0.id == id }) else { return pages }
        let shown = out[i].items.filter(visible)
        if let slot, slot < shown.count, let at = out[i].items.firstIndex(of: shown[slot]) { out[i].items.insert(e, at: at) }
        else { out[i].items.append(e) }
        return out.filter { !$0.items.isEmpty }
    }

    /// 自己變成一頁，排在 before 那一頁前面（nil＝最後面）。原本那一頁空了就用原本的號碼（選著的分頁不會跳走）
    static func split(_ e: String, newID: Int, before: Int?, pages: [LayoutPage]) -> [LayoutPage] {
        var out = pages
        var id = newID
        var at = before.flatMap { b in out.firstIndex { $0.id == b } } ?? out.count
        if let i = out.firstIndex(where: { $0.items.contains(e) }) {
            out[i].items.removeAll { $0 == e }
            if out[i].items.isEmpty {
                id = out[i].id
                out.remove(at: i)
                if i < at { at -= 1 }
            }
        }
        out.insert(LayoutPage(id: id, items: [e]), at: Swift.min(at, out.count))
        return out
    }

    /// a 那一頁整頁併進 b，排在 b 看得到的第 slot 個前面
    static func merge(_ a: Int, into b: Int, at slot: Int?, pages: [LayoutPage], visible: (String) -> Bool) -> [LayoutPage] {
        guard a != b, let src = pages.first(where: { $0.id == a }) else { return pages }
        var out = pages.filter { $0.id != a }
        guard let i = out.firstIndex(where: { $0.id == b }) else { return pages }
        let shown = out[i].items.filter(visible)
        let at = slot.flatMap { $0 < shown.count ? out[i].items.firstIndex(of: shown[$0]) : nil } ?? out[i].items.count
        out[i].items.insert(contentsOf: src.items, at: at)
        return out
    }
}

/// 拖著的那一格離自己的位置多遠。滑鼠每動一下都變，所以獨立一個：只有 Follow 那一層在看，其他的不跟著重算
final class Hand: ObservableObject {
    @Published var offset: CGSize = .zero
}

struct Follow: ViewModifier {
    @ObservedObject var hand: Hand
    let on: Bool
    func body(content: Content) -> some View { content.offset(on ? hand.offset : .zero) }
}

final class LayoutUI: ObservableObject {
    @Published var editing = false
    @Published private(set) var note: String?     // 下面那排的提醒（放不下了）
    @Published private(set) var hint: String?     // 拖著時：放開會怎樣
    @Published private(set) var dragId: String?   // 正拖著哪個（前面帶種類：pf. pc. 分頁、e. 元素、s. 下面那排的）
    let hand = Hand()
    private var comp: CGFloat = 0             // 換過位置後補回來的距離（換了格子，手還在原地）
    var frames: [String: CGRect] = [:]        // 每一格在螢幕上的位置（照 key；編輯中才記）
    var rows: [String: CGRect] = [:]          // "tabs" 分頁那一條、"page" 這一頁那排
    var tabPrefix = "pf."                     // 分頁那排現在是有字的（pf.）還是只有圖示的（pc.）
    private(set) var holdKey: String?         // 長按進編輯的那一格：不放開接著拖
    private var finish: ((CGPoint) -> Void)?  // 那一格放開時要做的事
    private var heldAt = Date.distantPast     // 那一次長按什麼時候放開的（同一下放開，另一個拖曳手勢不要再算一次）
    private var idle = 0
    var onBegin: () -> Void = {}              // 進編輯：卡片要停在某一頁上

    func setHint(_ h: String?) { if hint != h { hint = h } }
    func setNote(_ n: String?) { if note != n { note = n } }

    func begin() {
        guard !editing else { return }
        onBegin()
        Hover.shared.clear()
        withAnimation(.easeInOut(duration: 0.2)) { editing = true }
    }

    func end() {
        dragId = nil
        hand.offset = .zero
        note = nil
        hint = nil
        holdKey = nil
        finish = nil
        guard editing else { return }
        withAnimation(.easeInOut(duration: 0.2)) { editing = false }
    }

    /// 拖著排在一排裡的 name：跟著手走；還在自己那排（上下沒超過 lift）時，左右超過隔壁的一半就跟它換位置
    func move(_ name: String, by t: CGSize, order: [String], prefix: String, gap: CGFloat, lift: CGFloat, commit: ([String]) -> Void) {
        let key = prefix + name
        if dragId != key { dragId = key; comp = 0 }
        var x = t.width + comp
        if abs(t.height) <= lift, var i = order.firstIndex(of: name) {
            var list = order
            var moved = false
            while true {      // 一下子拖過好幾格：一格一格換到手下面那格（多 4 點才換，不會在邊界來回跳）
                if i + 1 < list.count, let w = frames[prefix + list[i + 1]]?.width, x > (w + gap) / 2 + 4 {
                    list.swapAt(i, i + 1); i += 1; comp -= w + gap; x -= w + gap
                } else if i > 0, let w = frames[prefix + list[i - 1]]?.width, x < -(w + gap) / 2 - 4 {
                    list.swapAt(i, i - 1); i -= 1; comp += w + gap; x += w + gap
                } else { break }
                moved = true
            }
            if moved { withAnimation(Motion.fade) { commit(list) } }
        }
        hand.offset = CGSize(width: x, height: t.height)
    }

    /// 下面那排的一顆：只是跟著手
    func lift(_ key: String, by t: CGSize) {
        if dragId != key { dragId = key; comp = 0 }
        hand.offset = t
    }

    /// 這一下拖曳歸編輯中那層管嗎（長按接著拖的那一下不歸它）
    var free: Bool { holdKey == nil && Date().timeIntervalSince(heldAt) > 0.25 }

    /// 長按進編輯，手還按著：之後的拖曳算這一格的
    func hold(_ key: String) { holdKey = key }
    func holding(finish: @escaping (CGPoint) -> Void) { self.finish = finish }

    /// 長按的那一下放開了。面板在把「放開」交給畫面之前先叫這裡（IslandPanel.sendEvent）：拖著的在這裡放下，
    /// 回 true＝面板把這一下當成放在卡片外面，元素裡剛好在手下面的按鈕就不會被當成點了一下
    func releaseHold(at p: CGPoint) -> Bool {
        guard holdKey != nil else { return false }
        if dragId != nil { finish?(p) }
        drop()
        return true
    }

    /// 手勢被系統中斷時不會通知結束：滑鼠已經放開卻還有東西拖著，就放下（卡片的定時檢查在叫）
    func unstick() {
        guard holdKey != nil || dragId != nil else { idle = 0; return }
        if SelfTest.down ?? (NSEvent.pressedMouseButtons & 1 != 0) { idle = 0; return }
        idle += 1
        if idle >= 3 { idle = 0; drop() }
    }

    func drop() {
        comp = 0
        setHint(nil)
        if holdKey != nil { heldAt = Date() }
        holdKey = nil
        finish = nil
        guard dragId != nil || hand.offset != .zero else { return }
        withAnimation(.spring(response: 0.28, dampingFraction: 0.8)) { dragId = nil; hand.offset = .zero }
    }

    /// 手在哪一排上（上下多算一點，好放）
    func over(_ row: String, _ p: CGPoint, slack: CGFloat = 0) -> Bool {
        guard let r = rows[row] else { return false }
        return r.insetBy(dx: -8, dy: -slack).contains(p)
    }

    /// 放在這一排的第幾個：手左邊有幾格
    func slot(_ names: [String], prefix: String, x: CGFloat) -> Int {
        names.filter { (frames[prefix + $0]?.midX ?? .infinity) < x }.count
    }
}

/// 一格（分頁或元素）：長按進編輯；編輯中會抖、左上角紅色的叉、拖著走。樹的樣子編輯前後不變，長按完不用放開就能接著拖
struct EditTile: ViewModifier {
    @ObservedObject var ui: LayoutUI
    let key: String
    let on: Bool
    let removable: Bool
    let phase: Double
    let amp: Double                 // 抖幾度（小的抖大一點，大的抖小一點）
    let moved: (CGPoint, CGSize) -> Void
    let ended: (CGPoint) -> Void
    let remove: () -> Void
    var tap: (() -> Void)? = nil    // 編輯中點一下（分頁：切到那一頁）

    func body(content: Content) -> some View {
        let mine = ui.dragId == key
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !on || mine)) { t in
            content
                .allowsHitTesting(!on)
                .overlay {
                    if on {
                        Color.clear.contentShape(Rectangle())
                            .onTapGesture { tap?() }
                            .gesture(DragGesture(minimumDistance: 3, coordinateSpace: .global)
                                .onChanged { if ui.free { moved($0.location, $0.translation) } }
                                .onEnded { if ui.free { ended($0.location); ui.drop() } })
                    }
                }
                .overlay(alignment: .topLeading) { if on && removable && !mine { cross.offset(x: -6, y: -6) } }
                .background {
                    if on {     // 編輯中才量位置（平常卡片開合時每一格都在動，不用跟著量）
                        GeometryReader { g in
                            Color.clear
                                .onAppear { ui.frames[key] = g.frame(in: .global) }
                                .onChange(of: g.frame(in: .global)) { _, f in ui.frames[key] = f }
                        }
                    }
                }
                .rotationEffect(.degrees(on && !mine ? sin(t.date.timeIntervalSinceReferenceDate * 21 + phase) * amp : 0))
        }
        .scaleEffect(mine ? 1.05 : 1)
        .modifier(Follow(hand: ui.hand, on: mine))
        .zIndex(mine ? 2 : 0)
        .transaction { if mine { $0.animation = nil } }     // 拖著的那格跟著手，不跟著別人一起滑
        .simultaneousGesture(hold)
    }

    /// 長按進編輯，手不放開接著拖這一格
    private var hold: some Gesture {
        LongPressGesture(minimumDuration: 0.45)
            .sequenced(before: DragGesture(minimumDistance: 0, coordinateSpace: .global))
            .onChanged { v in
                guard case .second(true, let d) = v else { return }
                if !ui.editing { ui.hold(key); ui.begin() }
                guard ui.holdKey == key, let d else { return }
                ui.holding(finish: ended)
                if ui.dragId == key || hypot(d.translation.width, d.translation.height) > 3 { moved(d.location, d.translation) }
            }
            .onEnded { v in
                guard ui.holdKey == key else { return }      // 平常面板已經先收走了（releaseHold）
                if case .second(true, let d?) = v, ui.dragId == key { ended(d.location) }
                ui.drop()
            }
    }

    private var cross: some View {
        Button {
            ui.setNote(nil)
            withAnimation(Motion.fade) { remove() }
        } label: {
            Image(systemName: "xmark")
                .font(.system(size: 8, weight: .heavy))
                .foregroundStyle(.white)
                .frame(width: 17, height: 17)
                .background(Circle().fill(Palette.red))
                .overlay(Circle().stroke(Color.black.opacity(0.35), lineWidth: 0.5))
                .contentShape(Circle().inset(by: -3))
        }
        .buttonStyle(.plain)
    }
}

/// 拖著某一種（key 開頭是 prefix）時，這一層畫到最上面
struct LiftAbove: ViewModifier {
    @ObservedObject var ui: LayoutUI
    let prefix: String
    func body(content: Content) -> some View {
        content.zIndex(ui.dragId?.hasPrefix(prefix) == true ? 3 : 0)
    }
}

enum TabSeg { case none, left, right }

/// 分頁按鈕的底：平常一顆膠囊；「房間」跟有夥伴的那一頁排在一起時各畫半邊，接成同一顆，選到的那邊裡面亮一塊
struct TabBack: View {
    let on: Bool
    let seg: TabSeg
    var key: String? = nil                  // 滑鼠指到這一顆（Hover）時底亮一點
    @ObservedObject private var hover = Hover.shared
    var body: some View {
        let rest = key != nil && hover.key == key && !on ? 0.2 : 0.1
        Group {
            if seg == .none {
                Capsule().fill(on ? Color.white.opacity(0.9) : Color.white.opacity(rest))
            } else {
                ZStack {
                    UnevenRoundedRectangle(cornerRadii: seg == .left ? .init(topLeading: 13, bottomLeading: 13, bottomTrailing: 0, topTrailing: 0)
                                                                     : .init(topLeading: 0, bottomLeading: 0, bottomTrailing: 13, topTrailing: 13), style: .continuous)
                        .fill(Color.white.opacity(rest))
                    if on { Capsule().fill(Color.white.opacity(0.9)).padding(2).transition(.opacity.combined(with: .scale(scale: 0.9))) }
                }
            }
        }
        .animation(Motion.fade, value: key != nil && hover.key == key)
    }
}

/// 編輯中記下一排在螢幕上的位置
struct RowFrame: ViewModifier {
    let ui: LayoutUI
    let row: String
    let on: Bool
    var prefix: String? = nil
    func body(content: Content) -> some View {
        content.background {
            if on {
                GeometryReader { g in
                    Color.clear
                        .onAppear { ui.rows[row] = g.frame(in: .global); if let prefix { ui.tabPrefix = prefix } }
                        .onChange(of: g.frame(in: .global)) { _, f in ui.rows[row] = f; if let prefix { ui.tabPrefix = prefix } }
                }
            }
        }
    }
}

/// 編輯中下面那排：還沒放上去的元素（點一下放進這一頁，或拖到上面要的地方），右邊「完成」
struct LayoutShelf: View {
    @ObservedObject var ui: LayoutUI
    let off: [String]                             // 還沒放上去的
    let hintFor: (String, CGPoint) -> String?     // 拖著它在那裡：放開會怎樣
    let add: (String) -> Void                     // 點了一下
    let dropped: (String, CGPoint) -> Void        // 拖到那裡放開

    var body: some View {
        let tip = ui.hint ?? ui.note ?? L("拖到上面那排：搬去別頁，或自己變成新的一頁", "Drag onto the top row to move it to another page, or to make a new page")
        HStack(spacing: 8) {
            ViewThatFits(in: .horizontal) {
                chips(compact: false)
                chips(compact: true)
            }
            Spacer(minLength: 8)
            Text(tip).font(.system(size: 12, weight: .semibold, design: .rounded))      // 放在右邊：放左邊會把正拖著的那顆擠走
                .foregroundStyle(ui.hint != nil || ui.note != nil ? Palette.accent : Palette.dim).lineLimit(1)
                .minimumScaleFactor(0.8)
                .layoutPriority(-1)       // 還沒放的那幾顆先排（寫得下名字就寫），剩下的寬才給這句
            Button { ui.end() } label: {
                Text(L("完成", "Done"))
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 18)
                    .frame(height: 30)
                    .background(Capsule().fill(Palette.accentDeep))
                    .contentShape(Capsule())
            }
            .buttonStyle(PressScale())
        }
        .padding(.horizontal, 4)
    }

    private func chips(compact: Bool) -> some View {
        HStack(spacing: 8) {
            if !off.isEmpty {
                Text(L("還沒放的", "Not placed")).font(.system(size: 12, weight: .semibold, design: .rounded)).foregroundStyle(Palette.dim).lineLimit(1)
                ForEach(off, id: \.self) { chip($0, compact) }
            }
        }
        .fixedSize()
    }

    /// 一顆還沒放上去的：點一下放進這一頁；拖到分頁那排、這一頁那排，放在手的位置
    private func chip(_ name: String, _ compact: Bool) -> some View {
        let key = "s." + name, info = Element.info(name)
        let mine = ui.dragId == key
        return HStack(spacing: 5) {
            Image(systemName: "plus.circle.fill").foregroundStyle(Palette.green)
            Image(systemName: info.icon)
            if !compact { Text(info.title).lineLimit(1) }
        }
        .font(.system(size: 13, weight: .semibold, design: .rounded))
        .foregroundStyle(Color.white.opacity(0.9))
        .padding(.horizontal, 11)
        .frame(height: 28)
        .background(Capsule().fill(mine ? Color.black.opacity(0.6) : Palette.chip))
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.25), style: StrokeStyle(lineWidth: 1, dash: [3, 3])))
        .contentShape(Capsule())
        .scaleEffect(mine ? 1.06 : 1)
        .modifier(Follow(hand: ui.hand, on: mine))
        .zIndex(mine ? 2 : 0)
        .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .global)
            .onChanged { v in
                guard ui.dragId == key || hypot(v.translation.width, v.translation.height) > 4 else { return }
                ui.lift(key, by: v.translation)
                ui.setHint(hintFor(name, v.location))
            }
            .onEnded { v in
                if ui.dragId != key { add(name) } else { dropped(name, v.location) }     // 沒拖：點一下
                ui.drop()
            })
    }
}

/// 沒在播音樂時站在音樂那格的牌子（編輯中，或那一頁只有音樂；平常沒在播這格不出現）
struct MusicPlaceholder: View {
    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: "music.note").font(.system(size: 26, weight: .semibold))
            Text(L("音樂（有在播才出現）", "Music (shows while playing)")).font(.system(size: 12, weight: .medium, design: .rounded))
        }
        .foregroundStyle(Palette.dim)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
