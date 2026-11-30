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

    enum Spot { case tab(Int), fresh, below, page, none }

    /// 手在哪：某一顆分頁上、分頁那排空的地方（變成新的一頁）、這一頁那排、那排下面
    func spot(_ at: CGPoint) -> Spot {
        let ui = s.layoutUI
        if ui.over("tabs", at, slack: 14) {
            if let p = s.pagesShown.first(where: { ui.frames[ui.tabPrefix + "\($0.id)"]?.insetBy(dx: -3, dy: -14).contains(at) == true }) { return .tab(p.id) }
            return .fresh
        }
        guard let r = ui.rows["page"] else { return .none }
        if at.y > r.maxY + 6 { return .below }
        return r.insetBy(dx: -8, dy: 0).contains(at) ? .page : .none
    }

    func elementMoved(_ e: String, _ page: LayoutPage, _ at: CGPoint, _ t: CGSize) {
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

    func elementEnded(_ e: String, _ page: LayoutPage, _ at: CGPoint) {
        let ui = s.layoutUI, all = s.config.pages
        switch spot(at) {
        case .tab(let id) where id != page.id:
            let to = saved(id)
            guard fits(to + [e]) else { return ui.setNote(L("那一頁放不下了，先拿掉一個", "No room on that page. Remove something first")) }
            ui.setNote(nil)
            withAnimation(Motion.fade) {
                save(PageOps.put(e, in: id, at: nil, pages: all, visible: s.visible))
                if page.items.count == 1 { s.tab = .page(id) }      // 這一頁空了：跟過去
            }
        case .fresh where page.items.count > 1:
            ui.setNote(nil)
            withAnimation(Motion.fade) { save(PageOps.split(e, newID: s.config.newPageID(), before: nil, pages: all)) }
        case .below where !(s.pagesShown.count == 1 && page.items.count == 1):
            ui.setNote(nil)
            withAnimation(Motion.fade) { save(PageOps.remove(e, from: all)) }
        default: break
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
            ui.setHint(fits(saved(cur.id) + saved(p.id)) ? L("放開：整頁併進這一頁", "Release to merge it into this page") : L("這一頁放不下那麼多", "This page has no room for all of it"))
        } else { ui.setHint(nil) }
    }

    /// 分頁放在下面那一頁上：整頁的元素併進現在這一頁（那顆分頁收掉）
    func tabEnded(_ p: LayoutPage, _ at: CGPoint) {
        let ui = s.layoutUI
        guard case .page = spot(at), let cur = s.page, cur.id != p.id else { return }
        guard fits(saved(cur.id) + saved(p.id)) else { return ui.setNote(L("這一頁放不下那麼多，先拿掉一個", "This page has no room for all of it. Remove something first")) }
        ui.setNote(nil)
        let slot = ui.slot(cur.items, prefix: "e.", x: at.x)
        withAnimation(Motion.fade) {
            save(PageOps.merge(p.id, into: cur.id, at: slot, pages: s.config.pages, visible: s.visible))
        }
    }

    // 下面那排還沒放上去的
    func shelfHint(_ e: String, _ at: CGPoint) -> String? {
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

    func shelfDropped(_ e: String, _ at: CGPoint) {
        let ui = s.layoutUI, all = s.config.pages
        switch spot(at) {
        case .tab(let id):
            let to = saved(id)
            guard fits(to + [e]) else { return ui.setNote(L("那一頁放不下了，先拿掉一個", "No room on that page. Remove something first")) }
            ui.setNote(nil)
            withAnimation(Motion.fade) { save(PageOps.put(e, in: id, at: nil, pages: all, visible: s.visible)) }
        case .fresh:
            ui.setNote(nil)
            withAnimation(Motion.fade) { save(PageOps.split(e, newID: s.config.newPageID(), before: nil, pages: all)) }
        case .page:
            guard let cur = s.page else { return }
            guard fits(saved(cur.id) + [e]) else { return ui.setNote(L("這一頁放不下了，拖到最上面那排變成新的一頁", "No room on this page. Drag it to the top row to make a new page")) }
            ui.setNote(nil)
            let slot = ui.slot(cur.items, prefix: "e.", x: at.x)
            withAnimation(Motion.fade) { save(PageOps.put(e, in: cur.id, at: slot, pages: all, visible: s.visible)) }
        default: break
        }
    }

    // 拖進來的檔案收進托盤；現在這一頁有桌布（沒有托盤）時拖影片＝加桌布
    func drop(_ providers: [NSItemProvider]) -> Bool {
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
