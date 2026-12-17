import DeskArt
import DeskCore
import SwiftUI

// 解鎖路線：點時鐘下面的等級打開（卡片自己一頁，沒有分頁鈕）。十站排兩排，走過的亮著、寫收集了多少；
// 下一站發光；還沒到的只有剪影和幾級開。點一站看它有什麼，還沒抽到的是剪影。
// 跟 Windows 的 src/renderer/isle/mates.js（IsleElements.route）一樣，大小、顏色照這裡

/// 時鐘下面那一行：等級、到下一級的經驗條；有升級禮物多一個禮物圖示。點等級打開解鎖路線
struct LevelLine: View {
    @ObservedObject var desk: DeskmatesLink      // 卡片本身不看它：這一行自己跟著經驗變
    let compact: Bool
    let open: () -> Void
    let gift: () -> Void

    var body: some View {
        if let g = desk.growth { line(g).padding(.top, 6) }
    }

    private func line(_ g: DeskmatesLink.Growth) -> some View {
        HStack(spacing: 8) {
            Button(action: open) {
                HStack(spacing: 6) {
                    Text("Lv \(g.level)").font(.ui(.body, true)).foregroundStyle(Palette.label)
                    XPBar(fill: g.fill, width: compact ? 40 : 64, height: 5)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(PressScale())
            .help(L("還差 \(g.left) 經驗升級。點開看解鎖路線", "\(g.left) XP to the next level. Click for the unlock route"))
            if g.gifts > 0 {
                Button(action: gift) { Image(systemName: "gift.fill").font(.ui(.body, true)).foregroundStyle(Palette.accent) }
                    .buttonStyle(PressScale())
                    .help(L("升級禮物：到招募免費抽一次", "Level-up gift: a free pull at Recruit"))
            }
        }
    }
}

/// 路線頁看的是哪裡：卡片一份（MatesUI.route）、房子的視窗一份（RoomUI.routeUI），各記各的
final class RouteUI: ObservableObject {
    @Published var stage: Int?                      // 打開了哪一站（等級）；nil＝整條路線
}

struct RouteView: View {
    @ObservedObject var desk: DeskmatesLink
    @ObservedObject var ui: RouteUI
    @ObservedObject var icons: DeskIcons
    /// 房子視窗上面拉下來的那塊（RoomStage routeBar）：跟編輯工具列一樣，一行字、下面一排往旁邊捲。
    /// 等級和經驗條房子左上已經有，這裡不放
    var narrow = false
    /// 升級禮物：到招募頁去領
    let gift: () -> Void

    /// 卡片下面那排要多高（IslandController.roomBody）：路、下面那站一排。Windows isle.js BODY.route
    static let height: CGFloat = 290

    var body: some View {
        VStack(alignment: .leading, spacing: narrow ? 8 : 10) {
            if let c = desk.collection {
                head(c)
                // 窄的（房子視窗上面那塊）：點了一站換成那站的東西；卡片：路下面一直列著選的那站（沒選＝下一站）
                if narrow {
                    if let level = ui.stage, let st = c.stages.first(where: { $0.level == level }) { stopItems(c, st) } else { route(c) }
                } else {
                    route(c)
                    if let st = c.stages.first(where: { $0.level == selected(c) }) { stopItems(c, st) }
                }
            } else {
                Text(L("讀取中…", "Loading…")).font(.ui(.body)).foregroundStyle(Palette.label2)
            }
            if !narrow { Spacer(minLength: 0) }
        }
        .frame(maxWidth: .infinity, maxHeight: narrow ? nil : .infinity, alignment: .topLeading)
        .onAppear { desk.readCollection() }
        // 經驗、金幣變了（升級、今天又賺了）：重讀
        .onChange(of: desk.growth) { _, _ in desk.readCollection() }
    }

    private enum Stop { case done, next, later }
    /// 走過的站、下一站、還沒到的站
    private func stop(_ c: DeskCollection, _ st: DeskCollection.Stage) -> Stop {
        if st.level <= c.open { return .done }
        return st.level == c.stages.first(where: { $0.level > c.open })?.level ? .next : .later
    }
    private func collected(_ c: DeskCollection, _ st: DeskCollection.Stage) -> (have: Int, total: Int) {
        let items = st.items.compactMap { c.item($0) }
        return (items.filter(\.owned).count, items.count)
    }
    /// 一站的小字：收集了多少、多大的地、幾級開
    private func stopSub(_ c: DeskCollection, _ st: DeskCollection.Stage) -> String {
        let n = collected(c, st)
        var sub = ["\(n.have)/\(n.total)"]
        if st.land > 0 { sub.append(L("\(st.land)×\(st.land) 的地", "\(st.land)×\(st.land) plot")) }
        if stop(c, st) == .next { sub.append(L("Lv\(st.level) 解鎖", "Opens at Lv\(st.level)")) }
        return sub.joined(separator: "・")
    }

    // 上面：打開一站時回來的鈕；等級、經驗條、下一站（窄的：「解鎖路線」，打開一站時是那一站的名字）；
    // 有升級禮物多一顆；右邊圖鑑
    private func head(_ c: DeskCollection) -> some View {
        let g = desk.growth
        let level = g?.level ?? c.level, fill = g?.fill ?? MatesView.toNext(c).fill, left = g?.left ?? MatesView.toNext(c).left
        let next = c.stages.first { $0.level > c.open }
        let open = narrow ? ui.stage.flatMap { l in c.stages.first { $0.level == l } } : nil
        return HStack(spacing: 8) {
            if open != nil {
                Button { ui.stage = nil } label: {
                    Text(L("‹ 路線", "‹ Route")).pill(small: true)
                }
                .buttonStyle(PressScale())
            }
            if narrow, let st = open {
                Text(st.name).font(.ui(.body, true)).foregroundStyle(Palette.label)
                Text(stopSub(c, st)).font(.ui(.small)).foregroundStyle(Palette.label2).lineLimit(1)
            } else {
                if narrow {
                    if open == nil { Text(L("解鎖路線", "Unlock route")).font(.ui(.body, true)).foregroundStyle(Palette.label) }
                } else {
                    Text("Lv \(level)").font(.ui(.body, true)).foregroundStyle(Palette.label)
                    XPBar(fill: fill, width: 120, height: 6)
                }
                Text(next.map { L("還差 \(left) 經驗・下一站「\($0.name)」", "\(left) XP to the next stop: \($0.name)") }
                     ?? L("路線走完了，什麼都抽得到", "Route complete: everything is in the machine"))
                    .font(.ui(.small)).foregroundStyle(Palette.label2).lineLimit(1)
            }
            Spacer(minLength: 0)
            if !c.gifts.isEmpty {
                Button(action: gift) {
                    HStack(spacing: 3) { Image(systemName: "gift.fill"); Text(L("升級禮物", "Level-up gift")) }.pill(.primary, small: true)
                }
                .buttonStyle(PressScale())
                .help(L("到招募免費抽一次", "A free pull at Recruit"))
            }
            Text(L("圖鑑 \(c.items.filter(\.owned).count) / \(c.items.count)", "Collection \(c.items.filter(\.owned).count) / \(c.items.count)"))
                .font(.ui(.small, true)).foregroundStyle(Palette.label2).lineLimit(1)
        }
        .frame(height: 22)
    }

    /// 卡片的路線頁在路下面列哪一站：點過的，不然下一站，都走完了是最後一站
    private func selected(_ c: DeskCollection) -> Int {
        ui.stage ?? c.stages.first(where: { $0.level > c.open })?.level ?? c.stages.last?.level ?? 1
    }

    // 解鎖路線：十站一排，上面一條路。路上每站一個點，亮到你走到的地方（往下一站那段照到下一級的經驗），你的角色站在亮的盡頭；
    // 路下面是每站的圖（照格子放到最大）、名字、收集了多少（還沒到的是幾級開）。窄的小一點、不寫收集多少。Windows 的 mates.js route
    private func route(_ c: DeskCollection) -> some View {
        let cw: CGFloat = narrow ? 72 : 88, lane: CGFloat = narrow ? 28 : 46
        let mw: CGFloat = narrow ? 24 : 34, mh: CGFloat = narrow ? 26 : 42
        let n = c.stages.count
        let last = c.stages.lastIndex { stop(c, $0) == .done } ?? 0
        let p = last >= n - 1 ? 0 : (desk.growth?.fill ?? MatesView.toNext(c).fill)
        let at = n > 1 ? (CGFloat(last) + CGFloat(min(1, max(0, p)))) / CGFloat(n - 1) : 1
        let me = c.people.first { $0.target == "user" }.map { $0.skin.isEmpty ? "skin:office" : $0.skin.contains(":") ? $0.skin : "skin:\($0.skin)" }
        let road = CGFloat(n - 1) * cw
        return ScrollView(.horizontal, showsIndicators: false) {
            ZStack(alignment: .topLeading) {
                Capsule().fill(Palette.fill).frame(width: road, height: 4).offset(x: cw / 2, y: lane - 5)
                Capsule().fill(Palette.accent)     // 進度：主題色
                    .frame(width: max(4, road * at), height: 4).offset(x: cw / 2, y: lane - 5)
                HStack(spacing: 0) {
                    ForEach(c.stages, id: \.level) { st in stopTile(c, st, sel: !narrow && st.level == selected(c)) }
                }
                if let me {
                    FitIcon(icons: icons, id: me, box: CGSize(width: mw, height: mh))
                        .frame(width: mw, height: mh, alignment: .bottom)
                        .offset(x: cw / 2 + road * at - mw / 2, y: lane - 5 - mh)
                        .help(L("你在這裡", "You are here"))
                        .allowsHitTesting(false)
                }
            }
            .frame(width: CGFloat(n) * cw, alignment: .topLeading)
        }
        .frame(height: narrow ? 88 : lane + 4 + 56 + 2 + 14 + 2 + 13)
    }

    private func stopTile(_ c: DeskCollection, _ st: DeskCollection.Stage, sel: Bool) -> some View {
        let cw: CGFloat = narrow ? 72 : 88, lane: CGFloat = narrow ? 28 : 46
        let nw: CGFloat = narrow ? 60 : 72, nh: CGFloat = narrow ? 38 : 56
        let s = stop(c, st), n = collected(c, st)
        let full = s == .done && n.total > 0 && n.have == n.total
        let gold = Palette.accent     // 下一站＝目前在哪：主題色
        let land = st.land > 0 ? L("、\(st.land)×\(st.land) 的地", ", a \(st.land)×\(st.land) plot") : ""
        let help: String
        switch s {
        case .later: help = L("Lv\(st.level) 解鎖", "Opens at Lv\(st.level)")
        case .next: help = L("Lv\(st.level) 解鎖「\(st.name)」\(land)", "Lv\(st.level) opens \(st.name)\(land)")
        case .done: help = L("\(st.name)：收集了 \(n.have)/\(n.total)", "\(st.name): \(n.have)/\(n.total) collected")
        }
        return Button { ui.stage = st.level } label: {
            VStack(spacing: 2) {
                ZStack {
                    RoundedRectangle(cornerRadius: Radius.tile, style: .continuous)
                        .fill(s == .later ? Palette.sep : Palette.fill)
                    FitIcon(icons: icons, id: st.icon, box: CGSize(width: nw, height: nh), ghost: s == .later)
                }
                .frame(width: nw, height: nh)
                .clipShape(RoundedRectangle(cornerRadius: Radius.tile, style: .continuous))
                .overlay {
                    // 選到的白框；不然下一站主題色框、收集齊了綠框
                    if sel || s == .next || full {
                        RoundedRectangle(cornerRadius: Radius.tile, style: .continuous)
                            .strokeBorder(sel ? Palette.on : s == .next ? gold : Palette.green, lineWidth: sel || s == .next ? 2 : 1.5)
                    }
                }
                .padding(.top, 4)
                Text(s == .later ? "？？？" : st.name).font(.ui(.small, true))
                    .foregroundStyle(s == .later ? Palette.label3 : Palette.label).lineLimit(1)
                if !narrow {
                    Text(s == .done ? (full ? "✓ " : "") + "\(n.have)/\(n.total)" : "Lv\(st.level)")
                        .font(.ui(.small)).monospacedDigit()
                        .foregroundStyle(s == .next ? gold : full ? Palette.green : Palette.label3)
                }
            }
            .padding(.top, lane)
            .frame(width: cw)
            .overlay(alignment: .top) {
                // 路上這站的點：走過的實心、下一站一圈、還沒到的暗
                Circle().fill(s == .done ? gold : Color(hex: s == .next ? "#2b2a33" : "#3b3a44"))
                    .overlay(Circle().strokeBorder(s == .next ? gold : .white.opacity(s == .done ? 0 : 0.22), lineWidth: s == .next ? 2 : 1.5))
                    .frame(width: 8, height: 8)
                    .offset(y: lane - 7)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressScale())
        .disabled(s == .later)
        .help(help)
    }

    // 打開一站：它有的全部東西，還沒抽到的是剪影。一排六個，超過三排可以捲（窄的：一排，格子跟編輯工具列一樣大）
    @ViewBuilder private func stopItems(_ c: DeskCollection, _ st: DeskCollection.Stage) -> some View {
        let items = st.items.compactMap { c.item($0) }
        if narrow {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(items, id: \.id) { i in itemTile(i).frame(width: 76, height: 84) }
                }
                .padding(.horizontal, 2)
            }
            .frame(height: 88)
        } else {
            // 卡片：路下面那站，一排往旁邊捲
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(st.name).font(.ui(.sub, true)).foregroundStyle(Palette.label)
                    Text(stopSub(c, st)).font(.ui(.small)).foregroundStyle(Palette.label2)
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) { ForEach(items, id: \.id) { i in itemTile(i).frame(width: 58, height: 50) } }
                }
                .frame(height: 50)
            }
        }
    }

    private func itemTile(_ i: DeskCollection.Item) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: Radius.tile, style: .continuous).fill(i.owned ? Palette.fill : Palette.sep)
            PixelIcon(icons: icons, id: i.id, ghost: !i.owned)
        }
        .help(i.owned ? i.name : L("\(i.name)（還沒抽到）", "\(i.name) (not yet)"))
    }
}
