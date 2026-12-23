import AppKit
import ApplicationServices
import IOKit.ps
import SwiftUI
import UniformTypeIdentifiers
import Combine

// CardBody 的編輯版面時的拖曳：手在哪、放開會怎樣（Layout.swift）
extension CardBody {
    // ---- 編輯版面時的拖曳（Layout.swift）----

    /// 存新的版面。選著的那一頁不見了（拿掉、併走）就回第一頁
    func save(_ pages: [LayoutPage]) {
        s.config.setLayout(pages)
        if case .page(let id) = s.tab, !s.pagesShown.contains(where: { $0.id == id }) { s.home() }
    }
    /// 這一頁放不放得下：照以前的卡片寬算（換到小螢幕也排得下，不會有元素被擠掉）
    func fits(_ items: [String]) -> Bool { Element.need(items) <= min(CardLayout.width, CardLayout.maxHalf * 2) - CardLayout.pad * 2 }   // 小螢幕（較大文字、Sidecar）卡片最寬也比 1020 窄
    /// 那一頁存著的全部（連現在看不到的：之後 Deskmates 接手、夥伴回來也要排得下）
    func saved(_ id: Int?) -> [String] { s.config.pages.first { $0.id == id }?.items ?? [] }

    /// 元素裡的按鈕：長按進編輯後放開的那一下不算點
    func live(_ f: () -> Void) { if !s.layoutUI.editing { f() } }

    enum Spot { case tab(Int), between(Int?), below, page, none }

    /// 看得到的每一顆分頁現在在哪
    func tabFrames() -> [(id: Int, frame: CGRect)] {
        let ui = s.layoutUI
        return s.pagesShown.compactMap { p in ui.frames[ui.tabPrefix + "\(p.id)"].map { (id: p.id, frame: $0) } }
    }
    private func tabWidths() -> [Int: CGFloat] { Dictionary(tabFrames().map { ($0.id, $0.frame.width) }, uniquingKeysWith: { a, _ in a }) }

    /// 手在哪：某一顆分頁上、兩顆分頁中間或後面空的地方（變成新的一頁）、這一頁那排、那排下面
    func spot(_ at: CGPoint) -> Spot {
        let ui = s.layoutUI
        if ui.over("tabs", at, slack: 14) {
            let same = ui.lift.grip.flatMap { $0.over.contains(at.x) ? $0.spot : nil }
            switch same ?? PageOps.tabSpot(at.x, tabFrames(), fresh: ui.lift.now?.fresh ?? -1) {
            case .on(let id): return .tab(id)
            case .between(let b): return .between(b)
            }
        }
        guard let r = ui.rows["page"] else { return .none }
        if at.y > r.maxY + 6 { return .below }
        return r.insetBy(dx: -8, dy: 0).contains(at) ? .page : .none
    }

    // ---- 拿起一塊元素（Lift.swift）：手到哪裡，版面就先排成放開後的樣子 ----

    /// 放下後那一格的大小（還沒放在哪一頁上的：最窄的樣子）
    func slotSize(_ e: String) -> CGSize {
        let h = e == "mates" ? Element.tall : CardLayout.body
        guard let items = s.page?.items, items.contains(e) else { return CGSize(width: Element.min(e), height: h) }
        return CGSize(width: Element.widths(Element.fitting(items, bottom.width), bottom.width)[e] ?? Element.min(e), height: h)
    }

    /// 元素、或下面那排還沒放的一顆，開始被拖著走
    func lift(_ e: String, _ at: CGPoint, _ t: CGSize) {
        let ui = s.layoutUI
        guard ui.canLift else { return }
        var grab = UnitPoint.center, target = Lifted.Target.off
        if let p = s.page, let i = p.items.firstIndex(of: e) {
            target = .page(p.id, i)
            if let f = ui.frames["e." + e], f.width > 0, f.height > 0 {
                grab = UnitPoint(x: min(max((at.x - t.width - f.minX) / f.width, 0), 1), y: min(max((at.y - t.height - f.minY) / f.height, 0), 1))
            }
        }
        ui.setNote(nil)
        ui.lift.pick(Lifted(items: [e], base: s.config.pages, fresh: s.config.newPageID(), grab: grab, target: target, full: target != .off), at: at, tabs: tabWidths(),
                     track: { lifted(to: $0) }, land: { landed() })
    }

    /// 分頁開始被拖著走：拿起整頁
    func lift(page id: Int, _ at: CGPoint) {
        let ui = s.layoutUI, shown = s.pagesShown
        guard ui.canLift, let p = s.config.pages.first(where: { $0.id == id }), let i = shown.firstIndex(where: { $0.id == id }) else { return }
        let next = i + 1 < shown.count ? shown[i + 1].id : nil
        ui.setNote(nil)
        ui.lift.pick(Lifted(items: p.items, base: s.config.pages, fresh: id, from: s.page?.id ?? id, seat: next, grab: .center, target: .fresh(next)), at: at, tabs: tabWidths(),
                     track: { lifted(to: $0) }, land: { landed() })
    }

    /// 手到了這裡
    func lifted(to at: CGPoint) {
        let ui = s.layoutUI, up = ui.lift
        guard let l = up.now else { return }
        let mine = { (e: String) in l.items.contains(e) }
        let placed = l.base.contains { $0.items.contains(where: mine) }
        let others = l.base.flatMap(\.items).contains { !mine($0) && s.visible($0) }
        func room(_ id: Int) -> Bool { fits((l.base.first { $0.id == id }?.items ?? []).filter { !mine($0) } + l.items) }
        /// 整頁的：不併了，回它自己那顆分頁
        func back() { if l.whole { place(.fresh(l.seat)) } }
        /// 停在一顆分頁上，或兩顆中間：排好之後，手只在附近一點點（不超過那顆原本的範圍）就還是這裡
        func grip(_ spot: PageOps.TabSpot) {
            let x = up.ghost.at.x
            if case .on(let id) = spot, let f = tabFrames().first(where: { $0.id == id })?.frame { up.setGrip(spot, min(x, max(x - 14, f.minX))...max(x, min(x + 14, f.maxX))) }
            else { up.setGrip(spot, x - 8...x + 8) }
        }
        var onPage: Int? {
            switch l.target {
            case .page(let id, _): return id
            case .fresh: return l.fresh
            case .off: return nil
            }
        }
        switch spot(at) {
        case .tab(let id):
            up.setFull(false)
            guard id != onPage else { up.wait(nil); return tip() }
            guard !l.whole || id != l.fresh else { ui.setHint(nil); return up.wait("tab\(id)") { grip(.on(id)); back() } }
            guard room(id) else {
                up.wait(nil)
                back()
                return ui.setHint(L("那一頁放不下了", "No room on that page"))
            }
            ui.setHint(nil)
            up.wait("tab\(id)") { grip(.on(id)); place(.page(id, nil)) }
        case .between(let before):
            up.setFull(false)
            ui.setHint(nil)
            if l.target == .fresh(before) { up.wait(nil) } else { up.wait("between\(before ?? -1)") { grip(.between(before)); place(.fresh(before)) } }
        case .page:
            up.wait(nil)
            up.setGrip(nil)
            guard let p = s.page else { return }
            if p.id == l.fresh {      // 剛變出來的那一頁：只有它自己。拖的就是看著的這一整頁：沒地方併
                ui.setHint(nil)
                return up.setFull(!l.whole)
            }
            guard room(p.id) else {
                up.setFull(false)
                back()
                return ui.setHint(l.whole ? L("這一頁放不下那麼多", "This page has no room for all of it") : L("這一頁放不下了，拖到最上面那排變成新的一頁", "No room on this page. Drag it to the top row to make a new page"))
            }
            place(.page(p.id, ui.slot(p.items.filter { !mine($0) }, prefix: "e.", x: at.x)))
            tip()
            up.setFull(!l.whole)
        case .below:
            up.wait(nil)
            up.setGrip(nil)
            guard !l.whole else { back(); return ui.setHint(nil) }
            guard others else { return }      // 最後一個：不給拿掉，卡片不會空
            up.setFull(false)
            place(.off)
            ui.setHint(placed ? L("放開：拿掉", "Release to remove") : nil)
        case .none: up.wait(nil)
        }
    }

    private func place(_ t: Lifted.Target) {
        let up = s.layoutUI.lift
        guard let l = up.now, l.target != t else { return }
        // 整頁的：換過順序再併，空的那顆留在換到的地方，不跳回原位
        let base = l.whole ? PageOps.lift(l.items, to: .fresh(l.seat), fresh: l.fresh, base: l.base, visible: s.visible) : l.base
        withAnimation(Motion.glide) {
            up.place(t, PageOps.lift(l.items, to: t, fresh: l.fresh, base: base, visible: s.visible))
            switch t {
            case .page(let id, _): if s.page?.id != id { s.tab = .page(id) }
            case .fresh: s.tab = .page(l.from ?? l.fresh)
            case .off: if case .page(let id) = s.tab, !s.pagesShown.contains(where: { $0.id == id }) { stay(l) }       // 從剛變出來的新頁拿走：回原本那一頁
            }
        }
        if l.whole { tip() }
    }
    /// 整頁正要併進別的一頁時說一聲，其他時候不說
    private func tip() {
        let ui = s.layoutUI
        ui.setHint(ui.lift.now?.joining == true ? L("放開：整頁併進這一頁", "Release to merge it into this page") : nil)
    }
    private func stay(_ l: Lifted) {
        if let p = l.base.first(where: { $0.items.contains(l.items[0]) }) { s.tab = .page(p.id) } else { s.home() }
    }

    /// 放開了：存起來，手上那塊滑進它的位置
    private func landed() {
        let ui = s.layoutUI, up = ui.lift
        guard let l = up.now, let pages = up.draft else { return }
        let slot = "e." + l.items[0], off = l.target == .off || l.whole      // 整頁的：那幾塊（或分頁）已經在位置上了，手上那顆直接淡掉
        withAnimation(Motion.glide) {
            up.settle { off ? nil : ui.frames[slot] }
            save(pages)
        }
    }

    // 下面那排還沒放上去的
    /// 點一下：放進這一頁；放不下就自己一頁
    func shelfAdd(_ e: String) {
        let ui = s.layoutUI, all = s.config.pages
        withAnimation(Motion.fade) {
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

    // 拖進來的檔案收進托盤；現在這一頁有桌布（沒有托盤）時拖影片＝加桌布
    /// 在捷徑那一格放開
    func dropShortcuts(_ providers: [NSItemProvider]) -> Bool {
        let store = s.config
        for p in providers {
            _ = p.loadObject(ofClass: URL.self) { url, _ in
                guard let url else { return }
                DispatchQueue.main.async { store.update { $0.shortcuts = Shortcuts.adding([url], to: $0.shortcutList) } }
            }
        }
        return !providers.isEmpty
    }

    /// 在卡片其他地方放開：App 做成捷徑，檔案收進托盤（桌布那頁的影片加成桌布）
    func drop(_ providers: [NSItemProvider]) -> Bool {
        guard s.dragApp else { return dropTray(providers) }
        withAnimation(Motion.fade) { s.show("shortcuts") }
        return dropShortcuts(providers)
    }

    func dropTray(_ providers: [NSItemProvider]) -> Bool {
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
        if any && !toWallpaper { withAnimation(Motion.fade) { s.show("tray") } }
        return any
    }
}
