import SwiftUI

// 島邊的一群：小騎士，每個 Claude、在跑的 GPT／Gemini（codex exec、agy -p）也各一隻小騎士，頭上有記號。
// 大家腳踩在島的底邊那條線上，在島兩邊走來走去，走到中間就從島後面穿過去（系統的島畫在所有視窗上面）。
// 走累了會停、躲在島邊探頭；島突然變大會嚇一跳被擠出去；滑鼠靠近時停著的會轉頭看。
// Claude 做事中＝走走停停；等你回覆＝走到島外面跳、黃色驚嘆號；剛做完＝舉手跳、綠勾，坐在島邊休息一下再走回島裡

// 走路的狀態，IslandController 每格算一次（滑鼠碰到也要知道牠在哪）
struct Walker: Identifiable, Equatable {
    enum Kind: Equatable { case knight, claude, gpt, gemini, mate }   // mate＝Deskmates 的角色（Deskmates.swift）
    enum Mode: Equatable { case walk, idle, hop, cheer, peek, sit, startle }

    let id: String
    let kind: Kind
    var state: ClaudeState
    var since: Date                     // 進到這個 state 的時間
    var x: CGFloat = 0                  // 腳底中心離島中線多遠（0＝躲在島後面）
    var dir: CGFloat = Bool.random() ? 1 : -1
    var mode = Mode.walk
    var timer = Double.random(in: 1...4)   // 現在這個動作還剩幾秒
    var goal: CGFloat?                  // 要走去哪（探頭的位置、被擠出去）
    var fast: CGFloat = 1
    var cheer: Double = 0               // 做完了還要舉手跳幾秒
    var rest: Double = 0                // 做完了坐在島邊休息幾秒
    var startle: Double = 0             // 嚇一跳還要跳幾秒
    var peekClock: Double = 0
    var busy = false                    // 小騎士：Unity 在編譯，站著等
    var leaving = false                 // 結束了：走回島裡就拿掉
    var held = false                    // 被滑鼠抓著拖：腳離地、不自己走

    static let speed: CGFloat = 22      // 每秒走幾點
    static let knightID = "knight"

    var knight: Bool { kind == .knight }
    var mate: Bool { kind == .mate }
    var mateID: String { String(id.dropFirst(5)) }   // "mate:<Deskmates 的 id>"
    var asleep = false                  // Deskmates 的角色：你離開電腦，他睡著
    var ai = false                      // Deskmates 的 AI 夥伴（Claude、GPT、Gemini）：等你／做完頭上有記號
    var fig = CGSize(width: 28, height: 38)   // Deskmates 的角色：身體多大（含 1 點描框），擋多寬、摸不摸得到照這個
    private var agent: Bool { kind == .gpt || kind == .gemini }

    init(id: String, kind: Kind, state: ClaudeState, since: Date) {
        self.id = id
        self.kind = kind
        self.state = state
        self.since = since
        cheer = Self.cheers(state, since)
    }

    static func makeKnight() -> Walker { Walker(id: knightID, kind: .knight, state: .working, since: Date()) }

    // 只比畫面用得到的：計時器每格都在變，全比的話站著不動也會每秒重畫 30 次
    static func == (a: Walker, b: Walker) -> Bool {
        a.id == b.id && a.x == b.x && a.dir == b.dir && a.mode == b.mode && a.state == b.state && a.asleep == b.asleep
    }

    // 剛做完（15 秒內）才慶祝；Deskmates 剛打開時讀到很久以前做完的就不跳
    private static func cheers(_ s: ClaudeState, _ since: Date) -> Double {
        let age = Date().timeIntervalSince(since)
        return s == .done && age >= 0 && age < 15 ? 3 : 0
    }

    mutating func set(_ s: ClaudeState, since d: Date) {
        guard s != state || d != since else { return }
        state = s
        since = d
        mode = .walk
        goal = nil
        timer = .random(in: 2...5)
        cheer = Self.cheers(s, d)
        rest = 0
    }

    /// 島突然從 old 變大到 new（半寬）：本來露在外面、現在被蓋到的嚇一跳，再被擠到新的島邊外面
    mutating func jolt(old: CGFloat, new: CGFloat, w: CGFloat) {
        guard !leaving, abs(x) + w / 2 > old - 1, abs(x) - w / 2 < new else { return }
        startle = 0.45
        goal = side * (new + w / 2 + 6)
        fast = 2
    }

    /// inner＝走到這裡整隻在島外面，outer＝最遠走到哪，w＝自己多寬，slot＝第幾隻在等你（停的位置錯開），
    /// sleeping＝深夜，look＝滑鼠在附近時的 x（停著的會轉頭看）。回傳 false＝可以拿掉了
    mutating func step(_ dt: Double, inner: CGFloat, outer: CGFloat, w: CGFloat, slot: Int = 0,
                       sleeping: Bool = false, look: CGFloat? = nil) -> Bool {
        if held { mode = .startle; goal = nil; return true }      // 被抓起來：提高一點、晃著（x 由拖的人給）
        if leaving { return !walk(to: 0, dt, fast: 1.5) }
        if startle > 0 {
            startle -= dt
            mode = .startle
            return true
        }
        if sleeping || busy {                // 在等 Unity／深夜：走到島外面站著（探頭到一半也不管了）
            goal = nil
            if abs(x) < inner + 4 { _ = walk(to: side * (inner + 8), dt, fast: fast) } else { mode = .idle; fast = 1; face(look) }
            return true
        }
        if let g = goal, mode != .peek {
            if walk(to: g, dt, fast: fast) {
                goal = nil
                fast = 1
                if mode == .walk, state == .working, abs(x) < inner {   // 走到探頭的位置
                    mode = .peek
                    timer = .random(in: 3...7)
                    peekClock = 0
                }
            }
            return true
        }
        switch state {
        case .waiting:
            let spot = (slot % 2 == 0 ? -1 : 1) * (inner + 8 + CGFloat(slot / 2) * (w + 4))
            if walk(to: spot, dt, fast: 1.6) { mode = .hop }
        case .done:
            if cheer > 0 {
                if abs(x) < inner + 4 { _ = walk(to: side * (inner + 8), dt, fast: 1.6) } else {
                    mode = .cheer
                    cheer -= dt
                    if cheer <= 0 { rest = agent ? 15 : 40 }
                }
            } else if rest > 0 {
                rest -= dt
                if abs(x) < inner + 4 { _ = walk(to: side * (inner + 8), dt) } else { mode = .idle; face(look) }
                if rest <= 0, agent { leaving = true }
            } else if agent {
                leaving = true
            } else if walk(to: 0, dt) {
                mode = .idle
            }
        case .working:
            wander(dt, inner: inner, outer: outer, w: w, look: look)
        }
        return true
    }

    private var side: CGFloat { x < 0 || (x == 0 && dir < 0) ? -1 : 1 }

    private mutating func face(_ look: CGFloat?) {
        if let l = look, abs(l - x) > 4 { dir = l > x ? 1 : -1 }
    }

    // 走走停停，走到最遠就回頭；停下來時：站著、躲在島邊探頭（偶爾縮回去）。
    // 不停在島後面（停著的時候島變寬蓋到牠也馬上走）
    private mutating func wander(_ dt: Double, inner: CGFloat, outer: CGFloat, w: CGFloat, look: CGFloat?) {
        timer -= dt
        switch mode {
        case .walk:
            x += dir * Self.speed * CGFloat(dt)
            if x > outer { x = outer; dir = -1 } else if x < -outer { x = -outer; dir = 1 }
            guard timer <= 0 else { return }
            if abs(x) < inner { timer = 0.5; return }
            let r = Double.random(in: 0..<1)
            if r < 0.4 {
                mode = .idle
                timer = .random(in: 1...3)
            } else {
                goal = side * (inner - w * 0.55)     // 身體大半在島後面，露出一點頭
                timer = 1
            }
        case .peek:
            peekClock += dt
            let spot = side * (inner - w * 0.55)
            x = peekClock.truncatingRemainder(dividingBy: 2.6) > 2.0 ? spot - side * w * 0.3 : spot
            dir = side
            if timer <= 0 { startWalk() }
        case .idle, .sit:
            face(look)
            if timer <= 0 || abs(x) < inner { startWalk() }
        default:
            startWalk()
        }
    }

    /// 走得到的範圍變小了（換到比較窄的螢幕）：站在外面的拉回來
    mutating func clamp(_ outer: CGFloat) {
        x = min(max(x, -outer), outer)
    }

    private mutating func startWalk() {
        mode = .walk
        timer = .random(in: 2...6)
        if Bool.random() { dir = -dir }
    }

    /// 往 target 走，到了回傳 true
    private mutating func walk(to target: CGFloat, _ dt: Double, fast: CGFloat = 1) -> Bool {
        let d = target - x
        if abs(d) < 1 { x = target; return true }
        dir = d > 0 ? 1 : -1
        x += dir * min(abs(d), Self.speed * fast * CGFloat(dt))
        mode = .walk
        return false
    }
}

// 島邊走的那一群；跟 NotchState 分開，走路每格更新只重畫走路那層，不連卡片一起重算
final class Crowd: ObservableObject {
    @Published var walkers: [Walker] = []
    @Published var half: CGFloat = 0          // 看得到的島半寬（亮麥克風小點時比讀到的寬），不含兩邊的電量、時間
    @Published var bubble: String?            // 小騎士旁邊的話（Unity 編譯中之類）
    @Published var talk: Talk?                // 哪隻 AI 正在說它在做什麼（一次只一隻）

    struct Talk: Equatable { let id: String; let text: String }
    @Published var battery: Battery?          // 島左邊顯示的電量
    let pomodoro = Pomodoro()                 // 番茄鐘：黑條右邊那格在跑時換成倒數（Pomodoro.swift）

    static let lobe: CGFloat = 76             // 島兩邊各長出來多寬（左邊電量、右邊時間）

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
struct WalkingLayer: View {
    @ObservedObject var crowd: Crowd
    let g: IslandGeo
    let art: Mascot
    let bun: CGSize
    let size: CGSize
    let desk: DeskmatesLink

    static func width(_ c: Walker, bun: CGSize) -> CGFloat {
        c.mate ? c.fig.width : bun.width
    }

    /// 有沒有一部分露在島外面（畫不畫、摸不摸得到都看這個）
    static func shown(_ c: Walker, half: CGFloat, bun: CGSize) -> Bool {
        abs(c.x) + width(c, bun: bun) / 2 > half - 2
    }

    /// 畫的範圍（面板座標）：角色整張圖＋AI 頭上記號的空間
    static func frame(_ c: Walker, island: CGRect, bun: CGSize) -> CGRect {
        let w = width(c, bun: bun), h = c.mate ? c.fig.height + (c.ai ? MateBadge.size.height : 0) : bun.height + 1 + (c.knight ? 0 : MateBadge.size.height)
        return CGRect(x: island.midX + c.x - w / 2, y: island.maxY - h, width: w, height: h)
    }

    var body: some View {
        let vis = max(crowd.half, g.seen.width / 2), half = vis + Crowd.cover(g.seen)
        ZStack(alignment: .topLeading) {
            ForEach(crowd.walkers) { c in
                if Self.shown(c, half: half, bun: bun) {
                    let f = Self.frame(c, island: g.seen, bun: bun)
                    Group {
                        if c.mate {
                            if let sheet = desk.sheets[c.mateID] { mate(c, sheet, f) }
                        } else {
                            knight(c, f)
                        }
                    }
                    .offset(x: px(f.minX), y: px(f.minY))
                    if c.knight || c.id == "mate:user", let b = crowd.bubble { bubble(b, knight: f) }
                }
            }
            // AI 說在做什麼的泡泡：最後才畫，不會被旁邊的角色蓋住
            if let t = crowd.talk, let c = crowd.walkers.first(where: { $0.id == t.id }), Self.shown(c, half: half, bun: bun) {
                bubble(t.text, knight: Self.frame(c, island: g.seen, bun: bun))
            }
        }
        .opacity(Double(max(0, 1 - g.open * 4)))
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .overlay(alignment: .topLeading) { lobes(vis) }   // 黑條不跟角色淡掉：卡片從它長出來、縮回它，上面的字自己淡進來
        .allowsHitTesting(false)
    }

    // 小騎士（沒有角色圖就畫邦邦）；Claude／GPT／Gemini 的也是小騎士，頭上留記號的位置
    private func knight(_ c: Walker, _ f: CGRect) -> some View {
        let badge: Bool? = c.knight ? nil : c.state == .waiting ? true : c.mode == .cheer ? false : nil
        return ZStack(alignment: .bottom) {
            Group {
                if let idle = art.idle {
                    // 走路時放走路動畫；描框：白色角色在亮的視窗上也看得到
                    let walking = c.mode == .walk && !art.resting(at: Date())
                    Sprite(pick: { (walking ? art.walk : nil) ?? art.island(at: $0) ?? idle }, scale: 1, outline: Critter.dark)
                } else {
                    Bunbun(awake: true, size: 30)
                }
            }
            .frame(width: bun.width, height: bun.height, alignment: .bottom)
            .scaleEffect(x: c.dir, y: 1)
            if let waiting = badge {
                MateBadge(waiting: waiting)
                    .offset(y: -bun.height - 2)
            }
        }
        .frame(width: f.width, height: f.height, alignment: .bottom)
        .offset(y: c.mode == .startle ? -5 : 0)
    }

    // Deskmates 的角色：身體（sheet.figure）對進 f 的底部中間，轉身照身體翻；AI 夥伴頭上留記號的位置
    private func mate(_ c: Walker, _ sheet: MateSheet, _ f: CGRect) -> some View {
        let fig = sheet.figure, s = sheet.size
        let left = c.dir < 0 ? s.width - fig.maxX : fig.minX
        let badge: Bool? = !c.ai ? nil : c.state == .waiting ? true : c.mode == .cheer ? false : nil
        return ZStack(alignment: .topLeading) {
            MateSprite(sheet: sheet, pose: Self.matePose(c), dir: c.dir)
                .frame(width: s.width, height: s.height)
                .offset(x: 1 - left, y: f.height - fig.maxY)
            if let waiting = badge {
                MateBadge(waiting: waiting)
                    .offset(x: (f.width - MateBadge.size.width) / 2, y: f.height - fig.height - MateBadge.size.height - 2)
            }
        }
        .frame(width: f.width, height: f.height, alignment: .topLeading)
        .offset(y: c.mode == .startle ? -5 : 0)
    }

    // Deskmates 角色的動作：睡著、走路、開心跳（做完、在等你），其他站著呼吸
    static func matePose(_ c: Walker) -> String {
        if c.asleep { return "sleep" }
        switch c.mode {
        case .walk: return "walk"
        case .cheer, .hop: return "done"
        default: return "rest"
        }
    }

    // 小騎士旁邊的對話框，放在離島遠的那一邊
    private func bubble(_ text: String, knight f: CGRect) -> some View {
        var left = f.midX < g.seen.midX
        // 走到螢幕邊邊時，泡泡換到另一邊才不會被切掉
        if left && f.minX - 164 < 2 { left = false } else if !left && f.maxX + 164 > size.width - 2 { left = true }
        return Text(text)
            .font(.system(size: 11, weight: .bold, design: .rounded))
            .foregroundStyle(.white)
            .lineLimit(1)
            .frame(maxWidth: 146)      // 不超過 160 點寬：靠螢幕邊時換邊才算得準
            .padding(.horizontal, 7)
            .frame(height: 18)
            .background(Capsule().fill(Critter.dark).overlay(Capsule().stroke(.white.opacity(0.5), lineWidth: 1)))
            .frame(width: 160, alignment: left ? .trailing : .leading)
            .offset(x: px(left ? f.minX - 164 : f.maxX + 4), y: px(max(f.minY + 2, g.island.minY + 7)))   // 高的角色頂到螢幕外面時，泡泡不跟著出去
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
                                .foregroundStyle(b.charging ? Palette.green : b.percent <= 20 ? Palette.red : .white.opacity(0.85))
                            Text("\(b.percent)%")
                        }
                    }
                }
                .frame(width: w)
                .offset(x: slide)
                Spacer(minLength: 0)
                BarClock(p: crowd.pomodoro)     // 番茄鐘在跑時換成倒數（Pomodoro.swift）
                .frame(width: w)
                .offset(x: -slide)
            }
            .font(.system(size: 13, weight: .semibold, design: .rounded))
            .foregroundStyle(.white.opacity(0.9))
            .monospacedDigit()
            .opacity(Double(r))
            .blur(radius: (1 - r) * 4)
            .scaleEffect(0.9 + 0.1 * r)
            .clipShape(Capsule())
        }
        .frame(width: b.width, height: b.height)
        .offset(x: px(b.minX), y: px(b.minY))
        .opacity(a.height > 50 ? 0 : 1)       // 系統的島整個展開（音樂大播放器）時先收起來
    }

    private func px(_ v: CGFloat) -> CGFloat { (v * 2).rounded() / 2 }   // 對齊螢幕像素，格子邊不糊
}

// 頭上記號的格子畫法（MateBadge 用）
enum Critter {
    static let dark = Color(red: 28 / 255, green: 28 / 255, blue: 28 / 255)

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
