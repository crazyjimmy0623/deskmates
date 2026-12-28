import AppKit
import DeskArt
import DeskCore
import SwiftUI

// 島上的角色和房子（原本的 Deskmates 搬進來了：DeskCore 算、DeskArt 畫，存檔還是 Deskmates 那份）：
// 你、居民、每個 Claude／GPT／Gemini 都在島兩邊走；卡片的「房間」「夥伴」分頁在卡片裡畫（RoomStage.swift、Mates.swift）。
// 像素一律一格＝1 點（螢幕 2 個像素），跟島上那隻同一個格子。
// 舊的 Deskmates 還開著時不搶存檔和 47321：島邊先沒有人，它關了才接手。

// 一個角色的圖：一排一個動作（rest 呼吸、walk 走路、sleep 睡覺、done 開心、wait 等），每格 w×h 像素＝w×h 點
struct MateSheet {
    struct Pose { let row: Int; let frames: Int; let ms: Double }
    let look: String
    let size: CGSize            // 一格多大（點）
    let figure: CGRect          // 站著那格裡身體佔的範圍（點）：腳底、寬度、身體中線照這個對
    let poses: [String: Pose]
    private let cells: [String: [NSImage]]
    private final class Playback {
        var pose = ""
        var start = 0.0
    }
    private let playback = Playback()
    private var motion: ImportedMotion?
    func has(_ key: String) -> Bool { motion?.clip(key) != nil }

    // 看得到的像素的範圍
    private static func bounds(_ rep: NSBitmapImageRep, y0: Int, w: Int, h: Int) -> CGRect {
        var minX = w, minY = h, maxX = -1, maxY = -1
        for y in 0..<h {
            for x in 0..<w where (rep.colorAt(x: x, y: y0 + y)?.alphaComponent ?? 0) > 0.1 {
                minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
            }
        }
        guard maxX >= 0 else { return CGRect(x: 0, y: 0, width: w, height: h) }
        return CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1)
    }

    /// 島自己畫的動作圖（DeskCore 的 Cast.sheet）
    init?(cg: CGImage, look: String, cell w: Int, _ h: Int, poses list: [(pose: String, frames: Int, ms: Double)], actor: ActorView? = nil) {
        self.look = look
        let cell = CGSize(width: w, height: h)
        size = cell
        var poses: [String: Pose] = [:], cells: [String: [NSImage]] = [:]
        for (row, p) in list.enumerated() {
            poses[p.pose] = Pose(row: row, frames: p.frames, ms: p.ms)
            cells[p.pose] = (0..<p.frames).compactMap { f in
                cg.cropping(to: CGRect(x: f * w, y: row * h, width: w, height: h)).map { NSImage(cgImage: $0, size: cell) }
            }
        }
        if let a = actor, let imported = Sprites.imported(a.skin) {
            motion = imported
            for key in imported.clips.keys {
                guard let clip = imported.clip(key) else { continue }
                let images = clip.frames.indices.compactMap { i -> NSImage? in
                    guard let frame = Cast.characterImage(a.skin, accessory: a.accessory, prop: false, pose: key, frame: 10000 + i, col: .hue(a.hue)) else { return nil }
                    return NSImage(cgImage: frame, size: cell)
                }
                if images.count == clip.frames.count { cells[key] = images }
            }
        }
        guard cells["rest"]?.isEmpty == false else { return nil }
        figure = Self.bounds(NSBitmapImageRep(cgImage: cg), y0: 0, w: w, h: h)
        self.poses = poses
        self.cells = cells
    }

    /// 那個動作的第幾格（跟著你按的次數換格，不照時間）
    func frame(_ pose: String, index: Int) -> NSImage {
        let name = cells[pose]?.isEmpty == false ? pose : "rest"
        let list = cells[name]!
        return list[((index % list.count) + list.count) % list.count]
    }

    func frame(_ pose: String, at t: Double) -> NSImage {
        let name = cells[pose]?.isEmpty == false ? pose : "rest"
        let list = cells[name]!, ms = poses[name]?.ms ?? 200
        if playback.pose != name { playback.pose = name; playback.start = t }
        if let clip = motion?.clip(name), clip.frames.count == list.count {
            return list[clip.index(Int((t - playback.start) * 1000))]
        }
        return list[Int(t * 1000 / ms) % list.count]
    }
}

struct MateInfo: Equatable {
    let id: String
    let kind: String        // user | resident | ai
    let name: String
    let state: String       // idle | think | work | wait | done | sleep | leaving
    let say: String
    let look: String
    let label: String       // 現在在做什麼（工具 · 檔案；等你時是在等什麼）
    let icon: String        // 那件事的小圖（emoji）
    var ai: Bool { kind == "ai" }
}

final class DeskmatesLink: ObservableObject {
    @Published private(set) var active = false        // 引擎接手了（舊的 Deskmates 開著時是 false）
    @Published private(set) var mates: [MateInfo] = []         // 在島邊的
    @Published private(set) var everyone: [MateInfo] = []      // 所有人，在房間的也算（時間旁邊的那位、誰在等你）
    @Published private(set) var build: BuildState?            // 蓋房子：在蓋嗎、手上拿什麼、有哪些零件
    @Published private(set) var roomSize: CGSize?             // 房子的畫面多大（點）
    private(set) var roomZoom = 2                              // 引擎照那個空間畫一格幾個螢幕像素（最多 4；RoomWindow 再整格放大）
    // 房子開在自己的視窗裡（RoomWindow.swift）。開著時放進房間的人才在房間：打開時他們從島上飛進去，
    // 關掉時從房間飛回島上（CarryLayer；關的那一下在 RoomWindow.close 先叫，房子的畫面還在）
    @Published var roomInWindow = false {
        didSet {
            guard roomInWindow != oldValue else { return }
            if roomInWindow { CarryLayer.shared.roomOpening(self) } else { engine?.roomOpen = false }
        }
    }
    let roomPlayer = RoomPlayer()           // 房子的畫面（RoomStage.swift），不經 Published，島不會跟著重畫
    let roomThumbs = RoomThumbs()
    let roomCamera = RoomCamera()
    private var castSynced = Date.distantPast
    @Published private(set) var collection: DeskCollection?   // 夥伴分頁：有什麼、誰穿什麼、金幣、成就（Mates.swift）
    /// 時鐘下面那一行和頭上的禮物記號：等級、到下一級多少、下一站叫什麼、有幾個升級禮物沒領
    struct Growth: Equatable {
        let level: Int; let fill: Double; let left: Int; let next: String?; let gifts: Int
        let coins: Int
        /// 今日獎勵到哪了（點，滿是 Catalog.bonusPoints）：金幣外面那一圈
        let bonus: Int
        /// 地現在最大幾格寬；下一次變大是幾級、變多大（到頂了是 nil）
        let land: Int; let landAt: Int?; let landTo: Int?
    }
    @Published private(set) var growth: Growth?
    let gains = Gains()
    let critters = Critters()
    private(set) var sheets: [String: MateSheet] = [:]   // 角色 id → 圖（走路那層每格都重畫，不用 Published）
    private var viewSent: CGSize?
    private var dprSent: CGFloat = 0
    private var hookSessions: [String: ClaudeSession] = [:]
    private var sentAgents: Set<String> = []
    private var agentRun: [String: Int] = [:]   // 每跑一次加一：舊的「20 秒後下班」不會趕走新的那次
    private var retired: [String: Date] = [:]   // 剛離開名單的角色：圖再留 180 秒，走回島裡那段才畫得出來

    private var checking = false
    private var checked = Date.distantPast

    /// 島自己的引擎（還沒接手是 nil）
    static private(set) var engine: Desk?
    var engine: Desk? { Self.engine }

    /// 設定檔的 name＝你在房間裡的名字（引擎拿到存檔之後才寫得進去）
    static func applyName(_ name: String?) {
        guard let d = engine, d.server.bound else { return }
        let name = name?.trimmingCharacters(in: .whitespaces) ?? ""
        let want = name.isEmpty ? "你" : name           // 清掉名字＝回到預設的「你」（跟 Windows 一樣），另一台也跟著清
        // 一樣就不寫（同步來的長名字不會被切成 12 字寫回去）
        if d.store.settings["userName"].string != want {
            if name.isEmpty { d.store.updateSettings(["userName": .string(want)]) } else { d.cast.setUserName(name) }
        }
        UserDefaults.standard.set(name, forKey: nameKey)
    }
    /// 上次跟存檔對好時，這台設定裡的名字（app 關著時改了 config.json，下次接手就照這台的）
    private static let nameKey = "name.synced"

    /// 接手時對名字：這台關著時改過 config.json 的名字＝照這台的寫進存檔；
    /// 不然照存檔（可能是另一台改的、同步過來的），這台的設定跟著改。從沒對過、存檔還是預設的「你」：這台取過名字就用這台的
    private static func adoptName(_ d: Desk) {
        let s = d.store.settings["userName"].string ?? "", stored = s == "你" ? "" : s
        let local = Config.shared.name ?? "", last = UserDefaults.standard.string(forKey: nameKey)
        if let last, local != last { applyName(local) }
        else if last == nil, stored.isEmpty { applyName(local) }
        else if stored != local { ConfigStore.shared.update { $0.name = stored.isEmpty ? nil : stored } }
        UserDefaults.standard.set(Config.shared.name ?? "", forKey: nameKey)
    }

    /// 存檔裡的名字被同步改掉了：這台的設定跟著（設定卡的名字欄位看的是設定）。
    /// 只看「變了」：第一次讀只記下來（接手時 adoptName 已經對過）；變回「你」＝另一台清掉了名字
    private var nameSeen: String?
    private func readName(_ d: Desk) {
        guard adopted, d.server.bound, let n = d.store.settings["userName"].string, n != nameSeen else { return }
        let first = nameSeen == nil
        nameSeen = n
        guard !first else { return }
        let want: String? = n.isEmpty || n == "你" ? nil : n
        if want != Config.shared.name { ConfigStore.shared.update { $0.name = want } }
    }

    /// engine：給檢查用的、已經建好的引擎（存檔的複本），不開伺服器
    init(engine given: Desk? = nil) {
        roomPlayer.busy = { [weak self] in self?.roomCamera.carrying != nil || self?.build?.editing == true }
        // 房子裡抓著的拖出視窗：交給手上那層，放在哪決定還在房間還是回島上
        roomCamera.onCarryOut = { [weak self] id in
            guard let self else { return }
            CarryLayer.shared.lift(id, sheet: self.sheet(for: id), dir: 1, desk: self, from: .room)
        }
        if let d = given {
            Self.engine = d
            d.onChange = { [weak self] in self?.read() }
            return
        }
        tryStart()
    }

    /// 舊的 Deskmates 沒在 47321 回答才接手（問它在背景問，主執行緒不等）；開著就 5 秒後再看
    private func tryStart() {
        guard Self.engine == nil, !checking, Date().timeIntervalSince(checked) > 5 else { return }
        checking = true
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let busy = Desk.deskmatesRunning()
            DispatchQueue.main.async {
                guard let self else { return }
                self.checking = false
                self.checked = Date()
                guard !busy, Self.engine == nil else { return }
                let d = Desk()
                Self.engine = d
                d.onChange = { [weak self] in self?.read() }
                // 升級、成就、簽到、新角色、同步換存檔：島打開說一聲。
                // 伺服器拿到 47321 才算真的接手；之前說的先留著（舊 Deskmates 回來接手時就丟掉，那些沒存進存檔）
                var live = false, held: [String] = []
                func post(_ t: String) { NotificationCenter.default.post(name: .deskToast, object: t) }
                d.onToast = { [weak d] text in
                    DispatchQueue.main.async {
                        guard let d, Self.engine === d else { return }
                        if live { post(text) } else { held.append(text) }
                    }
                }
                // bug、包裹（夥伴關掉時不來）：島邊、房間畫；bug 那隻在房間裡停下來打；幽浮從房間上面飛過去
                d.fx.on = { Config.shared.matesOn }
                d.fx.onEvent = { [weak self, weak d] e in
                    DispatchQueue.main.async {
                        guard let self, let d, Self.engine === d else { return }
                        self.critters.take(e)
                        if case let .bug(_, actor, until) = e { d.room.fight(actor, until: until) }
                        if case .ufo = e { d.room.ufo() }
                    }
                }
                // 賺到了：那一隻頭上冒出來（島邊、房間）
                d.progress.onCoins = { [weak self, weak d] actor, coins, xp, source in
                    DispatchQueue.main.async {
                        guard let self, let d, Self.engine === d, live else { return }
                        self.gains.add(actor: actor ?? "user", coins: coins, xp: xp, source: source)
                    }
                }
                // 47321 還沒拿到（Deskmates 剛關，舊連線還佔著半分鐘）：伺服器自己一直重試；
                // 這段時間 Deskmates 又開起來回答了，就放手、不寫存檔，5 秒後再看
                var ready = false
                d.server.onState = { [weak self, weak d] up in
                    guard up else { return }
                    ready = true
                    DispatchQueue.main.async {
                        guard let d, Self.engine === d, !live, d.server.bound else { return }
                        self?.adoptLocalPomodoro(d)     // 番茄鐘先：名字寫進存檔時會讀一次分鐘數，那時還沒搬就被 25／5 蓋掉了
                        Self.adoptName(d)
                        self?.adopted = true
                        self?.read()
                        live = true
                        held.forEach(post)
                        held = []
                    }
                }
                d.start()
                func watch() {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
                        guard !ready, Self.engine === d else { return }
                        DispatchQueue.global(qos: .utility).async {
                            let other = Desk.deskmatesRunning()
                            DispatchQueue.main.async {
                                guard !ready, Self.engine === d else { return }
                                // 回答的可能是我們自己剛綁好的伺服器（.ready 還沒傳到主執行緒）
                                guard other, !d.server.bound else { return watch() }
                                d.abandon()
                                Self.engine = nil
                                self?.drop()
                            }
                        }
                    }
                }
                watch()
                Self.saveOnQuit()
                self.read()
            }
        }
    }

    private var projectsSeen: [String] = []

    private func drop() {
        checked = Date()
        sheets = [:]
        retired = [:]
        if active { active = false }
        if !mates.isEmpty { mates = [] }
        if !everyone.isEmpty { everyone = [] }
        if collection != nil { collection = nil }
        if growth != nil { growth = nil }
        if build != nil { build = nil }
        adopted = false; pomodoroSeen = nil; nameSeen = nil
    }

    /// 結束（選單的結束、登出、launchctl 送的 SIGTERM）前把還沒寫的房子和存檔寫完
    static func stopForMaintenance() {
        guard let current = engine else { return }
        current.sync.leave()
        current.stop()
        current.store.freeze()
        engine = nil
    }

    private static var termSource: DispatchSourceSignal?
    private static func saveOnQuit() {
        guard termSource == nil else { return }
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { _ in engine?.stop() }
        signal(SIGTERM, SIG_IGN)
        let src = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        src.setEventHandler { engine?.stop(); exit(0) }
        src.resume()
        termSource = src
    }

    /// 名單和角色圖：本機算，不用等
    private func localRead(_ d: Desk) {
        // Pictures for the whole cast (one carried out of the room needs one too); the island's list is
        // only the ones on the island (Desk.onIsland: not in the room, not in your hand)
        let list = d.cast.islandMates()
        var fresh: [String: MateSheet] = [:]
        var everyone: [MateInfo] = []
        for a in list {
            let look = d.cast.lookKey(a)
            everyone.append(MateInfo(id: a.id, kind: a.kind, name: a.name, state: a.state, say: a.say ?? "", look: look, label: a.label, icon: a.icon))
            if let s = sheets[a.id], s.look == look { fresh[a.id] = s; continue }
            if let cg = d.cast.sheet(a), let s = MateSheet(cg: cg, look: look, cell: Sprites.W * 2, Sprites.H * 2, poses: Cast.islandPoses, actor: a) { fresh[a.id] = s }
        }
        let ids = Set(list.map(\.id))
        for (id, s) in sheets where !ids.contains(id) {
            if retired[id] == nil { retired[id] = Date() }
            if Date().timeIntervalSince(retired[id]!) < 180 { fresh[id] = s }   // 島邊可以走到螢幕邊邊，走回島裡要比較久
        }
        retired = retired.filter { fresh[$0.key] != nil && !ids.contains($0.key) }
        sheets = fresh
        if !active { active = true }
        if self.everyone != everyone { self.everyone = everyone }
        let mates = everyone.filter { d.onIsland($0.id) }
        if self.mates != mates { self.mates = mates }
        // 夥伴分頁比引擎早開：補上，不會一直「讀取中」；來了新專案的 AI，換裝頁也多一個可以換的
        let projects = d.cast.projectNames()
        if collection == nil || projects != projectsSeen { projectsSeen = projects; localCollection(d) }
        readGrowth(d)
        readPomodoro(d)
        readName(d)
        gains.setFill(Config.shared.matesOn ? d.earnFill : nil)
    }

    // ---- 番茄鐘幾分：存檔的 settings.pomodoro（跟著同步） ----

    private var adopted = false     // 接手時番茄鐘、名字都對過了（之前同步先觸發的讀取不算，不然還沒搬就被存檔的預設值蓋掉）
    var onPomodoro: (Int, Int) -> Void = { _, _ in }    // 存檔裡的分鐘數變了：島上的番茄鐘跟著改
    private var pomodoroSeen: [Int]?

    /// 引擎真的接手了（拿到 47321）才讀：之前讀到的可能是舊 Deskmates 回來前的那份
    private func readPomodoro(_ d: Desk) {
        guard adopted, d.server.bound else { return }
        let p = d.store.settings["pomodoro"]
        guard let f = p["focus"].int, let r = p["break"].int, f > 0, r > 0, [f, r] != pomodoroSeen else { return }
        pomodoroSeen = [f, r]
        onPomodoro(f, r)
    }

    /// 你在島上選了幾分
    func savePomodoro(focus: Int, rest: Int) {
        guard let d = Self.engine, d.server.bound, pomodoroSeen != nil, [focus, rest] != pomodoroSeen else { return }   // 還沒讀過存檔的不寫（不然另一格會用這台的舊值蓋掉）
        pomodoroSeen = [focus, rest]
        d.store.updateSettings(["pomodoro": .object(["focus": .number(Double(focus)), "break": .number(Double(rest))])])
    }

    /// 以前 Mac 只記在這台：第一次接手時，存檔還是預設的 25／5、這台選過別的，就把這台的寫進存檔（只做一次）
    private func adoptLocalPomodoro(_ d: Desk) {
        let ud = UserDefaults.standard
        guard !ud.bool(forKey: "pomodoro.synced") else { return }
        ud.set(true, forKey: "pomodoro.synced")
        let f = ud.object(forKey: "pomodoro.focus") as? Int ?? 25, r = ud.object(forKey: "pomodoro.rest") as? Int ?? 5
        let p = d.store.settings["pomodoro"]
        guard p["focus"].int == 25, p["break"].int == 5, f != 25 || r != 5 else { return }
        d.store.updateSettings(["pomodoro": .object(["focus": .number(Double(f)), "break": .number(Double(r))])])
    }

    private func localCollection(_ d: Desk) {
        guard let data = try? d.cast.collection().data(pretty: false), let c = try? JSONDecoder().decode(DeskCollection.self, from: data) else { return }
        // 第一次讀到：招募陣容的小圖先在背景畫好（夥伴分頁第一次打開就是全的，不會一張張冒出來）
        if collection == nil { DeskIcons.shared.warm(MatesView.pool(c).map(\.id)) }
        if c != collection { collection = c }
        readGrowth(d)
    }

    private func readGrowth(_ d: Desk) {
        let s = d.progress.snapshot()
        let span = s.levelCeil - s.levelFloor, got = s.xp - s.levelFloor
        let next = Catalog.stages.first { $0.level > s.open }.map { Words.name($0.name) }
        let grow = Catalog.stages.first { ($0.land ?? 0) > s.landMax }
        let g = Growth(level: s.level, fill: span > 0 ? got / span : 1, left: Int(max(0, (span - got).rounded(.up))), next: next, gifts: s.gifts.count,
                       coins: s.coins, bonus: s.bonus, land: s.landMax, landAt: grow?.level, landTo: grow?.land)
        if g != growth { growth = g }
    }

    /// 房子的時間和天氣（引擎的設定 timeOfDay／weather）：跟著時鐘或固定白天、傍晚、夜晚；隨季節或固定晴、雨、雪、櫻花、落葉
    var roomSky: (time: String, weather: String) {
        (engine?.store.settings["timeOfDay"].string ?? "clock", engine?.store.settings["weather"].string ?? "auto")
    }

    func setRoomSky(time: String? = nil, weather: String? = nil) {
        var patch: [String: JSON] = [:]
        if let time { patch["timeOfDay"] = .string(time) }
        if let weather { patch["weather"] = .string(weather) }
        guard let d = engine, !patch.isEmpty else { return }
        objectWillChange.send()      // 選單的勾跟著換
        d.store.updateSettings(patch)
    }

    /// 打開一個包裹（點了島邊、房間裡的）：金幣從那隻頭上冒出來。房間裡有的話：那裡噴出紙箱和金色的碎屑，
    /// 金幣從箱子跳到左上的金幣，數字從原本的滾到新的（Critters.opened；Windows room.js chest-open、window.js coinsUp）
    func openParcel(_ id: String) {
        guard let d = engine else { return }
        let before = growth?.coins
        let p = critters.parcels.first { $0.id == id }
        guard let coins = d.fx.openChest(id) else { return }
        readGrowth(d)
        guard let p, let at = p.room else { return }
        if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { d.room.parcelPop(x: at.x, y: at.y + 2, near: p.actor) }
        let to = growth?.coins ?? (before ?? 0) + coins
        critters.opening(id, coins: coins, from: before.map { min($0, to) } ?? max(0, to - coins), to: to)
    }

    /// 這個角色的圖（島上那份；房間裡多出來、島上沒位子的 AI 現在畫一份）
    func sheet(for id: String) -> MateSheet? {
        if let s = sheets[id] { return s }
        guard let d = engine, let a = d.actors.list().first(where: { $0.id == id }), let cg = d.cast.sheet(a),
              let s = MateSheet(cg: cg, look: d.cast.lookKey(a), cell: Sprites.W * 2, Sprites.H * 2, poses: Cast.islandPoses, actor: a) else { return nil }
        sheets[id] = s
        return s
    }

    /// 島和房間之間：抓起來帶出去了（兩邊都不在）、放下了（進房間或回島上）
    func carried(_ id: String) -> Bool { engine?.carried.contains(id) == true }
    func lift(_ id: String) { engine?.lift([id]) }
    func place(_ id: String, inRoom: Bool) { engine?.place(id, inRoom: inRoom) }

    /// 讀名單（平常每 2 秒，房間開著時更常，抽屜一開卡片馬上跟著長）；角色換了樣子才重抓圖
    func read() {
        guard let d = engine else { return tryStart() }
        localRead(d)
    }

    // ---- 房間分頁：房子的即時畫面、蓋房子（RoomStage.swift） ----

    /// 給房子多大的地方（房子照這個縮放）；變了才重算
    /// done：房子照這個空間算出來多大（點）。空間沒變就不再問引擎：上一次還在算就等它，算完了回它的答案。
    /// force：空間沒變也重算（房子自己變大變小了：換地、蓋藍圖）
    func fitRoom(maxW: CGFloat, maxH: CGFloat, dpr: CGFloat, force: Bool = false, done: ((CGSize) -> Void)? = nil) {
        let v = CGSize(width: maxW.rounded(), height: maxH.rounded())
        guard force || v != viewSent || dpr != dprSent, let d = engine else {
            if fitAsked != fitDone { if let done { fitWaiters.append(done) } } else if let s = roomSize { done?(s) }
            return
        }
        viewSent = v
        dprSent = dpr
        fitAsked += 1
        let mine = fitAsked
        if let done { fitWaiters.append(done) }
        d.room.fit(maxW: Double(v.width), maxH: Double(v.height), dpr: Double(dpr)) { [weak self] w, h, z in
            guard let self, mine == self.fitAsked else { return }      // 後面又問了一次：等那一次的答案
            self.fitDone = mine
            self.roomZoom = max(1, z)
            let s = CGSize(width: CGFloat(w) / dpr, height: CGFloat(h) / dpr)
            if self.roomSize != s { self.roomSize = s }
            let waiting = self.fitWaiters
            self.fitWaiters = []
            waiting.forEach { $0(s) }
        }
    }
    private var fitAsked = 0, fitDone = 0
    private var fitWaiters: [(CGSize) -> Void] = []

    /// 房間分頁還開著（畫面自己一直在畫）；角色名單一秒對一次，泡泡時間到了也要收
    func readRoomFrame() {
        guard let d = engine else { return }
        roomPlayer.beat()
        // 抓著角色但滑鼠已經放開了（拖曳被系統中斷，沒收到結束）：讓他掉下來
        if roomCamera.carrying != nil, NSEvent.pressedMouseButtons & 1 == 0 { roomCamera.carrying = nil; d.room.letGo() }
        if Date().timeIntervalSince(castSynced) > 1 { castSynced = Date(); d.syncRoom() }
    }

    /// 蓋房子的按鈕和點房子：edit、pick、flip、erase、click、hover、leave、land、plan、state。
    /// 直接叫 RoomEngine（在它自己的佇列上，照順序做），回來的狀態換成 BuildState
    func buildOp(_ op: String, _ extra: [String: Any] = [:]) {
        guard let d = engine else { return }
        func num(_ k: String) -> Double? {
            switch extra[k] {
            case let v as Double: return v
            case let v as CGFloat: return Double(v)
            case let v as Int: return Double(v)
            default: return nil
            }
        }
        let on = extra["on"] as? Bool ?? false
        let step: (RoomEngine) -> RoomBuildState
        switch op {
        case "edit": if on { editOff = false }; step = { $0.edit(on) }
        case "pick": let t = extra["type"] as? String ?? ""; step = { $0.pick(t) }
        case "flip": step = { $0.flip() }
        case "erase": step = { $0.erase(on) }
        case "block": let k = extra["kind"] as? String ?? "block", id = extra["id"] as? String ?? ""; step = { $0.block(k, id) }
        case "paint": let k = extra["key"] as? String ?? "floor", id = extra["id"] as? String ?? ""; step = { $0.paintStyle(k, id) }
        case "shelf": let id = extra["id"] as? String ?? "furniture"; step = { $0.shelf(id) }
        case "click":
            let x = num("x") ?? -1, y = num("y") ?? -1, button = Int(num("button") ?? 0), shift = extra["shift"] as? Bool ?? false
            step = { $0.click(x, y, button: button, shift: shift) }
        case "hover":
            let x = num("x") ?? -1, y = num("y") ?? -1, shift = extra["shift"] as? Bool ?? false
            step = { $0.hover(x, y, shift: shift) }
        case "leave": step = { $0.leave() }
        case "plan":
            let id = extra["id"] as? String ?? "", pay = num("pay").map { Int($0) }, dry = extra["dry"] as? Bool ?? false
            step = { $0.plan(id, pay: pay, dry: dry) }
        default: step = { $0.state() }
        }
        d.room.build(step) { [weak self] s in self?.takeBuild(s) }
    }

    /// 滑鼠在房子上移動：半透明的家具跟著跑（只留最新的位置）
    func buildHover(x: CGFloat, y: CGFloat, shift: Bool = false) {
        guard build?.editing == true, let d = engine else { return }
        d.room.hover(Double(x), Double(y), shift: shift) { [weak self] s in self?.takeBuild(s) }
    }

    func buildLeave() {
        guard build?.editing == true, let d = engine else { return }
        d.room.leave { [weak self] s in self?.takeBuild(s) }
    }

    private func takeBuild(_ s: RoomBuildState) {
        guard let data = try? JSONEncoder().encode(s), let b = try? JSONDecoder().decode(BuildState.self, from: data) else { return }
        // 關掉房子之後才回來的舊回話（還寫著在編輯）不算
        if editOff { if b.editing { return } else { editOff = false } }
        if b != build { build = b }
    }

    /// 離開房間分頁、卡片收起來（房子開在視窗時不關它）
    func leaveRoom() {
        guard !roomInWindow else { return }
        closeRoom()
    }

    /// 沒人在看房子了：停止蓋房子、畫面停下來
    func closeRoom() {
        viewSent = nil
        roomPlayer.leave()
        roomCamera.carrying = nil
        engine?.room.letGo()        // 抓到一半關掉：放回地上
        // 馬上當作沒在編輯（引擎晚一點才回話，島上那一格不能以為還在蓋又把視窗開回來）
        if let b = build, b.editing {
            build = BuildState(editing: false, mode: b.mode, tab: b.tab, tool: nil, coins: b.coins, shelves: b.shelves, house: b.house, note: nil, build: b.build)
        }
        buildOp("edit", ["on": false])
        editOff = true
    }
    private var editOff = false

    // ---- 島上的番茄鐘 ----

    /// 專注／休息／停了：你的角色跟著
    func focus(phase: String?) {
        engine?.actors.setFocus(phase)
    }

    /// 專注做完：照 Deskmates 的規則給金幣（25 分鐘 3 枚，長短照比例）；回幾枚，引擎還沒接手回 nil
    func focusDone(minutes: Int, done: @escaping (Int?) -> Void) {
        done(engine?.progress.onFocusDone(minutes: Double(minutes)))
    }

    /// 自己做的角色換樣子了，圖重抓
    var onHomemadeChanged: () -> Void = {}

    // ---- 夥伴分頁的資料和按鈕 ----

    func readCollection() {
        if let d = engine { localCollection(d) }
    }

    /// 換角色或配件（accessory: .some(nil)＝拿掉配件）
    func equip(_ target: String, skin: String? = nil, accessory: String?? = nil) {
        guard let d = engine else { return }
        d.cast.equip(target: target, skin: skin, accessory: accessory)
        localCollection(d); localRead(d)
    }

    /// 調整位置：挪一個外觀上某一格的配件（reset 放回原位）
    func fit(skin: String, slot: String, dx: Int = 0, dy: Int = 0, reset: Bool = false) {
        guard let d = engine, d.cast.fit(skin: skin, slot: slot, dx: dx, dy: dy, reset: reset) else { return }
        localCollection(d); localRead(d)
    }

    func forgetProject(_ name: String) {
        guard let d = engine else { return }
        d.cast.forgetProject(name)
        localCollection(d); localRead(d)
    }

    /// 請一個居民搬走、叫一個 AI 下班（房間裡按右鍵，ActorMenu）。AI 之後又做事的話會再來上工
    func moveOut(_ resident: String) {
        guard let d = engine else { return }
        d.cast.removeResident(resident)
        localCollection(d); localRead(d)
    }

    func sendHome(_ id: String) { engine?.actors.remove(id) }

    /// 你的小人現在在說的（沒在說＝nil）。直接問引擎：mates 隔一下才讀一次，三秒的話會晚出來、晚收
    var yourLine: String? { engine?.actors.map["user"]?.saying }

    func pull(_ count: Int, done: @escaping ([PullResult], String?) -> Void) {
        guard let d = engine else { return done([], L("還在準備，等一下再抽", "Still getting ready. Try again in a moment")) }
        let r = d.progress.pull(count == 10 ? 10 : 1)
        localCollection(d)
        done(r.results.map { PullResult(id: $0.id, duplicate: $0.duplicate) }, r.error)
    }

    /// 升級送的一抽：最早那一級開的東西裡抽一個
    func gift(done: @escaping ([PullResult], String?) -> Void) {
        guard let d = engine else { return done([], L("還在準備，等一下再抽", "Still getting ready. Try again in a moment")) }
        let r = d.progress.gift()
        localCollection(d)
        done(r.results.map { PullResult(id: $0.id, duplicate: $0.duplicate) }, r.error)
    }

    func preview(recipe: [String: Any], done: @escaping (NSImage?) -> Void) {
        done(engine?.cast.preview(recipe: JSON(any: recipe)).map { NSImage(cgImage: $0, size: CGSize(width: $0.width, height: $0.height)) })
    }

    /// 做好的角色存起來、直接穿到 target 身上；回它的 id 和名字，存不了回原因。
    /// id 有給＝改那一個（同一套零件又按一次「完成」：不多做一個）；name 空的＝「我的角色 N」
    func saveCustom(recipe: [String: Any], target: String, id: String? = nil, name: String = "") -> (id: String?, name: String, error: String?) {
        guard let d = engine else { return (nil, "", L("還在準備，等一下再存", "Still getting ready. Save again in a moment")) }
        let n = (collection?.homemade.filter { $0.id.hasPrefix("mix:") }.count ?? 0) + 1
        let old = id.flatMap { id in collection?.homemade.first { $0.id == "mix:\(id)" }?.name }
        let typed = name.trimmingCharacters(in: .whitespaces)
        let called = typed.isEmpty ? (old ?? L("我的角色 \(n)", "My Character \(n)")) : typed
        let r = d.cast.saveCustom(id: id, name: called, recipe: JSON(any: recipe))
        if let id = r.id { d.cast.equip(target: target, skin: "mix:\(id)") }
        localCollection(d); onHomemadeChanged(); localRead(d)
        return (r.id, r.id.flatMap { id in collection?.homemade.first { $0.id == "mix:\(id)" }?.name } ?? called, r.error)
    }

    /// 刪掉一個自己做的、自己畫的角色（mix:…、draw:…）；穿著它的人換回上班族
    func removeHomemade(_ id: String) {
        guard let d = engine else { return }
        d.cast.removeHomemade(id)
        localCollection(d); onHomemadeChanged(); localRead(d)
    }

    /// 名字那一格打的是密技名字：那個角色來了（第一次進收藏）、穿到 target 身上；不是密技回 nil
    func trySecret(name: String, target: String) -> (skin: String, name: String)? {
        guard let d = engine, let r = d.cast.trySecret(name: name, target: target) else { return nil }
        localCollection(d); localRead(d)
        return r
    }

    /// 畫畫板的起點：某個角色變成 48×44 的格子（自己畫的那張回原圖和它的 id，可以接著改）
    func art(skin: String, done: @escaping (_ px: [String?]?, _ id: String?) -> Void) {
        guard let d = engine else { return done(nil, nil) }
        let a = d.cast.art(skin: skin)
        done(a.px, a.id)
    }

    /// 畫好的角色存起來、直接穿到 target 身上；回它的 id（同一張再存是改它）或錯誤
    func saveDrawing(_ px: [String?], id: String?, target: String, name: String = "", motion: JSON? = nil, done: @escaping (_ id: String?, _ error: String?) -> Void) {
        guard let d = engine else { return done(nil, L("還在準備，等一下再存", "Still getting ready. Save again in a moment")) }
        let r = d.cast.saveDrawing(id: id, px: px, name: name, motion: motion)
        if let nid = r.id { d.cast.equip(target: target, skin: "draw:\(nid)") }
        localCollection(d)
        if r.error == nil { onHomemadeChanged(); localRead(d) }
        done(r.id, r.error)
    }

    /// The same lifecycle reports feed both the AI tab and the island characters.
    func forward(sessions: [ClaudeSession]) {
        guard let d = engine, active else { return }
        let current = Dictionary(uniqueKeysWithValues: sessions.filter {
            $0.id.hasPrefix("hook-")
        }.map { ($0.id, $0) })
        for (id, session) in current where hookSessions[id] != session {
            let status = session.state == .working ? "work" : session.state == .waiting ? "wait" : "done"
            d.actors.api(["id": id, "name": session.agent + " · " + session.title,
                          "source": id.hasPrefix("hook-codex-") ? "codex" : "agy",
                          "state": status, "label": session.note.isEmpty ? session.label : session.note])
            d.actors.map["api:\(id)"]?.cwd = session.cwd      // 房間裡按右鍵可以開他的專案資料夾（ActorMenu）
        }
        for id in hookSessions.keys where current[id] == nil {
            d.actors.api(["id": id, "state": "end"])
        }
        hookSessions = current
    }

    /// GPT／Gemini 在跑（島自己看得到 codex exec、agy -p）：變成 AI 夥伴走出來；跑完說好了，20 秒後下班
    func forward(agents running: Set<String>) {
        guard let d = engine else { return }
        let names = ["gpt": "GPT", "gemini": "Gemini"]
        for id in running.subtracting(sentAgents) {
            agentRun[id, default: 0] += 1
            d.actors.api(["id": id, "name": names[id] ?? id, "source": id, "state": "work", "station": "terminal"])
        }
        for id in sentAgents.subtracting(running) {
            d.actors.api(["id": id, "state": "done", "say": L("好了！", "Done!")])
            let run = agentRun[id]
            DispatchQueue.main.asyncAfter(deadline: .now() + 20) { [weak self] in
                guard let self, !self.sentAgents.contains(id), self.agentRun[id] == run else { return }
                d.actors.api(["id": id, "state": "end"])
            }
        }
        sentAgents = running
    }
}

// 島邊走的角色：照走路／睡覺／開心換動作，四邊描 1 點深色框（白色角色在亮的視窗上也看得到）
struct MateSprite: View {
    let sheet: MateSheet
    let pose: String
    let dir: CGFloat

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1.0 / 20)) { ctx in
            let img = sheet.frame(pose, at: ctx.date.timeIntervalSinceReferenceDate)
            let s = sheet.size
            PixelImage(img: img, size: s, outline: Critter.dark)
                .scaleEffect(x: dir, y: 1)
        }
    }
}

// AI 夥伴頭上的記號：在等你＝黃色驚嘆號、剛做完＝綠勾。跟角色同一個格子（一格 1 點），形狀放大一倍
struct MateBadge: View {
    /// 等你（黃色驚嘆號）、做完（綠色勾）、升級禮物還沒領（粉紅色禮物盒，深色緞帶）
    enum Mark: Hashable { case bang, check, gift }
    let mark: Mark

    static let gift = [".o.o.", "ooeoo", "eeeee", "ooeoo", "ooeoo"]

    var body: some View {
        let rows = Self.big(mark == .bang ? Critter.bang : mark == .check ? Critter.check : Self.gift)
        Canvas { g, _ in
            Critter.draw(rows, cell: CGSize(width: 1, height: 1), color: mark == .bang ? Palette.yellow : mark == .check ? Palette.green : Color(hex: "#ff8fb1"), in: &g)
        }
        .frame(width: CGFloat((rows.first?.count ?? 0) + 2), height: CGFloat(rows.count + 2))
    }

    static var size: CGSize { CGSize(width: 12, height: 12) }

    static func big(_ rows: [String]) -> [String] {
        rows.flatMap { r in
            let wide = String(r.flatMap { [$0, $0] })
            return [wide, wide]
        }
    }
}
