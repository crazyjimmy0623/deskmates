import AppKit
import DeskArt
import DeskCore
import SwiftUI

// 卡片的「夥伴」分頁：換裝、創角、招募、成就，全部在卡片裡畫，換裝的每一排可獨立捲動。
// 資料和圖從島自己的引擎拿（DeskmatesLink → DeskCore 的 Cast／Progress），像素一格＝1 點

struct DeskCollection: Decodable, Equatable {
    struct Rarity: Decodable, Equatable { let name: String; let color: String }
    struct Item: Decodable, Equatable { let id, type, rarity, name, desc: String; let owned: Bool }
    struct Achievement: Decodable, Equatable { let id, name, desc: String; let reward: Int; let done: Bool; let count, goal: Double }
    struct Homemade: Decodable, Equatable { let id, name: String }
    struct Person: Decodable, Equatable { let target, name, skin: String; let accessory: String?; var own: Bool? = nil }
    struct Part: Decodable, Equatable { let key, name: String; let open: Bool }
    /// A stop on the unlock route and what it holds (land: how far across the ground may reach from it, 0: no change).
    struct Stage: Decodable, Equatable { let level: Int; let name, icon: String; let land: Int; let items: [String] }
    /// A festival on now: its name, last day (month-day), share of pulls, and its set.
    struct Festival: Decodable, Equatable { let id, name, to: String; let share: Double; let items: [String] }
    let coins, level: Int
    let xp, levelFloor, levelCeil: Double
    /// How far the route has opened; level-ups whose free pull is waiting, oldest first.
    let open: Int
    let gifts: [Int]
    let stages: [Stage]
    /// Duplicates in a row, and how many of them make the next pull something new.
    let dupes, dupePity: Int
    var events: [Festival] = []
    /// What of the festivals on now is in season.
    var season: Set<String> { Set(events.flatMap(\.items)) }
    /// Today's coins and XP by where they came from (Progress.tally).
    let todayCoins, todayXP: [String: Double]
    let pullCost, refund: Int
    let rarity: [String: Rarity]
    let items: [Item]
    let achievements: [Achievement]
    let homemade: [Homemade]
    var fits: [String: [String: [Double]]]? = nil
    let people: [Person]
    let parts: [String: [Part]]
    let swatches: [String: [String]]

    func item(_ id: String) -> Item? { items.first { $0.id == id } }
}

struct PullResult: Decodable, Equatable { let id: String; let duplicate: Bool }

struct RevealPlan {
    let times: [TimeInterval]
    let jolts: [TimeInterval]
    let celebration: TimeInterval

    // Match turnOver and showPull in src/renderer/isle/mates.js, in integer ms.
    init(ranks: [Int]) {
        var t = ranks.count > 1 ? 720 : 260
        times = ranks.map { rank in
            if rank >= 3 { t += rank >= 4 ? 640 : 460 }
            defer { t += rank >= 3 ? 235 : 115 }
            return Double(t) / 1000
        }
        jolts = zip(times, ranks).compactMap { time, rank in rank >= 3 ? time + 0.1 : nil }
        celebration = Double(t + 260 + (ranks.count > 1 ? 250 : 0)) / 1000
    }
}

// 夥伴分頁的狀態（只裝命令列工具時不能用 @State，放這裡）
final class MatesUI: ObservableObject {
    enum Page: CaseIterable {
        case wardrobe, studio, gacha, trophies
        var title: String {
            switch self {
            case .wardrobe: return L("換裝", "Wardrobe")
            case .studio: return L("創角", "Create")
            case .gacha: return L("招募", "Recruit")
            case .trophies: return L("成就", "Trophies")
            }
        }
    }
    @Published var page = Page.wardrobe
    @Published var target = "user"                  // 正在換裝的是誰
    @Published var pulled: [PullResult] = []
    let route = RouteUI()                           // 卡片的解鎖路線頁看哪裡（Route.swift）
    @Published var note: String?                    // 金幣不夠之類
    @Published var recipe: [String: String] = ["head": "face", "hat": "hair", "body": "shirt", "extra": "none"]
    @Published var colors: [String: String] = [:]
    @Published var preview: NSImage?
    @Published var drawMode = false                 // 創角：false＝拼零件、true＝自己畫
    @Published var fitSlot: String?                 // 調整位置的方向鍵在挪哪一格（最後戴上的那個配件那格）
    let drawing = Drawing()
    var previewAsked = 0                            // 預覽編號：晚回來的舊預覽不蓋掉新的

    @Published var name = ""                        // 替下一個角色打的名字（空的＝我的角色 N）

    // 換裝頁刪自己做的角色：按那一格右上的叉，那一格變成紅色的「刪掉？」，再按一下才刪；3 秒沒按就算了
    @Published private(set) var deleting: String?
    private var deleteTimer: Timer?
    func askDelete(_ id: String?) {
        deleteTimer?.invalidate()
        deleteTimer = nil
        if deleting != id { deleting = id }
        guard id != nil else { return }
        let t = Timer(timeInterval: 3, repeats: false) { [weak self] _ in self?.askDelete(nil) }
        RunLoop.main.add(t, forMode: .common)
        deleteTimer = t
    }
    /// 剛做好的那個：同一個人、同一套零件再按「完成」不多做一個
    var lastMade: (key: String, id: String)?

    // 慶祝（Cheer.swift）：做好了、招募到好東西。一次一個，過兩三秒自己收
    @Published var cheer: Cheer?
    private var cheerTimer: Timer?
    func celebrate(_ c: Cheer) {
        cheerTimer?.invalidate()
        cheer = c
        let t = Timer(timeInterval: c.lasts, repeats: false) { [weak self] _ in self?.dismissCheer() }
        RunLoop.main.add(t, forMode: .common)
        cheerTimer = t
    }
    func dismissCheer() {
        cheerTimer?.invalidate()
        cheerTimer = nil
        guard cheer != nil else { return }
        withAnimation(.easeIn(duration: 0.3)) { cheer = nil }
    }

    // 招募：這一批什麼時候出來的（一張一張翻開從這裡算），還在翻嗎
    @Published var revealAt = Date.distantPast
    @Published var flipping = false
    @Published var breathing = false                // 史詩以上後面的光還在呼吸（幾秒就停，不一直畫）
    @Published var jolt = 0
    private var flipTimers: [Timer] = []
    private(set) var plan = RevealPlan(ranks: [])
    func reveal(_ collection: DeskCollection?) {
        let levels = ["starter": 0, "common": 1, "rare": 2, "epic": 3, "legend": 4, "secret": 5]
        plan = RevealPlan(ranks: pulled.map { r in
            r.duplicate ? 0 : (levels[collection?.item(r.id)?.rarity ?? "common"] ?? 1)
        })
        let last = plan.times.last ?? 0
        flipTimers.forEach { $0.invalidate() }
        revealAt = Date()
        flipping = true
        breathing = true
        flipTimers = [
            Timer(timeInterval: last + 1.1, repeats: false) { [weak self] _ in self?.flipping = false },
            Timer(timeInterval: last + PullGlow.lasts, repeats: false) { [weak self] _ in self?.breathing = false },
        ]
        for time in plan.jolts {
            flipTimers.append(Timer(timeInterval: time, repeats: false) { [weak self] _ in
                guard let self, page == .gacha, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
                jolt += 1
            })
        }
        flipTimers.forEach { RunLoop.main.add($0, forMode: .common) }
    }
}

// 小圖（像素一格＝1 點，引擎畫的）：角色和配件當場畫；家具、方塊、地板、牆、土地是房間的引擎在自己的佇列上畫，畫好才出現。
// 一次畫面要的整批一起問、整批一起回來，只重畫一次（以前一張一張回來、每張都讓整頁重畫：陣容幾百樣時先出一半、卡一下才全出）。
// 當場畫好的不用通知誰（畫面已經拿到了）。啟動後先把招募陣容的圖在背景備好（warm），第一次打開夥伴分頁就是全的
final class DeskIcons: ObservableObject {
    static let shared = DeskIcons()                 // 卡片和房子的視窗共用一份
    private var images: [String: NSImage] = [:]     // 不是 @Published：整批回來時 rev 加一，看著的畫面重畫一次
    @Published private(set) var rev = 0
    private var asking: Set<String> = []
    private var queued: [String] = []
    static let people = ["skin:", "acc:", "accessory:", "mix:", "draw:", "custom:"]

    func image(_ id: String) -> NSImage? {
        if let i = images[id] { return i }
        guard let d = DeskmatesLink.engine else { return nil }
        if Self.people.contains(where: id.hasPrefix) {
            guard let cg = d.cast.icon(id) else { return nil }
            let img = NSImage(cgImage: cg, size: CGSize(width: cg.width, height: cg.height))
            images[id] = img
            return img
        }
        ask([id])
        return nil
    }

    /// 這些先在房間引擎的佇列上畫好（還沒有的才畫）
    func warm(_ ids: [String]) {
        ask(ids.filter { !Self.people.contains(where: $0.hasPrefix) && images[$0] == nil })
    }

    /// 排進這一輪要問的；這一輪結束時一次問完
    private func ask(_ ids: [String]) {
        let new = ids.filter { !asking.contains($0) }
        guard !new.isEmpty else { return }
        let first = queued.isEmpty
        asking.formUnion(new)
        queued += new
        if first { DispatchQueue.main.async { [weak self] in self?.flush() } }
    }

    private func flush() {
        let ids = queued
        queued = []
        guard !ids.isEmpty, let d = DeskmatesLink.engine else { asking.subtract(ids); return }
        d.room.icons(ids) { [weak self] got in
            guard let self else { return }
            for (id, cg) in got {
                images[id] = NSImage(cgImage: cg, size: CGSize(width: cg.width, height: cg.height))
                asking.remove(id)       // 畫不出來的留在 asking：不再問
            }
            if !got.isEmpty { rev &+= 1 }
        }
    }

    /// 自己做的、自己畫的角色會改：每次打開夥伴分頁重抓
    func forgetHomemade() {
        let keep = images.filter { !$0.key.hasPrefix("mix:") && !$0.key.hasPrefix("draw:") }
        guard keep.count != images.count else { return }
        images = keep
        rev &+= 1
    }
}

struct PixelIcon: View {
    @ObservedObject var icons: DeskIcons
    let id: String
    var scale: CGFloat = 1
    var fit: CGFloat = .infinity      // 比這大就畫一半（家具有的很大）
    var ghost = false                 // 還沒拿到：淡淡的白色剪影

    var body: some View {
        if let img = icons.image(id) {
            // 不是角色的（家具…）比 64×56 那一格大就畫一半，跟 Windows 一樣
            let big = !DeskIcons.people.contains(where: id.hasPrefix) && (img.size.width > 64 || img.size.height > 56)
            let k = big || max(img.size.width, img.size.height) * scale > fit ? scale / 2 : scale
            let w = img.size.width * k, h = img.size.height * k
            // 角色描一圈深色框：白色的（小騎士）放在選中的白底上才看得到
            PixelImage(img: img, size: CGSize(width: w, height: h),
                       outline: ["skin:", "mix:", "draw:", "acc:"].contains(where: id.hasPrefix) ? Color.black.opacity(0.55) : nil, ghost: ghost)
        } else {
            Color.clear.frame(width: 32 * scale, height: 28 * scale)
        }
    }
}

/// 照格子放到最大：先裁掉四周透明的地方，放得下就整數倍放大（不糊，最多 3 倍），放不下就縮小。路線的每一站、你的角色。
/// Windows 的 mates.js fillIcons（data-fit）
struct FitIcon: View {
    @ObservedObject var icons: DeskIcons
    let id: String
    let box: CGSize
    var ghost = false                 // 還沒到：淡淡的白色剪影

    private static var cuts: [String: CGImage] = [:]
    /// 圖上有東西的那塊
    static func cut(_ id: String, _ img: NSImage) -> CGImage? {
        let key = "\(id)|\(img.size.width)x\(img.size.height)|\(ObjectIdentifier(img).hashValue)"
        if let hit = cuts[key] { return hit }
        guard let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil), let ctx = Painter.context(cg.width, cg.height) else { return nil }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
        guard let data = ctx.data else { return nil }
        let px = data.bindMemory(to: UInt8.self, capacity: ctx.bytesPerRow * cg.height)
        var x0 = cg.width, y0 = cg.height, x1 = -1, y1 = -1
        for y in 0..<cg.height { for x in 0..<cg.width where px[y * ctx.bytesPerRow + x * 4 + 3] >= 8 {
            x0 = min(x0, x); x1 = max(x1, x); y0 = min(y0, y); y1 = max(y1, y)
        } }
        // (the bitmap's first row in memory is the top one, as in the image)
        let out = x1 >= x0 ? cg.cropping(to: CGRect(x: x0, y: y0, width: x1 - x0 + 1, height: y1 - y0 + 1)) : cg
        if cuts.count > 300 { cuts = [:] }
        cuts[key] = out
        return out
    }

    var body: some View {
        if let img = icons.image(id), let cg = Self.cut(id, img) {
            // DeskIcons 的圖：一點一個像素
            let w = CGFloat(cg.width), h = CGFloat(cg.height)
            let pad: CGFloat = box.width >= 48 ? 8 : 0
            let room = min((box.width - pad) / w, (box.height - pad) / h)
            let k = room >= 1 ? min(3, room.rounded(.down)) : room
            Image(decorative: cg, scale: 1).renderingMode(ghost ? .template : .original).interpolation(.none).resizable()
                .foregroundStyle(Palette.ghost)
                .frame(width: w * k, height: h * k)
                .frame(width: box.width, height: box.height)
        } else {
            Color.clear.frame(width: box.width, height: box.height)
        }
    }
}

/// 調整位置的方向鍵：小圓角方塊，按下縮一點（PressScale）
private struct NudgeStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 11, weight: .bold))
            .frame(width: 26, height: 26)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Palette.sep))
            .contentShape(Rectangle())
            .scaleEffect(configuration.isPressed ? 0.9 : 1)
            .opacity(configuration.isPressed ? 0.8 : 1)
            .animation(.easeOut(duration: 0.2), value: configuration.isPressed)
    }
}

private struct OutfitPreview: View {
    let person: DeskCollection.Person
    var fit: [Int] = [0, 0]

    var body: some View {
        let skin = person.skin.isEmpty ? "office" : person.skin
        let reduced = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        ZStack {
            RoundedRectangle(cornerRadius: Radius.tile, style: .continuous).fill(Palette.sep)
            Ellipse().fill(.black.opacity(0.32)).frame(width: 66, height: 9).offset(y: 49)
            if let cg = Cast.characterImage(skin, accessory: person.accessory, prop: !skin.contains(":")) {
                Image(decorative: cg, scale: 1).interpolation(.none).resizable()
                    .frame(width: 128, height: 112)
                    .keyframeAnimator(initialValue: CGFloat.zero, trigger: reduced ? [] : [skin, person.accessory ?? ""]) { image, t in
                        image.scaleEffect(1 + 0.1 * t, anchor: .bottom).offset(y: -6 * max(0, t))
                    } keyframes: { _ in
                        MoveKeyframe(-1.8)
                        CubicKeyframe(1, duration: 0.187)
                        CubicKeyframe(0, duration: 0.153)
                    }
            }
        }
        .frame(width: 140, height: 128)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L("\(person.name) 的穿戴預覽", "Outfit preview for \(person.name)"))
    }
}

struct MatesPanel: View {
    let desk: DeskmatesLink
    @ObservedObject var ui: MatesUI
    let icons: DeskIcons
    let narrow: Bool
    var openRoute: () -> Void = {}
    var body: some View {
        let page = MatesView(desk: desk, ui: ui, icons: icons, openRoute: openRoute)
        if narrow && ui.page != .wardrobe { ScrollView(.vertical, showsIndicators: false) { page } }
        else { page }
    }
}

struct MatesView: View {
    @ObservedObject var desk: DeskmatesLink
    @ObservedObject var ui: MatesUI
    @ObservedObject var icons: DeskIcons
    /// 點上面的等級：打開解鎖路線
    var openRoute: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            if let c = desk.collection {
                switch ui.page {
                case .wardrobe: wardrobe(c)
                case .studio: studio(c)
                case .gacha: gacha(c)
                case .trophies: trophies(c)
                }
            } else {
                Text(L("讀取中…", "Loading…")).font(.ui(.body)).foregroundStyle(Palette.label2)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .overlay {
            if let cheer = ui.cheer {
                CheerView(cheer: cheer, icons: icons) { ui.dismissCheer() }
                    .clipShape(RoundedRectangle(cornerRadius: Radius.plate, style: .continuous))
                    .padding(-16)
                    .transition(.asymmetric(insertion: .identity, removal: .opacity.combined(with: .scale(scale: 1.03))))
            }
        }
        .keyframeAnimator(initialValue: CGSize.zero, trigger: ui.jolt) { view, delta in
            view.offset(delta)
        } keyframes: { _ in
            KeyframeTrack(\.width) {
                LinearKeyframe(-4, duration: 0.064)
                LinearKeyframe(3, duration: 0.08)
                LinearKeyframe(-2, duration: 0.08)
                LinearKeyframe(0, duration: 0.096)
            }
            KeyframeTrack(\.height) {
                LinearKeyframe(2, duration: 0.064)
                LinearKeyframe(-2, duration: 0.08)
                LinearKeyframe(1, duration: 0.08)
                LinearKeyframe(0, duration: 0.096)
            }
        }
        .onDisappear { ui.dismissCheer() }
        .onAppear {
            desk.readCollection()
            icons.forgetHomemade()
            let box = icons
            desk.onHomemadeChanged = { [weak box] in box?.forgetHomemade() }
        }
    }

    // 上排：四顆小膠囊切換、右邊金幣和等級
    private var header: some View {
        HStack(spacing: 6) {
            ForEach(MatesUI.Page.allCases, id: \.self) { p in
                capsule(p.title, on: ui.page == p) { ui.page = p; ui.note = nil }
                    .overlay(alignment: .topTrailing) {
                        // 升級的免費一抽還沒領：招募上一個小點
                        if p == .gacha, desk.collection?.gifts.isEmpty == false {
                            Circle().fill(Palette.yellow).frame(width: 6, height: 6).shadow(color: Palette.yellow, radius: 3).offset(x: -4, y: 3)
                        }
                    }
            }
            Spacer()
            if let n = ui.note { Text(n).font(.ui(.body)).foregroundStyle(Palette.red) }
            if let c = desk.collection {
                Label("\(c.coins)", systemImage: "circle.fill")
                    .labelStyle(CoinLabel(bonus: desk.growth?.bonus ?? 0))
                let xp = Self.toNext(c)
                Button(action: openRoute) {
                    HStack(spacing: 6) {
                        Text("Lv \(c.level)").font(.ui(.body, true)).foregroundStyle(Palette.label2)
                        XPBar(fill: xp.fill, width: 36, height: 4)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressScale())
                .help(L("經驗 \(jsNum(xp.got))/\(jsNum(xp.span))，再 \(xp.left) 升到 Lv.\(c.level + 1)", "\(jsNum(xp.got))/\(jsNum(xp.span)) XP, \(xp.left) more to Lv.\(c.level + 1)"))
            }
        }
    }

    // ---- 換裝：誰 → 角色 → 配件 ----
    @ViewBuilder
    private func wardrobe(_ c: DeskCollection) -> some View {
        if let person = c.people.first(where: { $0.target == ui.target }) ?? c.people.first { wardrobe(c, person) }
    }

    private func wardrobe(_ c: DeskCollection, _ person: DeskCollection.Person) -> some View {
        // 只列抽到的（加上這個人現在穿的）：還沒抽到的留著當驚喜
        let skins = c.items.filter { $0.type == "skin" && ($0.owned || person.skin == String($0.id.dropFirst(5))) }
        let worn = Sprites.wornList(person.accessory)
        let accs = c.items.filter { $0.type == "accessory" && ($0.owned || worn.contains(String($0.id.dropFirst(4)))) }
        return HStack(alignment: .top, spacing: 16) {
            VStack(spacing: 8) {
                OutfitPreview(person: person, fit: fitOf(c, person)).id(person.target)
                fitPad(c, person)
            }
            wardrobeRows(c, person, skins, accs)
        }
    }

    /// 調整位置：預覽下面一組小方向鍵，挪現在戴的配件（這個外觀同一格的配件都跟著），中間那顆放回原位。
    /// Windows 的 mates.js fitPad
    /// 方向鍵挪的那格：最後戴上的（ui.fitSlot），不然是戴著的最後一個
    private func fitSlotOf(_ person: DeskCollection.Person) -> String? {
        let slots = Sprites.wornList(person.accessory).compactMap { Sprites.extraSlot($0) }
        return ui.fitSlot.flatMap { slots.contains($0) ? $0 : nil } ?? slots.last
    }

    private func fitOf(_ c: DeskCollection, _ person: DeskCollection.Person) -> [Int] {
        let skin = person.skin.isEmpty ? "office" : person.skin
        guard let slot = fitSlotOf(person), let xy = c.fits?[skin]?[slot], xy.count == 2 else { return [0, 0] }
        return xy.map { Int($0) }
    }

    @ViewBuilder private func fitPad(_ c: DeskCollection, _ person: DeskCollection.Person) -> some View {
        let skin = person.skin.isEmpty ? "office" : person.skin
        if let slot = fitSlotOf(person), skin != "auto" {
            let names = Dictionary(uniqueKeysWithValues: Sprites.SLOTS.map { ($0, Self.slotName($0)) })
            let name = names[slot] ?? slot
            let slots = Sprites.wornList(person.accessory).compactMap { Sprites.extraSlot($0) }
            let moved = fitOf(c, person) != [0, 0]
            let key = { (dx: Int, dy: Int, symbol: String, label: String) in
                Button { desk.fit(skin: skin, slot: slot, dx: dx, dy: dy) } label: { Image(systemName: symbol) }
                    .buttonStyle(NudgeStyle()).accessibilityLabel(label)
            }
            VStack(spacing: 4) {
                if slots.count > 1 {
                    // 戴好幾個：先選要挪哪一格
                    HStack(spacing: 3) {
                        ForEach(slots, id: \.self) { x in
                            Button { ui.fitSlot = x } label: {
                                Text(names[x] ?? x).font(.ui(.small))
                                    .padding(.horizontal, 6).padding(.vertical, 1)
                                    .foregroundStyle(x == slot ? Color.black : Palette.label2)
                                    .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(x == slot ? Palette.accent : Palette.sep))
                            }.buttonStyle(.plain)
                        }
                    }.frame(maxWidth: 140)
                } else {
                    Text(L("位置・\(name)", "Fit · \(name)")).font(.ui(.small)).foregroundStyle(Palette.label2)
                }
                Grid(horizontalSpacing: 2, verticalSpacing: 2) {
                    GridRow { Color.clear.frame(width: 26, height: 26); key(0, -1, "chevron.up", L("往上", "Up")); Color.clear.frame(width: 26, height: 26) }
                    GridRow {
                        key(-1, 0, "chevron.left", L("往左", "Left"))
                        Button { desk.fit(skin: skin, slot: slot, reset: true) } label: { Image(systemName: "arrow.counterclockwise") }
                            .buttonStyle(NudgeStyle()).disabled(!moved).opacity(moved ? 1 : 0.35)
                            .accessibilityLabel(L("放回原位", "Reset")).help(L("放回原位", "Reset"))
                        key(1, 0, "chevron.right", L("往右", "Right"))
                    }
                    GridRow { Color.clear.frame(width: 26, height: 26); key(0, 1, "chevron.down", L("往下", "Down")); Color.clear.frame(width: 26, height: 26) }
                }
            }
            .help(L("這個角色戴在\(name)的配件都會跟著移動", "Moves every \(name.lowercased()) extra on this look"))
        }
    }

    private func wardrobeRows(_ c: DeskCollection, _ person: DeskCollection.Person,
                              _ skins: [DeskCollection.Item], _ accs: [DeskCollection.Item]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            // 誰：你、AI 夥伴（大家預設穿的）、每個專案的 AI 夥伴、居民。人多了左右捲
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(c.people, id: \.target) { p in
                            tile(on: p.target == person.target) { ui.target = p.target } content: {
                                VStack(spacing: 2) {
                                    PixelIcon(icons: icons, id: Self.skinID(p.skin))
                                    HStack(spacing: 2) {
                                        if p.target.hasPrefix("project:") { Image(systemName: "folder.fill").font(.system(size: 8)).opacity(0.6) }
                                        Text(p.name).font(.ui(.small, true)).lineLimit(1).truncationMode(.middle)
                                    }
                                    .frame(maxWidth: 64)
                                }
                            }
                            .help(Self.whoHelp(p))
                            .contextMenu {
                                if p.target.hasPrefix("project:"), p.own == true {
                                    Button(L("改回跟 AI 夥伴一樣", "Same as AI Mate again")) { desk.forgetProject(String(p.target.dropFirst(8))) }
                                }
                            }
                        }
                    }
                }.frame(height: 82)
                .onAppear { proxy.scrollTo(person.target) }      // 從房間選了「換角色…」的那個，可能排在看不到的地方
                .onChange(of: person.target) { _, who in withAnimation(Motion.snap) { proxy.scrollTo(who) } }
            }
            row(L("角色", "Look"), selection: person.skin) {
                ForEach(skins, id: \.id) { i in
                    let key = String(i.id.dropFirst(5))
                    tile(on: person.skin == key, locked: !i.owned) { desk.equip(person.target, skin: key) } content: {
                        PixelIcon(icons: icons, id: i.id, scale: 0.75)
                    }.id(key).help(i.name)
                }
                ForEach(c.homemade, id: \.id) { h in
                    HomemadeTile(ui: ui, id: h.id, name: h.name) { removeHomemade(h.id) } tile: {
                        tile(on: person.skin == h.id) { ui.askDelete(nil); desk.equip(person.target, skin: h.id) } content: {
                            PixelIcon(icons: icons, id: h.id, scale: 0.75)
                        }
                    }.id(h.id)
                }
            }
            // 配件：照部位分組（頭頂、眼睛、口鼻、脖子、腰、背後），一組只能戴一個，每組前面一個小字；
            // 按一下戴上或拿下（同一組戴著的換掉，滑鼠停著會說換掉誰）；🚫 全部拿下。Windows 的 mates.js
            let worn = Sprites.wornList(person.accessory)
            row(L("配件", "Extra"), selection: worn.last ?? "") {
                tile(on: worn.isEmpty) { desk.equip(person.target, accessory: .some(nil)) } content: {
                    Image(systemName: "nosign").font(.system(size: 18)).frame(width: 48, height: 42)
                }.id("").help(L("卸下全部配件", "Remove all accessories"))
                ForEach(Self.bySlot(accs)) { g in
                    if !g.id.isEmpty {
                        Text(Self.slotName(g.id)).font(.ui(.small, true)).foregroundStyle(Palette.label3)
                            .fixedSize().padding(.leading, 8)
                    }
                    ForEach(g.items, id: \.id) { i in
                        let key = String(i.id.dropFirst(4))
                        tile(on: worn.contains(key), locked: !i.owned) {
                            let next = Sprites.wearToggle(person.accessory, key)
                            if Sprites.wornList(next).contains(key) { ui.fitSlot = Sprites.extraSlot(key) }
                            desk.equip(person.target, accessory: .some(next.isEmpty ? nil : next))
                        } content: {
                            PixelIcon(icons: icons, id: i.id, scale: 0.75)
                        }.id(key).help(Self.accHelp(c, i, worn))
                    }
                }
            }
        }
    }

    /// 配件的一組：一個部位（Sprites.SLOTS 的順序）和它的配件；認不出部位的放最後、沒有小字（id 空的）
    struct AccGroup: Identifiable { let id: String; let items: [DeskCollection.Item] }
    static func bySlot(_ accs: [DeskCollection.Item]) -> [AccGroup] {
        let slot = { (i: DeskCollection.Item) in Sprites.extraSlot(String(i.id.dropFirst(4))) ?? "" }
        return (Sprites.SLOTS + [""]).compactMap { s in
            let g = accs.filter { s.isEmpty ? !Sprites.SLOTS.contains(slot($0)) : slot($0) == s }
            return g.isEmpty ? nil : AccGroup(id: s, items: g)
        }
    }

    /// 部位的名字（配件分組的小字、調整位置）。Windows 的 mates.js SLOT_NAMES
    static func slotName(_ s: String) -> String {
        switch s {
        case "top": return L("頭頂", "Head")
        case "eyes": return L("眼睛", "Eyes")
        case "mouth": return L("口鼻", "Face")
        case "neck": return L("脖子", "Neck")
        case "hips": return L("腰", "Waist")
        case "behind": return L("背後", "Back")
        default: return s
        }
    }

    /// 配件滑鼠停著：名字，下一行戴在哪；同一組戴著別的就說會換掉誰，戴著的說按一下拿下。Windows 的 mates.js accHelp
    static func accHelp(_ c: DeskCollection, _ i: DeskCollection.Item, _ worn: [String]) -> String {
        let key = String(i.id.dropFirst(4))
        guard let slot = Sprites.extraSlot(key) else { return i.name }
        let on: String = {
            switch slot {
            case "top": return L("戴在頭頂", "Worn on the head")
            case "eyes": return L("戴在眼睛", "Worn on the eyes")
            case "mouth": return L("戴在口鼻", "Worn on the face")
            case "neck": return L("戴在脖子", "Worn around the neck")
            case "hips": return L("戴在腰上", "Worn at the waist")
            default: return L("戴在背後", "Worn on the back")
            }
        }()
        if worn.contains(key) { return i.name + "\n" + L("\(on)・按一下拿下", "\(on) · click to take off") }
        let swap = worn.filter { Sprites.extraSlot($0) == slot }.map { w in c.items.first { $0.id == "acc:" + w }?.name ?? w }
        guard !swap.isEmpty else { return i.name + "\n" + on }
        return i.name + "\n" + L("\(on)，會換掉\(swap.joined(separator: "、"))", "\(on), replaces \(swap.joined(separator: ", "))")
    }

    /// 刪掉自己做的角色：穿著它的人換回上班族；創角頁正在改的就是它的話，下次存成新的
    private func removeHomemade(_ id: String) {
        ui.askDelete(nil)
        if let last = ui.lastMade, "mix:\(last.id)" == id { ui.lastMade = nil }
        if let d = ui.drawing.id, "draw:\(d)" == id { ui.drawing.id = nil; ui.drawing.loadedFor = nil }
        withAnimation(Motion.snap) { desk.removeHomemade(id) }
    }

    static func whoHelp(_ p: DeskCollection.Person) -> String {
        if p.target == "ai" { return L("沒自己換過的 AI 夥伴都穿這套", "Every AI mate without its own look wears this") }
        guard p.target.hasPrefix("project:") else { return p.name }
        return p.own == true ? L("在「\(p.name)」工作的 AI 夥伴（右鍵可改回跟 AI 夥伴一樣）", "AI mates working in \(p.name) (right-click to match AI Mate again)")
            : L("在「\(p.name)」工作的 AI 夥伴：換一套，就只有它穿", "AI mates working in \(p.name): pick a look just for them")
    }

    static func skinID(_ skin: String) -> String {
        skin.contains(":") ? skin : "skin:\(skin.isEmpty ? "office" : skin)"
    }

    // ---- 創角：拼零件（左邊預覽，右邊一排一排挑）或自己畫（左邊畫布，右邊工具） ----
    @ViewBuilder
    private func studio(_ c: DeskCollection) -> some View {
        if ui.drawMode { drawStudio(c) } else { partsStudio(c) }
    }

    private func modeSwitch(_ c: DeskCollection) -> some View {
        let who = (c.people.first { $0.target == ui.target } ?? c.people.first)?.name ?? ""
        return HStack(spacing: 6) {
            capsule(L("拼零件", "Parts"), icon: "square.grid.2x2", on: !ui.drawMode) { ui.drawMode = false }
            capsule(L("自己畫", "Draw"), icon: "paintbrush.pointed.fill", on: ui.drawMode) { ui.drawMode = true }
            capsule(L("匯入角色", "Import"), icon: "square.and.arrow.down", on: false) {
                if let p = c.people.first(where: { $0.target == ui.target }) ?? c.people.first {
                    CharacterCreator.shared.open(desk, target: p.target, skin: p.skin, who: p.name)
                }
            }
            Text(L("做好穿在\(who)身上", "\(who) will wear it")).font(.ui(.small)).foregroundStyle(Palette.label3)
        }
    }

    private func drawStudio(_ c: DeskCollection) -> some View {
        let person = c.people.first { $0.target == ui.target } ?? c.people.first
        let d = ui.drawing
        return HStack(alignment: .top, spacing: 18) {
            DrawBoard(d: d)
            VStack(alignment: .leading, spacing: 10) {
                modeSwitch(c)
                DrawTools(d: d, startFromLook: {
                    guard let person else { return }
                    let t = d.ask()
                    desk.art(skin: person.skin.isEmpty ? "office" : person.skin) { px, id in d.load(px, id: id, ticket: t) }
                }, save: { saveDrawn(person) },
                name: AnyView(nameField(c.homemade.first { $0.id == "draw:\(d.id ?? "")" }?.name
                                            ?? L("我畫的角色 \(c.homemade.filter { $0.id.hasPrefix("draw:") }.count + 1)", "My drawing \(c.homemade.filter { $0.id.hasPrefix("draw:") }.count + 1)"),
                                        width: 150) { saveDrawn(person) }))
            }
        }
        .onAppear {
            // 替這個人（穿這套）第一次打開：穿的是自己畫的就接著改那張，不然從空白開始
            guard let person else { return }
            let key = "\(person.target)|\(person.skin)"
            guard d.loadedFor != key else { return }
            d.loadedFor = key
            d.clear()
            if person.skin.hasPrefix("draw:") {
                let t = d.ask()
                desk.art(skin: person.skin) { px, id in d.load(px, id: id, ticket: t) }
            }
        }
    }

    /// 「完成，穿上」：存起來（同一張再存是改它）、穿上、跳出來說畫好了
    private func saveDrawn(_ person: DeskCollection.Person?) {
        let d = ui.drawing
        guard let person, !d.saving else { return }
        if trySecret(person) { return }
        if d.empty { d.note = L("先畫點東西吧", "Draw something first"); return }
        d.saving = true
        desk.saveDrawing(d.px, id: d.id, target: person.target, name: ui.name) { id, err in
            d.saving = false
            if let err { d.note = err; return }
            d.id = id
            d.loadedFor = "\(person.target)|draw:\(id ?? "")"     // 穿上的就是這張，回來不重開
            d.note = L("存好了，穿上了", "Saved and worn")
            ui.name = ""
            let called = desk.collection?.homemade.first { $0.id == "draw:\(id ?? "")" }?.name ?? L("新角色", "New look")
            ui.celebrate(Cheer(icon: "draw:\(id ?? "")", title: L("畫好了！", "Drawn!"),
                               sub: L("\(called)・穿在\(person.name)身上", "\(called) · worn by \(person.name)")))
        }
    }

    private func partsStudio(_ c: DeskCollection) -> some View {
        HStack(alignment: .top, spacing: 18) {
            VStack(spacing: 10) {
                Group {
                    if let img = ui.preview {
                        Image(nsImage: img).resizable().interpolation(.none).frame(width: img.size.width * 2, height: img.size.height * 2)
                    } else { Color.clear.frame(width: 128, height: 112) }
                }
                .frame(width: 140, height: 120)
                .background(RoundedRectangle(cornerRadius: Radius.tile, style: .continuous).fill(Palette.sep))
                nameField(L("我的角色 \(c.homemade.filter { $0.id.hasPrefix("mix:") }.count + 1)", "My Character \(c.homemade.filter { $0.id.hasPrefix("mix:") }.count + 1)"), width: 140) { finishParts(c) }
                HStack(spacing: 6) {
                    capsule(L("隨機", "Random"), icon: "dice.fill", on: false) { randomize(c) }
                    capsule(L("完成", "Done"), icon: "checkmark", on: true) { finishParts(c) }
                }
            }
            VStack(alignment: .leading, spacing: 7) {
                modeSwitch(c)
                ForEach([("head", L("頭", "Head")), ("hat", L("頭髮", "Hair")), ("body", L("身體", "Body")), ("extra", L("配件", "Extra"))], id: \.0) { kind, label in
                    HStack(spacing: 5) {
                        Text(label).font(.ui(.small, true)).foregroundStyle(Palette.label2).frame(width: 34, alignment: .leading)
                        // 還沒抽到的角色的零件不列（正在用的留著）
                        ForEach((c.parts[kind] ?? []).filter { $0.open || ui.recipe[kind] == $0.key }, id: \.key) { p in
                            small(p.name, on: ui.recipe[kind] == p.key, locked: !p.open) {
                                ui.recipe[kind] = p.key
                                refreshPreview()
                            }
                        }
                    }
                }
                ForEach([("skin", L("膚色", "Skin")), ("body", L("衣服", "Top")), ("leg", L("褲子", "Legs")), ("boot", L("鞋子", "Shoes")), ("hair", L("髮色", "Hair"))], id: \.0) { kind, label in
                    HStack(spacing: 6) {
                        Text(label).font(.ui(.small, true)).foregroundStyle(Palette.label2).frame(width: 34, alignment: .leading)
                        ForEach(c.swatches[kind] ?? [], id: \.self) { hex in
                            Button {
                                ui.colors[kind] = hex
                                refreshPreview()
                            } label: {
                                Circle().fill(Color(hex: hex)).frame(width: 16, height: 16)
                                    .overlay(Circle().stroke(.white, lineWidth: ui.colors[kind] == hex ? 2 : 0).padding(-3))
                            }
                            .buttonStyle(PressScale())
                        }
                    }
                }
            }
        }
        .onAppear { if ui.preview == nil { refreshPreview() } }
    }

    private var currentRecipe: [String: Any] { ["head": ui.recipe["head"] ?? "face", "hat": ui.recipe["hat"] ?? "hair",
                                                "body": ui.recipe["body"] ?? "shirt", "extra": ui.recipe["extra"] ?? "none", "colors": ui.colors] }

    /// 「完成」：存起來、穿上、跳出來說做好了。同一個人、同一套零件再按一次不多做一個（改名字或只是再穿上）
    private func finishParts(_ drawn: DeskCollection) {
        let c = desk.collection ?? drawn        // 現在的名單（連按兩下時，畫按鈕那時的還沒有剛做的那個）
        guard let person = c.people.first(where: { $0.target == ui.target }) ?? c.people.first else { return }
        ui.note = nil
        if trySecret(person) { return }
        let recipe = currentRecipe
        let text = (try? JSONSerialization.data(withJSONObject: recipe, options: [.sortedKeys])).map { String(decoding: $0, as: UTF8.self) } ?? ""
        let key = "\(person.target)|\(text)"
        let again = ui.lastMade.flatMap { last in last.key == key && c.homemade.contains { $0.id == "mix:\(last.id)" } ? last.id : nil }
        let r = desk.saveCustom(recipe: recipe, target: person.target, id: again, name: ui.name)
        guard let id = r.id else { ui.note = r.error ?? L("存不了，等一下再試", "Couldn't save. Try again in a moment"); return }
        ui.lastMade = (key, id)
        ui.name = ""
        ui.celebrate(Cheer(icon: "mix:\(id)", title: L("做好了！", "Made it!"), sub: L("\(r.name)・穿在\(person.name)身上", "\(r.name) · worn by \(person.name)")))
    }

    /// 名字那一格：空著就用預設的名字（淡淡寫在裡面），Enter 等於按「完成」
    private func nameField(_ usual: String, width: CGFloat, submit: @escaping () -> Void) -> some View {
        NameField(text: Binding(get: { ui.name }, set: { ui.name = $0 }), placeholder: "✎ \(usual)", submit: submit)
            .frame(width: width - 16, height: 26)
            .padding(.horizontal, 8)
            .background(Capsule().fill(Palette.fill))
            .help(L("取個名字", "Name it"))
    }

    /// 名字打的是密技：那個角色來了、穿上，不另外做一個
    private func trySecret(_ person: DeskCollection.Person) -> Bool {
        let name = ui.name.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty, let r = desk.trySecret(name: name, target: person.target) else { return false }
        ui.name = ""
        ui.celebrate(Cheer(icon: "skin:\(r.skin)", title: L("密技成功！", "Secret found!"),
                           sub: L("\(r.name)來了，穿在\(person.name)身上", "\(Words.name(r.name)) is here, worn by \(person.name)"), color: Color(hex: "#ffc83d"), big: true))
        return true
    }

    private func refreshPreview() {
        ui.previewAsked += 1
        let n = ui.previewAsked
        desk.preview(recipe: currentRecipe) { img in if n == ui.previewAsked { ui.preview = img } }
    }

    private func randomize(_ c: DeskCollection) {
        for kind in ["head", "hat", "body", "extra"] {
            if let p = c.parts[kind]?.filter(\.open).randomElement() { ui.recipe[kind] = p.key }
        }
        for (kind, list) in c.swatches { ui.colors[kind] = list.randomElement() }
        refreshPreview()
    }

    // ---- 招募：左邊按鈕；右邊保底，下面是這一級還有幾樣沒抽到（或抽到什麼） ----
    private func gacha(_ c: DeskCollection) -> some View {
        HStack(alignment: .top, spacing: 18) {
            VStack(alignment: .leading, spacing: 8) {
                // 字只留名字和價錢：其他的（至少一個稀有、重複退錢）在滑鼠停著時的說明裡
                let dup = L("抽到重複的退 \(c.refund) 金幣", "Duplicates give \(c.refund) coins back")
                if let first = c.gifts.first, let st = c.stages.first(where: { $0.level == first }) {
                    big(L("升級禮物", "Level-up gift"), sub: st.name + (c.gifts.count > 1 ? " ×\(c.gifts.count)" : ""), fill: Color(hex: "#8fe0b0")) { gift() }
                        .help(L("免費抽 1 次", "One free pull"))
                }
                big(L("招募 1 次", "Recruit ×1"), sub: L("\(c.pullCost) 金幣", "\(c.pullCost) coins")) { pull(1) }
                    .help(dup)
                big(L("招募 10 次", "Recruit ×10"), sub: L("\(c.pullCost * 10) 金幣", "\(c.pullCost * 10) coins"), fill: Color(hex: "#ffcc56")) { pull(10) }
                    .help(L("至少一個稀有", "At least one Rare") + "・" + dup)
            }
            .frame(width: 210)
            VStack(alignment: .leading, spacing: 12) {
                pity(c)
                if !ui.pulled.isEmpty { pulledGrid(c) } else { lineup(c) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            // 還沒抽的時候右邊放一台扭蛋機
            if ui.pulled.isEmpty { CapsuleMachine().padding(.trailing, 8).padding(.top, 4) }
        }
    }

    /// 到下一級：這一級拿了多少、這一級一共多少、還差多少、拿到的比例
    static func toNext(_ c: DeskCollection) -> (got: Double, span: Double, left: Int, fill: Double) {
        let span = c.levelCeil - c.levelFloor, got = c.xp - c.levelFloor
        return (got, span, Int(max(0, (span - got).rounded(.up))), span > 0 ? got / span : 1)
    }

    /// 這一級招募抽得到的全部（路線走過的站）
    static func pool(_ c: DeskCollection) -> [DeskCollection.Item] {
        c.stages.filter { $0.level <= c.open }.flatMap(\.items).compactMap { c.item($0) }
    }

    // 保底：連續抽到重複幾次（一格一格亮），滿了下一抽一定是還沒有的
    private func pity(_ c: DeskCollection) -> some View {
        let left = Self.pool(c).filter { !$0.owned }.count
        let full = c.dupes >= c.dupePity
        let gold = Palette.accent     // 保底的進度：主題色
        // 一個詞：格子和幾格；滿了說下一抽是新的。為什麼在滑鼠停著時的說明裡
        return HStack(spacing: 10) {
            Text(L("保底", "Pity")).font(.ui(.body, true)).foregroundStyle(Palette.label)
            HStack(spacing: 5) {
                ForEach(0..<c.dupePity, id: \.self) { i in
                    Capsule().fill(i < c.dupes ? gold : Palette.fill).frame(width: 24, height: 8)
                }
            }
            .animation(Motion.snap, value: c.dupes)
            Text(left == 0 ? L("都抽到了", "All found") : full ? L("下一抽必出新的", "Next pull: new") : "\(c.dupes)/\(c.dupePity)")
                .font(.ui(.small)).monospacedDigit().foregroundStyle(full && left > 0 ? gold : Palette.label2).lineLimit(1)
        }
        .help(L("連續抽到重複 \(c.dupePity) 次，下一抽一定是還沒有的", "After \(c.dupePity) duplicates in a row, your next pull is something new"))
    }

    // 還沒抽的時候：這一台的陣容（扭蛋機上那張「全 N 種」）。這一級抽得到的全部，稀有的排前面；還沒抽到的是剪影，
    // 普通以外右上一顆稀有度顏色的點；上面拿到幾樣、機率，兩排以上可以捲；下面一行下一站再加幾樣（點了看那一站）
    private func lineup(_ c: DeskCollection) -> some View {
        let weight = { (i: DeskCollection.Item) in Catalog.rarities.first { $0.id == i.rarity }?.weight ?? 0 }
        let pool = Self.pool(c).enumerated().sorted { (weight($0.element), $0.offset) < (weight($1.element), $1.offset) }.map(\.element)
        let have = pool.filter(\.owned).count
        let next = c.stages.first { $0.level > c.open }
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("\(have) / \(pool.count)")
                    .font(.ui(.body, true)).foregroundStyle(Palette.label).monospacedDigit()
                    .help(L("這一台抽到了幾樣", "Found in this machine"))
                ForEach(c.events, id: \.id) { ev in festival(c, ev) }
                Spacer(minLength: 0)
                rates(c)
            }
            ScrollView(.vertical, showsIndicators: false) {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 64, maximum: 64), spacing: 8)], alignment: .leading, spacing: 6) {
                    ForEach(pool, id: \.id) { i in
                        ZStack {
                            RoundedRectangle(cornerRadius: Radius.tile, style: .continuous).fill(i.owned ? Palette.fill : Palette.sep)
                            PixelIcon(icons: icons, id: i.id, ghost: !i.owned)
                        }
                        .frame(width: 64, height: 56)
                        .overlay {
                            // 節慶的東西加一圈主題色
                            if c.season.contains(i.id) {
                                RoundedRectangle(cornerRadius: Radius.tile, style: .continuous).strokeBorder(Palette.accent.opacity(0.7), lineWidth: 1.5)
                            }
                        }
                        .overlay(alignment: .topTrailing) {
                            if i.rarity != "common", let r = c.rarity[i.rarity] { Circle().fill(Color(hex: r.color)).frame(width: 6, height: 6).padding(5) }
                        }
                        .help(i.owned ? i.name : L("\(i.name)（還沒抽到）", "\(i.name) (not yet)"))
                    }
                }
            }
            .frame(height: 118)
            if let next {
                Button {
                    openRoute()
                    ui.route.stage = next.level
                } label: {
                    Text(L("Lv\(next.level) 再加 \(next.items.count) 樣 ›", "Lv\(next.level): \(next.items.count) more ›"))
                        .font(.ui(.body, true)).foregroundStyle(Palette.accent)
                }
                .buttonStyle(PressScale())
                .help(L("下一站「\(next.name)」", "Next stop: \(next.name)"))
            }
        }
    }

    // 正在過的節慶，放在數量旁邊：名字和那一組拿到幾樣；日期和機率在滑鼠停著時的說明裡
    private func festival(_ c: DeskCollection, _ ev: DeskCollection.Festival) -> some View {
        let have = ev.items.filter { c.item($0)?.owned == true }.count
        let all = ev.items.filter { c.item($0) != nil }.count
        let done = have == all
        let md = ev.to.split(separator: "-").compactMap { Int($0) }
        let to = md.count == 2 ? "\(md[0])/\(md[1])" : ev.to
        let pct = Int((ev.share * 100).rounded())
        return (Text(ev.name + " ") + Text("\(have)/\(all)").monospacedDigit())
            .font(.ui(.small, true))
            .foregroundStyle(done ? Palette.label2 : Palette.accent)
            .padding(.horizontal, 8).padding(.vertical, 2)
            .background(Capsule().fill(done ? Palette.fill : Palette.accent.opacity(0.18)))
            .lineLimit(1)
            .fixedSize()
            .help(done ? L("\(ev.name)的東西都拿齊了，招募回到平常的機率", "You have every \(ev.name) piece; pulls are back to the usual odds")
                       : L("\(ev.name)到 \(to)：每抽有 \(pct)% 機會出還沒有的\(ev.name)物品，過了節也還抽得到",
                           "\(ev.name) until \(to): each pull has a \(pct)% chance of a \(ev.name) piece you don't have yet; they stay in the machine after it"))
    }

    // 這一級抽到各種稀有度的機率（照池子裡每樣東西的權重算），名字照稀有度的顏色
    private func rates(_ c: DeskCollection) -> some View {
        let pool = Self.pool(c)
        let odds = Catalog.rarityOdds(pool.map { (id: $0.id, rarity: $0.rarity) }, season: c.season)
        let parts = Catalog.rarities.filter { r in r.weight > 0 && pool.contains { $0.rarity == r.id } }.map { r in
            let p = (odds[r.id] ?? 0) * 100
            return (name: c.rarity[r.id]?.name ?? r.name, color: Color(hex: r.color), pct: p < 10 ? String(format: "%.1f%%", p) : String(format: "%.0f%%", p))
        }
        return HStack(spacing: 10) {
            ForEach(parts, id: \.name) { p in Text("\(p.name) \(p.pct)").foregroundStyle(p.color) }
        }
        .font(.ui(.body, true))
        .monospacedDigit()
    }

    // 抽到什麼：一張一張翻開
    private func pulledGrid(_ c: DeskCollection) -> some View {
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(80), spacing: 8), count: 5), spacing: 8) {
                ForEach(Array(ui.pulled.enumerated()), id: \.offset) { i, r in
                    let item = c.item(r.id)
                    let rank = r.duplicate ? "dup" : (item?.rarity ?? "common")
                    let color = Color(hex: c.rarity[item?.rarity ?? ""]?.color ?? "#ffffff")
                    PullTile(index: i, delay: ui.plan.times.indices.contains(i) ? ui.plan.times[i] : 0, rank: rank, color: color, since: ui.revealAt, flipping: ui.flipping, breathing: ui.breathing) {
                        VStack(spacing: 2) {
                            PixelIcon(icons: icons, id: r.id).frame(width: 64, height: 56)
                            Text(r.duplicate ? L("重複 +\(c.refund)", "Duplicate +\(c.refund)") : (item?.name ?? r.id))
                                .font(.ui(.small, true)).lineLimit(1)
                                .foregroundStyle(r.duplicate ? Palette.label3 : color)
                        }
                        .frame(width: 80)
                    }
                }
            }
    }

    /// 升級送的一抽：從那一級開的東西裡抽一個
    private func gift() {
        ui.note = nil
        desk.gift { results, error in
            if let error { ui.note = error; return }
            ui.pulled = results
            ui.route.stage = nil
            ui.reveal(desk.collection)
            if let c = desk.collection, !results.isEmpty { showPull(c, results) }
        }
    }

    private func pull(_ n: Int) {
        ui.note = nil
        desk.pull(n) { results, error in
            if let error { ui.note = error; return }
            ui.pulled = results
            ui.route.stage = nil
            ui.reveal(desk.collection)
            if let c = desk.collection, !results.isEmpty { showPull(c, results) }
        }
    }

    private static let rank = ["starter": 0, "common": 1, "rare": 2, "epic": 3, "legend": 4, "secret": 5]

    /// 抽出來的：抽一次，那一個自己放大出來；十連抽等整排翻完，最好的那個新的是史詩以上才放大
    private func showPull(_ c: DeskCollection, _ results: [PullResult]) {
        func rank(_ r: PullResult) -> Int { Self.rank[c.item(r.id)?.rarity ?? "common"] ?? 1 }
        let best = results.filter { !$0.duplicate }.max { rank($0) < rank($1) }
        if results.count > 1 && (best == nil || rank(best!) < 3) { return }
        let r = best ?? results[0]
        let item = c.item(r.id), rarity = c.rarity[item?.rarity ?? ""]
        let cheer = r.duplicate
            ? Cheer(icon: r.id, title: L("重複了，退 \(c.refund) 金幣", "Duplicate, \(c.refund) coins back"), sub: item?.name ?? "", color: Palette.label2)
            : Cheer(icon: r.id, title: item?.name ?? r.id,
                    sub: item?.type == "sky" ? L("\(rarity?.name ?? "")・到房子的天氣換上", "\(Words.name(rarity?.name ?? "")) · pick it in the room's weather")
                        : L("\(rarity?.name ?? "")・新夥伴！", "\(Words.name(rarity?.name ?? "")) · new!"),
                    color: Color(hex: rarity?.color ?? "#ffffff"), big: rank(r) >= 3)
        let batch = ui.revealAt
        DispatchQueue.main.asyncAfter(deadline: .now() + ui.plan.celebration) {
            // 這段時間又抽了一次、或走到別頁了：不跳
            guard ui.revealAt == batch, ui.page == .gacha else { return }
            var c = cheer
            c.start = Date()
            ui.celebrate(c)
        }
    }

    // ---- 成就：四欄，做完的打勾，沒做完的有進度 ----
    private func trophies(_ c: DeskCollection) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), alignment: .leading, spacing: 8) {
            ForEach(c.achievements, id: \.id) { a in
                HStack(spacing: 7) {
                    Image(systemName: a.done ? "checkmark.circle.fill" : "circle.dashed")
                        .foregroundStyle(a.done ? Palette.green : Palette.label3)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(a.name).font(.ui(.body, true)).foregroundStyle(a.done ? Palette.label : Palette.label2).lineLimit(1)
                        if !a.done && a.goal > 0 {
                            GeometryReader { g in
                                Capsule().fill(Palette.fill)
                                    .overlay(alignment: .leading) { Capsule().fill(Palette.green).frame(width: g.size.width * min(1, a.count / a.goal)) }
                            }
                            .frame(height: 4)
                        } else {
                            Text(a.desc).font(.ui(.small)).foregroundStyle(Palette.label3).lineLimit(1)
                        }
                    }
                }
            }
        }
    }

    // ---- 小元件：膠囊、格子 ----
    private func capsule(_ title: String, icon: String? = nil, on: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if let icon { Image(systemName: icon) }
                Text(title)
            }
            .pill(on: on)
        }
        .buttonStyle(PressScale())
    }

    private func small(_ title: String, on: Bool, locked: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).pill(on: on, small: true).opacity(locked ? 0.4 : 1)
        }
        .buttonStyle(PressScale())
        .disabled(locked)
    }

    private func big(_ title: String, sub: String, fill: Color = Palette.on, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.ui(.sub, true))
                Text(sub).font(.ui(.small)).opacity(0.6)
            }
            .foregroundStyle(.black)
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, minHeight: 46, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: Radius.tile, style: .continuous).fill(fill))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressScale(to: 0.94))
    }

    private func tile<C: View>(on: Bool, locked: Bool = false, _ action: @escaping () -> Void, @ViewBuilder content: () -> C) -> some View {
        Button(action: action) {
            content()
                .foregroundStyle(Palette.label)
                .padding(4)
                .tileLook(on: on)
                .opacity(locked ? 0.25 : 1)
        }
        .buttonStyle(PressScale())
        .animation(Motion.snap, value: on)
        .disabled(locked)
    }

    // 角色和配件各佔一列，切換對象時捲到穿戴中的項目。
    private func row<C: View>(_ label: String, selection: String, @ViewBuilder _ content: @escaping () -> C) -> some View {
        HStack(spacing: 6) {
            Text(label).font(.ui(.small, true))
                .foregroundStyle(Palette.label2).frame(width: 34, alignment: .leading)
            ScrollViewReader { proxy in
                ScrollView(.horizontal) {
                    HStack(spacing: 6) { content() }.padding(.vertical, 5)
                }
                .onAppear { proxy.scrollTo(selection) }
                .onChange(of: selection) { _, id in withAnimation(Motion.snap) { proxy.scrollTo(id) } }
            }
        }
        .frame(height: 64)
    }
}

/// 換裝頁裡一個自己做的角色：滑鼠指到時右上角多一顆叉（或按右鍵），按了這一格變成紅色的「刪掉？」，再按一下才刪
struct HomemadeTile<T: View>: View {
    @ObservedObject var ui: MatesUI
    let id, name: String
    let remove: () -> Void
    @ViewBuilder var tile: () -> T
    @ObservedObject private var hover = Hover.shared

    var body: some View {
        let asking = ui.deleting == id, key = "mate.own." + id
        tile()
            .overlay {
                if asking {
                    Button(action: remove) {
                        VStack(spacing: 3) {
                            Image(systemName: "trash.fill").font(.system(size: 15, weight: .semibold))
                            Text(L("刪掉？", "Delete?")).font(.ui(.small, true))
                        }
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(RoundedRectangle(cornerRadius: Radius.tile, style: .continuous).fill(Palette.red.opacity(0.92)))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(PressScale())
                    .transition(.opacity)
                }
            }
            .overlay(alignment: .topTrailing) {
                if hover.key == key && !asking {
                    Button { ui.askDelete(id) } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 8, weight: .heavy))
                            .foregroundStyle(.white)
                            .frame(width: 17, height: 17)
                            .background(Circle().fill(Color.black.opacity(0.75)))
                            .overlay(Circle().strokeBorder(Palette.label3, lineWidth: 0.5))
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .padding(3)
                    .transition(.opacity)
                }
            }
            .onHover { hover.set(key, $0) }
            .onDisappear { hover.set(key, false) }
            .animation(Motion.fade, value: asking)
            .help(name)
            .contextMenu { Button(L("刪掉「\(name)」", "Delete \"\(name)\"")) { ui.askDelete(id) } }
    }
}

/// 招募頁右邊的扭蛋機：src/art/ui/machine.png（兩格一像素），一格像素 3 點。Windows 的 mates.js drawMachine 讀同一張
struct CapsuleMachine: View {
    static let px: CGFloat = 3
    private static let picture = DeskArt.Art.uiImage("machine")
    var body: some View {
        Group {
            if let cg = Self.picture { Image(decorative: cg, scale: 1).resizable().interpolation(.none) } else { Color.clear }
        }
        .frame(width: 32 * Self.px, height: 40 * Self.px)
    }
}

/// 到下一級的經驗條（綠色），fill 0…1
struct XPBar: View {
    let fill: Double
    let width, height: CGFloat
    var body: some View {
        Capsule().fill(Palette.fill).frame(width: width, height: height)
            .overlay(alignment: .leading) { Capsule().fill(Palette.green).frame(width: width * min(1, max(0, fill))) }
            .animation(Motion.snap, value: fill)
    }
}

struct CoinLabel: LabelStyle {
    var bonus: Int? = nil       // 今日獎勵到哪了（點）：金幣外面那一圈（CoinRing）；nil＝只有金幣（蓋房子時花錢那裡）
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) {
            if let bonus { CoinRing(points: bonus) } else { configuration.icon.foregroundStyle(Palette.yellow).font(.system(size: 9)) }
            configuration.title.font(.ui(.body, true)).monospacedDigit().foregroundStyle(Palette.label)
        }
    }
}

/// 今日獎勵：金幣外面一圈，像 Apple Watch 的圓圈，用電腦和 AI 做事把今天的點數補滿時閉合。Windows 的 Common.coinRing
struct CoinRing: View {
    let points: Int

    var body: some View {
        let f = min(1, max(0, Double(points) / Double(Catalog.bonusPoints)))
        ZStack {
            Circle().stroke(Palette.fillHi, lineWidth: 1.6)
            Circle().trim(from: 0, to: f)
                .stroke(Palette.yellow, style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .opacity(f > 0 ? 1 : 0)
            Circle().fill(Palette.yellow).frame(width: 6.4, height: 6.4)
        }
        .padding(0.8)
        .frame(width: 13, height: 13)
        .animation(Motion.glide, value: f)
        .help(points >= Catalog.bonusPoints ? L("今日獎勵拿滿了，明天再來", "Today's bonus is full. More tomorrow")
              : L("今日獎勵 \(points)/\(Catalog.bonusPoints)：用電腦、AI 做事都會補，補滿多 \(Catalog.bonusDone) 金幣",
                  "Today's bonus \(points)/\(Catalog.bonusPoints): using the computer and your AI's work fill it; full pays \(Catalog.bonusDone) more coins"))
    }
}

extension Color {
    init(hex: String) { self.init(rgb: rgbValue(hex) ?? 0xffffff) }
    init(rgb v: UInt32) {
        self.init(red: Double((v >> 16) & 0xff) / 255, green: Double((v >> 8) & 0xff) / 255, blue: Double(v & 0xff) / 255)
    }
}

/// "#rrggbb"（前面的 # 可以不寫）→ 0xrrggbb；看不懂回 nil
func rgbValue(_ hex: String) -> UInt32? { UInt32(hex.trimmingCharacters(in: CharacterSet(charactersIn: "#")), radix: 16) }
