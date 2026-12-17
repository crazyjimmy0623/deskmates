import DeskArt
import SwiftUI

// 島邊的一群：小騎士，每個 Claude、在跑的 GPT／Gemini（codex exec、agy -p）也各一隻小騎士，頭上有記號。
// 大家腳踩在島的底邊那條線上，在島兩邊走來走去，走到中間就從島後面穿過去（系統的島畫在所有視窗上面）。
// 走累了會停、躲在島邊探頭；島突然變大會嚇一跳被擠出去；滑鼠靠近時停著的會轉頭看。
// Claude 做事中＝走走停停；等你回覆＝走到島外面跳、黃色驚嘆號；剛做完＝舉手跳、綠勾，坐在島邊休息一下再走回島裡

// 走路的狀態，IslandController 每格算一次（滑鼠碰到也要知道牠在哪）
struct Walker: Identifiable, Equatable {
    enum Kind: Equatable { case knight, claude, gpt, gemini, mate }   // mate＝Deskmates 的角色（Deskmates.swift）
    enum Mode: Equatable { case walk, idle, hop, cheer, peek, startle, held, typing }   // held＝腳離地（抓著、在飛）；typing＝跟著你打字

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
    var arriving = true                 // 剛從島裡走出來：整隻出來以前淡淡的（WalkingLayer.seen）
    var held = false                    // 被滑鼠抓著拖：腳離地、不自己走
    // 抓著、甩出去、倒下、滑行（Carry.swift 在算）
    var dy: CGFloat = 0                 // 離站的位置多遠（往下為正）
    var vx: CGFloat = 0, vy: CGFloat = 0   // 抓著：手的速度（平滑過）；在飛：自己的速度
    var air = false                     // 放手了，還沒落地
    var ang = 0.0, angV = 0.0           // 掛在手下面晃、在空中傾：幾度（順時針為正）、每秒幾度
    var swing: Swing?
    var knockUntil = 0.0                // 倒著到什麼時候（0＝沒倒）
    var fall = 0.0, fallV = 0.0, fallSide = 1.0   // 倒了幾度、每秒幾度、往哪邊
    var slide: CGFloat = 0              // 沿著島邊滑的速度
    var thrown = false, dizzy = false   // 被丟出去的；落地會倒
    var flingDir = 1.0
    var whoaAt = -100.0, bumpAt = -100.0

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
            && a.dy == b.dy && a.ang == b.ang && a.fall == b.fall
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
                       sleeping: Bool = false, typing: Bool = false, look: CGFloat? = nil) -> Bool {
        if arriving, held || air || abs(x) >= inner - w { arriving = false }   // 整隻出來了（或被抓起來）：之後照常畫
        if held || air { mode = .held; goal = nil; return true }             // 被抓起來、放手還在飛：Carry.swift 在動它
        if knockUntil != 0 || slide != 0 { mode = .idle; goal = nil; return true }   // 倒著、在滑：不自己走
        if leaving { return !walk(to: 0, dt, fast: 1.5) }
        if startle > 0 {
            startle -= dt
            mode = .startle
            return true
        }
        // 你在打字（InputPulse）：走到島外面停下來，捧著小鍵盤跟著打，一下一顆；停手兩秒再走（Windows isle.js stepMate）
        if typing && !asleep {
            goal = nil
            if abs(x) < inner + 4 { _ = walk(to: side * (inner + 8), dt, fast: 1.6) } else { mode = .typing; fast = 1 }
            return true
        }
        if mode == .typing { startWalk() }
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
        case .idle:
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

extension Walker {
    mutating func hopFromEdge(_ side: CGFloat, distance: CGFloat) {
        arriving = false
        dir = side
        x = side * distance
        dy = 0
        goal = nil
        air = true
        vx = side * 140
        vy = -420
        thrown = false
        dizzy = false
        slide = 0
        knockUntil = 0
        fall = 0
        ang = 0
        angV = 0
    }
}
