import AppKit
import Carbon.HIToolbox
import ApplicationServices
import IOKit.ps
import SwiftUI
import UniformTypeIdentifiers
import Combine
import DeskCore

// IslandController 的島邊的小人：走路、頭上的話、跟著名單增減
extension IslandController {
    // 走一格；回傳滑鼠有沒有摸到島兩邊的電量、時間，還有指著哪一隻露在島外面的
    func stepWalkers(_ dt: Double, mouse p: CGPoint) -> (lobe: Bool, walker: String?) {
        state.crowd.mouse = p
        let gi = state.geo.seen, b = state.bunSize     // 島旁邊多一顆小泡泡（放音樂）時，當成島變寬了
        // 有程式在用麥克風時系統畫的島（約 111 點）比讀到的相機孔寬：停的位置照 112 算，才不會停在島邊被切一半；
        // 島兩邊還有電量、時間那兩塊，大家走到那兩塊外面才露出來
        let vis = max(gi.width, mic ? Self.micIsland : 0) / 2
        if abs(vis - state.crowd.half) > 0.5 { state.crowd.half = vis }
        let half = vis + Crowd.cover(gi)
        // 島突然變大（放音樂、開麥克風）：用沒平滑的島寬比，本來露在外面、現在被蓋到的嚇一跳被擠出去
        let raw = near.width / 2 + Crowd.cover(island)
        let jolt = lastRawHalf > 0 && raw - lastRawHalf > 7 ? lastRawHalf : nil
        lastRawHalf = raw
        let look: CGFloat? = p.y < gi.maxY + 90 && abs(p.x - gi.midX) < half + 260 ? p.x - gi.midX : nil   // 滑鼠在附近：停著的轉頭看
        // 走到螢幕邊邊為止（島不在正中間時，照比較近的那一邊）
        let edge = min(gi.midX, (panel?.frame.width ?? Self.size.width) - gi.midX)
        let far = { (inner: CGFloat, w: CGFloat) in max(inner + 40, edge - w / 2 - 6) }
        let wk = WalkingLayer.width(knight, bun: b), innerK = half + wk / 2 + 2
        if !Config.shared.matesOn, dragID != nil { dragID = nil }      // 夥伴關掉：島邊沒有人，抓著的先放下
        // 抓著的掛在滑鼠下面晃，放手飛出去、掉回島邊，甩得用力落地會倒、會滑（Carry.swift）
        let clock = CACurrentMediaTime()
        let panelSize = panel?.frame.size ?? Self.size
        var says: [(id: String, say: CarrySay)] = []
        let held = { (w: inout Walker, inner: CGFloat, width: CGFloat) in
            let grabbed = w.id == self.dragID
            if grabbed && !w.held { w.grab() } else if !grabbed && w.held {
                if let s = w.letGo(now: clock) { says.append((w.id, s)) }
            }
            guard w.carried else { return }
            let f = WalkingLayer.frame(w, island: gi, bun: b), h = f.height, rest = f.minY - w.dy      // 站著時頭頂在哪
            let box = CarryBox(left: -(gi.midX - width / 2), right: panelSize.width - gi.midX - width / 2,
                               low: panelSize.height - h - rest - 4, high: min(0, max(-h * 0.5, 1 - rest)), outer: far(inner, width))
            let hand = w.held ? CGPoint(x: p.x - gi.midX, y: p.y - Walker.hold - rest) : nil
            for s in w.carryStep(dt, hand: hand, box: box, now: clock) { says.append((w.id, s)) }
        }
        held(&knight, innerK, wk)
        if knight.dy == 0 { knight.clamp(far(innerK, wk)) }
        if let old = jolt { knight.jolt(old: old, new: raw, w: wk) }
        knight.busy = state.unity.compiling
        let quiet = (Config.shared.pomodoroQuiet ?? true) && state.pomodoro.phase == .focus   // 專注中：站著不亂跑
        _ = knight.step(dt, inner: innerK, outer: far(innerK, wk), w: wk, sleeping: state.art.resting(at: Date()) || quiet, look: look)
        syncMates()
        let dock = state.crowd.dockSide
        state.crowd.dockSide = 0
        var gone: [String] = []
        for i in mates.indices {
            let w = WalkingLayer.width(mates[i], bun: b), inner = half + w / 2 + 2
            if let old = jolt { mates[i].jolt(old: old, new: raw, w: w) }
            if mates[i].id == "mate:user", !mates[i].held, !mates[i].leaving {
                if dock != 0 {
                    mates[i].hopFromEdge(dock, distance: inner + 4)
                }
            }
            held(&mates[i], inner, w)
            if mates[i].dy == 0 { mates[i].clamp(far(inner, w)) }
            mates[i].busy = i == 0 && state.unity.compiling
            let typing = mates[i].id == "mate:user" && Config.shared.matesOn && InputPulse.shared.typing()
            if !mates[i].step(dt, inner: inner, outer: far(inner, w), w: w, sleeping: mates[i].asleep || quiet, typing: typing, look: look) { gone.append(mates[i].id) }
        }
        if !gone.isEmpty { mates.removeAll { gone.contains($0.id) } }
        var i = 0, slot = 0, removed = false
        while i < walkers.count {
            let w = WalkingLayer.width(walkers[i], bun: b), inner = half + w / 2 + 2
            if let old = jolt { walkers[i].jolt(old: old, new: raw, w: w) }
            held(&walkers[i], inner, w)
            if walkers[i].dy == 0 { walkers[i].clamp(far(inner, w)) }
            let waiting = walkers[i].state == .waiting && !walkers[i].leaving
            let hush = quiet && walkers[i].state == .working && !walkers[i].leaving   // 等你、做完的照樣跳（要讓你知道）
            let alive = walkers[i].step(dt, inner: inner, outer: far(inner, w), w: w, slot: waiting ? slot : 0, sleeping: hush, look: look)
            if waiting { slot += 1 }
            if alive { i += 1 } else { walkers.remove(at: i); removed = true }
        }
        if removed { syncWalkers() }      // 空出位子給還沒有小人的
        says += bumpWalkers(half: half, bun: b, now: clock)
        if let last = says.last { state.crowd.quip = Crowd.Quip(id: last.id, text: last.say.text, until: clock + last.say.seconds) }
        else if let q = state.crowd.quip, clock >= q.until { state.crowd.quip = nil }
        let all = walkers + (mates.isEmpty ? [knight] : mates.reversed())   // 小騎士（或你的 Deskmates 角色）畫在最前面
        // 卡片打開時大家都看不到：停在打開前的樣子（那一層自己會淡到看不見）
        if !(expanded && open.value > 0.3) { state.crowd.walkers = all }
        state.crowd.screen?.update()
        if state.battery != state.crowd.battery { state.crowd.battery = state.battery }
        guard !expanded, !orbOn, peel == nil else { return (false, nil) }
        let inRoom = !Config.shared.matesOn      // 夥伴關掉：大家淡掉了，抓不到
        // 摸到島兩邊的電量、時間
        let lobes = CGRect(x: gi.midX - half, y: gi.minY, width: half * 2, height: min(gi.height, 40))
        let lobe = gi.height <= 50 && lobes.contains(p) && !lobes.insetBy(dx: Crowd.lobe, dy: 0).contains(p)
        // 指著哪一隻：跟畫的位置同一套（WalkingLayer），畫在最前面的先算
        let hit = inRoom ? nil : all.reversed().first { w in
            WalkingLayer.seen(w, half: half, bun: b) >= 0.5 &&
                WalkingLayer.frame(w, island: gi, bun: b).insetBy(dx: -4, dy: -4).contains(p)
        }
        return (lobe, hit?.id)
    }

    /// 房間開著時，抓著的拖到房間視窗上（或拖到島這塊的下緣）：交給手上那層（CarryLayer），放在哪決定進房間還是回島上
    func carryOut(_ p: CGPoint) {
        guard let id = dragID, state.desk.roomInWindow, let panel, let i = mates.firstIndex(where: { $0.id == id }) else { return }
        guard RoomWindow.shared.contains(NSEvent.mouseLocation) || p.y > panel.frame.height - 24 else { return }
        let w = mates[i], actor = w.mateID
        guard let sheet = state.desk.sheet(for: actor) else { return }
        dragID = nil
        mates.remove(at: i)
        CarryLayer.shared.lift(actor, sheet: sheet, dir: w.dir, desk: state.desk, from: .island, swing: w.swing)
    }

    /// 開房間時要飛進去的那隻：從島邊站的地方起飛（島上馬上沒有他）。看不到（在島後面、島收著）時從島中間出來
    func takeOff(_ actor: String) -> (feet: CGPoint, dir: CGFloat)? {
        guard let panel else { return nil }
        let gi = state.geo.seen, b = state.bunSize
        if let i = mates.firstIndex(where: { $0.mateID == actor }) {
            let w = mates[i]
            mates.remove(at: i)
            if dragID == w.id { dragID = nil }
            let half = state.crowd.half + Crowd.cover(gi)
            if Config.shared.matesOn, !expanded, WalkingLayer.seen(w, half: half, bun: b) >= 0.5 {
                let f = WalkingLayer.frame(w, island: gi, bun: b)
                return (CGPoint(x: panel.frame.minX + f.midX, y: panel.frame.maxY - f.maxY), w.dir)
            }
        }
        guard gi.width > 0 else { return nil }
        return (CGPoint(x: panel.frame.minX + gi.midX, y: panel.frame.maxY - gi.maxY), 1)
    }

    /// 島的底邊中間在螢幕的哪（飛回來的人照這個排開）
    var islandFoot: CGPoint? {
        guard let panel, state.geo.seen.width > 0 else { return nil }
        let gi = state.geo.seen
        return CGPoint(x: panel.frame.minX + gi.midX, y: panel.frame.maxY - gi.maxY)
    }

    /// 關掉的視窗縮回哪裡（Tuck）：島露出來的那塊；浮球模式是球
    var homeRect: CGRect? {
        if orbOn { let b = orb.ball; return b.width > 0 ? b : nil }
        guard let panel, state.geo.seen.width > 0 else { return nil }
        let gi = state.geo.seen
        return CGRect(x: panel.frame.minX + gi.minX, y: panel.frame.maxY - gi.maxY, width: gi.width, height: gi.height)
    }

    /// 螢幕上一點離島（露出來的那塊）多遠，點；島收著、夥伴關掉時 nil（跟 landing 一樣）
    func islandDistance(_ p: CGPoint) -> CGFloat? {
        guard let panel, Config.shared.matesOn, !orbOn, !expanded, state.geo.seen.width > 0 else { return nil }
        let gi = state.geo.seen
        let r = CGRect(x: panel.frame.minX + gi.minX, y: panel.frame.maxY - gi.maxY, width: gi.width, height: gi.height)
        return hypot(max(r.minX - p.x, 0, p.x - r.maxX), max(r.minY - p.y, 0, p.y - r.maxY))
    }

    /// 從房間帶出來、在別的地方放手：落在島邊哪裡（x 離島中線，露在島外面；腳底在螢幕的哪）。島收著、夥伴關掉時 nil
    func landing(near g: CGPoint, width w: CGFloat) -> (x: CGFloat, feet: CGPoint)? {
        guard let panel, Config.shared.matesOn, !orbOn, !expanded else { return nil }
        let gi = state.geo.seen
        guard gi.width > 0 else { return nil }
        let inner = state.crowd.half + Crowd.cover(gi) + w / 2 + 2
        let edge = min(gi.midX, panel.frame.width - gi.midX)
        let far = max(inner + 40, edge - w / 2 - 6)
        var x = max(-far, min(far, g.x - (panel.frame.minX + gi.midX)))
        if abs(x) < inner { x = (x < 0 ? -1 : 1) * inner }
        return (x, CGPoint(x: panel.frame.minX + gi.midX + x, y: panel.frame.maxY - gi.maxY))
    }

    /// 那個角色下一次回到島的名單上時站在 x（不從島裡走出來）
    func land(_ actor: String, x: CGFloat) { landings[actor] = x }

    /// 抓著、在飛、在滑的撞到別人（Walker.collide）：看得到的那幾隻放在一起算，算完放回去
    private func bumpWalkers(half: CGFloat, bun: CGSize, now: Double) -> [(id: String, say: CarrySay)] {
        let solo = mates.isEmpty      // 有 Deskmates 的角色時小騎士不在場
        var all = (solo ? [knight] : []) + mates + walkers
        guard all.contains(where: { $0.held || $0.air || $0.slide != 0 }) else { return [] }
        var says: [(id: String, say: CarrySay)] = []
        for i in all.indices {
            says += Walker.collide(&all, at: i, dragID: dragID, now: now,
                                   shown: { WalkingLayer.shown($0, half: half, bun: bun) },
                                   size: { WalkingLayer.frame($0, island: .zero, bun: bun).size })
        }
        if solo { knight = all[0] }
        let m0 = solo ? 1 : 0
        mates = Array(all[m0..<(m0 + mates.count)])
        walkers = Array(all[(m0 + mates.count)...])
        return says
    }

    /// 卡片下面那排多高：照這一頁放的元素（有夥伴就高一點），編輯中下面多一排；房間分頁只剩一顆開視窗的按鈕
    var roomBody: CGFloat {
        if case .page = state.tab {
            let h = Element.height(state.page?.items ?? [])
            return h + (state.layoutUI.editing ? CardLayout.shelfGap + CardLayout.shelf : 0)
        }
        // 設定卡：固定側欄，右側內容可捲動
        if state.tab == .settings { return 280 }
        if state.tab == .route { return RouteView.height }
        guard state.desk.active, state.tab == .room else { return CardLayout.body }
        return RoomPage.height
    }

    /// 房間分頁開著：一秒抓 6 張畫面；離開就收工
    func roomTick() {
        let now = expanded && state.tab == .room && state.desk.active
        if now != inRoom {
            inRoom = now
            if !now { state.desk.leaveRoom() }
        }
        guard now else { return }
        if ticks % 5 == 0 { state.desk.readRoomFrame() }
        if ticks % 30 == 0 { state.desk.buildOp("state") }   // 金幣、在 Deskmates 那邊開始蓋的，每秒對一次
    }

    // AI 頭上的泡泡：誰開始做新的事（換工具、換檔案、收到指令、做完、出錯）就說 3.5 秒；
    // 一次只一隻，最新的那隻說；沒人有新的事時，在等你的那隻一直說
    // 還在島後面的先不算新的（走出來才說，不然 3.5 秒過了還沒露臉）
    func updateTalk(_ list: [MateInfo]) {
        let now = Date(), half = max(state.geo.seen.width, mic ? Self.micIsland : 0) / 2 + Crowd.cover(state.geo.seen)
        var fresh: Crowd.Talk?, waiting: Crowd.Talk?
        var alive = Set<String>()
        for m in list where m.ai && m.state != "leaving" {
            alive.insert(m.id)
            guard let w = mates.first(where: { $0.mateID == m.id }), WalkingLayer.shown(w, half: half, bun: state.bunSize) else { continue }
            let line = Self.aiLine(m)
            guard !line.isEmpty else { aiLines[m.id] = nil; continue }
            let t = Crowd.Talk(id: "mate:\(m.id)", text: Crowd.caption(line))
            if m.state == "wait" && waiting == nil { waiting = t }
            if aiLines[m.id] != line { fresh = t; aiLines[m.id] = line }
        }
        aiLines = aiLines.filter { alive.contains($0.key) }
        var next = state.crowd.talk
        if let f = fresh {
            next = f
            talkUntil = now.addingTimeInterval(3.5)
        } else if let cur = next, now < talkUntil, alive.contains(String(cur.id.dropFirst(5))) {
            // 還在說（工具一下就做完、狀態換回「想」也說滿 3.5 秒）
        } else {
            next = waiting
        }
        if next != state.crowd.talk { state.crowd.talk = next }
    }

    /// 這隻 AI 現在要說的那句（空＝沒什麼好說）
    static func aiLine(_ m: MateInfo) -> String {
        let s: String
        if !m.say.isEmpty { s = m.say }
        else {
            switch m.state {
            case "wait": s = "🔔 " + (m.label.isEmpty ? L("在等你", "Waiting for you") : L("等你允許：", "Needs your OK: ") + doing(m.label))
            case "work": s = m.label.isEmpty ? "" : "\(m.icon) \(doing(m.label))"
            case "done": s = L("✅ 做完了", "✅ Done")
            default: s = ""
            }
        }
        return s
    }

    /// 「Edit · Island.swift」→「改 Island.swift」
    static func doing(_ label: String) -> String {
        let parts = label.components(separatedBy: " · ")
        let tool = parts[0], detail = parts.dropFirst().joined(separator: " · ")
        let verb: String
        switch tool {
        case "Edit", "Write", "MultiEdit", "NotebookEdit": verb = L("改", "Editing")
        case "Read", "NotebookRead": verb = L("看", "Reading")
        case "Grep", "Glob", "LS", "ToolSearch": verb = L("找", "Searching")
        case "Bash", "PowerShell": verb = L("跑", "Running")
        case "WebFetch", "WebSearch": verb = L("查", "Looking up")
        case "Agent", "Task": verb = L("派小幫手", "Delegating")
        case "TodoWrite": verb = L("排待辦", "Planning")
        case "AskUserQuestion": verb = L("問你", "Asking you")
        default: verb = tool
        }
        return detail.isEmpty ? verb : "\(verb) \(detail)"
    }

    // Deskmates 開動態島模式：名單上每個角色一隻（新的從島裡走出來），關掉就換回小騎士。
    // 你離開電腦（sleep）走到島外站著睡；做完事（done）、在等你（wait）跳一下
    func syncMates() {
        let desk = state.desk
        if desk.active {                      // Deskmates 管全部：Claude、GPT、Gemini 的小騎士走回島裡
            for i in walkers.indices where !walkers[i].leaving { walkers[i].leaving = true }
        }
        let list = desk.active ? desk.mates.filter { desk.sheets[$0.id] != nil && !desk.carried($0.id) } : []
        updateTalk(list)
        guard !list.isEmpty || !mates.isEmpty else { return }
        var next: [Walker] = []
        for m in list {
            let had = mates.first { $0.mateID == m.id }
            if had == nil && m.state == "leaving" { continue }    // 已經走回島裡了，Deskmates 還在等它下班
            var w = had ?? Walker(id: "mate:\(m.id)", kind: .mate, state: .working, since: Date())
            if had == nil, let x = landings.removeValue(forKey: m.id) { w.x = x; w.arriving = false }   // 從房間帶回來的：落在放手那邊，不從島裡走出來
            guard let f = desk.sheets[m.id]?.figure else { continue }
            w.fig = CGSize(width: f.width + 2, height: f.height + 1)
            w.ai = m.ai
            w.asleep = m.state == "sleep"
            if m.state == "leaving" { w.leaving = true } else {
                if w.leaving { w.arriving = true }      // 走回去一半又不走了：從島裡淡出來
                w.leaving = false
                let s: ClaudeState = m.state == "wait" ? .waiting : m.state == "done" ? .done : .working
                if s != w.state { w.set(s, since: Date()) }
            }
            next.append(w)
        }
        for var old in mates where !list.contains(where: { $0.id == old.mateID }) && !desk.carried(old.mateID) {   // 不在名單上了：走回島裡（被帶走的馬上沒有）
            old.leaving = true
            next.append(old)
        }
        mates = next
    }

    // Claude session、GPT／Gemini 清單變了：新的從島裡走出來，換狀態的換動作；
    // Claude 結束的走回島裡，GPT／Gemini 跑完的舉手跳、坐一下再走回去。最多 maxWalkers 隻，排名變動不會趕走在跑的
    func syncWalkers() {
        guard !state.desk.active else { return }    // Deskmates 管全部（syncMates 把它們送回島裡）
        let sids = Set(state.sessions.map(\.id))
        for i in walkers.indices {
            switch walkers[i].kind {
            case .claude:
                walkers[i].leaving = !sids.contains(walkers[i].id)   // 先標走掉的，名額才算得對
            case .gpt, .gemini:
                if agents.contains(walkers[i].kind) {
                    if walkers[i].state != .working || walkers[i].leaving {   // 又跑起來了：回去工作
                        if walkers[i].leaving { walkers[i].arriving = true }
                        walkers[i].leaving = false
                        walkers[i].set(.working, since: Date())
                    }
                } else if walkers[i].state == .working {
                    walkers[i].set(.done, since: Date())                    // 跑完了：舉手跳、坐一下、走回去
                }
            case .knight, .mate:
                break
            }
        }
        let room = { self.walkers.filter { !$0.leaving }.count < Self.maxWalkers }
        for c in state.sessions {
            if let i = walkers.firstIndex(where: { $0.id == c.id }) {
                walkers[i].set(c.state, since: c.since)
            } else if room() {
                walkers.append(Walker(id: c.id, kind: .claude, state: c.state, since: c.since))
            }
        }
        for k in [Walker.Kind.gpt, .gemini] where agents.contains(k) && !walkers.contains(where: { $0.kind == k }) {
            walkers.append(Walker(id: k == .gpt ? "gpt" : "gemini", kind: k, state: .working, since: Date()))   // GPT、Gemini 一定有位子
        }
    }
}
