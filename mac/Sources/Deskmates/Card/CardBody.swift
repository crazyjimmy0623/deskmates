import AppKit
import ApplicationServices
import IOKit.ps
import SwiftUI
import UniformTypeIdentifiers
import Combine

/// 分頁那排的鬆緊，從寬鬆到最擠（ViewThatFits 挑放得下最寬鬆的）。rawValue＝量位置時的名字開頭
enum TabFit: String {
    case full = "pf."          // 有字
    case compact = "pc."       // 只有選到的那顆有字
    case tight = "pt."         // 全部只留圖示
    case tiny = "px."          // 圖示再靠近一點
    var pad: CGFloat { switch self { case .full, .compact: 12; case .tight: 7; case .tiny: 4.5 } }      // 每頁只放一塊（11 頁）也要排得下：macOS 15 的圖示寬一點
    var gap: CGFloat { switch self { case .full, .compact: 6; case .tight: 3; case .tiny: 2 } }
}

// 卡片裡的東西：左上一排分頁（一頁一顆）、右上 Unity 狀態、下面現在這一頁的元素（Layout.swift）。
// 位置沒變（left、right、bottom 一樣）就不重算：卡片開合、島長大縮小的每一格都不會動到這裡
struct CardBody: View, Equatable {
    @ObservedObject var s: NotchState
    let size: CGSize
    let left: CGRect
    let right: CGRect
    let bottom: CGRect
    var tabsBelow = false

    static func == (a: CardBody, b: CardBody) -> Bool {
        a.s === b.s && a.size == b.size && a.left == b.left && a.right == b.right && a.bottom == b.bottom && a.tabsBelow == b.tabsBelow
    }

    var body: some View {
        let edit = s.layoutUI.editing
        ZStack(alignment: .topLeading) {
            tabs
                .frame(width: left.width, height: left.height, alignment: tabsBelow ? .center : .leading)
                .modifier(RowFrame(ui: s.layoutUI, row: "tabs", on: edit))
                .offset(x: left.minX, y: left.minY)
            HStack(spacing: 14) {
                // 卡片窄、右邊擠不下就不放（島邊的泡泡也會說在編譯）
                if right.width >= 150 { unityChip.transition(Motion.pop).allowsHitTesting(false) }
                if right.width >= 150, s.tab != .settings { UpdateChip() }     // 有新版本（設定那頁自己有一列）
            }
            .animation(Motion.snap, value: s.unity.compiling ? 1 : s.unity.playing ? 2 : 0)
            .frame(width: right.width, height: right.height, alignment: .trailing)
            .offset(x: right.minX, y: right.minY)
            Group {
                switch s.tab {
                case .settings:
                    panel { SettingsPage(store: s.config, ui: s.settingsUI, orb: s.orbMode) }
                        .transition(Motion.swap)
                case .room:
                    RoomPageView(desk: s.desk, ui: s.roomUI)
                        .transition(Motion.swap)
                case .route:
                    panel { RouteView(desk: s.desk, ui: s.matesUI.route, icons: s.deskIcons) { openGift() } }
                        .transition(Motion.swap)
                case .page:
                    if let p = s.page {
                        pageView(p, edit)
                            .id(p.id)
                            .transition(Motion.swap)
                    } else {      // 一頁都看不到（只放了夥伴、Deskmates 又沒接手）：編輯時下面那排照樣在，能放東西上來
                        pageView(LayoutPage(id: -1, items: []), edit)
                    }
                }
            }
            .frame(width: bottom.width, height: bottom.height, alignment: .top)
            .offset(x: bottom.minX, y: bottom.minY)
            // 編輯版面時拿在手上的那一塊
            if let l = s.layoutUI.lift.now {
                let size = slotSize(l.items[0])
                GhostBlock(ghost: s.layoutUI.lift.ghost, lifted: l, shown: l.items.filter(s.visible), size: size, content: element(l.items[0], size.width, true))
                    .zIndex(9)
                    .transition(.identity)
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .onDrop(of: [.fileURL], isTargeted: $s.dropTarget) { providers in drop(providers) }
    }

    // 一塊元素的底：深色半透明（Plate）、大圓角
    func panel<C: View>(@ViewBuilder _ c: () -> C) -> some View {
        c()
            .padding(16)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Plate())
    }

    // ---- 一頁：一排元素。寬度照 Element.widths 分；編輯時每個會抖、可以拖，下面多一排還沒放上去的 ----

    func pageView(_ page: LayoutPage, _ edit: Bool) -> some View {
        let ui = s.layoutUI
        let up = ui.lift.now.flatMap { $0.whole && !$0.joining ? nil : $0 }       // 整頁只是在換順序：這一頁的東西不用標
        // 音樂那格：有在播、編輯中、或這一頁只有它，才佔位置
        let slot = s.music != nil || edit || !page.items.contains { $0 != "music" }
        let placed = Element.fitting(page.items.filter { $0 != "music" || slot }, bottom.width)
        let w = Element.widths(placed, bottom.width)
        let h = Element.height(page.items)       // 跟控制器算卡片多高用同一份（IslandController.roomBody）
        let last = s.pagesShown.count == 1 && page.items.count == 1      // 最後一頁的最後一個：不給拿掉，卡片不會空
        return VStack(spacing: CardLayout.shelfGap) {
            HStack(alignment: .top, spacing: Element.gap) {
                ForEach(Array(placed.enumerated()), id: \.element) { i, e in
                    let held = up?.items.contains(e) == true
                    element(e, w[e] ?? Element.min(e), edit)
                        .frame(width: w[e] ?? Element.min(e), height: e == "mates" ? h : CardLayout.body)
                        .modifier(LandingSpot(on: held, empty: held && up?.full == true))
                        .modifier(EditTile(ui: ui, key: "e." + e, on: edit, removable: !last,
                                           phase: Double(i) * 2.3, amp: e == "mates" ? 0.3 : 0.55,
                                           moved: { at, t in lift(e, at, t) },
                                           remove: { save(PageOps.remove(e, from: s.config.pages)) }, still: held))
                        .transition(Motion.pop)
                }
            }
            .frame(width: bottom.width, height: h, alignment: .topLeading)
            .modifier(RowFrame(ui: ui, row: "page", on: edit))
            if edit {
                LayoutShelf(ui: ui,
                            off: Config.allElements.filter { e in s.visible(e) && !(ui.lift.draft ?? s.config.pages).contains { $0.items.contains(e) } },
                            held: up?.items.first, add: shelfAdd, pick: lift)
                    .frame(height: CardLayout.shelf)
                    .transition(.asymmetric(insertion: .move(edge: .bottom).combined(with: .opacity), removal: .opacity))
            }
        }
    }

    /// 一個元素：照拿到的寬度畫大的（整頁那種）或小的（小卡）
    @ViewBuilder func element(_ e: String, _ w: CGFloat, _ edit: Bool) -> some View {
        switch e {
        case "music":
            if let m = s.music { panel { musicView(m) }.onHover { s.overMusic = $0 } }
            else { panel { MusicPlaceholder() } }
        case "clock": panel { clock(compact: w < 330, centered: w >= 640) }.contentShape(Rectangle()).contextMenu { ClockMateMenu(desk: s.desk) }   // 右鍵選時間旁邊放誰
        case "battery": panel { batteryGrid(w) }
        case "tray":
            if w >= 500 && s.clips.limit > 0 {      // 夠寬：右邊多一欄剛剛複製的文字
                HStack(spacing: Element.gap) {
                    trayPanel
                    panel { ClipColumn(clips: s.clips) }.frame(width: w >= 640 ? 300 : 220)
                }
            } else {
                trayPanel
            }
        case "shortcuts":
            panel {
                ShortcutsView(saved: s.config.c.shortcutList, width: w - 32, near: s.dropTarget || s.dropTray, over: s.shortcutLit, locked: edit,
                              terminal: { s.openTerminal($0, $1) }, open: { s.openShortcut($0) }, save: { list in s.config.update { $0.shortcuts = list } })
            }
            .onDrop(of: [.fileURL], isTargeted: $s.dropShortcut) { dropShortcuts($0) }      // 在這一格放開：什麼都做成捷徑；卡片其他地方歸外面那層（drop）
        case "shot": panel { ShotPanel(tool: s.shot, locked: edit, wide: w >= 520) }
        case "pomodoro":
            if w >= 440 { panel { PomodoroPage(p: s.pomodoro, centered: w >= 640) } }
            else { panel { PomodoroCard(p: s.pomodoro, locked: edit) } }
        case "wallpaper":
            if w >= 520 {
                panel {
                    VStack(alignment: .leading, spacing: 6) {
                        CarouselBar()
                        WallpaperPickerView(k: 1.45)
                    }
                    .frame(maxHeight: .infinity)
                }
            } else {
                panel { WallpaperCard(locked: edit) }
            }
        case "git": panel { GitPage(git: s.git, columns: w >= 520 ? 2 : 1) }
        case "mates":
            panel { MatesPanel(desk: s.desk, ui: s.matesUI, icons: s.deskIcons, narrow: w < 1000) { withAnimation(Motion.snap) { s.matesUI.route.stage = nil; s.tab = .route } } }
        default: panel { claudeList(compact: w < 400) }
        }
    }

    private var trayPanel: some View {
        panel { TrayView(tray: s.tray, target: s.trayLit) }
            .onDrop(of: [.fileURL], isTargeted: $s.dropTray) { dropTray($0) }       // 在這一格放開：什麼都收進托盤
    }

    // ---- 左上那排分頁：一頁一顆。放不下時沒選到的只留圖示（字不會被切成「…」）；
    // 還是放不下（頁很多、螢幕窄）就全部只留圖示、擠緊一點、再擠緊一點（卡片不為了分頁變寬）。這一排的右邊就是瀏海／動態島，不能長過去 ----

    var tabs: some View {
        ViewThatFits(in: .horizontal) {
            tabRow(.full)
            tabRow(.compact)
            tabRow(.tight)
            tabRow(.tiny)
        }
    }

    // 每一顆都包一層 EditTile：長按進編輯，編輯中點一下切過去；拖著走是整頁拿起來（Lift.swift）：換順序、併進別的一頁
    func tabRow(_ fit: TabFit) -> some View {
        let ui = s.layoutUI, edit = ui.editing
        let shown = s.pagesShown
        let prefix = fit.rawValue
        return HStack(spacing: fit.gap) {
            ForEach(Array(shown.enumerated()), id: \.element.id) { i, p in
                let held = ui.lift.now?.whole == true && ui.lift.now?.fresh == p.id
                pageTab(p, fit)
                    .frame(width: p.items.isEmpty ? ui.lift.tabWidths[p.id] : nil)      // 拿空了的：不縮，右邊的才不會往手下面擠
                    .opacity(held ? 0.5 : 1)
                    .overlay { if held { Capsule().strokeBorder(Palette.accent.opacity(0.85), style: StrokeStyle(lineWidth: 1.5, dash: [4, 3])) } }
                    .modifier(EditTile(ui: ui, key: prefix + "\(p.id)", on: edit, removable: shown.count > 1,
                                       phase: Double(i) * 1.9, amp: p.items.contains("mates") ? 1.5 : 2.2,
                                       moved: { at, _ in lift(page: p.id, at) },
                                       remove: { save(s.config.pages.map { $0.id == p.id ? LayoutPage(id: $0.id, items: $0.items.filter { !s.visible($0) }) : $0 }) },
                                       tap: { withAnimation(Motion.snap) { s.tab = .page(p.id) } }, still: held))
            }
            // 齒輪：不能排。編輯中它的位置換成「＋」（一樣寬，這一排不會因為進編輯變寬、突然換成只有圖示的那排）：
            // 元素拖到這裡（或這一排空的地方）＝自己變成新的一頁
            tabButton(on: s.tab == .settings, icons: ["gearshape.fill"], title: nil, fit: fit) { s.tab = .settings }
                .opacity(edit ? 0 : 1)
                .allowsHitTesting(!edit)
                .overlay {
                    if edit {
                        Image(systemName: "plus")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(Palette.label2)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .overlay(Capsule().strokeBorder(Palette.label3, style: StrokeStyle(lineWidth: 1, dash: [3, 3])))
                    }
                }
        }
        .fixedSize()
        .background {
            if fit == .tiny {       // 量最擠那排的真寬度，告訴控制器（估得太窄的話分頁會長進瀏海）
                GeometryReader { g in
                    Color.clear
                        .onAppear { reportTight(g.size.width) }
                        .onChange(of: g.size.width) { _, w in reportTight(w) }
                }
            }
        }
        .modifier(RowFrame(ui: ui, row: "tabrow", on: edit, prefix: prefix))
    }

    func reportTight(_ w: CGFloat) {
        let s = s
        DispatchQueue.main.async {
            let key = s.tabsKey
            guard s.tabsTight.map({ $0.key != key || abs($0.width - w) > 0.5 }) ?? true else { return }
            s.tabsTight = (key, w)
            s.relayout()
        }
    }

    /// 一頁的分頁按鈕：只有一個元素就寫它的名字，好幾個就排它們的圖示。有夥伴的那一頁左邊接一顆「房間」（同一顆膠囊的左右兩半）
    @ViewBuilder func pageTab(_ p: LayoutPage, _ fit: TabFit) -> some View {
        let on: Bool = { if case .page = s.tab { return s.page?.id == p.id }; return false }()
        let mates = p.items.contains("mates")
        HStack(spacing: 0) {
            if mates {      // 不是分頁：直接開房子的視窗
                RoomTabButton(desk: s.desk, ui: s.roomUI, title: L("房間", "Room"), fit: fit, seg: .left, locked: s.layoutUI.editing)
            }
            tabButton(on: on, icons: p.items.isEmpty ? ["square.dashed"] : p.items.map { Element.info($0).icon }, title: p.items.count == 1 ? tabTitle(p.items[0]) : nil,
                      fit: fit, seg: mates ? .right : .none) { s.tab = .page(p.id) }
                .onDrop(of: [.fileURL], isTargeted: Binding(get: { false }, set: { over in      // 拖著檔案停在分頁上：切過去（托盤、捷徑不在同一頁時）
                    if over, !s.layoutUI.editing { withAnimation(Motion.snap) { s.tab = .page(p.id) } }
                })) { drop($0) }
        }
    }

    func tabTitle(_ e: String) -> String {
        switch e {
        case "tray": return s.tray.items.isEmpty ? L("托盤", "Tray") : L("托盤 \(s.tray.items.count)", "Tray \(s.tray.items.count)")
        case "pomodoro": return s.pomodoro.running ? (s.pomodoro.phase == .rest ? L("番茄 休", "Break") : L("番茄 專", "Focus")) : L("番茄鐘", "Pomodoro")
        case "git": return s.git.dirtyCount > 0 ? "Git \(s.git.dirtyCount)" : "Git"
        default: return Element.info(e).title
        }
    }

    func tabButton(on: Bool, icons: [String], title: String?, fit: TabFit, seg: TabSeg = .none, go: @escaping () -> Void) -> some View {
        let many = icons.count > 4
        let key = "tab." + icons.joined(separator: ",")
        return Button {
            guard !s.layoutUI.editing else { return }      // 長按進編輯後放開，不算點了這個分頁
            s.overMusic = false
            withAnimation(Motion.snap) { go() }
        } label: {
            HStack(spacing: 5) {
                ForEach(Array(icons.prefix(many ? 3 : 4).enumerated()), id: \.offset) { _, i in Image(systemName: i) }
                if many { Text("+\(icons.count - 3)") }
                if let title, fit == .full || (fit == .compact && on) { Text(title).lineLimit(1) }
            }
            .font(.ui(.body, true))
            .foregroundStyle(on ? Palette.onText : Palette.label2)
            .padding(.horizontal, fit.pad)
            .frame(height: PillHeight.regular)
            .background(TabBack(on: on, seg: seg, key: s.layoutUI.editing ? nil : key))
            .contentShape(Capsule())
        }
        .buttonStyle(PressScale())
        .onHover { Hover.shared.set(key, $0) }
    }

    // 右上：Unity 在編譯／在 Play
    @ViewBuilder var unityChip: some View {
        if s.unity.compiling {
            chip("gearshape.2.fill", L("Unity 編譯中", "Unity compiling"), Palette.yellow)
        } else if s.unity.playing {
            chip("play.fill", L("Unity Play 中", "Unity playing"), Palette.green)
        }
    }

    func chip(_ icon: String, _ text: String, _ color: Color) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon).foregroundStyle(color)
            Text(text)
        }
        .pill()
    }

}
