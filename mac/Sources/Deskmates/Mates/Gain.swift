import AppKit
import DeskArt
import DeskCore
import SwiftUI

// 小人頭上的進度條（到下一枚金幣）和冒出來的收入：島邊（CrowdScreen）和房間（RoomStage RoomTagLayer）共用。
// 跟 Windows 一樣：common.js earnClock／gainHtml、isle/mates.css .earnbar／.gain、isle.js gainAt、room/window.js

/// 小人頭上冒出來的收入（Progress.onCoins）、你的小人到下一枚金幣多遠（Desk.earnFill）。島邊（CrowdScreen 每拍自己讀）
/// 和房間（RoomTagLayer）看這個；不放在 DeskmatesLink 的 Published 裡，整個島不會跟著重畫。
/// Windows 是 common.js earnClock／gainHtml、isle.js gainAt、room/window.js
final class Gains: ObservableObject {
    struct Pop: Identifiable, Equatable {
        let id: Int, actor: String, coins: Int, xp: Int, source: String?, at: CFTimeInterval
        /// 「+3」（沒有金幣：AI 今天的金幣給完了，「+5 經驗」）
        var amount: String { coins > 0 ? "+\(coins)" : "+\(xp) " + L("經驗", "XP") }
        /// 為什麼（用電腦、專心、做完了…）
        var why: String { source.flatMap { Catalog.earn[$0] }.map { L($0.zh, $0.en) } ?? "" }
    }
    /// 一個冒多久（往上 18、淡掉）
    static let life: CFTimeInterval = 1.4
    @Published private(set) var pops: [Pop] = []
    /// 到下一枚金幣多遠（0…1）；你離開了（停著）＝nil
    @Published private(set) var fill: Double?
    private var next = 0

    func add(actor: String, coins: Int, xp: Double, source: String?) {
        next += 1
        let now = CACurrentMediaTime()
        pops = pops.filter { now - $0.at < Self.life } + [Pop(id: next, actor: actor, coins: coins, xp: Int(xp.rounded()), source: source, at: now)]
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.life + 0.1) { [weak self] in
            guard let self else { return }
            let now = CACurrentMediaTime()
            if self.pops.contains(where: { now - $0.at >= Self.life }) { self.pops.removeAll { now - $0.at >= Self.life } }
        }
    }

    func setFill(_ f: Double?) {
        let r = f.map { ($0 * 300).rounded() / 300 }
        if r != fill { fill = r }
    }
}

/// 小人打的 bug、掉下來的包裹（DeskCore Fx）：島邊（CrowdScreen）和房間（RoomStage ParcelLayer、RoomTagLayer）畫；
/// 包裹點了打開（DeskmatesLink.openParcel），金幣照樣從頭上冒出來。Windows 是 isle.js critters、room.js
final class Critters: ObservableObject {
    struct Bug: Equatable { let id: String, actor: String, until: Date }
    struct Parcel: Equatable {
        let id: String, actor: String
        var room: CGPoint?      // 房子的圖上落在哪（像素）：第一次在房間裡看到時，釘在那隻旁邊
        var island: CGFloat?    // 島邊：離島中間多遠（點，正＝右邊），第一次畫時釘下
        var born = CACurrentMediaTime()
    }
    /// 還沒打開的包裹在招手：每 2.4 秒輕輕跳一下、亮一圈金光，0.6 秒內從 0 到 1 再回 0；age：落地後幾秒
    /// （RoomStage ParcelButton、CrowdScreen；Windows Common.beckon）
    static func beckon(_ age: Double) -> Double {
        guard age >= 0 else { return 0 }
        let t = age.truncatingRemainder(dividingBy: 2.4)
        return t < 0.6 ? sin(.pi * t / 0.6) : 0
    }
    /// 在房間裡打開的包裹：開著蓋子在原地留一下，金幣從裡面跳到左上 Lv 旁邊的金幣，那裡的數字從 from 滾到 to
    /// （RoomStage ParcelLayer、ParcelFlyLayer、ParcelCoins；Windows room.js drawParcel、room/window.js coinsUp）
    struct Opened: Equatable {
        let id: String, actor: String
        let room: CGPoint       // 包裹底下在房子圖上的哪（細像素）
        let coins: Int, from: Int, to: Int
        let at: CFTimeInterval
        /// 留多久：蓋子彈開、放大淡掉（1.25 秒），金幣一枚枚落進去、數字滾完（1.3 秒）
        static let life: CFTimeInterval = 1.4
    }
    @Published private(set) var bugs: [Bug] = []
    @Published private(set) var parcels: [Parcel] = []
    @Published private(set) var opened: [Opened] = []

    func take(_ e: Fx.Event) {
        switch e {
        case let .bug(id, actor, until):
            bugs = bugs.filter { $0.until > Date() } + [Bug(id: id, actor: actor, until: until)]
            DispatchQueue.main.asyncAfter(deadline: .now() + until.timeIntervalSinceNow + 0.1) { [weak self] in
                self?.bugs.removeAll { $0.id == id }
            }
        case let .chest(id, actor):
            parcels.append(Parcel(id: id, actor: actor))
        case let .chestOpen(id, _, _), let .chestGone(id):
            parcels.removeAll { $0.id == id }
        case .ufo: break        // 只在房間的天上飛（RoomEngine.drawUfos），島邊沒有它，跟 Windows 一樣
        }
    }

    /// 房間裡的包裹點開了（DeskmatesLink.openParcel，事件還沒回來前）：開著的那個留在原地，金幣從那裡出去
    func opening(_ id: String, coins: Int, from: Int, to: Int) {
        guard let p = parcels.first(where: { $0.id == id }), let at = p.room else { return }
        opened.append(Opened(id: id, actor: p.actor, room: at, coins: coins, from: from, to: to, at: CACurrentMediaTime()))
        DispatchQueue.main.asyncAfter(deadline: .now() + Opened.life) { [weak self] in self?.opened.removeAll { $0.id == id } }
    }

    /// 正在問房間要放哪一格的包裹（RoomStage pinParcels）
    var pinning = Set<String>()
    func pin(_ id: String, room: CGPoint? = nil, island: CGFloat? = nil) {
        guard let i = parcels.firstIndex(where: { $0.id == id }) else { return }
        if let room { parcels[i].room = room }
        if let island { parcels[i].island = island }
    }

    /// 房間裡的包裹和瓢蟲：跟家具一樣的斜角圖（Iso 物件 parcel、ladybug；Windows room.js drawParcel、drawView），
    /// 一格細像素 1 px。ax, ay：物件的原點在圖裡哪裡（站的那格中間在它下面 8 格）
    struct RoomPic { let img: CGImage; let w, h, ax, ay: CGFloat }
    private static let iso = IsoRenderer(maker: BitmapMaker())
    private static var roomPics: [String: RoomPic] = [:]
    static func roomPic(_ type: String, frame: Int = 0, open: Bool = false, flip: Bool = false) -> RoomPic? {
        let key = "\(type)|\(frame % 2)|\(open)|\(flip)"
        if let hit = roomPics[key] { return hit }
        let sp = iso.objectSprite(type, flip, IsoMoment(frame: frame % 2, active: open))
        guard let cg = (sp.canvas as? CanvasBitmap)?.cgImage() else { return nil }
        let pic = RoomPic(img: cg, w: CGFloat(sp.canvas.width), h: CGFloat(sp.canvas.height), ax: CGFloat(sp.ax), ay: CGFloat(sp.ay))
        roomPics[key] = pic
        return pic
    }

    /// bug、包裹的圖（照螢幕倍數畫好存著）：bug 兩格腳在動，包裹只有關著的
    private static var images: [String: CGImage] = [:]
    static func image(_ kind: String, frame: Int, facing: Int, unit: Int) -> CGImage? {
        let key = "\(kind)|\(frame)|\(facing)|\(unit)"
        if let hit = images[key] { return hit }
        let img = Painter.fx(kind, frame: frame, unit: unit, facing: facing)
        images[key] = img
        return img
    }
}

/// 冒出來的那一行：「+3」、金幣（黃點，跟錢包、價錢同一顆）、為什麼；白字一圈黑邊（跟小人說的話一樣）。
/// 沒有金幣（AI 今天的金幣給完了）：綠字「+5 經驗」
struct GainLabel: View {
    let pop: Gains.Pop

    var body: some View {
        HStack(spacing: 3) {
            Outlined(text: pop.amount, size: .body, color: pop.coins > 0 ? .white : Palette.green)
            if pop.coins > 0 {
                Circle().fill(Palette.yellow).frame(width: 9, height: 9).overlay(Circle().stroke(.black, lineWidth: 1))
            }
            if !pop.why.isEmpty { Outlined(text: pop.why, size: .small, color: Palette.label).padding(.leading, 2) }
        }
        .fixedSize()
        .padding(2)
    }

    /// 冒出來的這一刻（t：0…1）：往上多少、多大、多濃。0.14 彈出來（0.6→1.08 倍），0.24 站好，慢慢往上到 18，最後三成淡掉
    static func motion(_ t: Double) -> (dy: CGFloat, scale: CGFloat, alpha: Double) {
        let keys: [(at: Double, dy: Double, k: Double, a: Double)] = [(0, 4, 0.6, 0), (0.14, -4, 1.08, 1), (0.24, -6, 1, 1), (0.7, -13, 1, 1), (1, -18, 1, 0)]
        let i = max(0, keys.lastIndex { $0.at <= t } ?? 0), a = keys[i], z = keys[min(i + 1, keys.count - 1)]
        let f = z.at > a.at ? (t - a.at) / (z.at - a.at) : 0
        func mix(_ x: Double, _ y: Double) -> Double { x + (y - x) * f }
        return (CGFloat(mix(a.dy, z.dy)), CGFloat(mix(a.k, z.k)), mix(a.a, z.a))
    }
}

/// 飛進島的一枚金幣（Windows mates.css .coin-fly）
struct CoinDot: View {
    var body: some View {
        Circle().fill(Palette.yellow).frame(width: 9, height: 9)
            .overlay(Circle().stroke(.black, lineWidth: 1))
            .padding(1)
    }
}

/// 島下面冒出來的那一滴：你有多少金幣（Windows mates.css .wallet）。黑底、下面兩個角圓，像是從島長出來的
struct WalletLabel: View {
    let coins: Int
    var body: some View {
        HStack(spacing: 5) {
            Circle().fill(Palette.yellow).frame(width: 9, height: 9)
            Text("\(coins)").font(.ui(.body, true)).monospacedDigit().foregroundStyle(.white)
        }
        .padding(.horizontal, 10)
        .frame(height: 22)
        .background(UnevenRoundedRectangle(bottomLeadingRadius: 11, bottomTrailingRadius: 11).fill(.black))
        .fixedSize()
    }
}

/// 白字（或綠字）外面一圈 1 點黑邊：黑字往八個方向各偏 1 點墊在底下
struct Outlined: View {
    let text: String
    let size: TextSize
    let color: Color

    var body: some View {
        let word = { (c: Color) in Text(text).font(.ui(size, true)).foregroundStyle(c).lineLimit(1) }
        ZStack {
            ForEach(0..<8, id: \.self) { i in
                let a = Double(i) * .pi / 4
                word(.black).offset(x: (cos(a) * 1).rounded(), y: (sin(a) * 1).rounded())
            }
            word(color)
        }
    }
}

/// 你的小人到下一枚金幣的條：28×4，深底、黃色填滿。平常淡，滑鼠在附近（島邊）、在視窗上（房間）才清楚
struct EarnBar: View {
    let fill: Double
    let near: Bool
    static let size = CGSize(width: 28, height: 4)

    var body: some View {
        // 你按一下，前端閃白一下；在打字時整條清楚（InputPulse；島上 CrowdScreen 的 barTip 同一個樣子）
        TimelineView(.periodic(from: .now, by: 1.0 / 12)) { _ in
            let tick = InputPulse.shared.typing(within: 0.16), typing = InputPulse.shared.typing()
            ZStack(alignment: .leading) {
                Capsule().fill(.black.opacity(0.55))
                Capsule().fill(Palette.yellow).frame(width: max(0, Self.size.width * fill))
                Rectangle().fill(.white).frame(width: 3).offset(x: max(0, Self.size.width * fill - 3)).opacity(tick ? 1 : 0)
            }
            .frame(width: Self.size.width, height: Self.size.height)
            .clipShape(Capsule())
            .overlay(Capsule().strokeBorder(Palette.label3, lineWidth: 0.5))
            .opacity(near || typing ? 1 : 0.55)
            .animation(.easeInOut(duration: 0.25), value: near || typing)
        }
    }
}
