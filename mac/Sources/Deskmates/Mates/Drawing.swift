import SwiftUI

// 夥伴 → 創角 → 自己畫：在卡片裡一格一格畫角色（32×44 格，跟 Deskmates 畫畫板同一張圖）。
// 筆、橡皮擦、油漆桶、左右對稱、復原；可以從空白或「現在的樣子」開始。
// 按完成存起來並穿上；只畫正面，走路、工作、睡覺引擎會自己動
final class Drawing: ObservableObject {
    enum Tool { case pen, erase, fill }
    static let w = 32, h = 44, count = 32 * 44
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
    @Published var note: String?
    @Published var saving = false
    var id: String?                 // 正在改哪一張自己畫的（nil＝存成新的一張）
    var loadedFor: String?          // 這張是替誰、穿什麼時開的（換人、換衣服就重開）
    private var undoStack: [([String?], String?)] = []     // 圖和它是哪一張，一起復原
    private var ticket = 0          // 讀圖的編號：讀的途中又動了畫布，晚回來的圖不蓋上去
    private var last: (Int, Int)?
    private var down = false

    var empty: Bool { !px.contains { $0 != nil } }

    func load(_ p: [String?], id: String?) {
        remember()
        px = p
        self.id = id
        note = nil
    }

    /// 要去讀一張圖：拿編號，回來時用 load(_:id:ticket:)
    func ask() -> Int { ticket += 1; return ticket }

    func load(_ p: [String?]?, id: String?, ticket t: Int) {
        guard t == ticket else { return }
        if let p { load(p, id: id) } else { note = L("讀不到圖，等一下再試", "Couldn't load the picture. Try again in a moment") }
    }

    func clear() {
        ticket += 1
        load([String?](repeating: nil, count: Self.count), id: nil)
    }

    func undo() {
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
        if first { remember(); last = nil; note = nil; ticket += 1 }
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
            for i in 0...n {        // 連起來：滑很快也不會斷
                let t = Double(i) / Double(n)
                set(&p, Int((Double(x0) + Double(x - x0) * t).rounded()), Int((Double(y0) + Double(y - y0) * t).rounded()), c)
            }
        }
        last = (x, y)
        if p != px { px = p }
    }

    func end() { last = nil; down = false }

    /// 拖曳中的每一點：第一點才記復原
    func press(_ x: Int, _ y: Int) {
        let first = !down
        down = true
        stroke(x, y, first: first)
    }

    private func inside(_ x: Int, _ y: Int) -> Bool { x >= 0 && y >= 0 && x < Self.w && y < Self.h }

    private func set(_ p: inout [String?], _ x: Int, _ y: Int, _ c: String?) {
        for xx in mirror ? [x, Self.w - 1 - x] : [x] where inside(xx, y) { p[y * Self.w + xx] = c }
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
                ctx.fill(Path(CGRect(x: CGFloat(Drawing.w) * c / 2 - 0.5, y: 0, width: 1, height: CGFloat(Drawing.h) * c)), with: .color(.white.opacity(0.15)))
            }
        }
        .frame(width: CGFloat(Drawing.w) * c, height: CGFloat(Drawing.h) * c)
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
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
                pill(L("左右對稱", "Mirror"), "arrow.left.and.right", on: d.mirror) { d.mirror.toggle() }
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
            }
            Spacer(minLength: 0)
            HStack(spacing: 8) {
                if let name { name }
                pill(d.saving ? L("存檔中…", "Saving…") : L("完成，穿上", "Done, wear it"), "checkmark", on: true, save)
                if let n = d.note {
                    Text(n).font(.system(size: 12, design: .rounded)).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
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
            .font(.system(size: 12, weight: .semibold, design: .rounded))
            .foregroundStyle(on ? Color.black : Color.white.opacity(0.75))
            .padding(.horizontal, 10)
            .frame(height: 24)
            .background(Capsule().fill(on ? Color.white.opacity(0.9) : Palette.chip))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}
