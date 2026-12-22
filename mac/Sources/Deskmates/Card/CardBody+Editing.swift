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

    /// 手在哪：某一顆分頁上、兩顆分頁中間或後面空的地方（變成新的一頁）、這一頁那排、那排下面
    func spot(_ at: CGPoint) -> Spot {
        let ui = s.layoutUI
        if ui.over("tabs", at, slack: 14) {
            let tabs = s.pagesShown.compactMap { p in ui.frames[ui.tabPrefix + "\(p.id)"].map { (id: p.id, frame: $0) } }
            switch PageOps.tabSpot(at.x, tabs, fresh: ui.lift.now?.fresh ?? -1) {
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
        ui.lift.pick(Lifted(item: e, base: s.config.pages, fresh: s.config.newPageID(), grab: grab, target: target, full: target != .off), at: at,
                     track: { lifted(to: $0) }, land: { landed() })
    }

    /// 手到了這裡
    func lifted(to at: CGPoint) {
        let ui = s.layoutUI, up = ui.lift
        guard let l = up.now else { return }
        let placed = l.base.contains { $0.items.contains(l.item) }
        let others = l.base.flatMap(\.items).contains { $0 != l.item && s.visible($0) }
        func room(_ id: Int) -> Bool { fits((l.base.first { $0.id == id }?.items ?? []).filter { $0 != l.item } + [l.item]) }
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
            guard id != onPage else { up.wait(nil); return ui.setHint(nil) }
            guard room(id) else { up.wait(nil); return ui.setHint(L("那一頁放不下了", "No room on that page")) }
            ui.setHint(nil)
            up.wait("tab\(id)") { place(.page(id, nil)) }
        case .between(let before):
            up.setFull(false)
            ui.setHint(nil)
            if l.target == .fresh(before) { up.wait(nil) } else { up.wait("between\(before ?? -1)") { place(.fresh(before)) } }
        case .page:
            up.wait(nil)
            guard let p = s.page else { return }
            if p.id == l.fresh {      // 剛變出來的那一頁：只有它自己
                ui.setHint(nil)
                return up.setFull(true)
            }
            guard room(p.id) else {
                up.setFull(false)
                return ui.setHint(L("這一頁放不下了，拖到最上面那排變成新的一頁", "No room on this page. Drag it to the top row to make a new page"))
            }
            ui.setHint(nil)
            place(.page(p.id, ui.slot(p.items.filter { $0 != l.item }, prefix: "e.", x: at.x)))
            up.setFull(true)
        case .below:
            up.wait(nil)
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
        withAnimation(Motion.glide) {
            up.place(t, PageOps.lift(l.item, to: t, fresh: l.fresh, base: l.base, visible: s.visible))
            switch t {
            case .page(let id, _): if s.page?.id != id { s.tab = .page(id) }
            case .fresh: s.tab = .page(l.fresh)
            case .off: if case .page(let id) = s.tab, !s.pagesShown.contains(where: { $0.id == id }) { stay(l) }       // 從剛變出來的新頁拿走：回原本那一頁
            }
        }
    }
    private func stay(_ l: Lifted) {
        if let p = l.base.first(where: { $0.items.contains(l.item) }) { s.tab = .page(p.id) } else { s.home() }
    }

    /// 放開了：存起來，手上那塊滑進它的位置
    private func landed() {
        let ui = s.layoutUI, up = ui.lift
        guard let l = up.now, let pages = up.draft else { return }
        let slot = "e." + l.item, off = l.target == .off
        withAnimation(Motion.glide) {
            up.settle { off ? nil : ui.frames[slot] }
            save(pages)
        }
    }

    func tabMoved(_ p: LayoutPage, _ shown: [LayoutPage], _ prefix: String, _ at: CGPoint, _ t: CGSize) {
        let ui = s.layoutUI
        ui.move("\(p.id)", by: t, order: shown.map { "\($0.id)" }, prefix: prefix, gap: 6, lift: 22) { order in
            let all = s.config.pages
            let ids = PageOps.reorder(all.map(\.id), shown: shown.map(\.id), to: order.compactMap { Int($0) })
            save(ids.compactMap { id in all.first { $0.id == id } })
        }
        if case .page = spot(at), let cur = s.page, cur.id != p.id {
            let ok = fits(saved(cur.id) + saved(p.id))
            ui.setHint(ok ? L("放開：整頁併進這一頁", "Release to merge it into this page") : L("這一頁放不下那麼多", "This page has no room for all of it"))
            var items = cur.items
            items.insert(contentsOf: p.items, at: ui.slot(cur.items, prefix: "e.", x: at.x))
            withAnimation(Motion.glide) { ui.lift.setMerge(ok ? .init(page: cur.id, items: items, added: p.items) : nil) }
        } else {
            ui.setHint(nil)
            withAnimation(Motion.glide) { ui.lift.setMerge(nil) }
        }
    }

    /// 分頁放在下面那一頁上：整頁的元素併進現在這一頁（那顆分頁收掉）
    func tabEnded(_ p: LayoutPage, _ at: CGPoint) {
        let ui = s.layoutUI
        guard case .page = spot(at), let cur = s.page, cur.id != p.id else { return }
        guard fits(saved(cur.id) + saved(p.id)) else { return ui.setNote(L("這一頁放不下那麼多，先拿掉一個", "This page has no room for all of it. Remove something first")) }
        ui.setNote(nil)
        let slot = ui.slot(cur.items, prefix: "e.", x: at.x)
        withAnimation(Motion.fade) {
            ui.lift.setMerge(nil)
            save(PageOps.merge(p.id, into: cur.id, at: slot, pages: s.config.pages, visible: s.visible))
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
