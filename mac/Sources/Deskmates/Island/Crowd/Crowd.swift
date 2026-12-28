import SwiftUI

// 島邊走的那一群；跟 NotchState 分開，走路每格更新不連卡片一起重算。
// 角色、泡泡不是 Published：CrowdScreen 每拍自己來讀（SwiftUI 不用跟著重排）
final class Crowd: ObservableObject {
    var walkers: [Walker] = []
    @Published var half: CGFloat = 0          // 看得到的島半寬（亮麥克風小點時比讀到的寬），不含兩邊的電量、時間
    var bubble: String?                       // 你旁邊一下下的話：錄影秒數、截圖存好了、編譯好了
    var compiling: String?                    // Unity 編譯中：一直在，有別的話時讓一下（yours）
    var talk: Talk?                           // 哪隻 AI 正在說它在做什麼（一次只一隻）
    weak var screen: CrowdScreen?             // 畫角色的那一層
    var emergeAt: CFTimeInterval = 0          // 島到新螢幕的那一刻：大家從島後面彈出來
    var dockSide: CGFloat = 0
    static func caption(_ line: String) -> String {
        line.count > 60 ? String(line.prefix(59)) + "…" : line
    }
    var tuckAt: CFTimeInterval = 0            // 島要換螢幕了：大家先躲回島後面（0＝沒有要換）
    var suck: Suck?                           // 島正被拉下來：大家被吸往那顆水滴（越拉越靠近、越小、越淡，斷的時候差不多沒了）

    struct Suck: Equatable { var k: CGFloat; var x: CGFloat; var y: CGFloat }     // 拉了多少（0…1）、水滴在哪（面板座標）

    struct Talk: Equatable { let id: String; let text: String }

    /// 你旁邊說哪一句，一次一句：被甩的時候喊的 → 錄影、截圖、編譯好了 → 你的小人說的（歡迎回來、包裹送到、你打的指令：
    /// DeskCore Actors 的 say）→ 編譯中…。前三個跟 Windows 同一個順序（isle.js placeBubbles）；
    /// 編譯中是狀態，不是一句話，墊在最後：你說完它又回來
    static func yours(quip: String?, note: String?, say: String?, compiling: String?) -> String? {
        quip ?? note ?? say ?? compiling
    }

    /// 另一個泡泡是誰說的：別人被甩時喊的先說，沒有才是 AI 在做什麼。你自己喊的在你旁邊，AI 的照樣在
    static func theirs(quip: Talk?, talk: Talk?, me: String?) -> Talk? {
        if let quip, quip.id != me { return quip }
        return talk
    }
    var quip: Quip?                           // 小人自己喊的話（被甩、落地、撞到）：比 talk 優先，時間到就收
    var mouse: CGPoint?                       // 滑鼠在哪（跟 WalkingLayer.frame 同一種座標）：你腳下的條靠近才清楚
    struct Quip: Equatable { let id: String; let text: String; let until: CFTimeInterval }
    @Published var battery: Battery?          // 島左邊顯示的電量
    let pomodoro = Pomodoro()                 // 番茄鐘：黑條右邊那格在跑時換成倒數（Pomodoro.swift）

    static let rest: CGFloat = 76             // 島兩邊平常各長出來多寬（左邊電量、右邊時間）
    static var lobe = rest                    // 現在多寬：有新版本要說時島拉長（IslandController 每格算，IslandUpdate.swift）

    /// 兩邊那兩塊現在擋多寬（系統的島整個展開時收起來＝0）
    static func cover(_ island: CGRect) -> CGFloat { island.height > 50 ? 0 : lobe }

    /// 收著時看得到的那整條黑的（島＋兩邊電量、時間）。vis＝看得到的島半寬。
    /// 系統畫的島比讀到的相機孔上面多 1 點（實測島 33 高、孔 32 高）：黑條上下各比看得到的島多 1.5 點，黑接黑看不出來，
    /// 滑鼠剛碰到島、黑條還沒跟上那一下也蓋得住。lift＝滑鼠在島上時系統的島放大（約 1.15 倍、上下各長約 2.5 點），
    /// 黑條跟著多長出去的。卡片從這條長出來、縮回這條
    static func bar(island a: CGRect, vis: CGFloat, lift: CGFloat = 0) -> CGRect {
        guard a.width > 0, a.height > 0 else { return a }     // 還沒讀到島
        let v = max(vis, a.width / 2), c = cover(a)
        guard c > 0 else { return a }
        let top = 2.5 + lift, bottom = 1.5 + lift
        return CGRect(x: a.midX - v - c - lift, y: a.minY - top, width: (v + c + lift) * 2, height: min(a.height, 40) + top + bottom)
    }
}

// 腳踩在島底邊那條線上走；走到島中間被系統的島蓋住＝從島後面穿過去。
// 外框的底剛好在島底邊，躲在島後面時不露線；整隻在島後面就不畫。
// 島兩邊各長出一塊純黑（跟島接起來像島變寬了）：左邊電量、右邊時間（選單列藏起來了，平常看這裡）。大家從這兩塊後面穿過去
enum WalkingLayer {
    static func width(_ c: Walker) -> CGFloat {
        c.fig.width
    }

    /// 有沒有一部分露在島外面（畫不畫、摸不摸得到都看這個）
    static func shown(_ c: Walker, half: CGFloat) -> Bool {
        c.up || abs(c.x) + width(c) / 2 > half - 2
    }

    /// 畫多濃（畫在島前面）：平常走到島前面、穿過島中間都照常畫，不淡。
    /// 只有要走回島裡拿掉的（leaving）、剛從島裡走出來的（arriving）才淡：整隻進到島裡之後再走一段淡完。
    /// 0＝不畫，不到一半摸不到（底下的島照樣點得到）。Windows isle.js drawWalker 同一條
    /// hush＝島拉長了在說話（0…1）：這時候穿過島的一到島邊就淡掉，不擋到字和按鍵
    static func seen(_ c: Walker, half: CGFloat, hush: CGFloat = 0) -> CGFloat {
        let behind = c.leaving || c.arriving
        if c.up || !(behind || hush > 0) { return 1 }
        let w = width(c), out = abs(c.x) + w / 2 - (half - 2)
        let a = behind ? min(1, max(0, (out + w * 0.8) / (w * 0.8))) : 1
        let quick = min(1, max(0, (out - w * 0.35) / (w * 0.5)))        // 說話時：碰到島邊就開始淡，走到字之前就看不見了
        return min(a, 1 - (1 - quick) * hush)
    }

    /// 畫的範圍（面板座標）：角色整張圖＋AI 頭上記號的空間
    static func frame(_ c: Walker, island: CGRect) -> CGRect {
        let w = width(c), h = c.fig.height + (c.ai ? MateBadge.size.height : 0)
        return CGRect(x: island.midX + c.x - w / 2, y: island.maxY - h + sink(c, island: island) + c.dy, width: w, height: h)
    }

    /// 帽子、光環高過螢幕上緣 3 點以上的角色，整個人站低一點（多出來的＋1 點），頭飾才不會被切掉；泡泡、記號跟著低
    static func sink(_ c: Walker, island: CGRect) -> CGFloat {
        guard island.height > 0 else { return 0 }
        let over = c.fig.height - island.maxY       // 畫出來的最上面那列高過螢幕頂多少
        return over > 3 ? (over + 1).rounded(.up) : 0
    }

    // Deskmates 角色的動作：睡著、走路、開心跳（做完、在等你），其他站著呼吸
    static func matePose(_ c: Walker) -> String {
        if c.up { return "dangle" }
        if c.asleep { return "sleep" }
        switch c.mode {
        case .walk: return "walk"
        case .typing: return "keys"
        case .cheer, .hop: return "done"
        default: return "rest"
        }
    }
}

// 島兩邊各長出一塊純黑：左電量、右時間。不看角色走路（Crowd.walkers 不是 Published），走一步這裡不重算
struct CrowdLobes: View {
    @ObservedObject var crowd: Crowd
    @ObservedObject var update: IslandUpdate
    let g: IslandGeo
    let size: CGSize

    var body: some View {
        lobes(max(crowd.half, g.seen.width / 2))
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            .allowsHitTesting(false)
    }

    // 島兩邊：左電量、右時間（整條的位置跟卡片收合時同一個 Crowd.bar）
    private func lobes(_ vis: CGFloat) -> some View {
        let a = g.seen, w = Crowd.lobe, b = Crowd.bar(island: a, vis: vis, lift: g.lift)
        let r = g.reveal, slide = (1 - r) * 18     // 字從島後面往外滑出來、邊變清楚
        return ZStack {
            Capsule().fill(Color.black)
            HStack(spacing: 0) {
                Group {
                    if let b = crowd.battery {
                        HStack(spacing: 3) {
                            Image(systemName: b.symbol)
                                .foregroundStyle(b.charging ? Palette.green : b.percent <= 20 ? Palette.red : Palette.label)
                            Text("\(b.percent)%")
                        }
                    }
                }
                .frame(width: w)
                .offset(x: slide)
                Spacer(minLength: 0)
                HStack(spacing: 6) {
                    BarClock(p: crowd.pomodoro)     // 番茄鐘在跑時換成倒數（Pomodoro.swift）
                    if update.ring { UpdateRing(say: update.last, size: IslandUpdate.ring).transition(.scale.combined(with: .opacity)) }     // 有新版本
                }
                .animation(Motion.glide, value: update.ring)
                .frame(width: w)
                .offset(x: -slide)
            }
            .font(.ui(.body, true))
            .foregroundStyle(Palette.label)
            .monospacedDigit()
            .opacity(Double(r))
            .blur(radius: (1 - r) * 4)
            .scaleEffect(0.9 + 0.1 * r)
            .modifier(LobeWords(shown: !update.speaking))     // 島拉長了在說話：先讓開，說完再出來
            .clipShape(Capsule())
        }
        .frame(width: b.width, height: b.height)
        .offset(x: px(b.minX), y: px(b.minY))
        .opacity(a.height > 50 ? 0 : 1)       // 系統的島整個展開（音樂大播放器）時先收起來
    }

    private func px(_ v: CGFloat) -> CGFloat { (v * 2).rounded() / 2 }   // 對齊螢幕像素，格子邊不糊
}

/// 電量、時間讓給島要說的話：很快淡掉，那句話才出來；說完島縮回去了再淡進來
private struct LobeWords: ViewModifier {
    let shown: Bool
    func body(content: Content) -> some View {
        content.opacity(shown ? 1 : 0).blur(radius: shown ? 0 : 4)
            .animation(shown ? .easeOut(duration: 0.28).delay(0.2) : .easeOut(duration: 0.09), value: shown)
    }
}

// 頭上記號的格子畫法（MateBadge 用）
enum Critter {
    static let darkCG = CGColor(srgbRed: 28 / 255, green: 28 / 255, blue: 28 / 255, alpha: 1)
    static let dark = Color(cgColor: darkCG)

    static let bang = ["o", "o", "o", ".", "o"]
    static let check = ["....o", "...o.", "o.o..", ".o..."]

    // 先畫四向 1 點深色外框（亮的背景上也看得到），再畫格子；Canvas 多留 1 點，從 (1,1) 開始
    static func draw(_ rows: [String], cell: CGSize, color: Color, in g: inout GraphicsContext) {
        var outline = Path(), body = Path(), eyes = Path()
        for (y, r) in rows.enumerated() {
            for (x, c) in r.enumerated() where c != "." {
                let rc = CGRect(x: 1 + CGFloat(x) * cell.width, y: 1 + CGFloat(y) * cell.height, width: cell.width, height: cell.height)
                outline.addRect(rc.insetBy(dx: -1, dy: 0))
                outline.addRect(rc.insetBy(dx: 0, dy: -1))
                if c == "e" { eyes.addRect(rc) } else { body.addRect(rc) }
            }
        }
        g.fill(outline, with: .color(dark))
        g.fill(body, with: .color(color))
        g.fill(eyes, with: .color(dark))
    }
}
