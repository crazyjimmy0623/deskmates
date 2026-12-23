import AppKit
import Carbon.HIToolbox
import ApplicationServices
import IOKit.ps
import SwiftUI
import UniformTypeIdentifiers
import Combine
import DeskCore

// IslandController 的讀系統的：Unity、AI 程序、截圖、電量、音樂、Claude 狀態
extension IslandController {
    // Unity、GPT／Gemini、麥克風（背景佇列，每 2 秒）
    func readWatchers() {
        guard !readingWatch else { return }
        readingWatch = true
        watchReads += 1
        // 你沒在動（一分鐘以上）時看有沒有東西在播：在看影片、聽歌也算你在電腦前（Actors.setPresent）
        let askMedia = watchReads % 6 == 0 && Activity.idleSeconds > 60
        watchQueue.async { [weak self, unityWatch] in
            let (u, builds) = unityWatch.read()
            let a = AgentWatch.read(), m = MicWatch.inUse()
            let playing: Bool? = askMedia ? (MediaControl.read()?.playing ?? false) : nil
            DispatchQueue.main.async {
                guard let self else { return }
                self.readingWatch = false
                // 開會（麥克風在用）、有東西在播：沒碰鍵盤滑鼠也算你在，最多兩小時（Actors.presentMax）
                if let d = DeskmatesLink.engine {
                    d.actors.setPresent("call", m)
                    if let playing { d.actors.setPresent("media", playing) }
                }
                if m != self.mic {            // 島看起來變寬、變窄了：看得到的那塊重算
                    self.mic = m
                    self.near = Self.near(self.island, self.pieces, mic: m)
                    self.seenEdges[0].target = self.near.minX
                    self.seenEdges[1].target = self.near.maxX
                    self.wake()
                }
                if let a {          // 讀不到程序清單就先不動
                    let covered = Set(self.state.sessions.compactMap { session -> Walker.Kind? in
                        if session.id.hasPrefix("hook-codex-") { return .gpt }
                        if session.id.hasPrefix("hook-agy-") { return .gemini }
                        return nil
                    })
                    let visible = a.subtracting(covered)
                    self.agents = visible
                    self.state.reviewers = SelfTest.demo ? [] : [Walker.Kind.gpt, .gemini].filter { visible.contains($0) }
                    self.syncWalkers()
                }
                self.state.desk.forward(agents: Set(self.agents.map { $0 == .gpt ? "gpt" : "gemini" }))
                self.applyUnity(u, builds)
            }
        }
    }

    // Unity：編譯中小騎士站著等、旁邊說「編譯中…」，好了、沒過都說一聲（編很久才跳卡片）；進 Play 說一聲；Build 做完跳卡片
    func applyUnity(_ u: UnityStatus, _ builds: [(ok: Bool, seconds: Int)]) {
        let prev = state.unity
        if u != prev { state.unity = u }
        if u.compiling && !prev.compiling { compileStart = Date() }
        if let end = u.finished(since: prev) {
            let secs = prev.compiling ? Int(Date().timeIntervalSince(compileStart ?? Date())) : 0
            if end == .failed {
                flash(L("Unity 編譯失敗", "Unity compilation failed"))      // 跟 Windows 說的一樣
                if secs >= 30 { say(L("Unity 編譯失敗", "Unity compilation failed")) }
            } else {
                flash(L("編譯好了！", "Compiled!"))
                if secs >= 30 { say(L("Unity 編譯好了（\(secs) 秒）", "Unity compiled (\(secs)s)")) }
            }
        }
        if u.playing && !prev.playing { flash("Play ▶") }
        if !u.running { tempBubble = nil }
        showBubble()
        for b in builds {
            let t = b.seconds >= 60 ? L("\(b.seconds / 60) 分 \(b.seconds % 60) 秒", "\(b.seconds / 60)m \(b.seconds % 60)s") : L("\(b.seconds) 秒", "\(b.seconds)s")
            say(b.ok ? L("Build 好了！（\(t)）", "Build done! (\(t))") : L("Build 失敗了", "Build failed"))
        }
    }

    // 小騎士旁邊的話：編譯中一直說「編譯中…」；不然說一下下的那句（3 秒）
    func flash(_ text: String) {
        tempBubble = text
        bubbleWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.tempBubble == text else { return }
            self.tempBubble = nil
            self.showBubble()
        }
        bubbleWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 3, execute: work)
    }

    func shotNote(_ text: String) {
        shotSaid = text
        shotWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.shotSaid = nil; self?.showBubble() }
        shotWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 3, execute: work)
        showBubble()
    }

    // 你的小人自己說的（歡迎回來、包裹送到）不在這裡：CrowdScreen 每拍跟引擎要，照 Crowd.yours 排
    func showBubble() {
        let rec = state.shot.recordingSince.map { "● " + L("錄影中 ", "Recording ") + ShotTool.elapsed($0, Date()) }
        let b = rec ?? shotSaid ?? (state.unity.compiling ? nil : tempBubble)
        if state.crowd.bubble != b { state.crowd.bubble = b }
        state.crowd.compiling = state.unity.compiling ? L("編譯中…", "Compiling…") : nil
    }

    // 所有裝置的電量（背景；卡片打開時、每分鐘）
    func readBatteries() {
        guard !readingBatteries else { return }
        readingBatteries = true
        mediaQueue.async { [weak self] in
            let list = DeviceBattery.read()
            DispatchQueue.main.async {
                guard let self else { return }
                self.readingBatteries = false
                if list != self.state.batteries { self.state.batteries = list }
            }
        }
    }

    // 正在播的歌（卡片開著時每秒，背景佇列）；換歌、換封面才重抓封面
    func readMusic() {
        if SelfTest.demo { if state.music == nil { state.music = SelfTest.demoMusic }; return }
        guard !readingMusic else { return }
        readingMusic = true
        let lastKey = musicKey
        mediaQueue.async { [weak self] in
            let np = MediaControl.read()
            let key = np.map { "\($0.app)\u{1}\($0.title)\u{1}\($0.artist)\u{1}\($0.duration)\u{1}\($0.artId ?? "")" } ?? ""
            // 換歌才抓封面；這次沒抓到下次再試
            let art: NSImage?? = key == lastKey ? .none : .some(MediaControl.artwork(for: np))
            DispatchQueue.main.async {
                guard let self else { return }
                self.readingMusic = false
                // 剛點過進度條、讀到的還是舊位置（同一首、播放暫停沒變、差超過 1.5 秒）或一時讀不到：3 秒內先留著畫面上跳過去的樣子，
                // 不然會跳回去再跳回來。換歌、按了暫停就照讀到的
                var stale = false
                if let tg = self.state.seekTarget {
                    let now = Date(), was = tg.snap
                    if now.timeIntervalSince(tg.at) >= 3 {
                        self.state.seekTarget = nil
                    } else if let np {
                        if np.title == was.title, np.app == was.app, np.duration == was.duration, np.playing == was.playing,
                           abs(np.position(at: now) - was.position(at: now)) > 1.5 {
                            stale = true
                        } else {
                            self.state.seekTarget = nil
                        }
                    } else {
                        stale = true
                    }
                }
                if !stale, np != self.state.music { self.state.music = np }
                guard case .some(let a) = art else { return }
                self.state.artwork = a
                // 讀到了、系統說沒封面、試了 3 次：這首不再讀；不然下次再試
                if key != self.artMisses.key { self.artMisses = (key, 0) }
                let none = np?.artId == nil && np?.app != "com.apple.Music"
                if a != nil || none || self.artMisses.count >= 2 { self.musicKey = key } else { self.musicKey = ""; self.artMisses.count += 1 }   // 清掉：切回上一首也會重抓
            }
        }
    }


    // Claude 狀態（每秒）、電池（偶爾）
    func readStatus(battery: Bool) {
        if battery { batteryPending = true }
        guard !readingStatus else { return }
        readingStatus = true
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let list = SelfTest.demo ? SelfTest.demoSessions : ClaudeState.read()
            DispatchQueue.main.async {
                guard let self else { return }
                self.readingStatus = false
                if list != self.state.sessions {
                    self.state.sessions = list
                    self.syncWalkers()
                }
                self.state.desk.forward(sessions: list)
                if self.batteryPending { self.batteryPending = false; self.readBattery() }
                self.wake()
            }
        }
    }

    static let batteryQ = DispatchQueue(label: "desk.battery", qos: .utility)
    static var batteryAsked = 0     // 只在 batteryQ 上動

    func gotBattery(_ b: Battery?, _ n: Int) {
        guard n > batteryShown else { return }
        batteryShown = n
        if b != state.battery { state.battery = b; wake() }
    }


    /// 插上、拔掉充電線（電源有變）系統會說：馬上讀一次，不等 20 秒那一拍
    func watchPower() {
        guard powerSource == nil else { return }
        let me = Unmanaged.passUnretained(self).toOpaque()
        guard let src = IOPSNotificationCreateRunLoopSource({ ctx in
            guard let ctx else { return }
            Unmanaged<IslandController>.fromOpaque(ctx).takeUnretainedValue().readBattery()
        }, me)?.takeRetainedValue() else { return }
        CFRunLoopAddSource(CFRunLoopGetMain(), src, .commonModes)
        powerSource = src
    }

    func readBattery() {
        Self.batteryQ.async { [weak self] in      // 一次讀一個，號碼照讀的先後
            Self.batteryAsked += 1
            let n = Self.batteryAsked, b = Battery.read()
            DispatchQueue.main.async { self?.gotBattery(b, n) }
        }
    }

    var settled: Bool {
        edges.allSatisfy(\.settled) && groupEdges.allSatisfy(\.settled) && seenEdges.allSatisfy(\.settled) && open.settled && reveal.settled && hover.settled
            && cardHalf.settled && cardBelow.settled
    }
}
