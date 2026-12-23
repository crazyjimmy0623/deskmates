import AppKit
import SwiftUI
import UniformTypeIdentifiers

// 捷徑那一格：放常用的 App、檔案、資料夾，點一下打開。
// 拖到這一格放開就加一個；拖的是 App 的話，放在卡片哪裡都算（除了托盤那一格），檔案、資料夾放在別的地方就進托盤；標題上的「＋」從檔案挑；拖著圖示換順序；滑過去按 ✕ 或右鍵拿掉（只拿掉捷徑，不動檔案）。
// 終端機也可以放（好幾種都行，TerminalApp）：開新桌面、全螢幕打開，一個螢幕一顆。第一次用的人預設不放，從「＋」加。
// 存在設定檔的 shortcuts（Config.swift）：照順序，App、檔案、資料夾寫路徑，終端機寫 "terminal:它的 bundle id"（只寫 "terminal"＝裝了的第一個）
enum Shortcuts {
    static let terminal = "terminal"
    /// 設定檔沒寫 shortcuts：以前就在用的人，終端機那顆原本在 AI 那一格，搬過來不能不見（第一次用的寫成空的，ConfigStore）
    static let standard = [terminal]
    static let gap: CGFloat = 6, cellMin: CGFloat = 54, cellH: CGFloat = 52

    static func isTerminal(_ item: String) -> Bool { item == terminal || item.hasPrefix(terminal + ":") }
    /// 這一個是哪個終端機；沒裝就是 nil（先不列出來，設定檔裡留著）
    static func bundle(_ item: String, installed: [String]) -> String? {
        guard isTerminal(item) else { return nil }
        let id = String(item.dropFirst(terminal.count + 1))
        return id.isEmpty ? installed.first : installed.first { $0 == id }
    }

    /// 存的樣子：家目錄寫成 ~（同一份設定檔換一台也讀得懂）
    static func key(_ url: URL) -> String { (url.standardizedFileURL.path as NSString).abbreviatingWithTildeInPath }
    static func url(_ item: String) -> URL { URL(fileURLWithPath: (item as NSString).expandingTildeInPath) }

    /// 設定檔手寫的：空的、重複的不要
    static func clean(_ list: [String]) -> [String] {
        var seen = Set<String>()
        return list.filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    /// 拖進來的接在後面；已經有的不再加一個
    static func adding(_ urls: [URL], to list: [String]) -> [String] { clean(list + urls.filter(\.isFileURL).map(key)) }

    static func onlyApps(_ urls: [URL]) -> Bool { !urls.isEmpty && urls.allSatisfy { $0.pathExtension.lowercased() == "app" } }

    /// 打開 App、檔案、資料夾。App 要用打開 App 的那個方法：當成檔案打開的話，系統會順便在 App 上記一筆，
    /// 被 macOS 擋下來，還跳「已防止 Deskmates 修改 App」的通知
    static func launch(_ url: URL) {
        if onlyApps([url]) { NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration()) } else { NSWorkspace.shared.open(url) }
    }

    static func name(_ item: String) -> String { FileManager.default.displayName(atPath: url(item).path) }

    static func columns(_ width: CGFloat) -> Int { max(1, Int((width + gap) / (cellMin + gap))) }

    /// 拖著 item 時要排成怎樣：試每一個位置，挑它那一格離手最近的（at＝手把它帶到第幾欄、第幾列，可以是小數）。
    /// span：每個佔幾格（終端機一個螢幕一格）
    static func order(_ list: [String], moving item: String, to at: CGPoint, columns: Int, span: (String) -> Int) -> [String] {
        let rest = list.filter { $0 != item }
        guard rest.count < list.count else { return list }
        var best = list, far = CGFloat.infinity, before = 0
        for k in 0...rest.count {
            let d = hypot(CGFloat(before % columns) - at.x, CGFloat(before / columns) - at.y)
            if d < far - 0.001 { far = d; best = rest; best.insert(item, at: k) }
            if k < rest.count { before += span(rest[k]) }
        }
        return best
    }
}

/// 每個捷徑的圖示、還在不在（那一格出現、改清單時看一次，不是每次重畫都問系統）；正拖著哪一個
final class ShortcutUI: ObservableObject {
    static let shared = ShortcutUI()
    struct Look { let image: NSImage; let missing: Bool }
    @Published private(set) var looks: [String: Look] = [:]
    @Published private(set) var terminals = TerminalApp.installed()      // 裝了哪些終端機
    @Published var drag: (item: String, order: [String], offset: CGSize)?
    var dragged = false          // 這一下是拖，放開不算點

    /// 卡片收起來了：拖到一半的那個放回去。畫面拆掉後手勢不會說「放開了」，不清掉的話之後整格都按不動
    func letGo() {
        dragged = false
        if drag != nil { drag = nil }
    }

    func load(_ list: [String]) {
        var out: [String: Look] = [:]
        let have = TerminalApp.installed()
        if terminals != have { terminals = have }
        for i in list {
            if Shortcuts.isTerminal(i) {
                if let b = Shortcuts.bundle(i, installed: have), let u = TerminalApp.url(b) { out[i] = Look(image: NSWorkspace.shared.icon(forFile: u.path), missing: false) }
                continue
            }
            let path = Shortcuts.url(i).resolvingSymlinksInPath().path      // Safari 在「應用程式」裡只是一個連結，照連結拿的圖示會多一個箭頭
            out[i] = Look(image: NSWorkspace.shared.icon(forFile: path), missing: !FileManager.default.fileExists(atPath: path))
        }
        looks = out
    }
}

struct ShortcutsView: View {
    let saved: [String]                       // 設定檔裡的
    let width: CGFloat                        // 裡面有多寬
    var near = false                          // 檔案拖到卡片上了
    var over = false                          // 現在放開就會進這一格
    var locked = false                        // 編輯版面中：不算點
    var displays = NewTerminal.targets()
    let terminal: (CGDirectDisplayID, String) -> Void
    let open: (URL) -> Void
    let save: ([String]) -> Void
    @ObservedObject var ui = ShortcutUI.shared
    @ObservedObject private var hover = Hover.shared

    /// 一格；終端機的帶著在哪個螢幕開、是哪一個
    private struct Cell: Identifiable {
        let id: String
        let item: String
        var terminal: (display: NewTerminal.Target, bundle: String)? = nil
        var name: String { terminal.map { AutomationAccess.name($0.bundle) } ?? Shortcuts.name(item) }
    }

    private var list: [String] { saved.filter { !Shortcuts.isTerminal($0) || Shortcuts.bundle($0, installed: ui.terminals) != nil } }
    private var cells: [Cell] {
        (ui.drag?.order ?? list).flatMap { i -> [Cell] in
            guard Shortcuts.isTerminal(i) else { return [Cell(id: "k." + i, item: i)] }
            guard let b = Shortcuts.bundle(i, installed: ui.terminals) else { return [] }
            return displays.map { Cell(id: "k.\(i)#\($0.id)", item: i, terminal: ($0, b)) }
        }
    }
    /// 這一格很寬、一排就放得下：圖示放大（跟托盤的一樣大）
    private static let bigW: CGFloat = 88, bigH: CGFloat = 92
    private var big: Bool { width >= 480 && CGFloat(cells.count) * (Self.bigW + Shortcuts.gap) <= width + Shortcuts.gap }
    private var cols: Int { big ? max(1, cells.count) : Shortcuts.columns(width) }
    private var cellW: CGFloat { big ? Self.bigW : (width - Shortcuts.gap * CGFloat(cols - 1)) / CGFloat(cols) }
    private var cellH: CGFloat { big ? Self.bigH : Shortcuts.cellH }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "square.grid.2x2.fill").foregroundStyle(Palette.accent)
                    .help(L("捷徑", "Shortcuts"))
                Spacer(minLength: 4)
                Button { if !locked { addMenu() } } label: { Image(systemName: "plus").pill(small: true, iconOnly: true) }
                    .buttonStyle(PressScale())
                    .help(L("加一個捷徑", "Add a shortcut"))
            }
            .font(.ui(.body, true))
            ZStack {
                if near || over || list.isEmpty { target.transition(.opacity) } else { grid.transition(.opacity) }
            }
            .frame(maxHeight: .infinity)
            .animation(Motion.fade, value: near || over)
        }
        .onAppear { ui.load(saved) }
        .onChange(of: saved) { _, now in ui.load(now) }
    }

    /// 空的、或檔案正拖在卡片上：放的地方。空的時候點一下也能挑
    private var target: some View {
        Button { if !locked { pick() } } label: {
            Image(systemName: over ? "arrow.down.circle.fill" : "plus.square.dashed").font(.system(size: 30, weight: .semibold))
            .foregroundStyle(.white.opacity(over ? 0.95 : 0.5))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(RoundedRectangle(cornerRadius: Radius.tile, style: .continuous)
                .strokeBorder(style: StrokeStyle(lineWidth: 2, dash: [7, 5]))
                .foregroundStyle(.white.opacity(over ? 0.7 : 0.2)))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressScale(to: 0.985))
        .help(L("把常用的 App 拖到這裡，點一下就打開", "Drag apps you use here, then click to open them"))
    }

    private var grid: some View {
        ScrollView(.vertical, showsIndicators: false) {
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(cellW), spacing: Shortcuts.gap), count: cols), alignment: .leading, spacing: Shortcuts.gap) {
                ForEach(cells) { c in
                    let mine = ui.drag?.item == c.item
                    cell(c)
                        .offset(mine ? ui.drag?.offset ?? .zero : .zero)
                        .zIndex(mine ? 2 : 0)
                        .transaction { if mine { $0.animation = nil } }       // 拖著的那格跟著手，不跟著別人一起滑
                }
            }
        }
    }

    // ---- 一格 ----

    private func cell(_ c: Cell) -> some View {
        let look = ui.looks[c.item], gone = look?.missing == true
        let named = c.terminal == nil && !Shortcuts.onlyApps([Shortcuts.url(c.item)])      // App 看圖示就認得（名字在提示裡）；檔案、資料夾都長一樣，要寫
        let side: CGFloat = named ? (big ? 60 : 34) : (big ? 68 : 44)
        return Button {
            guard !locked, !ui.dragged else { return }
            if let t = c.terminal { terminal(t.display.id, t.bundle) } else { open(Shortcuts.url(c.item)) }
        } label: {
            VStack(spacing: big ? 6 : 3) {
                Group {
                    if let look { Image(nsImage: look.image).resizable().interpolation(.high).opacity(gone ? 0.3 : 1) } else { Color.clear }
                }
                .frame(width: side, height: side)
                .overlay(alignment: .bottomTrailing) { if let t = c.terminal { badge(displays.count > 1 ? t.display.icon : "plus") } }
                if named { Text(c.name).font(.ui(.small)).foregroundStyle(gone ? Palette.label3 : Palette.label2).lineLimit(1) }
            }
            .frame(width: cellW, height: cellH)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressScale())
        .hoverGlow(c.id, RoundedRectangle(cornerRadius: Radius.thumb, style: .continuous), on: !locked && ui.drag == nil)
        .overlay(alignment: .topTrailing) { if hover.key == c.id, !locked, ui.drag == nil { cross(c) } }
        .simultaneousGesture(DragGesture(minimumDistance: 10, coordinateSpace: .global)      // 點的時候手滑一點點還是算點
            .onChanged { move(c, $0.translation) }.onEnded { _ in drop() })
        .help(tip(c, gone))
        .accessibilityLabel(c.name)
        .contextMenu {
            if c.terminal == nil {
                Button(L("在 Finder 顯示", "Show in Finder")) { NSWorkspace.shared.activateFileViewerSelecting([Shortcuts.url(c.item)]) }
            }
            Button(L("從捷徑拿掉", "Remove from shortcuts")) { remove(c.item) }
        }
    }

    private func tip(_ c: Cell, _ gone: Bool) -> String {
        if let t = c.terminal { return L("在\(t.display.label)螢幕開新桌面，全螢幕打開 \(c.name)", "\(c.name), full screen on a new desktop on the \(t.display.label) display") }
        return gone ? L("找不到「\(c.name)」了", "“\(c.name)” is gone") : c.name
    }

    /// 滑過去時右上角的 ✕（跟桌布的一樣）：只拿掉捷徑
    private func cross(_ c: Cell) -> some View {
        Button { Hover.shared.clear(); remove(c.item) } label: {
            Image(systemName: "xmark").font(.system(size: 7.5, weight: .bold)).foregroundStyle(.white)
                .frame(width: 16, height: 16)
                .background(Circle().fill(Color.black.opacity(0.62)))
                .overlay(Circle().stroke(Color.white.opacity(0.35), lineWidth: 0.5))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(L("從捷徑拿掉", "Remove from shortcuts"))
    }

    /// 終端機右下角的小記號：開在哪個螢幕；只有一個螢幕時是「＋」（跟直接打開那個 App 的捷徑分得出來）
    private func badge(_ icon: String) -> some View {
        Image(systemName: icon).font(.system(size: 8, weight: .bold)).foregroundStyle(Palette.label)
            .frame(width: 15, height: 12)
            .background(RoundedRectangle(cornerRadius: 4, style: .continuous).fill(.black))
            .offset(x: 3, y: 1)
    }

    // ---- 改清單 ----

    private func remove(_ item: String) { withAnimation(Motion.fade) { save(saved.filter { $0 != item }) } }

    private func first(_ item: String, in order: [String]) -> CGPoint {
        let n = order.prefix { $0 != item }.reduce(0) { $0 + span($1) }
        return CGPoint(x: CGFloat(n % cols), y: CGFloat(n / cols))
    }
    private func span(_ item: String) -> Int { Shortcuts.isTerminal(item) ? displays.count : 1 }

    /// 拖著換順序：別的讓開，手上這個跟著手
    private func move(_ c: Cell, _ t: CGSize) {
        guard !locked, ui.drag == nil || ui.drag?.item == c.item else { return }
        ui.dragged = true
        let pw = cellW + Shortcuts.gap, ph = cellH + Shortcuts.gap
        let from = first(c.item, in: list)
        let order = Shortcuts.order(list, moving: c.item, to: CGPoint(x: from.x + t.width / pw, y: from.y + t.height / ph), columns: cols, span: span)
        let now = first(c.item, in: order)
        let next = (item: c.item, order: order, offset: CGSize(width: t.width - (now.x - from.x) * pw, height: t.height - (now.y - from.y) * ph))
        if ui.drag?.order != order { withAnimation(Motion.fade) { ui.drag = next } } else { ui.drag = next }
    }

    private func drop() {
        if let d = ui.drag {
            let order = d.order + saved.filter { !d.order.contains($0) }       // 沒列出來的（現在沒裝的終端機）留著
            withAnimation(Motion.fade) { ui.drag = nil; if order != saved { save(order) } }
        }
        DispatchQueue.main.async { ui.dragged = false }       // 按鈕這一下的「放開」先過去
    }

    private func addMenu() {
        var items = [PopMenu.Item(title: L("App、檔案或資料夾…", "App, file or folder…"), image: NSImage(systemSymbolName: "plus.app", accessibilityDescription: nil)) { pick() }]
        let have = saved.compactMap { Shortcuts.bundle($0, installed: ui.terminals) }
        let more = ui.terminals.filter { !have.contains($0) }
        if !more.isEmpty { items.append(PopMenu.Item(title: L("終端機：開新桌面、全螢幕", "Terminal: full screen on a new desktop"), image: nil, go: nil)) }
        for b in more {
            items.append(PopMenu.Item(title: AutomationAccess.name(b), image: TerminalApp.url(b).map { NSWorkspace.shared.icon(forFile: $0.path) }) {
                save(saved + ["\(Shortcuts.terminal):\(b)"])
            })
        }
        if items.count == 1 { pick() } else { PopMenu.show(items) }
    }

    private func pick() {
        let panel = NSOpenPanel()
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.prompt = L("加入", "Add")
        panel.message = L("選要放到島上的 App、檔案或資料夾", "Pick apps, files or folders to keep on the island")
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK else { return }
        save(Shortcuts.adding(panel.urls, to: saved))
    }
}

/// 在滑鼠的地方跳出一張選單
final class PopMenu: NSObject {
    struct Item { let title: String; let image: NSImage?; let go: (() -> Void)? }      // 沒有 go＝一段的標題
    private static var open: PopMenu?         // NSMenuItem 不會抓住它的 target
    private let items: [Item]
    private init(_ items: [Item]) { self.items = items }

    static func show(_ items: [Item]) {
        let me = PopMenu(items), menu = NSMenu()
        for (i, item) in items.enumerated() {
            if item.go == nil { menu.addItem(.sectionHeader(title: item.title)); continue }
            let m = NSMenuItem(title: item.title, action: #selector(pressed), keyEquivalent: "")
            m.target = me
            m.tag = i
            if let image = item.image?.copy() as? NSImage { image.size = NSSize(width: 16, height: 16); m.image = image }
            menu.addItem(m)
        }
        open = me
        menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
    }

    @objc private func pressed(_ m: NSMenuItem) { items[m.tag].go?() }
}
