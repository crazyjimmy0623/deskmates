import AppKit
import ApplicationServices
import IOKit.ps
import SwiftUI
import UniformTypeIdentifiers
import Combine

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
                .modifier(LiftAbove(ui: s.layoutUI, prefix: "p"))     // 拖著分頁往下放時，分頁畫在元素上面
            HStack(spacing: 14) {
                if right.width >= 150 { unityChip.transition(Motion.pop) }     // 卡片窄、右邊擠不下就不放（島邊的泡泡也會說在編譯）
            }
            .animation(Motion.snap, value: s.unity.compiling ? 1 : s.unity.playing ? 2 : 0)
            .frame(width: right.width, height: right.height, alignment: .trailing)
            .offset(x: right.minX, y: right.minY)
            .allowsHitTesting(false)
            Group {
                switch s.tab {
                case .settings:
                    panel { SettingsPage(store: s.config, ui: s.settingsUI) }
                        .transition(Motion.swap)
                case .room:
                    RoomPageView(desk: s.desk, ui: s.roomUI, icons: s.deskIcons)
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
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .onDrop(of: [.fileURL], isTargeted: $s.dropTarget) { providers in drop(providers) }
    }

    // 一塊元素的底：深色半透明（Plate）、大圓角
    private func panel<C: View>(@ViewBuilder _ c: () -> C) -> some View {
        c()
            .padding(16)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Plate(radius: 22))
    }

    // ---- 一頁：一排元素。寬度照 Element.widths 分；編輯時每個會抖、可以拖，下面多一排還沒放上去的 ----

    private func pageView(_ page: LayoutPage, _ edit: Bool) -> some View {
        let ui = s.layoutUI
        // 音樂那格：有在播、編輯中、或這一頁只有它，才佔位置
        let slot = s.music != nil || edit || !page.items.contains { $0 != "music" }
        let placed = Element.fitting(page.items.filter { $0 != "music" || slot }, bottom.width)
        let w = Element.widths(placed, bottom.width)
        let h = Element.height(page.items)       // 跟控制器算卡片多高用同一份（IslandController.roomBody）
        let last = s.pagesShown.count == 1 && page.items.count == 1      // 最後一頁的最後一個：不給拿掉，卡片不會空
        return VStack(spacing: CardLayout.shelfGap) {
            HStack(alignment: .top, spacing: Element.gap) {
                ForEach(Array(placed.enumerated()), id: \.element) { i, e in
                    element(e, w[e] ?? Element.min(e), edit)
                        .frame(width: w[e] ?? Element.min(e), height: e == "mates" ? h : CardLayout.body)
                        .modifier(EditTile(ui: ui, key: "e." + e, on: edit, removable: !last,
                                           phase: Double(i) * 2.3, amp: e == "mates" ? 0.3 : 0.55,
                                           moved: { at, t in elementMoved(e, page, at, t) },
                                           ended: { at in elementEnded(e, page, at) },
                                           remove: { save(PageOps.remove(e, from: s.config.pages)) }))
                        .transition(Motion.pop)
                }
            }
            .frame(width: bottom.width, height: h, alignment: .topLeading)
            .modifier(RowFrame(ui: ui, row: "page", on: edit))
            if edit {
                LayoutShelf(ui: ui,
                            off: Config.allElements.filter { e in s.visible(e) && !s.config.pages.contains { $0.items.contains(e) } },
                            hintFor: shelfHint, add: shelfAdd, dropped: shelfDropped)
                    .frame(height: CardLayout.shelf)
                    .transition(.asymmetric(insertion: .move(edge: .bottom).combined(with: .opacity), removal: .opacity))
            }
        }
    }

    /// 一個元素：照拿到的寬度畫大的（整頁那種）或小的（小卡）
    @ViewBuilder private func element(_ e: String, _ w: CGFloat, _ edit: Bool) -> some View {
        switch e {
        case "music":
            if let m = s.music { panel { musicView(m) }.onHover { s.overMusic = $0 } }
            else { panel { MusicPlaceholder() } }
        case "clock": panel { clock(compact: w < 330) }.contentShape(Rectangle()).contextMenu { ClockMateMenu(desk: s.desk) }   // 右鍵選時間旁邊放誰
        case "battery": panel { batteryGrid }
        case "tray":
            if w >= 640 && s.clips.limit > 0 {      // 夠寬：右邊多一欄剛剛複製的文字
                HStack(spacing: Element.gap) {
                    panel { TrayView(tray: s.tray, target: s.dropTarget) }
                    panel { ClipColumn(clips: s.clips) }.frame(width: 300)
                }
            } else {
                panel { TrayView(tray: s.tray, target: s.dropTarget) }
            }
        case "shot": panel { ShotPanel(tool: s.shot, locked: edit) }
        case "pomodoro":
            if w >= 440 { panel { PomodoroPage(p: s.pomodoro) } }
            else { panel { PomodoroCard(p: s.pomodoro, locked: edit) } }
        case "wallpaper":
            if w >= 520 {
                panel {
                    VStack(alignment: .leading, spacing: 6) {
                        CarouselBar()
                        SteamLoginOr { WallpaperPickerView(k: 1.45) }
                    }
                    .frame(maxHeight: .infinity)
                }
            } else {
                panel { WallpaperCard(locked: edit) }
            }
        case "git": panel { GitPage(git: s.git, columns: w >= 520 ? 2 : 1) }
        case "mates":
            if w >= 1000 { panel { MatesView(desk: s.desk, ui: s.matesUI, icons: s.deskIcons) } }
            else {          // 旁邊還有別的：格子會多排幾列，往下捲
                panel { ScrollView(.vertical, showsIndicators: false) { MatesView(desk: s.desk, ui: s.matesUI, icons: s.deskIcons) } }
            }
        default: panel { claudeList(compact: w < 400) }
        }
    }

    // ---- 左上那排分頁：一頁一顆。放不下時沒選到的只留圖示（字不會被切成「…」）；
    // 還是放不下（頁很多、螢幕窄）就全部只留圖示、擠緊一點。這一排的右邊就是瀏海／動態島，不能長過去 ----

    private var tabs: some View {
        ViewThatFits(in: .horizontal) {
            tabRow(compact: false)
            tabRow(compact: true)
            tabRow(compact: true, tight: true)
        }
    }

    // 每一顆都包一層 EditTile：長按進編輯，編輯中拖著排、點一下切過去、拖下來整頁併進現在這一頁
    private func tabRow(compact: Bool, tight: Bool = false) -> some View {
        let ui = s.layoutUI, edit = ui.editing
        let shown = s.pagesShown
        let prefix = tight ? "pt." : compact ? "pc." : "pf."
        return HStack(spacing: tight ? 3 : 6) {
            ForEach(Array(shown.enumerated()), id: \.element.id) { i, p in
                pageTab(p, compact, tight)
                    .modifier(EditTile(ui: ui, key: prefix + "\(p.id)", on: edit, removable: shown.count > 1,
                                       phase: Double(i) * 1.9, amp: p.items.contains("mates") ? 1.5 : 2.2,
                                       moved: { at, t in tabMoved(p, shown, prefix, at, t) },
                                       ended: { at in tabEnded(p, at) },
                                       remove: { save(s.config.pages.map { $0.id == p.id ? LayoutPage(id: $0.id, items: $0.items.filter { !s.visible($0) }) : $0 }) },
                                       tap: { withAnimation(Motion.snap) { s.tab = .page(p.id) } }))
            }
            // 齒輪：不能排。編輯中它的位置換成「＋」（一樣寬，這一排不會因為進編輯變寬、突然換成只有圖示的那排）：
            // 元素拖到這裡（或這一排空的地方）＝自己變成新的一頁
            tabButton(on: s.tab == .settings, icons: ["gearshape.fill"], title: nil, compact: true, tight: tight) { s.tab = .settings }
                .opacity(edit ? 0 : 1)
                .allowsHitTesting(!edit)
                .overlay {
                    if edit {
                        Image(systemName: "plus")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(Color.white.opacity(0.7))
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .overlay(Capsule().strokeBorder(Color.white.opacity(0.35), style: StrokeStyle(lineWidth: 1, dash: [3, 3])))
                    }
                }
        }
        .fixedSize()
        .modifier(RowFrame(ui: ui, row: "tabrow", on: edit, prefix: prefix))
    }

    /// 一頁的分頁按鈕：只有一個元素就寫它的名字，好幾個就排它們的圖示。有夥伴的那一頁左邊接一顆「房間」（同一顆膠囊的左右兩半）
    @ViewBuilder private func pageTab(_ p: LayoutPage, _ compact: Bool, _ tight: Bool = false) -> some View {
        let on: Bool = { if case .page = s.tab { return s.page?.id == p.id }; return false }()
        let mates = p.items.contains("mates")
        HStack(spacing: 0) {
            if mates {      // 不是分頁：直接開房子的視窗
                RoomTabButton(desk: s.desk, ui: s.roomUI, title: L("房間", "Room"), compact: compact, tight: tight, seg: .left, locked: s.layoutUI.editing)
            }
            tabButton(on: on, icons: p.items.map { Element.info($0).icon }, title: p.items.count == 1 ? tabTitle(p.items[0]) : nil,
                      compact: compact, tight: tight, seg: mates ? .right : .none) { s.tab = .page(p.id) }
        }
    }

    private func tabTitle(_ e: String) -> String {
        switch e {
        case "tray": return s.tray.items.isEmpty ? L("托盤", "Tray") : L("托盤 \(s.tray.items.count)", "Tray \(s.tray.items.count)")
        case "pomodoro": return s.pomodoro.running ? (s.pomodoro.phase == .rest ? L("番茄 休", "Break") : L("番茄 專", "Focus")) : L("番茄鐘", "Pomodoro")
        case "git": return s.git.dirtyCount > 0 ? "Git \(s.git.dirtyCount)" : "Git"
        default: return Element.info(e).title
        }
    }

    private func tabButton(on: Bool, icons: [String], title: String?, compact: Bool, tight: Bool = false, seg: TabSeg = .none, go: @escaping () -> Void) -> some View {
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
                if let title, !tight, !compact || on { Text(title).lineLimit(1) }
            }
            .font(.system(size: 13, weight: .semibold, design: .rounded))
            .foregroundStyle(on ? Color.black : Color.white.opacity(0.75))
            .padding(.horizontal, tight ? 7 : 12)
            .frame(height: 26)
            .background(TabBack(on: on, seg: seg, key: s.layoutUI.editing ? nil : key))
            .contentShape(Capsule())
        }
        .buttonStyle(PressScale())
        .onHover { Hover.shared.set(key, $0) }
    }

    // ---- 編輯版面時的拖曳（Layout.swift）----

    /// 存新的版面。選著的那一頁不見了（拿掉、併走）就回第一頁
    private func save(_ pages: [LayoutPage]) {
        s.config.setLayout(pages)
        if case .page(let id) = s.tab, !s.pagesShown.contains(where: { $0.id == id }) { s.home() }
    }
    /// 這一頁放不放得下：照以前的卡片寬算（換到小螢幕也排得下，不會有元素被擠掉）
    private func fits(_ items: [String]) -> Bool { Element.need(items) <= min(CardLayout.width, CardLayout.maxHalf * 2) - CardLayout.pad * 2 }   // 小螢幕（較大文字、Sidecar）卡片最寬也比 1020 窄
    /// 那一頁存著的全部（連現在看不到的：之後 Deskmates 接手、夥伴回來也要排得下）
    private func saved(_ id: Int?) -> [String] { s.config.pages.first { $0.id == id }?.items ?? [] }

    /// 元素裡的按鈕：長按進編輯後放開的那一下不算點
    private func live(_ f: () -> Void) { if !s.layoutUI.editing { f() } }

    private enum Spot { case tab(Int), fresh, below, page, none }

    /// 手在哪：某一顆分頁上、分頁那排空的地方（變成新的一頁）、這一頁那排、那排下面
    private func spot(_ at: CGPoint) -> Spot {
        let ui = s.layoutUI
        if ui.over("tabs", at, slack: 14) {
            if let p = s.pagesShown.first(where: { ui.frames[ui.tabPrefix + "\($0.id)"]?.insetBy(dx: -3, dy: -14).contains(at) == true }) { return .tab(p.id) }
            return .fresh
        }
        guard let r = ui.rows["page"] else { return .none }
        if at.y > r.maxY + 6 { return .below }
        return r.insetBy(dx: -8, dy: 0).contains(at) ? .page : .none
    }

    private func elementMoved(_ e: String, _ page: LayoutPage, _ at: CGPoint, _ t: CGSize) {
        let ui = s.layoutUI
        ui.move(e, by: t, order: page.items, prefix: "e.", gap: Element.gap, lift: 70) { order in
            save(s.config.pages.map { $0.id == page.id ? LayoutPage(id: $0.id, items: PageOps.reorder($0.items, shown: page.items, to: order)) : $0 })
        }
        switch spot(at) {
        case .tab(let id) where id != page.id:
            let to = saved(id)
            ui.setHint(fits(to + [e]) ? L("放開：搬去那一頁", "Release to move it to that page") : L("那一頁放不下了", "No room on that page"))
        case .fresh where page.items.count > 1:
            ui.setHint(L("放開：自己變成新的一頁", "Release to make it a new page"))
        case .below where !(s.pagesShown.count == 1 && page.items.count == 1):
            ui.setHint(L("放開：拿掉", "Release to remove"))
        default: ui.setHint(nil)
        }
    }

    private func elementEnded(_ e: String, _ page: LayoutPage, _ at: CGPoint) {
        let ui = s.layoutUI, all = s.config.pages
        switch spot(at) {
        case .tab(let id) where id != page.id:
            let to = saved(id)
            guard fits(to + [e]) else { return ui.setNote(L("那一頁放不下了，先拿掉一個", "No room on that page. Remove something first")) }
            ui.setNote(nil)
            withAnimation(.easeInOut(duration: 0.18)) {
                save(PageOps.put(e, in: id, at: nil, pages: all, visible: s.visible))
                if page.items.count == 1 { s.tab = .page(id) }      // 這一頁空了：跟過去
            }
        case .fresh where page.items.count > 1:
            ui.setNote(nil)
            withAnimation(.easeInOut(duration: 0.18)) { save(PageOps.split(e, newID: s.config.newPageID(), before: nil, pages: all)) }
        case .below where !(s.pagesShown.count == 1 && page.items.count == 1):
            ui.setNote(nil)
            withAnimation(.easeInOut(duration: 0.18)) { save(PageOps.remove(e, from: all)) }
        default: break
        }
    }

    private func tabMoved(_ p: LayoutPage, _ shown: [LayoutPage], _ prefix: String, _ at: CGPoint, _ t: CGSize) {
        let ui = s.layoutUI
        ui.move("\(p.id)", by: t, order: shown.map { "\($0.id)" }, prefix: prefix, gap: 6, lift: 22) { order in
            let all = s.config.pages
            let ids = PageOps.reorder(all.map(\.id), shown: shown.map(\.id), to: order.compactMap { Int($0) })
            save(ids.compactMap { id in all.first { $0.id == id } })
        }
        if case .page = spot(at), let cur = s.page, cur.id != p.id {
            ui.setHint(fits(saved(cur.id) + saved(p.id)) ? L("放開：整頁併進這一頁", "Release to merge it into this page") : L("這一頁放不下那麼多", "This page has no room for all of it"))
        } else { ui.setHint(nil) }
    }

    /// 分頁放在下面那一頁上：整頁的元素併進現在這一頁（那顆分頁收掉）
    private func tabEnded(_ p: LayoutPage, _ at: CGPoint) {
        let ui = s.layoutUI
        guard case .page = spot(at), let cur = s.page, cur.id != p.id else { return }
        guard fits(saved(cur.id) + saved(p.id)) else { return ui.setNote(L("這一頁放不下那麼多，先拿掉一個", "This page has no room for all of it. Remove something first")) }
        ui.setNote(nil)
        let slot = ui.slot(cur.items, prefix: "e.", x: at.x)
        withAnimation(.easeInOut(duration: 0.18)) {
            save(PageOps.merge(p.id, into: cur.id, at: slot, pages: s.config.pages, visible: s.visible))
        }
    }

    // 下面那排還沒放上去的
    private func shelfHint(_ e: String, _ at: CGPoint) -> String? {
        switch spot(at) {
        case .tab(let id):
            let to = saved(id)
            return fits(to + [e]) ? L("放開：放進那一頁", "Release to put it on that page") : L("那一頁放不下了", "No room on that page")
        case .fresh: return L("放開：自己變成新的一頁", "Release to make it a new page")
        case .page:
            return fits(saved(s.page?.id) + [e]) ? L("放開：放進這一頁", "Release to put it on this page")
                : L("這一頁放不下了，拖到最上面那排變成新的一頁", "No room on this page. Drag it to the top row to make a new page")
        default: return nil
        }
    }

    /// 點一下：放進這一頁；放不下就自己一頁
    private func shelfAdd(_ e: String) {
        let ui = s.layoutUI, all = s.config.pages
        withAnimation(.easeInOut(duration: 0.18)) {
            if let cur = s.page, fits(saved(cur.id) + [e]) {
                ui.setNote(nil)
                save(PageOps.put(e, in: cur.id, at: nil, pages: all, visible: s.visible))
            } else {
                let id = s.config.newPageID()
                ui.setNote(L("這一頁放不下，放到新的一頁了", "No room on this page, so it got a new page"))
                save(PageOps.split(e, newID: id, before: nil, pages: all))
                s.tab = .page(id)
            }
        }
    }

    private func shelfDropped(_ e: String, _ at: CGPoint) {
        let ui = s.layoutUI, all = s.config.pages
        switch spot(at) {
        case .tab(let id):
            let to = saved(id)
            guard fits(to + [e]) else { return ui.setNote(L("那一頁放不下了，先拿掉一個", "No room on that page. Remove something first")) }
            ui.setNote(nil)
            withAnimation(.easeInOut(duration: 0.18)) { save(PageOps.put(e, in: id, at: nil, pages: all, visible: s.visible)) }
        case .fresh:
            ui.setNote(nil)
            withAnimation(.easeInOut(duration: 0.18)) { save(PageOps.split(e, newID: s.config.newPageID(), before: nil, pages: all)) }
        case .page:
            guard let cur = s.page else { return }
            guard fits(saved(cur.id) + [e]) else { return ui.setNote(L("這一頁放不下了，拖到最上面那排變成新的一頁", "No room on this page. Drag it to the top row to make a new page")) }
            ui.setNote(nil)
            let slot = ui.slot(cur.items, prefix: "e.", x: at.x)
            withAnimation(.easeInOut(duration: 0.18)) { save(PageOps.put(e, in: cur.id, at: slot, pages: all, visible: s.visible)) }
        default: break
        }
    }

    // 拖進來的檔案收進托盤；現在這一頁有桌布（沒有托盤）時拖影片＝加桌布
    private func drop(_ providers: [NSItemProvider]) -> Bool {
        let tray = s.tray
        let toWallpaper = s.on("wallpaper") && !s.on("tray")
        var any = false
        var videos: [URL] = []   // 桌布分頁：等全部讀完一次交給匯入（只在主執行緒動）
        let group = DispatchGroup()
        for p in providers where p.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            any = true
            group.enter()
            _ = p.loadObject(ofClass: URL.self) { url, _ in
                DispatchQueue.main.async {
                    defer { group.leave() }
                    guard let url, url.isFileURL else { return }
                    if toWallpaper && WallpaperImport.isVideo(url) { videos.append(url) } else { tray.add([url]) }
                }
            }
        }
        group.notify(queue: .main) { if !videos.isEmpty { WallpaperImport.shared.add(videos) } }
        if any && !toWallpaper { withAnimation(.easeInOut(duration: 0.18)) { s.show("tray") } }
        return any
    }

    // 右上：Unity 在編譯／在 Play
    @ViewBuilder private var unityChip: some View {
        if s.unity.compiling {
            chip("gearshape.2.fill", L("Unity 編譯中", "Unity compiling"), Palette.yellow)
        } else if s.unity.playing {
            chip("play.fill", L("Unity Play 中", "Unity playing"), Palette.green)
        }
    }

    private func chip(_ icon: String, _ text: String, _ color: Color) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon).foregroundStyle(color)
            Text(text)
        }
        .font(.system(size: 13, weight: .semibold, design: .rounded))
        .foregroundStyle(.white.opacity(0.85))
        .padding(.horizontal, 10)
        .frame(height: 24)
        .background(Capsule().fill(Palette.chip))
    }

    // 正在播的歌：封面、歌名、歌手，上一首／播放暫停／下一首（系統的「正在播放」，哪個 app 在播都能控制）
    private func musicView(_ m: NowPlaying) -> some View {
        HStack(spacing: 14) {
            ZStack(alignment: .bottomTrailing) {
                ZStack {
                    LinearGradient(colors: [Palette.accentDeep.opacity(0.7), Palette.red.opacity(0.4)], startPoint: .topLeading, endPoint: .bottomTrailing)
                    if let a = s.artwork {
                        Image(nsImage: a).resizable().aspectRatio(contentMode: .fill)
                            .id(ObjectIdentifier(a))
                            .transition(.opacity)
                    } else {
                        Image(systemName: "music.note").font(.system(size: 36, weight: .semibold)).foregroundStyle(.white.opacity(0.85))
                    }
                }
                .frame(width: 112, height: 112)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .animation(.easeInOut(duration: 0.35), value: s.artwork)
                .contentShape(Rectangle())
                .onTapGesture { live { s.openPlayer(m) } }
                .help(L("跳到在播的地方", "Go to what's playing"))
                if let icon = appIcon(m.app) {          // 在播的 app（像系統的「正在播放」）
                    Image(nsImage: icon).resizable().frame(width: 30, height: 30).offset(x: 6, y: 6)
                        .shadow(color: .black.opacity(0.5), radius: 3)
                }
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(m.title)
                    .font(.system(size: 17, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .contentTransition(.opacity)
                    .animation(.easeInOut(duration: 0.3), value: m.title)
                    .contentShape(Rectangle())
                    .onTapGesture { live { s.openPlayer(m) } }
                Text(m.artist)
                    .font(.system(size: 14, design: .rounded))
                    .foregroundStyle(Palette.dim)
                    .lineLimit(1)
                    .contentTransition(.opacity)
                    .animation(.easeInOut(duration: 0.3), value: m.artist)
                    .contentShape(Rectangle())
                    .onTapGesture { live { s.openPlayer(m) } }
                Spacer(minLength: 0)
                if m.duration > 0 { progress(m) }
                HStack(spacing: 16) {
                    mediaButton("backward.fill", 16) { MediaControl.send(.previous) }
                    mediaButton(m.playing ? "pause.fill" : "play.fill", 24) { MediaControl.send(.toggle) }
                    mediaButton("forward.fill", 16) { MediaControl.send(.next) }
                }
            }
            .frame(maxHeight: 112)
        }
        .frame(maxHeight: .infinity)
    }

    // 進度條：播到哪、全長（每秒走一格）。點或拖到哪就跳到哪（上下多留一點好點）
    private func progress(_ m: NowPlaying) -> some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            let pos = m.position(at: ctx.date)
            VStack(spacing: 2) {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.18))
                        Capsule().fill(Color.white.opacity(0.9)).frame(width: geo.size.width * CGFloat(min(max(pos / max(m.duration, 0.001), 0), 1)))
                            // 平常一秒一秒順順地走；自己拖進度的那一下快快到位
                            .animation(s.seekTarget.map { Date().timeIntervalSince($0.1) < 1.2 } == true ? Motion.snap : .linear(duration: 1), value: pos)
                    }
                    .frame(height: 4)
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0).onEnded { v in
                        let t = Double(min(max(v.location.x / max(geo.size.width, 1), 0), 1)) * m.duration
                        seek(m, to: t)
                    })
                }
                .frame(height: 14)
                HStack {
                    Text(clock(pos))
                    Spacer()
                    Text("-" + clock(max(0, m.duration - pos)))
                }
                .font(.system(size: 10, weight: .medium, design: .rounded))
                .foregroundStyle(Palette.dim)
                .monospacedDigit()
            }
        }
    }

    private func seek(_ m: NowPlaying, to t: Double) {
        var n = m                     // 畫面先跳過去，再去讀真的
        n.elapsed = t
        n.stamp = Date()
        s.music = n
        s.seekTarget = (n, Date())
        DispatchQueue.global(qos: .userInitiated).async {
            MediaControl.seek(to: t, app: m.app)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { s.refreshMusic() }
        }
    }

    private func clock(_ t: Double) -> String {
        let s = Int(t.rounded(.down))
        return String(format: "%d:%02d", s / 60, s % 60)
    }

    private static var appIcons: [String: NSImage] = [:]      // 查過的記起來（畫面每重算一次都會問）
    private func appIcon(_ bundle: String) -> NSImage? {
        guard !bundle.isEmpty else { return nil }
        if let i = Self.appIcons[bundle] { return i }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle) else { return nil }
        let i = NSWorkspace.shared.icon(forFile: url.path)
        Self.appIcons[bundle] = i
        return i
    }

    private func mediaButton(_ icon: String, _ size: CGFloat, _ action: @escaping () -> Void) -> some View {
        Button {
            guard !s.layoutUI.editing else { return }
            action()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { s.refreshMusic() }
        } label: {
            Image(systemName: icon)
                .font(.system(size: size, weight: .bold))
                .foregroundStyle(.white)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: size + 14, height: size + 14)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressScale(to: 0.82))
        .animation(Motion.snap, value: icon)
    }

    // 所有裝置的電量（像系統的「電池」小工具）：兩個一排的大圈，圈裡是裝置圖示、圈的長度＝電量，下面寫幾 %
    private var batteryGrid: some View {
        let list = Array(s.batteries.prefix(4))
        return Group {
            if list.isEmpty {
                Image(systemName: "battery.100").font(.system(size: 30)).foregroundStyle(Palette.dim)
            } else {
                LazyVGrid(columns: [GridItem(.fixed(62), spacing: 16), GridItem(.fixed(62))], spacing: 6) {
                    ForEach(list) { batteryRing($0) }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private static var symbols: [String: Bool] = [:]          // 系統有沒有這個圖示：查過的記起來
    private static func symbol(_ n: String) -> String {
        let ok = symbols[n] ?? (NSImage(systemSymbolName: n, accessibilityDescription: nil) != nil)
        symbols[n] = ok
        return ok ? n : "battery.100"
    }

    private func batteryRing(_ d: DeviceBattery) -> some View {
        let tint = d.charging ? Palette.green : d.percent <= 20 ? Palette.red : Palette.green.opacity(0.9)
        return VStack(spacing: 3) {
            ZStack {
                Circle().stroke(Color.black.opacity(0.3), lineWidth: 5)
                Circle()
                    .trim(from: 0, to: CGFloat(d.percent) / 100)
                    .stroke(tint, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(Motion.glide, value: d.percent)
                Image(systemName: Self.symbol(d.symbol))
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.92))
            }
            .frame(width: 46, height: 46)
            HStack(spacing: 2) {
                if d.charging { Image(systemName: "bolt.fill").font(.system(size: 9, weight: .bold)).foregroundStyle(Palette.green) }
                Text("\(d.percent)%").contentTransition(.numericText())
            }
            .animation(Motion.glide, value: d.percent)
            .font(.system(size: 13, weight: .semibold, design: .rounded))
            .foregroundStyle(.white.opacity(0.85))
            .monospacedDigit()
        }
        .help(d.name)
    }

    // 角色＋時間（別的程式叫它說話時，時間換成那句話）；compact＝旁邊有音樂，角色小一點
    private func clock(compact: Bool) -> some View {
        HStack(spacing: compact ? 12 : 18) {
            ClockMate(desk: s.desk, compact: compact, fallback: s.art.pet ?? s.art.idle)
            if let m = s.message {
                Text(m)
                    .font(.system(size: 22, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
                    .lineLimit(3)
            } else if s.pomodoro.running {
                PomodoroCountdown(p: s.pomodoro)      // 番茄鐘在跑：整張換成倒數
            } else {
                TimelineView(.everyMinute) { ctx in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(ctx.date, format: .dateTime.hour().minute().locale(Lang.locale))
                            .font(.system(size: 46, weight: .bold, design: .rounded))
                            .foregroundStyle(.white)
                            .minimumScaleFactor(0.45)      // 12 小時制有「晚上」「PM」比較長
                            .lineLimit(1)
                            .contentTransition(.numericText())
                            .animation(Motion.glide, value: Int(ctx.date.timeIntervalSinceReferenceDate / 60))
                        Text(ctx.date, format: .dateTime.month().day().weekday().locale(Lang.locale))
                            .font(.system(size: 16, design: .rounded))
                            .foregroundStyle(Palette.dim)
                    }
                    .environment(\.locale, Lang.locale)      // Text 寫日期時看的是這個
                }
            }
            Spacer(minLength: 0)
        }
        .frame(maxHeight: .infinity)
    }

    // 每個 Claude 在幹嘛：等你的排最前面；compact＝旁邊有音樂，不寫「做事中」（看圖示的顏色）
    private func claudeList(compact: Bool) -> some View {
        TimelineView(.everyMinute) { ctx in
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 6) {
                    Image(systemName: "sparkle").foregroundStyle(Palette.accentDeep)
                    Text("AI").foregroundStyle(Palette.dim).fixedSize()
                    Spacer(minLength: 6)
                    // Claude 狀態的開關：放得下寫字，再不行只留圖示，還是不行就不放（按右鍵也能開關）
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 6) { ClaudeHookChip(ui: s.settingsUI); newTerminalButtons }
                        HStack(spacing: 6) { ClaudeHookChip(ui: s.settingsUI, compact: true); newTerminalButtons }
                        newTerminalButtons
                    }
                }
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .contentShape(Rectangle())
                .contextMenu { ClaudeHookMenu(ui: s.settingsUI) }
                ClaudeHookError(ui: s.settingsUI)
                if s.sessions.isEmpty && s.reviewers.isEmpty {
                    ClaudeIdleLine(ui: s.settingsUI)
                        .transition(.opacity)
                    Spacer(minLength: 0)
                } else {
                    // 全部列出來，多了往下捲
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(alignment: .leading, spacing: 9) {
                            ForEach(s.sessions) { c in sessionRow(c, compact: compact, now: ctx.date).transition(Motion.pop) }
                            ForEach(s.reviewers, id: \.self) { reviewerRow($0).transition(Motion.pop) }
                        }
                    }
                    .transition(.opacity)
                }
            }
            // 動畫掛在一直都在的這層：從沒有到有、清到沒有也有過場
            .animation(Motion.glide, value: s.sessions.map { $0.id })
            .animation(Motion.glide, value: s.reviewers)
        }
    }

    // 開新終端：一個螢幕一顆（只有一個螢幕就只寫「終端」）
    private var newTerminalButtons: some View {
        let ts = NewTerminal.targets()
        return HStack(spacing: 6) {
            ForEach(ts) { t in
                Button { live { s.openTerminal(t.id) } } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "plus")
                        Image(systemName: ts.count > 1 ? t.icon : "terminal")
                        if ts.count == 1 { Text(L("終端", "Terminal")) }
                    }
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(Capsule().fill(Palette.chip))
                    .contentShape(Capsule())
                }
                .buttonStyle(PressScale())
                .hoverGlow("term.\(t.id)", Capsule(), on: !s.layoutUI.editing)
                .help(L("在\(t.label)螢幕開新桌面＋全螢幕終端", "New desktop with a full-screen terminal on the \(t.label) display"))
            }
        }
    }

    private func sessionRow(_ c: ClaudeSession, compact: Bool, now: Date) -> some View {
        Button { live { s.focusSession(c) } } label: {   // 點一下跳到那個 Claude 的視窗
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 10) {
                    ClaudeIcon(state: c.state, size: 14).frame(width: 22)
                    if !c.agent.isEmpty {   // 不是 Claude：寫是哪個 AI
                        Text(c.agent)
                            .font(.system(size: 11, weight: .bold, design: .rounded))
                            .foregroundStyle(.black)
                            .padding(.horizontal, 6)
                            .frame(height: 17)
                            .background(Capsule().fill(Color.white.opacity(0.7)))
                    }
                    Text(c.title)
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Spacer(minLength: 6)
                    if !compact { Text(c.label).foregroundStyle(color(c.state)) }
                    Text(ago(c.since, now)).foregroundStyle(Palette.dim)
                        .frame(width: 52, alignment: .trailing)
                }
                .font(.system(size: 16, weight: .medium, design: .rounded))
                if c.state == .waiting, !c.note.isEmpty {   // 等你：它在問什麼
                    Text(c.note)
                        .font(.system(size: 12, design: .rounded))
                        .foregroundStyle(Palette.yellow.opacity(0.9))
                        .lineLimit(1)
                        .padding(.leading, 32)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressScale(to: 0.985))
        .hoverGlow("s." + c.id, RoundedRectangle(cornerRadius: 8, style: .continuous).inset(by: -5), on: !s.layoutUI.editing)
    }

    // GPT／Gemini 複查在跑
    private func reviewerRow(_ k: Walker.Kind) -> some View {
        HStack(spacing: 10) {
            Image(systemName: k == .gpt ? "antenna.radiowaves.left.and.right" : "sparkles")
                .foregroundStyle(k == .gpt ? Palette.green : Color(red: 0.45, green: 0.65, blue: 1))
                .frame(width: 22)
            Text(k == .gpt ? L("GPT 複查", "GPT review") : L("Gemini 複查", "Gemini review")).foregroundStyle(.white)
            Spacer(minLength: 6)
            Text(L("跑著", "running")).foregroundStyle(Palette.dim)
        }
        .font(.system(size: 16, weight: .medium, design: .rounded))
    }

    private func color(_ c: ClaudeState) -> Color {
        switch c {
        case .waiting: return Palette.yellow
        case .working: return Palette.orange
        default: return Palette.green
        }
    }

    private func ago(_ d: Date, _ now: Date) -> String {
        let m = Int(now.timeIntervalSince(d) / 60)
        return m < 1 ? L("剛剛", "now") : m < 60 ? L("\(m) 分", "\(m)m") : L("\(m / 60) 小時", "\(m / 60)h")
    }

}
