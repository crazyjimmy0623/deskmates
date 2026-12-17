import SwiftUI
import UniformTypeIdentifiers

// 夥伴 → 創角 → 自己畫：在卡片裡一格一格畫角色（48×44 格，跟 Deskmates 畫畫板同一張圖）。
// 筆、橡皮擦、油漆桶、左右對稱、復原；可以從空白或「現在的樣子」開始。
// 按完成存起來並穿上；只畫正面，走路、工作、睡覺引擎會自己動
final class Drawing: ObservableObject {
    enum Tool { case pen, erase, fill }
    static let w = 48, h = 44, count = w * h
    static let colors = [
        "#f6cfa6", "#e8b48a", "#c98e64", "#8d5a3c", "#ffffff", "#f4f4f6", "#c9ced8",
        "#8a91a3", "#4a4f5e", "#2a2b33", "#e2564a", "#b8323a", "#ff8fb1", "#f5a3a3",
        "#f0a35e", "#f0b54d", "#ffe066", "#a8d86a", "#7cc47f", "#4a8a4a", "#9ed8f0",
        "#5aa7ff", "#2c3a5a", "#8a6ad8", "#c27bff", "#b07a4a", "#6b4423", "#d97757",
    ]

    @Published var px = [String?](repeating: nil, count: Drawing.count)
    @Published var tool = Tool.pen
    @Published var color = "#3a2a20"
    @Published var mirror = true
    @Published var pixelPerfect = true
    @Published var note: String?
    @Published var saving = false
    var id: String?                 // 正在改哪一張自己畫的（nil＝存成新的一張）
    var loadedFor: String?          // 這張是替誰、穿什麼時開的（換人、換衣服就重開）
    private var undoStack: [([String?], String?)] = []     // 圖和它是哪一張，一起復原
    private var ticket = 0          // 讀圖的編號：讀的途中又動了畫布，晚回來的圖不蓋上去
    private struct Stamp {
        let previous: (Int, Int)?
        let x, y, index, reflected: Int
        let under, other: String?
    }
    private var tip: Stamp?
    private var last: (Int, Int)?
    private var down = false

    var empty: Bool { !px.contains { $0 != nil } }

    func load(_ p: [String?], id: String?) {
        end()
        remember()
        px = p
        self.id = id
        note = nil
    }

    /// 要去讀一張圖：拿編號，回來時用 load(_:id:ticket:)
    func ask() -> Int { ticket += 1; return ticket }

    @MainActor func pasteImage() {
        let pasteboard = NSPasteboard.general
        importPNG(pasteboard.data(forType: .png) ?? pasteboard.data(forType: .tiff), ticket: ask())
    }

    func importPNG(_ data: Data?, ticket t: Int) {
        guard t == ticket else { return }
        guard let data, data.count <= 64 * 1024 * 1024, let bitmap = NSBitmapImageRep(data: data),
              bitmap.pixelsWide > 0, bitmap.pixelsHigh > 0, bitmap.pixelsWide * bitmap.pixelsHigh <= 16777216 else {
            note = L("無法讀取圖片", "Cannot read image"); return
        }
        let sw = bitmap.pixelsWide, sh = bitmap.pixelsHigh
        let scale = min(1.0, Double(Self.w) / Double(sw), Double(Self.h) / Double(sh))
        let width = max(1, Int((Double(sw) * scale).rounded()))
        let height = max(1, Int((Double(sh) * scale).rounded()))
        var pic = [String?](repeating: nil, count: Self.count), palette = Set<String>()
        for y in 0..<height {
            for x in 0..<width {
                let sx = (2*x+1)*sw/(2*width), sy = (2*y+1)*sh/(2*height)
                guard let c = bitmap.colorAt(x: sx, y: sy)?.usingColorSpace(.sRGB), c.alphaComponent > 0 else { continue }
                let hex = String(format: "#%02x%02x%02x", Int((c.redComponent*255).rounded()), Int((c.greenComponent*255).rounded()), Int((c.blueComponent*255).rounded()))
                palette.insert(hex)
                guard c.alphaComponent == 1, palette.count <= 52 else {
                    note = L("半透明或超過 52 色請用「匯入角色」", "For partial alpha or >52 colours use Import"); return
                }
                pic[(Self.h-height+y)*Self.w + (Self.w-width)/2+x] = hex
            }
        }
        load(pic, id: nil, ticket: t)
    }

    @MainActor func exportPNG() {
        guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Self.w, pixelsHigh: Self.h, bitsPerSample: 8,
            samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 32) else { return }
        for (i, c) in px.enumerated() {
            let color: NSColor
            if let c, let n = UInt32(c.dropFirst(), radix: 16) {
                color = NSColor(srgbRed: CGFloat(n >> 16)/255, green: CGFloat((n >> 8) & 255)/255, blue: CGFloat(n & 255)/255, alpha: 1)
            } else { color = .clear }
            bitmap.setColor(color, atX: i % Self.w, y: i / Self.w)
        }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = "Deskmate.png"
        guard panel.runModal() == .OK, let url = panel.url, let data = bitmap.representation(using: .png, properties: [:]) else { return }
        do { try data.write(to: url, options: .atomic) }
        catch { note = error.localizedDescription }
    }

    func load(_ p: [String?]?, id: String?, ticket t: Int) {
        guard t == ticket else { return }
        if let p { load(p, id: id) } else { note = L("讀不到圖，等一下再試", "Couldn't load the picture. Try again in a moment") }
    }

    func clear() {
        ticket += 1
        load([String?](repeating: nil, count: Self.count), id: nil)
    }

    func undo() {
        end()
        guard let (p, i) = undoStack.popLast() else { return }
        ticket += 1
        px = p
        id = i
    }

    private func remember() {
        undoStack.append((px, id))
        if undoStack.count > 60 { undoStack.removeFirst() }
    }

    /// 手指（滑鼠）在格子 (x, y)；first＝剛按下去
    func stroke(_ x: Int, _ y: Int, first: Bool) {
        if first { remember(); last = nil; tip = nil; note = nil; ticket += 1 }
        if let last, last == (x, y) { return }
        var p = px
        switch tool {
        case .fill:
            guard first, inside(x, y) else { return }
            fill(&p, x, y, color)
            if mirror { fill(&p, Self.w - 1 - x, y, color) }
        case .pen, .erase:
            let c = tool == .erase ? nil : color
            let (x0, y0) = last ?? (x, y)
            let n = max(abs(x - x0), abs(y - y0), 1)
            for i in 1...n {        // 連起來：滑很快也不會斷
                let t = Double(i) / Double(n)
                stamp(&p, Int(floor(Double(x0) + Double(x - x0) * t + 0.5)), Int(floor(Double(y0) + Double(y - y0) * t + 0.5)), c)
            }
        }
        last = (x, y)
        if p != px { px = p }
    }

    func end() { last = nil; tip = nil; down = false }

    /// 拖曳中的每一點：第一點才記復原
    func press(_ x: Int, _ y: Int) {
        let first = !down
        down = true
        stroke(x, y, first: first)
    }

    private func inside(_ x: Int, _ y: Int) -> Bool { x >= 0 && y >= 0 && x < Self.w && y < Self.h }

    // Match mates.js. Restore both pixels beneath the last stamp, including
    // the previous colour when a stroke crosses itself or the mirror axis.
    private func stamp(_ p: inout [String?], _ x: Int, _ y: Int, _ c: String?) {
        guard inside(x, y) else { tip = nil; return }
        let index = y * Self.w + x
        let reflected = mirror ? y * Self.w + Self.w - 1 - x : index
        if pixelPerfect {
            if tip?.index == index { return }
            var previous = tip.map { ($0.x, $0.y) }
            if let b = tip, let a = b.previous, abs(a.0 - x) == 1, abs(a.1 - y) == 1,
               abs(b.x - x) + abs(b.y - y) == 1 {
                p[b.index] = b.under
                p[b.reflected] = b.other
                previous = a
            }
            tip = Stamp(previous: previous, x: x, y: y, index: index, reflected: reflected,
                        under: p[index], other: p[reflected])
        }
        p[index] = c
        p[reflected] = c
    }

    private func fill(_ p: inout [String?], _ x: Int, _ y: Int, _ c: String) {
        let from = p[y * Self.w + x]
        guard from != c else { return }
        var stack = [(x, y)]
        while let (a, b) = stack.popLast() {
            guard inside(a, b), p[b * Self.w + a] == from else { continue }
            p[b * Self.w + a] = c
            stack += [(a + 1, b), (a - 1, b), (a, b + 1), (a, b - 1)]
        }
    }
}

// 畫布：一格 6 點，深色棋盤底
struct DrawBoard: View {
    @ObservedObject var d: Drawing
    static let cell: CGFloat = 6

    var body: some View {
        let c = Self.cell
        Canvas { ctx, _ in
            for y in 0..<Drawing.h {
                for x in 0..<Drawing.w {
                    let r = CGRect(x: CGFloat(x) * c, y: CGFloat(y) * c, width: c, height: c)
                    if let hex = d.px[y * Drawing.w + x] {
                        ctx.fill(Path(r), with: .color(Color(hex: hex)))
                    } else {
                        ctx.fill(Path(r), with: .color(Color.white.opacity((x + y) % 2 == 0 ? 0.05 : 0.09)))
                    }
                }
            }
            // 中線：左右對稱時看得到對稱軸
            if d.mirror {
                ctx.fill(Path(CGRect(x: CGFloat(Drawing.w) * c / 2 - 0.5, y: 0, width: 1, height: CGFloat(Drawing.h) * c)), with: .color(Palette.fill))
            }
        }
        .frame(width: CGFloat(Drawing.w) * c, height: CGFloat(Drawing.h) * c)
        .onDrop(of: [.png], isTargeted: nil) { items in
            guard let item = items.first, items.count == 1 else { return false }
            let t = d.ask()
            item.loadDataRepresentation(forTypeIdentifier: UTType.png.identifier) { data, _ in
                DispatchQueue.main.async { d.importPNG(data, ticket: t) }
            }
            return true
        }
        .clipShape(RoundedRectangle(cornerRadius: Radius.thumb, style: .continuous))
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 0)
            .onChanged { v in
                d.press(Int(floor(v.location.x / c)), Int(floor(v.location.y / c)))
            }
            .onEnded { _ in d.end() })
        .onDisappear { d.end() }    // 拖到一半卡片收起來：下次按下去重新開始
    }
}

// 畫布右邊：工具、顏色、復原／重來／現在的樣子、完成
struct DrawTools: View {
    @ObservedObject var d: Drawing
    let startFromLook: () -> Void
    let save: () -> Void
    var name: AnyView? = nil        // 名字那一格（Mates.swift 給的），在「完成」左邊

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 6) {
                pill(L("筆", "Pen"), "pencil", on: d.tool == .pen) { d.tool = .pen }
                pill(L("橡皮擦", "Eraser"), "eraser", on: d.tool == .erase) { d.tool = .erase }
                pill(L("油漆桶", "Fill"), "drop.fill", on: d.tool == .fill) { d.tool = .fill }
            }
            HStack(spacing: 6) {
                pill(L("左右對稱", "Mirror"), "arrow.left.and.right", on: d.mirror) { d.mirror.toggle() }
                pill("Pixel Perfect", "square.grid.3x3.topleft.filled", on: d.pixelPerfect) { d.pixelPerfect.toggle() }
                    .help(L("筆和橡皮擦會自動修掉斜線轉角多出的一格。畫直角時可關閉。", "Trim extra corners on pen and eraser strokes. Turn off for square corners."))
                    .accessibilityValue(d.pixelPerfect ? L("開", "On") : L("關", "Off"))
            }
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(22), spacing: 5), count: 10), alignment: .leading, spacing: 6) {
                ForEach(Drawing.colors, id: \.self) { hex in
                    Button {
                        d.color = hex
                        if d.tool == .erase { d.tool = .pen }
                    } label: {
                        Circle().fill(Color(hex: hex)).frame(width: 18, height: 18)
                            .overlay(Circle().stroke(.white, lineWidth: d.color == hex && d.tool != .erase ? 2 : 0).padding(-3))
                            .frame(width: 22, height: 22)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                }
            }
            HStack(spacing: 6) {
                pill(L("復原", "Undo"), "arrow.uturn.backward", on: false) { d.undo() }
                pill(L("空白重來", "Clear"), "square.dashed", on: false) { d.clear() }
                pill(L("用現在的樣子", "Start from current look"), "person.fill", on: false, startFromLook)
                pill("", "doc.on.clipboard", on: false) { d.pasteImage() }
                    .help(L("貼上圖片", "Paste image")).keyboardShortcut("v", modifiers: .command)
                pill("PNG", "square.and.arrow.up", on: false) { d.exportPNG() }
            }
            Spacer(minLength: 0)
            HStack(spacing: 8) {
                if let name { name }
                pill(d.saving ? L("存檔中…", "Saving…") : L("完成，穿上", "Done, wear it"), "checkmark", on: true, save)
                if let n = d.note {
                    Text(n).font(.ui(.small)).foregroundStyle(Palette.label2).lineLimit(1)
                }
            }
        }
    }

    private func pill(_ title: String, _ icon: String, on: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                Text(title)
            }
            .pill(on: on)
        }
        .buttonStyle(.plain)
    }
}
