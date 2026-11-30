import AppKit
import ApplicationServices
import IOKit.ps
import SwiftUI
import UniformTypeIdentifiers
import Combine

// MARK: - 讀系統的動態島

enum IslandRead {
    case untrusted              // 沒給輔助使用權限
    case failed                 // 這次讀不到（MenuBarAgent 慢、元件剛換掉），保留上一次
    case items([CGRect])        // 島裡每一塊的框；空的＝島裡沒東西
}

// MenuBarAgent 把動態島裡的東西（現在播放之類）做成輔助使用元件，讀得到即時的框。
// 要「輔助使用」權限。島裡沒東西時只剩相機那顆孔，用螢幕留給瀏海的空隙推算。
// 只在 IslandController 的背景佇列上用（輔助使用的呼叫會等對方回應，不放主執行緒）
final class IslandTracker {
    private var hud: AXUIElement?          // MenuBarAgent 蓋住整個內建螢幕的透明視窗，島是它的子元件
    private var nextScan = Date.distantPast

    func reset() {
        hud = nil
        nextScan = .distantPast
    }

    /// screen＝螢幕框、primaryH＝主螢幕高（都是 NSScreen 的左下原點座標）
    func read(screen f: CGRect, primaryH: CGFloat) -> IslandRead {
        guard AXIsProcessTrusted() else { hud = nil; return .untrusted }
        if hud == nil {
            guard Date() >= nextScan else { return .failed }    // 還沒到下次找的時間，維持原樣
            switch findHud(f, primaryH) {
            case .found(let h):
                hud = h
            case .none:                                          // 確定沒有（MenuBarAgent 沒開、沒有這個螢幕的視窗）
                nextScan = Date().addingTimeInterval(2)
                return .items([])
            case .error:
                nextScan = Date().addingTimeInterval(0.5)
                return .failed
            }
        }
        guard let h = hud, let kids = Self.children(h) else { reset(); return .failed }
        var out: [CGRect] = []
        for k in kids {
            guard let role = Self.role(k) else { return .failed }
            guard role == "AXMenuBarItem" else { continue }
            guard let r = Self.frame(k, primaryH) else { return .failed }
            if r.width > 1, r.width < 800, r.height < 300, r.maxY > f.maxY - 160, r.midX > f.minX, r.midX < f.maxX {
                out.append(r)
            }
        }
        return .items(out)
    }

    /// 這個螢幕要不要自己畫島：沒有瀏海（或 DESKMATES_NONOTCH=1 假裝沒有）就畫，回傳樣子；有瀏海回 nil
    static func drawn(_ scr: NSScreen) -> DrawnIsland? {
        let fake = ProcessInfo.processInfo.environment["DESKMATES_NONOTCH"] == "1"
        guard fake || scr.safeAreaInsets.top <= 20 else { return nil }
        return Config.shared.islandStyle == "notch" ? .notch : .island
    }

    /// 相機那顆孔（島裡沒東西時的樣子）：寬＝瀏海空隙，底＝safeArea 上緣。實測 68×37.5（文字放大時等比縮）
    /// 沒有瀏海的螢幕：自己畫的那塊（瀏海＝貼著頂端，島＝離頂端 6 點的膠囊）
    static func hole(_ scr: NSScreen) -> CGRect {
        let f = scr.frame, top = scr.safeAreaInsets.top
        if let d = drawn(scr) {
            let w: CGFloat = 186, h: CGFloat = 32
            return CGRect(x: f.midX - w / 2, y: f.maxY - h - (d == .island ? 6 : 0), width: w, height: h)
        }
        guard top > 20, let l = scr.auxiliaryTopLeftArea, let r = scr.auxiliaryTopRightArea else {
            let bar = NSStatusBar.system.thickness
            return CGRect(x: f.midX - 90, y: f.maxY - bar, width: 180, height: bar)
        }
        let w = r.minX - l.maxX - 2, h = min(38, top - 8)
        return CGRect(x: (l.maxX + r.minX - w) / 2, y: f.maxY - top + 0.5, width: w, height: h)
    }

    private enum Hud { case found(AXUIElement), none, error }

    private func findHud(_ f: CGRect, _ primaryH: CGFloat) -> Hud {
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.MenuBarAgent").first
        else { return .none }
        guard let wins = Self.children(AXUIElementCreateApplication(app.processIdentifier)) else { return .error }
        for w in wins {
            guard let role = Self.role(w) else { return .error }
            guard role == kAXWindowRole as String else { continue }
            guard let r = Self.frame(w, primaryH) else { return .error }
            if abs(r.minX - f.minX) < 1 && abs(r.minY - f.minY) < 1 && abs(r.width - f.width) < 1 && abs(r.height - f.height) < 1 {
                return .found(w)
            }
        }
        return .none
    }

    private static func attr(_ e: AXUIElement, _ name: String) -> CFTypeRef? {
        AXUIElementSetMessagingTimeout(e, 0.2)
        var v: CFTypeRef?
        return AXUIElementCopyAttributeValue(e, name as CFString, &v) == .success ? v : nil
    }

    private static func children(_ e: AXUIElement) -> [AXUIElement]? {
        guard let v = attr(e, kAXChildrenAttribute) else { return nil }
        return v as? [AXUIElement]
    }

    private static func role(_ e: AXUIElement) -> String? { attr(e, kAXRoleAttribute) as? String }

    // 輔助使用的座標是左上原點，換成 NSScreen 的左下原點
    private static func frame(_ e: AXUIElement, _ primaryH: CGFloat) -> CGRect? {
        guard let pv = attr(e, kAXPositionAttribute), let sv = attr(e, kAXSizeAttribute),
              CFGetTypeID(pv) == AXValueGetTypeID(), CFGetTypeID(sv) == AXValueGetTypeID()
        else { return nil }
        var p = CGPoint.zero, s = CGSize.zero
        guard AXValueGetValue(pv as! AXValue, .cgPoint, &p), AXValueGetValue(sv as! AXValue, .cgSize, &s)
        else { return nil }
        return CGRect(x: p.x, y: primaryH - p.y - s.height, width: s.width, height: s.height)
    }
}

// MARK: - 彈簧

// 只裝命令列工具時不靠 SwiftUI 的動畫，每格自己算
struct Spring {
    var value: CGFloat
    var target: CGFloat
    var velocity: CGFloat = 0
    var response: CGFloat
    var damping: CGFloat
    let eps: CGFloat

    init(_ v: CGFloat, response: CGFloat, damping: CGFloat, eps: CGFloat = 0.002) {
        value = v
        target = v
        self.response = response
        self.damping = damping
        self.eps = eps
    }

    var settled: Bool { value == target && velocity == 0 }

    mutating func snap(_ v: CGFloat) {
        value = v
        target = v
        velocity = 0
    }

    mutating func step(_ dt: CGFloat) {
        guard !settled else { return }
        let k = pow(2 * .pi / response, 2), c = 4 * .pi * damping / response
        var t = dt
        while t > 0 {
            let h = min(t, 1.0 / 240)
            velocity += (k * (target - value) - c * velocity) * h
            value += velocity * h
            t -= h
        }
        if abs(target - value) < eps && abs(velocity) < eps * 20 {
            value = target
            velocity = 0
        }
    }
}

// MARK: - 畫面

// 面板座標（左上原點）裡要畫的東西，每格由 IslandController 算好
enum DrawnIsland: Equatable { case island, notch }   // 沒有瀏海的螢幕自己畫的島

struct IslandGeo: Equatable {
    var drawn: DrawnIsland?    // 沒有瀏海：自己畫一塊黑的當島（有瀏海、有系統的島就是 nil）
    var island = CGRect.zero   // 系統的島（主島，平滑過）
    var group = CGRect.zero    // 主島加旁邊的小泡泡（平滑過）
    var seen = CGRect.zero     // 主島加緊貼著它的小泡泡（放音樂時多出來的那顆圓）：黑條、電量、時間、走路的都讓到這塊外面
    var open: CGFloat = 0      // 0 收著、1 展開成卡片（彈簧會稍微超過 1）
    var bar = CGRect.zero      // 收著時那整條黑的（島＋兩邊電量、時間），卡片從這裡長出來
    var reveal: CGFloat = 1    // 黑條上的電量、時間：卡片縮回黑條後才淡進來（0 看不到、1 清楚）
    var lift: CGFloat = 0      // 滑鼠在系統的島上（島會長大）：黑條跟著多長幾點
    var body = CardLayout.body // 下面那排多高（房間分頁：Deskmates 的房間那麼高）
    var bodyW: CGFloat = 0     // 下面那排至少多寬（房間分頁：房間開抽屜會變寬）
    var half = CardLayout.width / 2   // 卡片半寬（換頁時彈簧慢慢變）
    var below: CGFloat = 0     // 分頁那排搬到島下面（0 在島左邊、1 在島下面，彈簧慢慢變）
    var goalHalf = CardLayout.width / 2   // 卡片最後會停的半寬：裡面的東西照這個排，長大縮小的途中不用每格重排
    var tabsBelow = false      // 最後分頁在不在島下面
}

/// 卡片下半現在是什麼：版面上的某一頁（號碼是 LayoutPage.id，Layout.swift）、設定卡、房子畫在卡片裡（除錯用，平常房子是自己的視窗）
enum CardTab: Equatable { case page(Int), settings, room }

/// 島和卡片的位置。開合、島長大縮小時每一格都在變，所以獨立一個：只有 IslandView 最外面那層在看，卡片裡的東西不跟著重算
final class GeoBox: ObservableObject {
    @Published var geo = IslandGeo()
}

final class NotchState: ObservableObject {
    let geoBox = GeoBox()
    var geo: IslandGeo {
        get { geoBox.geo }
        set { geoBox.geo = newValue }
    }
    @Published var message: String?
    @Published var sessions: [ClaudeSession] = []   // 每個 Claude 在幹嘛：卡片裡列清單
    let crowd = Crowd()                             // 島兩邊走來走去的小騎士（Helpers.swift）
    @Published var battery: Battery?
    @Published var touchMode = false                // 用手點開的：點卡片外面才收（觸控沒有「滑鼠離開」）
    var dismissTap: () -> Void = {}
    var focusSession: (ClaudeSession) -> Void = { _ in }   // 點清單裡的 Claude：跳到它的視窗
    var openTerminal: (CGDirectDisplayID) -> Void = { _ in }   // Claude 卡右上的按鈕：在那個螢幕開新桌面＋全螢幕終端
    var seekTarget: (snap: NowPlaying, at: Date)?        // 剛點進度條後畫面上的樣子：系統的「正在播放」要一下下才更新，這段時間讀到舊位置先不蓋掉
    @Published var tab = CardTab.page(0)            // 卡片下半停在哪一頁，每次打開回到第一頁（號碼對不到＝第一頁）
    @Published var unity = UnityStatus()            // Unity 在編譯／在 Play（右上角）
    @Published var music: NowPlaying?               // 正在播的歌（主頁左邊）
    @Published var artwork: NSImage?
    @Published var dropTarget = false               // 檔案拖到卡片上了
    @Published var batteries: [DeviceBattery] = []  // 所有裝置的電量（右上角）
    let tray = Tray()
    let shot = ShotTool()          // 島上的截圖、錄影（Screenshot.swift）
    let git = GitWatch()                            // Git 分頁（Extras.swift）
    let config = ConfigStore.shared                 // 設定（改了分頁、語言馬上跟著變）
    let settingsUI = SettingsUI()                   // 設定卡（Settings.swift）
    let layoutUI = LayoutUI()                       // 編輯版面：哪幾頁、每頁放哪些元素（Layout.swift）
    let clips = ClipHistory()                       // 托盤右邊：剛剛複製的文字
    @Published var reviewers: [Walker.Kind] = []    // 在跑的 GPT／Gemini 複查：Claude 清單也列出來
    var openPlayer: (NowPlaying) -> Void = { _ in }   // 點音樂小卡的封面、歌名：跳到在播的 app（瀏覽器就切到那個分頁）
    var overMusic = false                           // 滑鼠在音樂小卡上：兩指滑動調音量、切歌
    let desk = DeskmatesLink()                      // Deskmates 動態島模式：角色、房子（Deskmates.swift）
    let matesUI = MatesUI()                         // 夥伴分頁的狀態（Mates.swift）
    let roomUI = RoomUI()                           // 房間分頁的狀態（RoomPage.swift）
    let deskIcons = DeskIcons()
    var refreshMusic: () -> Void = {}
    private var trayLink: AnyCancellable?
    private var deskLink: AnyCancellable?
    private var pomodoroLink: AnyCancellable?
    private var gitLink: AnyCancellable?
    private var configLink: AnyCancellable?
    private var layoutLink: AnyCancellable?
    var pomodoro: Pomodoro { crowd.pomodoro }
    @Published var art: Mascot
    @Published var mascots: [String]    // 右鍵「換角色」的清單，卡片打開時重掃

    init() {
        let all = Mascot.all, saved = UserDefaults.standard.string(forKey: "character") ?? Mascot.standard
        mascots = all
        art = Mascot(all.contains(saved) ? saved : Mascot.standard)
        trayLink = tray.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }   // 分頁上的數字跟著變
        deskLink = desk.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }   // 房間分頁跟著出現、消失
        pomodoroLink = crowd.pomodoro.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }   // 時間小卡換成倒數
        gitLink = git.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }   // Git 分頁上的數字
        configLink = config.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }   // 分頁、語言
        layoutLink = layoutUI.$editing.sink { [weak self] _ in self?.objectWillChange.send() }   // 進出編輯版面
    }

    // 掛著那隻現在的大小（深夜換休息動畫，大小可能不一樣）
    var bunSize: CGSize { art.island(at: Date())?.size ?? CGSize(width: 42, height: 45) }

    func use(_ name: String) {
        guard name != art.name else { return }
        art = Mascot(name)
        UserDefaults.standard.set(name, forKey: "character")
    }

    func rescan() {
        let all = Mascot.all
        if all != mascots { mascots = all }
    }

    // ---- 版面（Layout.swift）：哪幾頁、現在在哪一頁 ----

    /// 這個元素現在出不出現（夥伴：Deskmates 接手了才有；沒接手時留在設定裡、不畫）
    func visible(_ e: String) -> Bool { e != "mates" || desk.active }

    /// 看得到的頁（每頁只留看得到的元素；整頁都看不到的不算）
    var pagesShown: [LayoutPage] {
        config.pages.compactMap { p in
            let items = p.items.filter(visible)
            return items.isEmpty ? nil : LayoutPage(id: p.id, items: items)
        }
    }

    /// 現在這一頁（不在某一頁上、或那一頁不見了＝第一頁）
    var page: LayoutPage? {
        let all = pagesShown
        if case .page(let id) = tab, let p = all.first(where: { $0.id == id }) { return p }
        return all.first
    }

    /// 現在這一頁上有沒有這個元素
    func on(_ e: String) -> Bool {
        if case .page = tab { return page?.items.contains(e) == true }
        return false
    }

    /// 切到放著這個元素的那一頁（沒放就不動）
    func show(_ e: String) {
        if let p = pagesShown.first(where: { $0.items.contains(e) }), tab != .page(p.id) { tab = .page(p.id) }
    }

    /// 回第一頁
    func home() {
        if let p = pagesShown.first { if tab != .page(p.id) { tab = .page(p.id) } }
        else if tab != .page(-1) { tab = .page(-1) }      // 一頁都看不到：站在空的那一頁（編輯時下面那排在那裡）
    }
}

// 展開的卡片（排法參考 NotchNook）：最上面一排跟島同高，島在正中間，左邊分頁（主頁／托盤／桌布）、右邊 Unity 狀態和電池；
// 下面一排小卡：主頁＝正在播的歌、角色和時間、Claude 清單；托盤＝拖進來放著的檔案；桌布＝輪播開關和一排桌布小圖。
// 系統的島永遠畫在所有視窗上面（視窗層級開到最高也一樣），卡片墊在它底下；OLED 的純黑＝不發光，卡片用純黑跟島接起來。
// 島裡有東西（音樂、麥克風）時系統會在島外描一圈 2.5 點的灰框，選單列看得到時才描（全螢幕、選單列藏起來時不描），
// 改卡片底色、島底下墊亮色都擋不掉（11-26 實測）
enum CardLayout {
    static let width: CGFloat = 1060
    static let radius: CGFloat = 40
    static let pad: CGFloat = 20       // 下面那排離卡片左右、底邊
    static let barPad: CGFloat = 30    // 最上面那排離卡片左右（避開上面的大圓角）
    static let gap: CGFloat = 12       // 島底到下面那排
    static let body: CGFloat = 176     // 下面那排的高
    static let shelf: CGFloat = 34     // 編輯版面時下面多一排（還沒放上去的、完成）
    static let shelfGap: CGFloat = 10
    static let margin: CGFloat = 5
    static let side: CGFloat = 16      // 島旁的小泡泡離卡片左右邊至少這麼遠（不被圓角切到）
    static let rowH: CGFloat = 26      // 分頁那排的高（卡片窄、搬到島下面時多這一排）
    static let reach: CGFloat = 538    // 島旁的小泡泡離主島中間多遠以內算同一群（卡片整群包住）
    static var screenW: CGFloat = 1080 // 島在的那個螢幕多寬（layout 時設）
    static var maxHalf: CGFloat { screenW / 2 - 8 }    // 最寬到螢幕兩邊各留 8 點

    /// island＝主島（相機孔那塊），group＝主島加旁邊的小泡泡。卡片以主島為中心，半寬 half，至少把整群包進來
    static func card(island: CGRect, group: CGRect, body: CGFloat = body, half want: CGFloat, below: CGFloat) -> CGRect {
        let half = min(max(want, island.midX - group.minX + side, group.maxX - island.midX + side), maxHalf)
        let top = max(1, group.minY - margin)
        let bottom = group.maxY + gap + below * (rowH + gap) + body + pad
        return CGRect(x: island.midX - half, y: top, width: half * 2, height: bottom - top)
    }

    /// 現在的大小（換頁時還在變）
    static func card(for g: IslandGeo) -> CGRect { card(island: g.island, group: g.group, body: g.body, half: g.half, below: g.below) }
    /// 最後會停的大小：卡片裡的東西照這個擺
    static func goal(for g: IslandGeo) -> CGRect { card(island: g.island, group: g.group, body: g.body, half: g.goalHalf, below: g.tabsBelow ? 1 : 0) }

    /// 卡片要多寬（半寬）、分頁要不要搬到島下面。最窄＝收著時那條黑的；下面那排照這一頁的元素（content＝那排要多寬）；
    /// 分頁（tabs＝那排要多寬）放得進島左邊就放上面，差一點點就撐寬一點，差很多就搬到島下面，不為了它把卡片撐寬
    static func fit(island: CGRect, group: CGRect, bar: CGRect, content: CGFloat, tabs: CGFloat) -> (half: CGFloat, below: Bool) {
        let base = min(max(bar.width / 2, content / 2 + pad, island.midX - group.minX + side, group.maxX - island.midX + side), maxHalf)
        let left = island.midX - group.minX + 12 + tabs + barPad
        if left <= base + 40 { return (min(max(base, left), maxHalf), false) }
        return (min(max(base, tabs / 2 + pad), maxHalf), true)
    }

    /// 現在畫出來的樣子：從收著那整條黑的長到卡片（兩邊的電量、時間跟著淡掉，看起來是那條變大）
    static func current(_ g: IslandGeo) -> (rect: CGRect, radius: CGFloat) {
        let p = max(0, g.open), a = g.bar.width > 0 ? g.bar : g.island, b = card(for: g)
        let r = CGRect(x: a.minX + (b.minX - a.minX) * p, y: a.minY + (b.minY - a.minY) * p,
                       width: a.width + (b.width - a.width) * p, height: a.height + (b.height - a.height) * p)
        return (r, min(a.height / 2 + (radius - a.height / 2) * p, r.height / 2, r.width / 2))
    }
}

// SwiftUI 裡放一塊 TapView（手指、滑鼠點都收）
struct TapCatcher: NSViewRepresentable {
    let action: () -> Void
    func makeNSView(context: Context) -> TapView { TapView(mouse: true, action) }
    func updateNSView(_ v: TapView, context: Context) {}
}

// 平常角色掛在島的底邊；摸角色，島本身長大成卡片（從島的形狀彈開），收回時縮回島裡。
// 開合的動畫每一格只重算這一層（底、縮放、淡入）；卡片裡的東西在 CardBody，位置沒變就不跟著重算
struct IslandView: View {
    @ObservedObject var s: NotchState
    @ObservedObject var box: GeoBox
    let size: CGSize

    init(s: NotchState, size: CGSize) {
        self.s = s
        box = s.geoBox
        self.size = size
    }

    var body: some View {
        let g = box.geo
        let p = max(0, g.open)
        let card = CardLayout.goal(for: g)      // 裡面的東西照最後的大小擺，長大縮小途中被卡片的形狀遮住
        let (cur, r) = CardLayout.current(g)
        let scale = 0.7 + 0.3 * min(p, 1.05)
        let fade = Double(min(max((p - 0.6) / 0.3, 0), 1))

        ZStack(alignment: .topLeading) {
            if s.touchMode {          // 用手點開時：點卡片外面（面板裡透明的地方）收起來
                TapCatcher { s.dismissTap() }
            }
            CrowdScreenView(s: s, g: g).frame(width: size.width, height: size.height)
            CrowdLobes(crowd: s.crowd, g: g, size: size)     // 黑條不跟角色淡掉：卡片從它長出來、縮回它，上面的字自己淡進來
            if let d = g.drawn, p <= 0.002 {   // 沒有瀏海：自己畫的島（畫在角色前面，大家從它後面穿過去，跟系統的島一樣）
                drawnIsland(d, g.island)
            }
            if p > 0.002 {
                RoundedRectangle(cornerRadius: r, style: .continuous)
                    .fill(Color.black.opacity(1 - fade))   // 打開後黑底讓開：玻璃要直接看到底下的桌布（上面的黑由 CardBackdrop 自己畫）
                    .frame(width: cur.width, height: cur.height)
                    .overlay(CardBackdrop(black: g.island.maxY + 1.5 + g.lift - cur.minY, radius: r)   // 島的高度內純黑（滑鼠碰到系統的島、島長大時跟著多黑幾點），再往下是玻璃
                        .opacity(fade)
                        .clipShape(RoundedRectangle(cornerRadius: r, style: .continuous)))
                    .offset(x: cur.minX, y: cur.minY)
                    .contextMenu { menu }
                // 卡片裡的東西，都用面板座標擺：左上分頁、右上狀態、下面那一頁
                // 分頁：卡片夠寬時在島左邊，窄的時候搬到島正下方一排、置中
                let bar = (y: g.island.minY, h: g.island.height), row = g.group.maxY + CardLayout.gap
                let low = g.tabsBelow
                CardBody(s: s, size: size,
                         left: low ? CGRect(x: card.minX + CardLayout.pad, y: row, width: card.width - CardLayout.pad * 2, height: CardLayout.rowH)
                                   : CGRect(x: card.minX + CardLayout.barPad, y: bar.y,
                                            width: max(0, g.group.minX - 12 - card.minX - CardLayout.barPad), height: bar.h),
                         right: CGRect(x: g.group.maxX + 12, y: bar.y,
                                       width: max(0, card.maxX - CardLayout.barPad - g.group.maxX - 12), height: bar.h),
                         bottom: CGRect(x: card.minX + CardLayout.pad, y: row + (low ? CardLayout.rowH + CardLayout.gap : 0),
                                        width: card.width - CardLayout.pad * 2, height: g.body),
                         tabsBelow: low)
                    .equatable()
                    .scaleEffect(scale, anchor: UnitPoint(x: g.island.midX / size.width, y: g.island.minY / size.height))
                    .opacity(fade)
                    .mask(alignment: .topLeading) {
                        RoundedRectangle(cornerRadius: r, style: .continuous)
                            .frame(width: cur.width, height: cur.height)
                            .offset(x: cur.minX, y: cur.minY)
                    }
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
    }

    // 沒有瀏海的螢幕自己畫的島：膠囊，或貼著頂端、下面兩個角圓的瀏海
    @ViewBuilder private func drawnIsland(_ d: DrawnIsland, _ r: CGRect) -> some View {
        if d == .island {
            Capsule().fill(Color.black)
                .frame(width: r.width, height: r.height)
                .offset(x: r.minX, y: r.minY)
        } else {
            UnevenRoundedRectangle(cornerRadii: .init(topLeading: 0, bottomLeading: 12, bottomTrailing: 12, topTrailing: 0), style: .continuous)
                .fill(Color.black)
                .frame(width: r.width, height: r.maxY)
                .offset(x: r.minX, y: 0)
        }
    }

    @ViewBuilder private var menu: some View {
        Menu(L("換角色", "Character")) {
            ForEach(s.mascots, id: \.self) { n in
                Toggle(Mascot.title(n), isOn: Binding(get: { s.art.name == n }, set: { _ in s.use(n) }))
            }
        }
        Button(L("編輯版面", "Edit Layout")) { s.layoutUI.begin() }
        Divider()
        Button(L("結束 Deskmates", "Quit Deskmates")) { NSApp.terminate(nil) }
    }
}

// 卡片裡的東西：左上一排分頁（一頁一顆）、右上 Unity 狀態、下面現在這一頁的元素（Layout.swift）。
// 位置沒變（left、right、bottom 一樣）就不重算：卡片開合、島長大縮小的每一格都不會動到這裡
struct CardBody: View, Equatable {
    @ObservedObject var s: NotchState
    let size: CGSize
    let left: CGRect
    let right: CGRect
    let bottom: CGRect
    var tabsBelow = false

    static func == (a: CardBody, b: CardBody) -> Bool {
        a.s === b.s && a.size == b.size && a.left == b.left && a.right == b.right && a.bottom == b.bottom && a.tabsBelow == b.tabsBelow
    }

    var body: some View {
        let edit = s.layoutUI.editing
        ZStack(alignment: .topLeading) {
            tabs
                .frame(width: left.width, height: left.height, alignment: tabsBelow ? .center : .leading)
                .modifier(RowFrame(ui: s.layoutUI, row: "tabs", on: edit))
                .offset(x: left.minX, y: left.minY)
                .modifier(LiftAbove(ui: s.layoutUI, prefix: "p"))     // 拖著分頁往下放時，分頁畫在元素上面
            HStack(spacing: 14) {
                if right.width >= 150 { unityChip.transition(Motion.pop) }     // 卡片窄、右邊擠不下就不放（島邊的泡泡也會說在編譯）
            }
            .animation(Motion.snap, value: s.unity.compiling ? 1 : s.unity.playing ? 2 : 0)
            .frame(width: right.width, height: right.height, alignment: .trailing)
            .offset(x: right.minX, y: right.minY)
            .allowsHitTesting(false)
            Group {
                switch s.tab {
                case .settings:
                    panel { SettingsPage(store: s.config, ui: s.settingsUI) }
                        .transition(Motion.swap)
                case .room:
                    RoomPageView(desk: s.desk, ui: s.roomUI, icons: s.deskIcons)
                        .transition(Motion.swap)
                case .page:
                    if let p = s.page {
                        pageView(p, edit)
                            .id(p.id)
                            .transition(Motion.swap)
                    } else {      // 一頁都看不到（只放了夥伴、Deskmates 又沒接手）：編輯時下面那排照樣在，能放東西上來
                        pageView(LayoutPage(id: -1, items: []), edit)
                    }
                }
            }
            .frame(width: bottom.width, height: bottom.height, alignment: .top)
            .offset(x: bottom.minX, y: bottom.minY)
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .onDrop(of: [.fileURL], isTargeted: $s.dropTarget) { providers in drop(providers) }
    }

    // 一塊元素的底：深色半透明（Plate）、大圓角
    private func panel<C: View>(@ViewBuilder _ c: () -> C) -> some View {
        c()
            .padding(16)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Plate(radius: 22))
    }

    // ---- 一頁：一排元素。寬度照 Element.widths 分；編輯時每個會抖、可以拖，下面多一排還沒放上去的 ----

    private func pageView(_ page: LayoutPage, _ edit: Bool) -> some View {
        let ui = s.layoutUI
        // 音樂那格：有在播、編輯中、或這一頁只有它，才佔位置
        let slot = s.music != nil || edit || !page.items.contains { $0 != "music" }
        let placed = Element.fitting(page.items.filter { $0 != "music" || slot }, bottom.width)
        let w = Element.widths(placed, bottom.width)
        let h = Element.height(page.items)       // 跟控制器算卡片多高用同一份（IslandController.roomBody）
        let last = s.pagesShown.count == 1 && page.items.count == 1      // 最後一頁的最後一個：不給拿掉，卡片不會空
        return VStack(spacing: CardLayout.shelfGap) {
            HStack(alignment: .top, spacing: Element.gap) {
                ForEach(Array(placed.enumerated()), id: \.element) { i, e in
                    element(e, w[e] ?? Element.min(e), edit)
                        .frame(width: w[e] ?? Element.min(e), height: e == "mates" ? h : CardLayout.body)
                        .modifier(EditTile(ui: ui, key: "e." + e, on: edit, removable: !last,
                                           phase: Double(i) * 2.3, amp: e == "mates" ? 0.3 : 0.55,
                                           moved: { at, t in elementMoved(e, page, at, t) },
                                           ended: { at in elementEnded(e, page, at) },
                                           remove: { save(PageOps.remove(e, from: s.config.pages)) }))
                        .transition(Motion.pop)
                }
            }
            .frame(width: bottom.width, height: h, alignment: .topLeading)
            .modifier(RowFrame(ui: ui, row: "page", on: edit))
            if edit {
                LayoutShelf(ui: ui,
                            off: Config.allElements.filter { e in s.visible(e) && !s.config.pages.contains { $0.items.contains(e) } },
                            hintFor: shelfHint, add: shelfAdd, dropped: shelfDropped)
                    .frame(height: CardLayout.shelf)
                    .transition(.asymmetric(insertion: .move(edge: .bottom).combined(with: .opacity), removal: .opacity))
            }
        }
    }

    /// 一個元素：照拿到的寬度畫大的（整頁那種）或小的（小卡）
    @ViewBuilder private func element(_ e: String, _ w: CGFloat, _ edit: Bool) -> some View {
        switch e {
        case "music":
            if let m = s.music { panel { musicView(m) }.onHover { s.overMusic = $0 } }
            else { panel { MusicPlaceholder() } }
        case "clock": panel { clock(compact: w < 330) }.contentShape(Rectangle()).contextMenu { ClockMateMenu(desk: s.desk) }   // 右鍵選時間旁邊放誰
        case "battery": panel { batteryGrid }
        case "tray":
            if w >= 640 && s.clips.limit > 0 {      // 夠寬：右邊多一欄剛剛複製的文字
                HStack(spacing: Element.gap) {
                    panel { TrayView(tray: s.tray, target: s.dropTarget) }
                    panel { ClipColumn(clips: s.clips) }.frame(width: 300)
                }
            } else {
                panel { TrayView(tray: s.tray, target: s.dropTarget) }
            }
        case "shot": panel { ShotPanel(tool: s.shot, locked: edit) }
        case "pomodoro":
            if w >= 440 { panel { PomodoroPage(p: s.pomodoro) } }
            else { panel { PomodoroCard(p: s.pomodoro, locked: edit) } }
        case "wallpaper":
            if w >= 520 {
                panel {
                    VStack(alignment: .leading, spacing: 6) {
                        CarouselBar()
                        SteamLoginOr { WallpaperPickerView(k: 1.45) }
                    }
                    .frame(maxHeight: .infinity)
                }
            } else {
                panel { WallpaperCard(locked: edit) }
            }
        case "git": panel { GitPage(git: s.git, columns: w >= 520 ? 2 : 1) }
        case "mates":
            if w >= 1000 { panel { MatesView(desk: s.desk, ui: s.matesUI, icons: s.deskIcons) } }
            else {          // 旁邊還有別的：格子會多排幾列，往下捲
                panel { ScrollView(.vertical, showsIndicators: false) { MatesView(desk: s.desk, ui: s.matesUI, icons: s.deskIcons) } }
            }
        default: panel { claudeList(compact: w < 400) }
        }
    }

    // ---- 左上那排分頁：一頁一顆。放不下時沒選到的只留圖示（字不會被切成「…」）；
    // 還是放不下（頁很多、螢幕窄）就全部只留圖示、擠緊一點。這一排的右邊就是瀏海／動態島，不能長過去 ----

    private var tabs: some View {
        ViewThatFits(in: .horizontal) {
            tabRow(compact: false)
            tabRow(compact: true)
            tabRow(compact: true, tight: true)
        }
    }

    // 每一顆都包一層 EditTile：長按進編輯，編輯中拖著排、點一下切過去、拖下來整頁併進現在這一頁
    private func tabRow(compact: Bool, tight: Bool = false) -> some View {
        let ui = s.layoutUI, edit = ui.editing
        let shown = s.pagesShown
        let prefix = tight ? "pt." : compact ? "pc." : "pf."
        return HStack(spacing: tight ? 3 : 6) {
            ForEach(Array(shown.enumerated()), id: \.element.id) { i, p in
                pageTab(p, compact, tight)
                    .modifier(EditTile(ui: ui, key: prefix + "\(p.id)", on: edit, removable: shown.count > 1,
                                       phase: Double(i) * 1.9, amp: p.items.contains("mates") ? 1.5 : 2.2,
                                       moved: { at, t in tabMoved(p, shown, prefix, at, t) },
                                       ended: { at in tabEnded(p, at) },
                                       remove: { save(s.config.pages.map { $0.id == p.id ? LayoutPage(id: $0.id, items: $0.items.filter { !s.visible($0) }) : $0 }) },
                                       tap: { withAnimation(Motion.snap) { s.tab = .page(p.id) } }))
            }
            // 齒輪：不能排。編輯中它的位置換成「＋」（一樣寬，這一排不會因為進編輯變寬、突然換成只有圖示的那排）：
            // 元素拖到這裡（或這一排空的地方）＝自己變成新的一頁
            tabButton(on: s.tab == .settings, icons: ["gearshape.fill"], title: nil, compact: true, tight: tight) { s.tab = .settings }
                .opacity(edit ? 0 : 1)
                .allowsHitTesting(!edit)
                .overlay {
                    if edit {
                        Image(systemName: "plus")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(Color.white.opacity(0.7))
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .overlay(Capsule().strokeBorder(Color.white.opacity(0.35), style: StrokeStyle(lineWidth: 1, dash: [3, 3])))
                    }
                }
        }
        .fixedSize()
        .modifier(RowFrame(ui: ui, row: "tabrow", on: edit, prefix: prefix))
    }

    /// 一頁的分頁按鈕：只有一個元素就寫它的名字，好幾個就排它們的圖示。有夥伴的那一頁左邊接一顆「房間」（同一顆膠囊的左右兩半）
    @ViewBuilder private func pageTab(_ p: LayoutPage, _ compact: Bool, _ tight: Bool = false) -> some View {
        let on: Bool = { if case .page = s.tab { return s.page?.id == p.id }; return false }()
        let mates = p.items.contains("mates")
        HStack(spacing: 0) {
            if mates {      // 不是分頁：直接開房子的視窗
                RoomTabButton(desk: s.desk, ui: s.roomUI, title: L("房間", "Room"), compact: compact, tight: tight, seg: .left, locked: s.layoutUI.editing)
            }
            tabButton(on: on, icons: p.items.map { Element.info($0).icon }, title: p.items.count == 1 ? tabTitle(p.items[0]) : nil,
                      compact: compact, tight: tight, seg: mates ? .right : .none) { s.tab = .page(p.id) }
        }
    }

    private func tabTitle(_ e: String) -> String {
        switch e {
        case "tray": return s.tray.items.isEmpty ? L("托盤", "Tray") : L("托盤 \(s.tray.items.count)", "Tray \(s.tray.items.count)")
        case "pomodoro": return s.pomodoro.running ? (s.pomodoro.phase == .rest ? L("番茄 休", "Break") : L("番茄 專", "Focus")) : L("番茄鐘", "Pomodoro")
        case "git": return s.git.dirtyCount > 0 ? "Git \(s.git.dirtyCount)" : "Git"
        default: return Element.info(e).title
        }
    }

    private func tabButton(on: Bool, icons: [String], title: String?, compact: Bool, tight: Bool = false, seg: TabSeg = .none, go: @escaping () -> Void) -> some View {
        let many = icons.count > 4
        let key = "tab." + icons.joined(separator: ",")
        return Button {
            guard !s.layoutUI.editing else { return }      // 長按進編輯後放開，不算點了這個分頁
            s.overMusic = false
            withAnimation(Motion.snap) { go() }
        } label: {
            HStack(spacing: 5) {
                ForEach(Array(icons.prefix(many ? 3 : 4).enumerated()), id: \.offset) { _, i in Image(systemName: i) }
                if many { Text("+\(icons.count - 3)") }
                if let title, !tight, !compact || on { Text(title).lineLimit(1) }
            }
            .font(.system(size: 13, weight: .semibold, design: .rounded))
            .foregroundStyle(on ? Color.black : Color.white.opacity(0.75))
            .padding(.horizontal, tight ? 7 : 12)
            .frame(height: 26)
            .background(TabBack(on: on, seg: seg, key: s.layoutUI.editing ? nil : key))
            .contentShape(Capsule())
        }
        .buttonStyle(PressScale())
        .onHover { Hover.shared.set(key, $0) }
    }

    // ---- 編輯版面時的拖曳（Layout.swift）----

    /// 存新的版面。選著的那一頁不見了（拿掉、併走）就回第一頁
    private func save(_ pages: [LayoutPage]) {
        s.config.setLayout(pages)
        if case .page(let id) = s.tab, !s.pagesShown.contains(where: { $0.id == id }) { s.home() }
    }
    /// 這一頁放不放得下：照以前的卡片寬算（換到小螢幕也排得下，不會有元素被擠掉）
    private func fits(_ items: [String]) -> Bool { Element.need(items) <= min(CardLayout.width, CardLayout.maxHalf * 2) - CardLayout.pad * 2 }   // 小螢幕（較大文字、Sidecar）卡片最寬也比 1020 窄
    /// 那一頁存著的全部（連現在看不到的：之後 Deskmates 接手、夥伴回來也要排得下）
    private func saved(_ id: Int?) -> [String] { s.config.pages.first { $0.id == id }?.items ?? [] }

    /// 元素裡的按鈕：長按進編輯後放開的那一下不算點
    private func live(_ f: () -> Void) { if !s.layoutUI.editing { f() } }

    private enum Spot { case tab(Int), fresh, below, page, none }

    /// 手在哪：某一顆分頁上、分頁那排空的地方（變成新的一頁）、這一頁那排、那排下面
    private func spot(_ at: CGPoint) -> Spot {
        let ui = s.layoutUI
        if ui.over("tabs", at, slack: 14) {
            if let p = s.pagesShown.first(where: { ui.frames[ui.tabPrefix + "\($0.id)"]?.insetBy(dx: -3, dy: -14).contains(at) == true }) { return .tab(p.id) }
            return .fresh
        }
        guard let r = ui.rows["page"] else { return .none }
        if at.y > r.maxY + 6 { return .below }
        return r.insetBy(dx: -8, dy: 0).contains(at) ? .page : .none
    }

    private func elementMoved(_ e: String, _ page: LayoutPage, _ at: CGPoint, _ t: CGSize) {
        let ui = s.layoutUI
        ui.move(e, by: t, order: page.items, prefix: "e.", gap: Element.gap, lift: 70) { order in
            save(s.config.pages.map { $0.id == page.id ? LayoutPage(id: $0.id, items: PageOps.reorder($0.items, shown: page.items, to: order)) : $0 })
        }
        switch spot(at) {
        case .tab(let id) where id != page.id:
            let to = saved(id)
            ui.setHint(fits(to + [e]) ? L("放開：搬去那一頁", "Release to move it to that page") : L("那一頁放不下了", "No room on that page"))
        case .fresh where page.items.count > 1:
            ui.setHint(L("放開：自己變成新的一頁", "Release to make it a new page"))
        case .below where !(s.pagesShown.count == 1 && page.items.count == 1):
            ui.setHint(L("放開：拿掉", "Release to remove"))
        default: ui.setHint(nil)
        }
    }

    private func elementEnded(_ e: String, _ page: LayoutPage, _ at: CGPoint) {
        let ui = s.layoutUI, all = s.config.pages
        switch spot(at) {
        case .tab(let id) where id != page.id:
            let to = saved(id)
            guard fits(to + [e]) else { return ui.setNote(L("那一頁放不下了，先拿掉一個", "No room on that page. Remove something first")) }
            ui.setNote(nil)
            withAnimation(.easeInOut(duration: 0.18)) {
                save(PageOps.put(e, in: id, at: nil, pages: all, visible: s.visible))
                if page.items.count == 1 { s.tab = .page(id) }      // 這一頁空了：跟過去
            }
        case .fresh where page.items.count > 1:
            ui.setNote(nil)
            withAnimation(.easeInOut(duration: 0.18)) { save(PageOps.split(e, newID: s.config.newPageID(), before: nil, pages: all)) }
        case .below where !(s.pagesShown.count == 1 && page.items.count == 1):
            ui.setNote(nil)
            withAnimation(.easeInOut(duration: 0.18)) { save(PageOps.remove(e, from: all)) }
        default: break
        }
    }

    private func tabMoved(_ p: LayoutPage, _ shown: [LayoutPage], _ prefix: String, _ at: CGPoint, _ t: CGSize) {
        let ui = s.layoutUI
        ui.move("\(p.id)", by: t, order: shown.map { "\($0.id)" }, prefix: prefix, gap: 6, lift: 22) { order in
            let all = s.config.pages
            let ids = PageOps.reorder(all.map(\.id), shown: shown.map(\.id), to: order.compactMap { Int($0) })
            save(ids.compactMap { id in all.first { $0.id == id } })
        }
        if case .page = spot(at), let cur = s.page, cur.id != p.id {
            ui.setHint(fits(saved(cur.id) + saved(p.id)) ? L("放開：整頁併進這一頁", "Release to merge it into this page") : L("這一頁放不下那麼多", "This page has no room for all of it"))
        } else { ui.setHint(nil) }
    }

    /// 分頁放在下面那一頁上：整頁的元素併進現在這一頁（那顆分頁收掉）
    private func tabEnded(_ p: LayoutPage, _ at: CGPoint) {
        let ui = s.layoutUI
        guard case .page = spot(at), let cur = s.page, cur.id != p.id else { return }
        guard fits(saved(cur.id) + saved(p.id)) else { return ui.setNote(L("這一頁放不下那麼多，先拿掉一個", "This page has no room for all of it. Remove something first")) }
        ui.setNote(nil)
        let slot = ui.slot(cur.items, prefix: "e.", x: at.x)
        withAnimation(.easeInOut(duration: 0.18)) {
            save(PageOps.merge(p.id, into: cur.id, at: slot, pages: s.config.pages, visible: s.visible))
        }
    }

    // 下面那排還沒放上去的
    private func shelfHint(_ e: String, _ at: CGPoint) -> String? {
        switch spot(at) {
        case .tab(let id):
            let to = saved(id)
            return fits(to + [e]) ? L("放開：放進那一頁", "Release to put it on that page") : L("那一頁放不下了", "No room on that page")
        case .fresh: return L("放開：自己變成新的一頁", "Release to make it a new page")
        case .page:
            return fits(saved(s.page?.id) + [e]) ? L("放開：放進這一頁", "Release to put it on this page")
                : L("這一頁放不下了，拖到最上面那排變成新的一頁", "No room on this page. Drag it to the top row to make a new page")
        default: return nil
        }
    }

    /// 點一下：放進這一頁；放不下就自己一頁
    private func shelfAdd(_ e: String) {
        let ui = s.layoutUI, all = s.config.pages
        withAnimation(.easeInOut(duration: 0.18)) {
            if let cur = s.page, fits(saved(cur.id) + [e]) {
                ui.setNote(nil)
                save(PageOps.put(e, in: cur.id, at: nil, pages: all, visible: s.visible))
            } else {
                let id = s.config.newPageID()
                ui.setNote(L("這一頁放不下，放到新的一頁了", "No room on this page, so it got a new page"))
                save(PageOps.split(e, newID: id, before: nil, pages: all))
                s.tab = .page(id)
            }
        }
    }

    private func shelfDropped(_ e: String, _ at: CGPoint) {
        let ui = s.layoutUI, all = s.config.pages
        switch spot(at) {
        case .tab(let id):
            let to = saved(id)
            guard fits(to + [e]) else { return ui.setNote(L("那一頁放不下了，先拿掉一個", "No room on that page. Remove something first")) }
            ui.setNote(nil)
            withAnimation(.easeInOut(duration: 0.18)) { save(PageOps.put(e, in: id, at: nil, pages: all, visible: s.visible)) }
        case .fresh:
            ui.setNote(nil)
            withAnimation(.easeInOut(duration: 0.18)) { save(PageOps.split(e, newID: s.config.newPageID(), before: nil, pages: all)) }
        case .page:
            guard let cur = s.page else { return }
            guard fits(saved(cur.id) + [e]) else { return ui.setNote(L("這一頁放不下了，拖到最上面那排變成新的一頁", "No room on this page. Drag it to the top row to make a new page")) }
            ui.setNote(nil)
            let slot = ui.slot(cur.items, prefix: "e.", x: at.x)
            withAnimation(.easeInOut(duration: 0.18)) { save(PageOps.put(e, in: cur.id, at: slot, pages: all, visible: s.visible)) }
        default: break
        }
    }

    // 拖進來的檔案收進托盤；現在這一頁有桌布（沒有托盤）時拖影片＝加桌布
    private func drop(_ providers: [NSItemProvider]) -> Bool {
        let tray = s.tray
        let toWallpaper = s.on("wallpaper") && !s.on("tray")
        var any = false
        var videos: [URL] = []   // 桌布分頁：等全部讀完一次交給匯入（只在主執行緒動）
        let group = DispatchGroup()
        for p in providers where p.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            any = true
            group.enter()
            _ = p.loadObject(ofClass: URL.self) { url, _ in
                DispatchQueue.main.async {
                    defer { group.leave() }
                    guard let url, url.isFileURL else { return }
                    if toWallpaper && WallpaperImport.isVideo(url) { videos.append(url) } else { tray.add([url]) }
                }
            }
        }
        group.notify(queue: .main) { if !videos.isEmpty { WallpaperImport.shared.add(videos) } }
        if any && !toWallpaper { withAnimation(.easeInOut(duration: 0.18)) { s.show("tray") } }
        return any
    }

    // 右上：Unity 在編譯／在 Play
    @ViewBuilder private var unityChip: some View {
        if s.unity.compiling {
            chip("gearshape.2.fill", L("Unity 編譯中", "Unity compiling"), Palette.yellow)
        } else if s.unity.playing {
            chip("play.fill", L("Unity Play 中", "Unity playing"), Palette.green)
        }
    }

    private func chip(_ icon: String, _ text: String, _ color: Color) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon).foregroundStyle(color)
            Text(text)
        }
        .font(.system(size: 13, weight: .semibold, design: .rounded))
        .foregroundStyle(.white.opacity(0.85))
        .padding(.horizontal, 10)
        .frame(height: 24)
        .background(Capsule().fill(Palette.chip))
    }

    // 正在播的歌：封面、歌名、歌手，上一首／播放暫停／下一首（系統的「正在播放」，哪個 app 在播都能控制）
    private func musicView(_ m: NowPlaying) -> some View {
        HStack(spacing: 14) {
            ZStack(alignment: .bottomTrailing) {
                ZStack {
                    LinearGradient(colors: [Palette.accentDeep.opacity(0.7), Palette.red.opacity(0.4)], startPoint: .topLeading, endPoint: .bottomTrailing)
                    if let a = s.artwork {
                        Image(nsImage: a).resizable().aspectRatio(contentMode: .fill)
                            .id(ObjectIdentifier(a))
                            .transition(.opacity)
                    } else {
                        Image(systemName: "music.note").font(.system(size: 36, weight: .semibold)).foregroundStyle(.white.opacity(0.85))
                    }
                }
                .frame(width: 112, height: 112)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .animation(.easeInOut(duration: 0.35), value: s.artwork)
                .contentShape(Rectangle())
                .onTapGesture { live { s.openPlayer(m) } }
                .help(L("跳到在播的地方", "Go to what's playing"))
                if let icon = appIcon(m.app) {          // 在播的 app（像系統的「正在播放」）
                    Image(nsImage: icon).resizable().frame(width: 30, height: 30).offset(x: 6, y: 6)
                        .shadow(color: .black.opacity(0.5), radius: 3)
                }
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(m.title)
                    .font(.system(size: 17, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .contentTransition(.opacity)
                    .animation(.easeInOut(duration: 0.3), value: m.title)
                    .contentShape(Rectangle())
                    .onTapGesture { live { s.openPlayer(m) } }
                Text(m.artist)
                    .font(.system(size: 14, design: .rounded))
                    .foregroundStyle(Palette.dim)
                    .lineLimit(1)
                    .contentTransition(.opacity)
                    .animation(.easeInOut(duration: 0.3), value: m.artist)
                    .contentShape(Rectangle())
                    .onTapGesture { live { s.openPlayer(m) } }
                Spacer(minLength: 0)
                if m.duration > 0 { progress(m) }
                HStack(spacing: 16) {
                    mediaButton("backward.fill", 16) { MediaControl.send(.previous) }
                    mediaButton(m.playing ? "pause.fill" : "play.fill", 24) { MediaControl.send(.toggle) }
                    mediaButton("forward.fill", 16) { MediaControl.send(.next) }
                }
            }
            .frame(maxHeight: 112)
        }
        .frame(maxHeight: .infinity)
    }

    // 進度條：播到哪、全長（每秒走一格）。點或拖到哪就跳到哪（上下多留一點好點）
    private func progress(_ m: NowPlaying) -> some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            let pos = m.position(at: ctx.date)
            VStack(spacing: 2) {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.18))
                        Capsule().fill(Color.white.opacity(0.9)).frame(width: geo.size.width * CGFloat(min(max(pos / max(m.duration, 0.001), 0), 1)))
                            // 平常一秒一秒順順地走；自己拖進度的那一下快快到位
                            .animation(s.seekTarget.map { Date().timeIntervalSince($0.1) < 1.2 } == true ? Motion.snap : .linear(duration: 1), value: pos)
                    }
                    .frame(height: 4)
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0).onEnded { v in
                        let t = Double(min(max(v.location.x / max(geo.size.width, 1), 0), 1)) * m.duration
                        seek(m, to: t)
                    })
                }
                .frame(height: 14)
                HStack {
                    Text(clock(pos))
                    Spacer()
                    Text("-" + clock(max(0, m.duration - pos)))
                }
                .font(.system(size: 10, weight: .medium, design: .rounded))
                .foregroundStyle(Palette.dim)
                .monospacedDigit()
            }
        }
    }

    private func seek(_ m: NowPlaying, to t: Double) {
        var n = m                     // 畫面先跳過去，再去讀真的
        n.elapsed = t
        n.stamp = Date()
        s.music = n
        s.seekTarget = (n, Date())
        DispatchQueue.global(qos: .userInitiated).async {
            MediaControl.seek(to: t, app: m.app)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { s.refreshMusic() }
        }
    }

    private func clock(_ t: Double) -> String {
        let s = Int(t.rounded(.down))
        return String(format: "%d:%02d", s / 60, s % 60)
    }

    private static var appIcons: [String: NSImage] = [:]      // 查過的記起來（畫面每重算一次都會問）
    private func appIcon(_ bundle: String) -> NSImage? {
        guard !bundle.isEmpty else { return nil }
        if let i = Self.appIcons[bundle] { return i }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle) else { return nil }
        let i = NSWorkspace.shared.icon(forFile: url.path)
        Self.appIcons[bundle] = i
        return i
    }

    private func mediaButton(_ icon: String, _ size: CGFloat, _ action: @escaping () -> Void) -> some View {
        Button {
            guard !s.layoutUI.editing else { return }
            action()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { s.refreshMusic() }
        } label: {
            Image(systemName: icon)
                .font(.system(size: size, weight: .bold))
                .foregroundStyle(.white)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: size + 14, height: size + 14)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressScale(to: 0.82))
        .animation(Motion.snap, value: icon)
    }

    // 所有裝置的電量（像系統的「電池」小工具）：兩個一排的大圈，圈裡是裝置圖示、圈的長度＝電量，下面寫幾 %
    private var batteryGrid: some View {
        let list = Array(s.batteries.prefix(4))
        return Group {
            if list.isEmpty {
                Image(systemName: "battery.100").font(.system(size: 30)).foregroundStyle(Palette.dim)
            } else {
                LazyVGrid(columns: [GridItem(.fixed(62), spacing: 16), GridItem(.fixed(62))], spacing: 6) {
                    ForEach(list) { batteryRing($0) }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private static var symbols: [String: Bool] = [:]          // 系統有沒有這個圖示：查過的記起來
    private static func symbol(_ n: String) -> String {
        let ok = symbols[n] ?? (NSImage(systemSymbolName: n, accessibilityDescription: nil) != nil)
        symbols[n] = ok
        return ok ? n : "battery.100"
    }

    private func batteryRing(_ d: DeviceBattery) -> some View {
        let tint = d.charging ? Palette.green : d.percent <= 20 ? Palette.red : Palette.green.opacity(0.9)
        return VStack(spacing: 3) {
            ZStack {
                Circle().stroke(Color.black.opacity(0.3), lineWidth: 5)
                Circle()
                    .trim(from: 0, to: CGFloat(d.percent) / 100)
                    .stroke(tint, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(Motion.glide, value: d.percent)
                Image(systemName: Self.symbol(d.symbol))
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.92))
            }
            .frame(width: 46, height: 46)
            HStack(spacing: 2) {
                if d.charging { Image(systemName: "bolt.fill").font(.system(size: 9, weight: .bold)).foregroundStyle(Palette.green) }
                Text("\(d.percent)%").contentTransition(.numericText())
            }
            .animation(Motion.glide, value: d.percent)
            .font(.system(size: 13, weight: .semibold, design: .rounded))
            .foregroundStyle(.white.opacity(0.85))
            .monospacedDigit()
        }
        .help(d.name)
    }

    // 角色＋時間（別的程式叫它說話時，時間換成那句話）；compact＝旁邊有音樂，角色小一點
    private func clock(compact: Bool) -> some View {
        HStack(spacing: compact ? 12 : 18) {
            ClockMate(desk: s.desk, compact: compact, fallback: s.art.pet ?? s.art.idle)
            if let m = s.message {
                Text(m)
                    .font(.system(size: 22, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
                    .lineLimit(3)
            } else if s.pomodoro.running {
                PomodoroCountdown(p: s.pomodoro)      // 番茄鐘在跑：整張換成倒數
            } else {
                TimelineView(.everyMinute) { ctx in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(ctx.date, format: .dateTime.hour().minute().locale(Lang.locale))
                            .font(.system(size: 46, weight: .bold, design: .rounded))
                            .foregroundStyle(.white)
                            .minimumScaleFactor(0.45)      // 12 小時制有「晚上」「PM」比較長
                            .lineLimit(1)
                            .contentTransition(.numericText())
                            .animation(Motion.glide, value: Int(ctx.date.timeIntervalSinceReferenceDate / 60))
                        Text(ctx.date, format: .dateTime.month().day().weekday().locale(Lang.locale))
                            .font(.system(size: 16, design: .rounded))
                            .foregroundStyle(Palette.dim)
                    }
                    .environment(\.locale, Lang.locale)      // Text 寫日期時看的是這個
                }
            }
            Spacer(minLength: 0)
        }
        .frame(maxHeight: .infinity)
    }

    // 每個 Claude 在幹嘛：等你的排最前面；compact＝旁邊有音樂，不寫「做事中」（看圖示的顏色）
    private func claudeList(compact: Bool) -> some View {
        TimelineView(.everyMinute) { ctx in
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 6) {
                    Image(systemName: "sparkle").foregroundStyle(Palette.accentDeep)
                    Text("AI").foregroundStyle(Palette.dim).fixedSize()
                    Spacer(minLength: 6)
                    // Claude 狀態的開關：放得下寫字，再不行只留圖示，還是不行就不放（按右鍵也能開關）
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 6) { ClaudeHookChip(ui: s.settingsUI); newTerminalButtons }
                        HStack(spacing: 6) { ClaudeHookChip(ui: s.settingsUI, compact: true); newTerminalButtons }
                        newTerminalButtons
                    }
                }
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .contentShape(Rectangle())
                .contextMenu { ClaudeHookMenu(ui: s.settingsUI) }
                ClaudeHookError(ui: s.settingsUI)
                if s.sessions.isEmpty && s.reviewers.isEmpty {
                    ClaudeIdleLine(ui: s.settingsUI)
                        .transition(.opacity)
                    Spacer(minLength: 0)
                } else {
                    // 全部列出來，多了往下捲
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(alignment: .leading, spacing: 9) {
                            ForEach(s.sessions) { c in sessionRow(c, compact: compact, now: ctx.date).transition(Motion.pop) }
                            ForEach(s.reviewers, id: \.self) { reviewerRow($0).transition(Motion.pop) }
                        }
                    }
                    .transition(.opacity)
                }
            }
            // 動畫掛在一直都在的這層：從沒有到有、清到沒有也有過場
            .animation(Motion.glide, value: s.sessions.map { $0.id })
            .animation(Motion.glide, value: s.reviewers)
        }
    }

    // 開新終端：一個螢幕一顆（只有一個螢幕就只寫「終端」）
    private var newTerminalButtons: some View {
        let ts = NewTerminal.targets()
        return HStack(spacing: 6) {
            ForEach(ts) { t in
                Button { live { s.openTerminal(t.id) } } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "plus")
                        Image(systemName: ts.count > 1 ? t.icon : "terminal")
                        if ts.count == 1 { Text(L("終端", "Terminal")) }
                    }
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(Capsule().fill(Palette.chip))
                    .contentShape(Capsule())
                }
                .buttonStyle(PressScale())
                .hoverGlow("term.\(t.id)", Capsule(), on: !s.layoutUI.editing)
                .help(L("在\(t.label)螢幕開新桌面＋全螢幕終端", "New desktop with a full-screen terminal on the \(t.label) display"))
            }
        }
    }

    private func sessionRow(_ c: ClaudeSession, compact: Bool, now: Date) -> some View {
        Button { live { s.focusSession(c) } } label: {   // 點一下跳到那個 Claude 的視窗
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 10) {
                    ClaudeIcon(state: c.state, size: 14).frame(width: 22)
                    if !c.agent.isEmpty {   // 不是 Claude：寫是哪個 AI
                        Text(c.agent)
                            .font(.system(size: 11, weight: .bold, design: .rounded))
                            .foregroundStyle(.black)
                            .padding(.horizontal, 6)
                            .frame(height: 17)
                            .background(Capsule().fill(Color.white.opacity(0.7)))
                    }
                    Text(c.title)
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Spacer(minLength: 6)
                    if !compact { Text(c.label).foregroundStyle(color(c.state)) }
                    Text(ago(c.since, now)).foregroundStyle(Palette.dim)
                        .frame(width: 52, alignment: .trailing)
                }
                .font(.system(size: 16, weight: .medium, design: .rounded))
                if c.state == .waiting, !c.note.isEmpty {   // 等你：它在問什麼
                    Text(c.note)
                        .font(.system(size: 12, design: .rounded))
                        .foregroundStyle(Palette.yellow.opacity(0.9))
                        .lineLimit(1)
                        .padding(.leading, 32)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressScale(to: 0.985))
        .hoverGlow("s." + c.id, RoundedRectangle(cornerRadius: 8, style: .continuous).inset(by: -5), on: !s.layoutUI.editing)
    }

    // GPT／Gemini 複查在跑
    private func reviewerRow(_ k: Walker.Kind) -> some View {
        HStack(spacing: 10) {
            Image(systemName: k == .gpt ? "antenna.radiowaves.left.and.right" : "sparkles")
                .foregroundStyle(k == .gpt ? Palette.green : Color(red: 0.45, green: 0.65, blue: 1))
                .frame(width: 22)
            Text(k == .gpt ? L("GPT 複查", "GPT review") : L("Gemini 複查", "Gemini review")).foregroundStyle(.white)
            Spacer(minLength: 6)
            Text(L("跑著", "running")).foregroundStyle(Palette.dim)
        }
        .font(.system(size: 16, weight: .medium, design: .rounded))
    }

    private func color(_ c: ClaudeState) -> Color {
        switch c {
        case .waiting: return Palette.yellow
        case .working: return Palette.orange
        default: return Palette.green
        }
    }

    private func ago(_ d: Date, _ now: Date) -> String {
        let m = Int(now.timeIntervalSince(d) / 60)
        return m < 1 ? L("剛剛", "now") : m < 60 ? L("\(m) 分", "\(m)m") : L("\(m / 60) 小時", "\(m / 60)h")
    }

}

// 怪物食光的 Resurrect 64 暖色（跟 SwiftBar 外掛同一組）
enum Palette {
    static let orange = Color(red: 0xe6 / 255, green: 0x90 / 255, blue: 0x4e / 255)
    static let yellow = Color(red: 0xfb / 255, green: 0xb9 / 255, blue: 0x54 / 255)
    static let green = Color(red: 0x91 / 255, green: 0xdb / 255, blue: 0x69 / 255)
    static let red = Color(red: 0xe8 / 255, green: 0x3b / 255, blue: 0x3b / 255)
    // 上面四個是狀態的顏色（等你＝黃、做事中＝橘、好了＝綠、出錯＝紅；金幣也是黃），不跟主題換。
    // 主題色：按鈕、小標的圖示、選到的東西。亮的一個、深的一個，設定卡可以換（Theme）
    static var accent: Color { Theme.current.light }
    static var accentDeep: Color { Theme.current.deep }
    // 卡片是清透的玻璃，底下什麼桌布都有：字和按鈕都墊在深色半透明的底上才看得清楚
    static let dim = Color.white.opacity(0.72)          // 次要的字（原本的灰色）
    static let chip = Color.black.opacity(0.32)         // 沒選到的按鈕底
}

/// 主題色：一組兩個顏色（Resurrect 64 調色盤裡挑的，上面放黑字都看得清楚）。存在設定檔的 theme，不寫＝暖黃
struct Theme: Identifiable {
    let id: String
    let zh, en: String
    let light, deep: Color
    var name: String { L(zh, en) }

    private static func hex(_ v: UInt32) -> Color {
        Color(red: Double((v >> 16) & 0xff) / 255, green: Double((v >> 8) & 0xff) / 255, blue: Double(v & 0xff) / 255)
    }
    static let all: [Theme] = [
        Theme(id: "amber", zh: "暖黃", en: "Amber", light: hex(0xfbb954), deep: hex(0xe6904e)),
        Theme(id: "rose", zh: "玫瑰", en: "Rose", light: hex(0xf68181), deep: hex(0xf04f78)),
        Theme(id: "sky", zh: "天藍", en: "Sky", light: hex(0x8fd3ff), deep: hex(0x4d9be6)),
        Theme(id: "mint", zh: "薄荷", en: "Mint", light: hex(0x8ff8e2), deep: hex(0x30e1b9)),
        Theme(id: "violet", zh: "紫", en: "Violet", light: hex(0xc9a8ff), deep: hex(0xa884f3)),
        Theme(id: "mono", zh: "白", en: "Mono", light: hex(0xffffff), deep: hex(0xc7dcd0)),
    ]
    static var current: Theme {
        let v = Config.shared.theme
        if let v, v.hasPrefix("#") { return custom(v) }
        return all.first { $0.id == v } ?? all[0]
    }

    // 自己調的：設定檔的 theme 寫 "#rrggbb"（亮的那個，設定卡的調色盤調的）。深的那個同一個顏色，濃一點、暗一點
    private static var made: (hex: String, theme: Theme)?
    static func custom(_ hex: String) -> Theme {
        if let m = made, m.hex == hex { return m.theme }
        let c = hsb(hex)
        let t = Theme(id: "custom", zh: "自己調的", en: "Custom", light: Color(hue: c.h, saturation: c.s, brightness: c.b),
                      deep: Color(hue: c.h, saturation: Swift.min(1, c.s + 0.2), brightness: c.b * 0.9))
        made = (hex, t)
        return t
    }

    static func hsb(_ hex: String) -> (h: Double, s: Double, b: Double) {
        let v = UInt32(hex.dropFirst(), radix: 16) ?? 0xfbb954
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        NSColor(srgbRed: CGFloat((v >> 16) & 0xff) / 255, green: CGFloat((v >> 8) & 0xff) / 255, blue: CGFloat(v & 0xff) / 255, alpha: 1).getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        return (Double(h), Double(s), Double(b))
    }

    /// 最亮的那個顏色（亮度 1）：色相 0…1、濃淡 0…1
    static func hex(hue: Double, saturation: Double) -> String {
        let h = (hue - hue.rounded(.down)) * 6, s = Swift.min(1, Swift.max(0, saturation))
        let x = 1 - abs(h.truncatingRemainder(dividingBy: 2) - 1)
        let c: (Double, Double, Double)
        switch Int(h) {
        case 0: c = (1, x, 0)
        case 1: c = (x, 1, 0)
        case 2: c = (0, 1, x)
        case 3: c = (0, x, 1)
        case 4: c = (x, 0, 1)
        default: c = (1, 0, x)
        }
        func byte(_ v: Double) -> Int { Int(((1 - s + s * v) * 255).rounded()) }
        return String(format: "#%02x%02x%02x", byte(c.0), byte(c.1), byte(c.2))
    }
}

/// 小卡的底：深色半透明＋一條細亮邊，玻璃上什麼桌布都讀得到字
struct Plate: View {
    var radius: CGFloat = 22
    var lit = false               // 選到的（開關打開）亮一點
    var body: some View {
        RoundedRectangle(cornerRadius: radius, style: .continuous)
            .fill(Color.black.opacity(lit ? 0.26 : 0.34))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(Color.white.opacity(lit ? 0.12 : 0)))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(Color.white.opacity(0.12), lineWidth: 1))
    }
}

// 做事中＝三顆橘點輪流跳；等你＝黃色舉手；做完了＝綠勾
struct ClaudeIcon: View {
    let state: ClaudeState
    let size: CGFloat

    var body: some View {
        switch state {
        case .working:
            TimelineView(.periodic(from: .now, by: 1.0 / 15)) { ctx in
                let t = ctx.date.timeIntervalSinceReferenceDate
                HStack(spacing: size * 0.18) {
                    ForEach(0..<3) { i in
                        Circle()
                            .fill(Palette.orange)
                            .frame(width: size * 0.3, height: size * 0.3)
                            .offset(y: -size * 0.18 * max(0, sin(t * 6 - Double(i) * 0.9)))
                    }
                }
            }
            .frame(width: size * 1.3, height: size)
        case .waiting:
            Image(systemName: "hand.raised.fill").font(.system(size: size)).foregroundStyle(Palette.yellow)
        case .done:
            Image(systemName: "checkmark").font(.system(size: size, weight: .bold)).foregroundStyle(Palette.green)
        }
    }
}

// 面板不會變成焦點視窗，第一下點擊預設只拿來「叫醒視窗」被吃掉；直接交給按鈕
final class FirstClickHost<V: View>: NSHostingView<V> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

// 點一下就叫 action：手指一定算（直接觸控只有手勢辨識器收得到），mouse＝滑鼠點也算
final class TapView: NSView {
    private let action: () -> Void

    init(mouse: Bool, _ action: @escaping () -> Void) {
        self.action = action
        super.init(frame: .zero)
        let g = NSClickGestureRecognizer(target: self, action: #selector(tapped))
        g.allowedTouchTypes = [.direct]
        if !mouse { g.buttonMask = 0 }
        addGestureRecognizer(g)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    @objc private func tapped() { action() }
}

// MARK: - 控制

// 面板蓋住螢幕頂端正中間一塊（平常滑鼠穿透），島的位置每秒讀 10 次（背景佇列）；
// 有東西在動時用螢幕更新率算彈簧，全部停下來就停掉，不讓 ProMotion 一直跑 120Hz
final class IslandController: NSObject {
    let state = NotchState()
    private let tracker = IslandTracker()
    private let queue = DispatchQueue(label: "com.crazyjimmy0623.deskmates.island")
    private var panel: NSPanel?
    private var screen: NSScreen?
    private var link: CADisplayLink?
    private var lastFrame: CFTimeInterval = 0
    private var ticks = 0               // 一秒 30 拍（讀狀態、電量那些照這個數）
    private var lastBeat: CFTimeInterval = 0   // poll 一秒叫 60 次；離上一拍 1/30 秒以上才算一拍（主執行緒忙、少叫幾次也不會變慢）
    private var hideWork: DispatchWorkItem?
    private var reading = false
    private var readingStatus = false
    private var generation = 0          // 換螢幕後丟掉舊的讀取結果
    private var readGen = -1            // 讀到島的那一次是第幾代（＝generation：這台螢幕的島讀到了）

    // 主島、整群的四個邊（minX minY maxX maxY），展開
    private var edges = (0..<4).map { _ in Spring(0, response: 0.3, damping: 0.86, eps: 0.05) }
    private var groupEdges = (0..<4).map { _ in Spring(0, response: 0.3, damping: 0.86, eps: 0.05) }
    private var seenEdges = (0..<2).map { _ in Spring(0, response: 0.3, damping: 0.86, eps: 0.05) }   // 主島加緊貼的小泡泡：左、右
    private var open = Spring(0, response: 0.42, damping: 0.72)
    private var reveal = Spring(1, response: 0.5, damping: 1)   // 黑條上的字：卡片收回黑條後才淡進來
    private var hover = Spring(0, response: 0.14, damping: 0.9)  // 滑鼠在系統的島上：黑條跟著島長大（快長、慢縮）
    private var cardHalf = Spring(CardLayout.width / 2, response: 0.34, damping: 0.86, eps: 0.05)   // 卡片半寬：換頁時跟著那一頁變
    private var cardBelow = Spring(0, response: 0.34, damping: 0.86)                               // 分頁那排搬到島下面
    private var hoverUntil: CFTimeInterval = 0                    // 滑鼠離開島後系統的島還大一下下，黑條留到這時候
    private var lastCard = CGRect.zero         // 上一拍的卡片
    private var shrinkMouse: CGPoint?          // 卡片從游標底下縮走那時游標在哪：游標沒動就不收（換到窄的那頁不會一點就收掉）
    private var editWide = false               // 編輯版面：長按那一下放開後才撐寬（按著時寬度跳，手上那格會跑掉）
    private static let hoverLift: CGFloat = 3.5
    private var walkers: [Walker] = []  // 每個 Claude、GPT／Gemini 各一隻小騎士，最多 maxWalkers 隻
    private var knight = Walker.makeKnight()
    private var aiLines: [String: String] = [:]   // 每隻 AI 上次說的那句（變了才冒泡泡）
    private var talkUntil = Date.distantPast
    private var mates: [Walker] = []    // Deskmates 動態島模式：你的角色、居民、AI 夥伴，取代小騎士和小怪物
    private var lastRoomBody = CGSize.zero
    private var lastPoll: CFTimeInterval = 0
    private var lastHalf: CGFloat = 0
    private static let maxWalkers = 6
    private let watchQueue = DispatchQueue(label: "com.crazyjimmy0623.deskmates.watch", qos: .utility)
    private let unityWatch = UnityWatch()   // 只在 watchQueue 上用
    private var readingWatch = false
    private var agents = Set<Walker.Kind>()   // 現在在跑的 GPT／Gemini
    private var mic = false
    private var compileStart: Date?
    private var bubbleWork: DispatchWorkItem?
    private var tempBubble: String?      // 一下下的話（編譯好了、Play），編譯中的話優先
    private var dragTabbed = false       // 這次拖檔案已經切到托盤了
    private var lastRawHalf: CGFloat = 0
    private var dragID: String?         // 正被滑鼠抓著拖的那隻（島邊的角色）
    private var dragMonitor: Any?
    private var editMonitors: [Any] = []
    private let mediaQueue = DispatchQueue(label: "com.crazyjimmy0623.deskmates.media", qos: .utility)
    private var readingBatteries = false
    private var dragBase = 0             // 滑鼠放開時拖曳剪貼簿的編號；按著時變了＝正在拖東西
    private var dragging = false
    private var musicKey = ""            // 換歌才重抓封面
    private var readingMusic = false
    private var island = CGRect.zero    // 主島現在真正的位置（面板座標，沒平滑）
    private var group = CGRect.zero     // 主島加旁邊的小泡泡（沒平滑）
    private var near = CGRect.zero      // 主島加緊貼著它的小泡泡（沒平滑）
    private var pieces: [CGRect] = []   // 島和旁邊的小泡泡，一塊一塊
    private var expanded = false
    private var primed = false
    private var tapPanel: NSPanel?       // 島兩邊那條上面一塊透明的，接手指（觸控沒有「滑鼠移過去」）
    private var closedAt = Date.distantPast   // 上次收起來的時間（記得分頁）
    private var sticky = false                // 快捷鍵打開的：滑鼠動了也不收，再按一次或點外面才收
    private var hotKey: HotKey?
    private var recordLink: AnyCancellable?
    private var bodyLink: AnyCancellable?
    private var hotKeySpec = ""
    private var keyMonitors: [Any] = []
    private let shots = ScreenshotWatch()
    private var scrollAcc = CGSize.zero
    private var scrollAt = Date.distantPast
    private var scrollSkipped = false         // 這次滑動已經切過歌了（慣性的那幾格不再切）
    private let terminalQueue = DispatchQueue(label: "com.crazyjimmy0623.deskmates.terminal")   // 開新桌面會等好幾秒，不佔音樂那條
    private var dismissPanel: NSPanel?   // 用手點開時蓋滿螢幕，點卡片外面收起來
    private var touchMode = false
    private var touchMouse = CGPoint.zero   // 用手點開那時游標在哪（游標一動＝改用滑鼠了）
    private var mouseMonitors: [Any] = []   // 觸控模式時聽滑鼠真的在動（事件監聽器收不到手指）

    static let size = CGSize(width: 1080, height: 480)
    // 除錯：DESKMATES_PIN=1 卡片一直開著（截圖看版面不用動滑鼠），=tray／wallpaper／pomodoro／room／mates 開在托盤／桌布／番茄鐘／房間／夥伴分頁，=house 蓋房子的土地藍圖、=draw 自己畫、=cheer 招募頁演一次翻牌和慶祝（假的，不動存檔）
    private let pin: String? = {
        let v = ProcessInfo.processInfo.environment["DESKMATES_PIN"]
        return v == "1" || v == "wallpaper" || v == "tray" || v == "pomodoro" || v == "git" || v == "settings" || v == "room" || v == "mates" || v == "house" || v == "draw" || v == "layout" || v == "cheer" || v == "name" ? v : nil
    }()

    func start() {
        layout()
        SelfTest.run({ [weak self] in self?.panel }, expand: { [weak self] on in self?.setExpanded(on) }, show: { [weak self] e in self?.state.show(e) })     // 除錯：DESKMATES_TEST 送一串假的滑鼠動作
        readStatus(battery: true)
        watchPower()
        readWatchers()
        readBatteries()
        state.refreshMusic = { [weak self] in self?.readMusic() }
        state.focusSession = { [weak self] c in self?.focus(c) }
        registerHotKey()
        var style = Config.shared.islandStyle, place = Config.shared.islandScreen
        ConfigStore.shared.onChange = { [weak self] in   // 設定卡改了：快捷鍵、截圖、剪貼簿跟著開關
            guard let self else { return }
            if !self.state.settingsUI.recording { self.registerHotKey() }
            self.shots.start()
            self.state.clips.start()
            if Config.shared.islandStyle != style { style = Config.shared.islandStyle; self.layout() }   // 島的樣子換了
            if Config.shared.islandScreen != place {    // 島換螢幕（還是同一台就不重排，不然開著的設定卡會被收掉）
                place = Config.shared.islandScreen
                if Self.pickScreen()?.frame != self.screen?.frame { self.layout() }
            }
        }
        state.layoutUI.onBegin = { [weak self] in     // 在設定卡上按「編輯版面」：先回到某一頁
            guard let st = self?.state else { return }
            if case .page = st.tab { return }
            st.home()
        }
        state.settingsUI.editLayout = { [weak self] in self?.state.layoutUI.begin() }
        state.settingsUI.done = { [weak self] in
            self?.touchClose()
            self?.setExpanded(false)
        }
        recordLink = state.settingsUI.$recording.dropFirst().sink { [weak self] on in self?.recordHotKey(on) }
        // 換頁、進出編輯版面、版面改了：下面那排的高度可能變了，馬上重算（不等下一次讀島）
        bodyLink = state.objectWillChange.sink { [weak self] _ in
            DispatchQueue.main.async { if let self, self.primed { self.publish() } }
        }
        if ConfigStore.shared.firstRun {   // 第一次打開：島自己長出設定卡
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
                guard let self else { return }
                self.touchOpen(sticky: true)
                self.state.tab = .settings
            }
        }
        shots.found = { [weak self] urls in self?.state.tray.add(urls) }
        state.shot.collapse = { [weak self] in self?.touchClose(); self?.setExpanded(false) }
        state.shot.done = { [weak self] url in
            self?.state.tray.add([url])
            self?.shotNote(url.pathExtension == "mov" ? L("錄好了，在托盤", "Saved to the tray") : L("截好了，在托盤", "Saved to the tray"))
        }
        state.shot.changed = { [weak self] in self?.showBubble() }
        shots.start()
        state.clips.start()
        NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] e in
            guard let self, self.expanded, self.state.overMusic, self.state.music != nil else { return e }
            self.musicScroll(e)
            return nil
        }
        state.openPlayer = { [weak self] m in
            self?.touchClose()
            self?.setExpanded(false)
            self?.mediaQueue.async { PlayerFocus.run(m) }
        }
        state.openTerminal = { [weak self] d in
            self?.touchClose()
            self?.setExpanded(false)
            self?.terminalQueue.async {
                if let why = NewTerminal.open(on: d) { DispatchQueue.main.async { self?.say(why) } }
            }
        }
        state.pomodoro.announce = { [weak self] m in self?.say(m) }
        state.pomodoro.save = { [weak self] f, r in self?.state.desk.savePomodoro(focus: f, rest: r) }
        state.desk.onPomodoro = { [weak self] f, r in self?.state.pomodoro.apply(focus: f, rest: r) }
        state.pomodoro.onPhase = { [weak self] p, ends, total in
            self?.state.desk.focus(phase: p == .focus ? "focus" : p == .rest ? "break" : nil, endsAt: ends, total: total)
        }
        state.pomodoro.reward = { [weak self] minutes, done in
            guard let self else { done(nil); return }
            self.state.desk.focusDone(minutes: minutes, done: done)
        }
        if pin != nil {
            setExpanded(true)
            if let pin, Config.allElements.contains(pin) { state.show(pin) }     // DESKMATES_PIN=git：停在放著它的那一頁
            if pin == "settings" { state.tab = .settings }
            if pin == "layout" { state.layoutUI.begin() }
            if pin == "room" { state.tab = .room }
            if pin == "house" { state.tab = .room; state.roomUI.shelf = "house"; state.desk.buildOp("edit", ["on": true]) }
            if pin == "draw" { state.show("mates"); state.matesUI.page = .studio; state.matesUI.drawMode = true }
            if pin == "name" { state.show("mates"); state.matesUI.page = .studio; state.matesUI.drawMode = false }     // 創角（拼零件）：測名字那一格
            if pin == "cheer" {
                state.show("mates")
                state.matesUI.page = .gacha
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [state] in
                    guard let c = state.desk.collection else { return }
                    // 每種稀有度挑幾個湊十個，第二個當重複的
                    let picks = ["common", "rare", "epic", "legend"].flatMap { r in c.items.filter { $0.rarity == r }.prefix(3) }.prefix(10)
                    state.matesUI.pulled = picks.enumerated().map { PullResult(id: $1.id, duplicate: $0 == 1) }
                    state.matesUI.reveal(picks.count)
                    let best = picks.last { $0.rarity == "legend" } ?? picks.last
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) {
                        guard let best else { return }
                        state.matesUI.celebrate(Cheer(icon: best.id, title: best.name, sub: L("傳說・新夥伴！", "Legendary · new!"),
                                                      color: Color(hex: c.rarity[best.rarity]?.color ?? "#ffffff"), big: true))
                    }
                }
            }
        }
        if !AXIsProcessTrusted() {
            _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
        }
        // 螢幕睡了、醒了（鎖定、切使用者是 IslandSpace 在聽）
        let ws = NSWorkspace.shared.notificationCenter
        ws.addObserver(forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main) { [weak self] _ in self?.screensAsleep = true; self?.sleepNoticeAt = CACurrentMediaTime() }
        ws.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { [weak self] _ in self?.screensAsleep = false; self?.sleepNoticeAt = CACurrentMediaTime() }
        // .common：開右鍵選單、拖視窗時也照常跑
        RunLoop.main.add(Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in self?.poll() }, forMode: .common)
        // 島邊的角色可以抓起來拖：按下時滑鼠在哪一隻上就抓那隻，放開就放下（位置在 stepWalkers 跟著滑鼠）
        dragMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .leftMouseUp]) { [weak self] e in
            guard let self, let panel = self.panel, e.window === panel else { return e }
            if e.type == .leftMouseDown, !self.expanded, let id = self.underMouse { self.dragID = id; return nil }
            if e.type == .leftMouseUp, self.dragID != nil { self.dragID = nil; return nil }
            return e
        }
        // 編輯版面時點卡片外面（別的 App、桌面、房間視窗）＝編輯好了，不用按「完成」
        let outside: (NSEvent) -> Void = { [weak self] e in
            guard let self, self.state.layoutUI.editing, let panel = self.panel else { return }
            let m = e.window.map { $0.convertPoint(toScreen: e.locationInWindow) } ?? e.locationInWindow   // 按下那一刻的位置
            let p = CGPoint(x: m.x - panel.frame.minX, y: panel.frame.maxY - m.y)
            if !CardLayout.current(self.state.geo).rect.contains(p) { self.state.layoutUI.end() }
        }
        let clicks: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        if let g = NSEvent.addGlobalMonitorForEvents(matching: clicks, handler: outside) { editMonitors.append(g) }
        if let l = NSEvent.addLocalMonitorForEvents(matching: clicks, handler: { outside($0); return $0 }) { editMonitors.append(l) }
    }

    func layout() {
        SelfTest.armFlight()
        guard let scr = Self.pickScreen() else {
            panel?.orderOut(nil)
            screen = nil
            generation += 1
            return
        }
        screen = scr
        CardLayout.screenW = scr.frame.width
        generation += 1
        queue.async { [tracker] in tracker.reset() }
        // 面板跟螢幕一樣寬：島邊的角色可以一路走到螢幕兩邊；卡片還是照 Self.size 的寬度長
        let hole = IslandTracker.hole(scr), sz = CGSize(width: scr.frame.width, height: Self.size.height)
        let frame = NSRect(x: scr.frame.minX, y: scr.frame.maxY - sz.height, width: sz.width, height: sz.height)

        if panel == nil {
            let p = IslandPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                                backing: .buffered, defer: false)
            p.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.mainMenuWindow)) + 3)
            p.collectionBehavior = [.canJoinAllSpaces, .transient, .fullScreenAuxiliary, .ignoresCycle]
            p.isOpaque = false
            p.backgroundColor = .clear
            p.hasShadow = false
            p.ignoresMouseEvents = true
            p.contentView = FirstClickHost(rootView: IslandView(s: state, size: sz))
            p.releaseHold = { [weak self] at in self?.state.layoutUI.releaseHold(at: at) ?? false }
            panel = p
            let l = p.contentView!.displayLink(target: self, selector: #selector(step(_:)))
            l.isPaused = true
            l.add(to: .main, forMode: .common)
            link = l
        }
        if let h = panel?.contentView as? FirstClickHost<IslandView>, h.rootView.size != sz { h.rootView = IslandView(s: state, size: sz) }
        panel?.setFrame(frame, display: true)
        panel?.orderFrontRegardless()
        if let p = panel { IslandSpace.shared?.adopt(p) }      // 切換空間時島不跟著滑走（IslandSpace.swift）
        if tapPanel == nil {
            // 滑鼠靠近就會打開，所以接手指那塊不收滑鼠；收起用的那張滑鼠點也收
            tapPanel = Self.overlay(level: Int(CGWindowLevelForKey(.mainMenuWindow)) + 3, mouse: false) { [weak self] in self?.touchOpen() }
            dismissPanel = Self.overlay(level: Int(CGWindowLevelForKey(.mainMenuWindow)) + 2, mouse: true) { [weak self] in self?.touchClose() }
            state.dismissTap = { [weak self] in self?.touchClose() }
        }
        tapPanel?.orderOut(nil)        // poll 擺到對的位置再出來
        touchClose()
        primed = false
        apply(.items([]), hole: hole)    // 先放在相機孔，讀到島再彈過去
        readIsland()
    }

    /// 島放哪個螢幕（設定卡選的）：有瀏海那台（沒有就主螢幕）、主螢幕（選單列那台）、跟著滑鼠
    static func pickScreen() -> NSScreen? {
        let all = NSScreen.screens
        if let i = SelfTest.flyTo, !all.isEmpty { return all[i % all.count] }
        switch Config.shared.islandScreen {
        case "main": return all.first
        case "mouse":
            let m = NSEvent.mouseLocation
            return all.first { NSMouseInRect(m, $0.frame, false) } ?? all.first
        default: return all.first { $0.safeAreaInsets.top > 0 } ?? all.first     // NSScreen.main 是作用中視窗那台，會跟著跳
        }
    }

    /// 跟著滑鼠換螢幕：小人躲回島後面，這邊的島收起來、新螢幕同時長出來（IslandSwap）
    private var moving = false
    private var swap: IslandSwap?
    private func moveScreen() {
        guard !moving, let p = panel else { return }
        moving = true
        state.crowd.tuckAt = CACurrentMediaTime()      // 小人先躲回島後面，島才收
        let s = IslandSwap(from: blackRect(in: p), level: p.level.rawValue + 1) { [weak self] in
            guard let self, let p = self.panel else { return nil }
            return self.blackRect(in: p)       // 每一格都重看：新螢幕的島長到一半位置變了也跟得上
        }
        swap = s
        s.run(prepare: { [weak self] in      // 一樣的黑已經疊在上面了：這時才收掉真的島、搬到新螢幕（很花時間，搬完才開始動）
            guard let self else { return }
            self.panel?.alphaValue = 0
            self.layout()
            self.publish()
        }, ready: { [weak self] in
            guard let self else { return true }
            return self.readGen == self.generation
        }, landed: { [weak self] in
            guard let self else { return }
            self.emerge()
            self.panel?.alphaValue = 1
        }, done: { [weak self] in
            guard let self else { return }
            self.panel?.alphaValue = 1
            self.state.crowd.tuckAt = 0
            self.swap = nil
            self.moving = false
        })
    }

    /// 新螢幕的島長好、真的島出來那一格：小人從島後面彈出來，黑條上的電量、時間重新滑出來（不然一下全冒出來）
    private func emerge() {
        state.crowd.tuckAt = 0
        state.crowd.emergeAt = CACurrentMediaTime()
        reveal.snap(0)
        reveal.target = 1
        publish()
        state.crowd.screen?.update()
        wake()
    }

    /// 現在黑的那塊（黑條，沒有就主島）在螢幕上的位置
    private func blackRect(in p: NSWindow) -> CGRect {
        let g = state.geo, r = g.bar.width > 0 ? g.bar : g.island
        return CGRect(x: p.frame.minX + r.minX, y: p.frame.maxY - r.maxY, width: r.width, height: r.height)
    }

    // 要說的話排隊，一句一句來（升級＋成就常常一起到）；說在卡片的時間格上
    private var sayQueue: [String] = []
    private var saying = false              // 正在說一句，或說完停一下的那段
    private var sayRetry: DispatchWorkItem?

    func say(_ raw: String) {
        let msg = raw.isEmpty ? L("嗨！", "Hi!") : raw
        if msg != state.message, !sayQueue.contains(msg), sayQueue.count < 5 { sayQueue.append(msg) }
        sayNext()
    }

    private func sayNext() {
        guard !saying, !sayQueue.isEmpty else { return }
        // 看不到就等一下再試：鎖著、螢幕睡了、正在拉截圖的框或錄影（不然會被拍進去）、換螢幕途中、卡片開著但停在沒有時間格的那頁（你在看別的）
        if unseen || state.shot.picking || state.shot.recording || moving || (expanded && anyPage("clock") && !state.on("clock")) {
            sayRetry?.cancel()
            let w = DispatchWorkItem { [weak self] in self?.sayNext() }
            sayRetry = w
            DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: w)
            return
        }
        saying = true
        state.message = sayQueue.removeFirst()
        setExpanded(true)
        state.show("clock")
        NSSound(named: "Pop")?.play()
        NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)   // 手指在觸控板上會輕輕震一下
        hideWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.state.message = nil
            self.hideWork = nil
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in      // 停一下再說下一句
                self?.saying = false
                self?.sayNext()
            }
        }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 4, execute: work)
    }

    private func setExpanded(_ v: Bool) {
        guard v != expanded, !(v && (state.shot.picking || moving)) else { return }     // 換螢幕途中也不打開（搬完會被收掉）     // 正在拉截圖的框：什麼都不打開卡片（不然會被拍進去）
        expanded = v
        shrinkMouse = nil
        lastCard = .zero
        Hover.shared.clear()       // 開、收的那一下不算指著誰（收起來時畫面不一定會說滑鼠離開了）
        if v {
            state.rescan()
            state.tray.prune()
            // 收起來沒多久又打開：停在上次的分頁；不然回第一頁
            let keep = Date().timeIntervalSince(closedAt) < (Config.shared.rememberTabMinutes ?? 3) * 60
            if !keep { state.home() }
            if state.shot.recording {       // 錄影中：打開就是停止鍵那頁；那格被拿掉了就直接停下來存好
                if state.pagesShown.contains(where: { $0.items.contains("shot") }) { state.show("shot") } else { state.shot.stop() }
            }
            if state.on("git") { state.git.refresh(force: true) } else if anyPage("git") { state.git.refresh() }
            musicShown = false; batteryCardShown = false        // 歌、電量由 reads() 在那一格出現的那一拍讀
        }
        if !v { closedAt = Date(); sticky = false; state.overMusic = false; state.settingsUI.recording = false; state.layoutUI.end(); (panel as? IslandPanel)?.endTyping() }
        open.target = v ? 1 : 0
        open.damping = v ? 0.72 : 1      // 打開彈一下，收回不彈（不然在 0 附近閃）
        if v { reveal.snap(0) }          // 打開時字馬上收掉（卡片從黑條長出來會蓋住）
        wake()
    }

    private var screensAsleep = CGDisplayIsAsleep(CGMainDisplayID()) != 0
    private var sleepNoticeAt = 0.0     // 上次收到螢幕睡著、醒來的通知
    /// 沒人看得到島：螢幕睡了，或鎖著、切到別的使用者（IslandSpace 把島藏起來了）
    private var unseen: Bool { screensAsleep || IslandSpace.shared?.hidden == true }

    private var musicShown = false, batteryCardShown = false      // 上一拍音樂格、電池格在不在畫面上（而且讀過了）
    /// 有沒有哪一頁放著這個元素
    private func anyPage(_ e: String) -> Bool { state.pagesShown.contains { $0.items.contains(e) } }

    /// 照拍子讀的那些（ticks 一秒 30 拍）
    private func reads() {
        if ticks % 30 == 0 { readStatus(battery: ticks % 600 == 0) }   // Claude 每秒、電池每 20 秒
        if ticks % 60 == 0 { readWatchers(); state.desk.read() }        // Unity、GPT／Gemini、麥克風、Deskmates 每 2 秒
        // 下面三個卡片收著＝沒人看，不讀
        // 那一格出現的那一拍馬上讀（上一次還在讀就下一拍再試）
        let battery = expanded && state.on("battery"), wasBattery = readingBatteries   // 電量：這頁有電池格才讀，每分鐘
        if battery && (!batteryCardShown || ticks % 1800 == 900) { readBatteries() }
        batteryCardShown = battery && (batteryCardShown || !wasBattery)
        let music = expanded && state.on("music"), wasMusic = readingMusic             // 歌：這頁有音樂格才讀，3 秒一次（進度條自己推）
        if music && (!musicShown || ticks % 90 == 15) { readMusic() }
        musicShown = music && (musicShown || !wasMusic)
        if expanded && ticks % 300 == 150 && anyPage("git") { state.git.refresh() }    // Git 分頁上的數字（GitWatch 自己一分鐘最多讀一次）
        if ticks % 30 == 0 && state.shot.recording { showBubble() }     // 島邊的錄影秒數
    }

    private func poll() {
        guard let panel, screen != nil else { return }
        // 角色走路、滑鼠一秒 60 次；下面這些讀取一秒 30 拍就夠
        let t = CACurrentMediaTime()
        let beat = t - lastBeat >= 1.0 / 30 - 0.004
        if beat {
            lastBeat = t
            ticks += 1
            if ticks % 30 == 0 {      // 睡著、醒來、鎖定、解鎖的通知漏掉了也跟得上：一秒照系統現在說的對一次
                if t - sleepNoticeAt > 5 { screensAsleep = CGDisplayIsAsleep(CGMainDisplayID()) != 0 }    // 通知比螢幕真的睡著先到
                IslandSpace.shared?.recheck()
            }
            // 跟著滑鼠：滑鼠到別的螢幕、卡片收著時，島搬過去
            if ticks % 10 == 0, !moving, Config.shared.islandScreen == "mouse", !expanded, let cur = screen,
               let to = Self.pickScreen(), to.frame != cur.frame { moveScreen(); return }
            if unseen {
                // 沒人看得到：不走路、不重畫（白白吃 CPU）。讀狀態那些照原本的拍子做：回來時是最新的
                reads()
                return
            }
            // 島換螢幕的那半秒什麼都不讀（新螢幕的島讀到一次就好）：每讀一次畫面要重排，動畫會頓一兩格
            let swapping = moving && readGen == generation
            if ticks % (expanded ? 1 : 3) == 0, !swapping { readIsland() }    // 卡片開著時島一變就跟上，不然被長大的島蓋住
            if !moving { reads() }
        } else if unseen { return }

        let m = NSEvent.mouseLocation
        let p = CGPoint(x: m.x - panel.frame.minX, y: panel.frame.maxY - m.y)
        let now = CACurrentMediaTime()
        let dt = lastPoll == 0 ? 1.0 / 60 : min(now - lastPoll, 0.1)   // 照真的經過時間走；卡住很久也不瞬移
        lastPoll = now
        let (bodyH, bodyW) = roomBody
        if CGSize(width: bodyW, height: bodyH) != lastRoomBody {   // 換到房間分頁、開抽屜：卡片要重新長
            lastRoomBody = CGSize(width: bodyW, height: bodyH)
            publish()      // 彈簧都停了也要把新的大小送出去
        }
        let card = CardLayout.card(for: state.geo)
        if beat { roomTick() }
        if dragID != nil && NSEvent.pressedMouseButtons & 1 == 0 { dragID = nil }    // 在別的地方放開了
        let (lobe, under) = stepWalkers(dt, mouse: p)
        underMouse = under
        let onSystem = pieces.contains { $0.contains(p) }
        let drawn = CardLayout.current(state.geo).rect

        // 正在拖檔案：滑鼠按著、拖曳剪貼簿換了、裡面有檔案
        let pb = NSPasteboard(name: .drag)
        if NSEvent.pressedMouseButtons & 1 == 0 {
            dragBase = pb.changeCount
            dragging = false
            dragTabbed = false
        } else if !dragging && pb.changeCount != dragBase {
            dragging = pb.types?.contains(.fileURL) ?? false
            dragBase = pb.changeCount
        }
        let approach = CGRect(x: island.midX - 220, y: 0, width: 440, height: island.maxY + 60)
        if touchMode && (!expanded || (!sticky && hypot(m.x - touchMouse.x, m.y - touchMouse.y) > 2)) {
            endTouch()           // 游標動了＝改用滑鼠，回到滑鼠離開就收
        }
        placeTapPanel()
        // 滑鼠在看得到的島上（亮麥克風時比相機孔寬；多算旁邊 4 點，比系統早一點長）。
        // 卡片開著也算：滑鼠經過島再離開，卡片縮回來時島還大著，黑條要已經跟著大
        let wide = near
        let seenHalf = max(state.crowd.half, wide.width / 2)
        let seen = CGRect(x: wide.midX - seenHalf, y: island.minY - 1, width: seenHalf * 2, height: island.height + 1)
        if ([seen] + pieces).contains(where: { $0.insetBy(dx: -4, dy: -4).contains(p) }) { hoverUntil = now + 0.6 }
        let overIsland: CGFloat = now < hoverUntil ? 1 : 0
        if hover.target != overIsland {
            hover.target = overIsland
            hover.response = overIsland > 0 ? 0.14 : 0.3
        }

        if expanded {
            // 卡片還在變大變小時，滑鼠在畫出來的那張上也算在裡面
            // 編輯版面中：拖著不收；滑鼠要離卡片 120 點遠才收（拖的時候常常滑出去一點）
            state.layoutUI.unstick()
            let editing = state.layoutUI.editing && (NSEvent.pressedMouseButtons & 1 != 0 || card.insetBy(dx: -120, dy: -120).contains(p))
            let typing = (panel as? IslandPanel)?.typing ?? false       // 正在打名字：滑鼠滑出去也不收
            if card.width < lastCard.width - 0.5, lastCard.contains(p), shrinkMouse == nil { shrinkMouse = p }
            if let s = shrinkMouse, card.contains(p) || hypot(p.x - s.x, p.y - s.y) > 2 { shrinkMouse = nil }
            lastCard = card
            if !touchMode && !card.contains(p) && !drawn.contains(p) && !(dragging && approach.contains(p)) && state.message == nil && pin == nil && !editing && !typing && shrinkMouse == nil {
                setExpanded(false)
            }
        } else if dragging && approach.contains(p) {
            setExpanded(true)    // 拖檔案到島上：打開托盤
        } else if lobe && !onSystem && dragID == nil && !state.shot.picking {      // 正在拉截圖的框：不打開（不然會被拍進去）
            setExpanded(true)    // 摸到島兩邊的電量、時間（摸到角色不打開，角色可以拖）
        }
        if expanded && dragging && approach.contains(p) && !dragTabbed {   // 拖檔案靠近島：切到托盤（卡片本來就開著也一樣）
            dragTabbed = true
            // 桌布那頁開著（上面沒有托盤）：留在這裡，放下來的影片才是加桌布
            if !(state.on("wallpaper") && !state.on("tray")) { withAnimation(.easeInOut(duration: 0.18)) { state.show("tray") } }
        }
        // 只有滑鼠在畫出來的卡片上才接點擊；卡片外、還有島和小泡泡本身（音樂暫停之類）穿透給底下
        // 用手點開的：整張面板都接（手指點哪裡事先不知道），面板裡卡片外面的地方由 IslandView 收
        // 卡片收著時，滑鼠指著島邊的角色（或正在拖）也接，才抓得起來
        panel.ignoresMouseEvents = touchMode ? false : !((expanded && drawn.contains(p) && !onSystem) || (!expanded && !dragging && (under != nil || dragID != nil)))
        wake()
    }

    // MARK: 觸控

    // 一塊透明的小視窗，點一下就叫 action（手指一定收，mouse＝滑鼠也收）
    private static func overlay(level: Int, mouse: Bool, _ action: @escaping () -> Void) -> NSPanel {
        let p = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 10, height: 10), styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        p.level = NSWindow.Level(rawValue: level)
        p.collectionBehavior = [.canJoinAllSpaces, .transient, .fullScreenAuxiliary, .ignoresCycle]
        p.isOpaque = false
        p.backgroundColor = NSColor.black.withAlphaComponent(0.002)
        p.hasShadow = false
        p.ignoresMouseEvents = false
        p.contentView = TapView(mouse: mouse, action)
        return p
    }

    // 接手指的那塊放在島兩邊那條（電量、時間）上：從螢幕頂到島底下一點，至少 36 點高（觸控的目標大小）
    private func placeTapPanel() {
        guard let panel, let tap = tapPanel else { return }
        let gi = state.geo.seen
        guard !expanded, Crowd.cover(gi) > 0, gi.width > 0 else {
            if tap.isVisible { tap.orderOut(nil) }
            return
        }
        let b = Crowd.bar(island: gi, vis: state.crowd.half)
        let h = max(gi.maxY + 4, b.maxY + 4, 36)
        let r = NSRect(x: panel.frame.minX + b.minX, y: panel.frame.maxY - h, width: b.width, height: h)
        let f = tap.frame
        if abs(r.minX - f.minX) + abs(r.minY - f.minY) + abs(r.width - f.width) + abs(r.height - f.height) > 0.5 {
            tap.setFrame(r, display: false)
        }
        if !tap.isVisible { tap.order(.above, relativeTo: panel.windowNumber); IslandSpace.shared?.adopt(tap) }   // 面板收合時不接點擊，放上面才不會被它擋到手指
    }

    private func registerHotKey() {
        let spec = Config.shared.hotkey ?? "ctrl+option+space"
        if hotKey != nil && spec == hotKeySpec { return }   // 沒換就不重來（別的設定改了也會叫到這裡）
        hotKey = nil   // 先放掉舊的，同一組才註冊得回去
        hotKey = HotKey(spec) { [weak self] in self?.toggleByKey() }
        hotKeySpec = spec
    }

    // 錄快捷鍵：先放掉現在的（按同一組也錄得到），下一個有修飾鍵的組合就是新的；Esc 取消
    private func recordHotKey(_ on: Bool) {
        keyMonitors.forEach { NSEvent.removeMonitor($0) }
        keyMonitors = []
        guard on else { registerHotKey(); return }
        hotKey = nil
        let handle: (NSEvent) -> Void = { [weak self] e in
            guard let self, self.state.settingsUI.recording else { return }
            if e.keyCode == 53 { self.state.settingsUI.recording = false; return }
            guard let spec = HotKey.spec(from: e) else { return }
            // 這組被別的程式用掉了（註冊不起來）：不存，繼續等下一組；原本那組在結束錄的時候註冊回去
            guard HotKey(spec, action: {}) != nil else { NSSound.beep(); return }
            self.state.settingsUI.recording = false
            ConfigStore.shared.update { $0.hotkey = spec }
        }
        if let g = NSEvent.addGlobalMonitorForEvents(matching: .keyDown, handler: handle) { keyMonitors.append(g) }
        if let l = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { handle($0); return nil }) { keyMonitors.append(l) }
    }

    // 快捷鍵：開著就收，收著就打開（滑鼠不在島上也不會自己收）
    private func toggleByKey() {
        if moving { return }      // 正在換螢幕：等搬完
        // 跟著滑鼠：還沒搬過去（每 1/3 秒才看一次）就先搬，卡片才開在滑鼠那台
        if !expanded, Config.shared.islandScreen == "mouse", let cur = screen, let to = Self.pickScreen(), to.frame != cur.frame { layout() }
        if expanded {
            touchClose()
            setExpanded(false)
        } else {
            touchOpen(sticky: true)
        }
    }

    // 音樂小卡上兩指滑：上下調音量、左右切歌
    private func musicScroll(_ e: NSEvent) {
        if e.phase == .began || Date().timeIntervalSince(scrollAt) > 0.4 { scrollAcc = .zero; scrollSkipped = false }
        scrollAt = Date()
        if scrollSkipped { return }      // 一次滑動（含慣性）只切一首
        scrollAcc.width += e.scrollingDeltaX
        scrollAcc.height += e.scrollingDeltaY
        if abs(scrollAcc.width) > 70 && abs(scrollAcc.width) > abs(scrollAcc.height) * 1.5 {
            let next = scrollAcc.width < 0   // 往左滑＝下一首
            scrollSkipped = true
            MediaControl.send(next ? .next : .previous)
            NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in self?.readMusic() }
        } else if abs(scrollAcc.height) > 24 {
            let up = scrollAcc.height > 0
            scrollAcc.height = 0
            mediaQueue.async { Volume.nudge(up ? 6 : -6) }
        }
    }

    // 點清單裡的 Claude：收起卡片，跳到它的視窗
    private func focus(_ c: ClaudeSession) {
        touchClose()
        setExpanded(false)
        let tty = c.tty, app = c.app
        mediaQueue.async { SessionFocus.run(tty: tty, app: app) }
    }

    private func touchOpen(sticky keep: Bool = false) {
        guard !expanded, let scr = screen, let panel else { return }
        touchMode = true
        sticky = keep
        touchMouse = NSEvent.mouseLocation
        state.touchMode = true
        dismissPanel?.setFrame(scr.frame, display: false)
        dismissPanel?.order(.below, relativeTo: panel.windowNumber)
        if let d = dismissPanel { IslandSpace.shared?.adopt(d) }       // 跟島同一層，切空間時一起不動
        let moved: (NSEvent) -> Void = { [weak self] _ in if self?.sticky == false { self?.endTouch() } }   // 滑鼠動了（就算一下下又回原位）
        let kinds: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged, .rightMouseDragged, .scrollWheel]
        if let g = NSEvent.addGlobalMonitorForEvents(matching: kinds, handler: moved) { mouseMonitors.append(g) }
        if let l = NSEvent.addLocalMonitorForEvents(matching: kinds, handler: { moved($0); return $0 }) { mouseMonitors.append(l) }
        setExpanded(true)
    }

    private func touchClose() {
        if touchMode { setExpanded(false) }
        endTouch()
    }

    private func endTouch() {
        touchMode = false
        sticky = false
        if state.touchMode { state.touchMode = false }
        dismissPanel?.orderOut(nil)
        mouseMonitors.forEach { NSEvent.removeMonitor($0) }
        mouseMonitors = []
    }

    private var underMouse: String?

    // 走一格；回傳滑鼠有沒有摸到島兩邊的電量、時間，還有指著哪一隻露在島外面的
    private func stepWalkers(_ dt: Double, mouse p: CGPoint) -> (lobe: Bool, walker: String?) {
        let gi = state.geo.seen, b = state.bunSize     // 島旁邊多一顆小泡泡（放音樂）時，當成島變寬了
        // 有程式在用麥克風時系統畫的島（約 111 點）比讀到的相機孔寬：停的位置照 112 算，才不會停在島邊被切一半；
        // 島兩邊還有電量、時間那兩塊，大家走到那兩塊外面才露出來
        let vis = max(gi.width, mic ? 112 : 0) / 2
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
        let held = { (w: inout Walker, inner: CGFloat, width: CGFloat) in
            w.held = w.id == self.dragID
            if w.held { w.x = min(max(p.x - gi.midX, -far(inner, width)), far(inner, width)) }
        }
        held(&knight, innerK, wk)
        knight.clamp(far(innerK, wk))
        if let old = jolt { knight.jolt(old: old, new: raw, w: wk) }
        knight.busy = state.unity.compiling
        let quiet = (Config.shared.pomodoroQuiet ?? true) && state.pomodoro.phase == .focus   // 專注中：站著不亂跑
        _ = knight.step(dt, inner: innerK, outer: far(innerK, wk), w: wk, sleeping: state.art.resting(at: Date()) || quiet, look: look)
        syncMates()
        var gone: [String] = []
        for i in mates.indices {
            let w = WalkingLayer.width(mates[i], bun: b), inner = half + w / 2 + 2
            if let old = jolt { mates[i].jolt(old: old, new: raw, w: w) }
            held(&mates[i], inner, w)
            mates[i].clamp(far(inner, w))
            mates[i].busy = i == 0 && state.unity.compiling
            if !mates[i].step(dt, inner: inner, outer: far(inner, w), w: w, sleeping: mates[i].asleep || quiet, look: look) { gone.append(mates[i].id) }
        }
        if !gone.isEmpty { mates.removeAll { gone.contains($0.id) } }
        var i = 0, slot = 0, removed = false
        while i < walkers.count {
            let w = WalkingLayer.width(walkers[i], bun: b), inner = half + w / 2 + 2
            if let old = jolt { walkers[i].jolt(old: old, new: raw, w: w) }
            held(&walkers[i], inner, w)
            walkers[i].clamp(far(inner, w))
            let waiting = walkers[i].state == .waiting && !walkers[i].leaving
            let hush = quiet && walkers[i].state == .working && !walkers[i].leaving   // 等你、做完的照樣跳（要讓你知道）
            let alive = walkers[i].step(dt, inner: inner, outer: far(inner, w), w: w, slot: waiting ? slot : 0, sleeping: hush, look: look)
            if waiting { slot += 1 }
            if alive { i += 1 } else { walkers.remove(at: i); removed = true }
        }
        if removed { syncWalkers() }      // 空出位子給還沒有小人的
        let all = walkers + (mates.isEmpty ? [knight] : mates.reversed())   // 小騎士（或你的 Deskmates 角色）畫在最前面
        // 卡片打開時大家都看不到：停在打開前的樣子（那一層自己會淡到看不見）
        if !(expanded && open.value > 0.3) { state.crowd.walkers = all }
        state.crowd.screen?.update()
        if state.battery != state.crowd.battery { state.crowd.battery = state.battery }
        guard !expanded else { return (false, nil) }
        // 摸到島兩邊的電量、時間
        let lobes = CGRect(x: gi.midX - half, y: gi.minY, width: half * 2, height: min(gi.height, 40))
        let lobe = gi.height <= 50 && lobes.contains(p) && !lobes.insetBy(dx: Crowd.lobe, dy: 0).contains(p)
        // 指著哪一隻：跟畫的位置同一套（WalkingLayer），畫在最前面的先算
        let hit = all.reversed().first { w in
            WalkingLayer.shown(w, half: half, bun: b) &&
                WalkingLayer.frame(w, island: gi, bun: b).insetBy(dx: -4, dy: -4).contains(p)
        }
        return (lobe, hit?.id)
    }

    // Deskmates 開動態島模式：名單上每個角色一隻（新的從島裡走出來），關掉就換回小騎士。
    // 你離開電腦（sleep）走到島外站著睡；做完事（done）、在等你（wait）跳一下
    /// 卡片下面那排多大：照這一頁放的元素（有夥伴就高一點），編輯中下面多一排；房間分頁照 Deskmates 房間視窗的大小
    private var roomBody: (CGFloat, CGFloat) {
        if case .page = state.tab {
            let h = Element.height(state.page?.items ?? [])
            return (h + (state.layoutUI.editing ? CardLayout.shelfGap + CardLayout.shelf : 0), 0)
        }
        // 設定卡：有跨電腦同步那一列（兩行）時高一點，左邊那欄才放得完
        if state.tab == .settings { return (280, 0) }
        guard state.desk.active else { return (CardLayout.body, 0) }
        guard state.tab == .room else { return (CardLayout.body, 0) }
        return (min(max(RoomPage.height(state.desk), 120), DeskmatesLink.maxBody), 0)
    }

    /// 房間分頁開著：告訴 Deskmates 卡片給房子多大的地方、一秒抓 6 張畫面；離開就收工
    private var inRoom = false
    private func roomTick() {
        let now = expanded && state.tab == .room && state.desk.active
        if now != inRoom {
            inRoom = now
            if !now { state.desk.leaveRoom() }
        }
        guard now else { return }
        state.desk.view(maxW: 560, maxH: DeskmatesLink.maxBody - RoomPage.barH - 40)   // 右邊留給蓋房子的格子
        if ticks % 5 == 0 { state.desk.readRoomFrame() }
        if ticks % 30 == 0 { state.desk.buildOp("state") }   // 金幣、在 Deskmates 那邊開始蓋的，每秒對一次
    }

    // AI 頭上的泡泡：誰開始做新的事（換工具、換檔案、收到指令、做完、出錯）就說 3.5 秒；
    // 一次只一隻，最新的那隻說；沒人有新的事時，在等你的那隻一直說
    // 還在島後面的先不算新的（走出來才說，不然 3.5 秒過了還沒露臉）
    private func updateTalk(_ list: [MateInfo]) {
        let now = Date(), half = max(state.geo.seen.width, mic ? 112 : 0) / 2 + Crowd.cover(state.geo.seen)
        var fresh: Crowd.Talk?, waiting: Crowd.Talk?
        var alive = Set<String>()
        for m in list where m.ai && m.state != "leaving" {
            alive.insert(m.id)
            guard let w = mates.first(where: { $0.mateID == m.id }), WalkingLayer.shown(w, half: half, bun: state.bunSize) else { continue }
            let line = Self.aiLine(m)
            guard !line.isEmpty else { aiLines[m.id] = nil; continue }
            let t = Crowd.Talk(id: "mate:\(m.id)", text: line.count > 26 ? String(line.prefix(25)) + "…" : line)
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
    private static func aiLine(_ m: MateInfo) -> String {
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
    private static func doing(_ label: String) -> String {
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

    private func syncMates() {
        let desk = state.desk
        if desk.active {                      // Deskmates 管全部：Claude、GPT、Gemini 的小騎士走回島裡
            for i in walkers.indices where !walkers[i].leaving { walkers[i].leaving = true }
        }
        let list = desk.active ? desk.mates.filter { desk.sheets[$0.id] != nil } : []
        updateTalk(list)
        guard !list.isEmpty || !mates.isEmpty else { return }
        var next: [Walker] = []
        for m in list {
            let had = mates.first { $0.mateID == m.id }
            if had == nil && m.state == "leaving" { continue }    // 已經走回島裡了，Deskmates 還在等它下班
            var w = had ?? Walker(id: "mate:\(m.id)", kind: .mate, state: .working, since: Date())
            let f = desk.sheets[m.id]!.figure
            w.fig = CGSize(width: f.width + 2, height: f.height + 1)
            w.ai = m.ai
            w.asleep = m.state == "sleep"
            if m.state == "leaving" { w.leaving = true } else {
                w.leaving = false
                let s: ClaudeState = m.state == "wait" ? .waiting : m.state == "done" ? .done : .working
                if s != w.state { w.set(s, since: Date()) }
            }
            next.append(w)
        }
        for var old in mates where !list.contains(where: { $0.id == old.mateID }) {   // 不在名單上了：走回島裡
            old.leaving = true
            next.append(old)
        }
        mates = next
    }

    // Claude session、GPT／Gemini 清單變了：新的從島裡走出來，換狀態的換動作；
    // Claude 結束的走回島裡，GPT／Gemini 跑完的舉手跳、坐一下再走回去。最多 maxWalkers 隻，排名變動不會趕走在跑的
    private func syncWalkers() {
        guard !state.desk.active else { return }    // Deskmates 管全部（syncMates 把它們送回島裡）
        let sids = Set(state.sessions.map(\.id))
        for i in walkers.indices {
            switch walkers[i].kind {
            case .claude:
                walkers[i].leaving = !sids.contains(walkers[i].id)   // 先標走掉的，名額才算得對
            case .gpt, .gemini:
                if agents.contains(walkers[i].kind) {
                    if walkers[i].state != .working || walkers[i].leaving {   // 又跑起來了：回去工作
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

    // Unity、GPT／Gemini、麥克風（背景佇列，每 2 秒）
    private func readWatchers() {
        guard !readingWatch else { return }
        readingWatch = true
        watchQueue.async { [weak self, unityWatch] in
            let (u, builds) = unityWatch.read()
            let a = AgentWatch.read(), m = MicWatch.inUse()
            DispatchQueue.main.async {
                guard let self else { return }
                self.readingWatch = false
                if m != self.mic {            // 島看起來變寬、變窄了：看得到的那塊重算
                    self.mic = m
                    self.near = Self.near(self.island, self.pieces, mic: m)
                    self.seenEdges[0].target = self.near.minX
                    self.seenEdges[1].target = self.near.maxX
                    self.wake()
                }
                if let a, a != self.agents {          // 讀不到程序清單就先不動
                    self.agents = a
                    self.state.reviewers = SelfTest.demo ? [] : [Walker.Kind.gpt, .gemini].filter { a.contains($0) }
                    self.syncWalkers()
                }
                self.state.desk.forward(agents: Set(self.agents.map { $0 == .gpt ? "gpt" : "gemini" }))
                self.applyUnity(u, builds)
            }
        }
    }

    // Unity：編譯中小騎士站著等、旁邊說「編譯中…」，好了說一聲（編很久才跳卡片）；進 Play 說一聲；Build 做完跳卡片
    private func applyUnity(_ u: UnityStatus, _ builds: [(ok: Bool, seconds: Int)]) {
        let prev = state.unity
        if u != prev { state.unity = u }
        if u.compiling && !prev.compiling {
            compileStart = Date()
        } else if !u.compiling && prev.compiling && u.running && !u.lost {   // 編譯中把 Unity 關掉、伺服器失聯都不算編好
            let secs = Int(Date().timeIntervalSince(compileStart ?? Date()))
            flash(L("編譯好了！", "Compiled!"))
            if secs >= 30 { say(L("Unity 編譯好了（\(secs) 秒）", "Unity compiled (\(secs)s)")) }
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
    private func flash(_ text: String) {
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

    private var shotSaid: String?
    private var shotWork: DispatchWorkItem?
    private func shotNote(_ text: String) {
        shotSaid = text
        shotWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.shotSaid = nil; self?.showBubble() }
        shotWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 3, execute: work)
        showBubble()
    }

    private func showBubble() {
        let rec = state.shot.recordingSince.map { "● " + L("錄影中 ", "Recording ") + ShotTool.elapsed($0, Date()) }
        let b = rec ?? shotSaid ?? (state.unity.compiling ? L("編譯中…", "Compiling…") : tempBubble)
        if state.crowd.bubble != b { state.crowd.bubble = b }
    }

    // 所有裝置的電量（背景；卡片打開時、每分鐘）
    private func readBatteries() {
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

    // 正在播的歌（卡片開著時每秒，背景佇列）；換歌才重抓封面（Music 才抓得到）
    private func readMusic() {
        if SelfTest.demo { if state.music == nil { state.music = SelfTest.demoMusic }; return }
        guard !readingMusic else { return }
        readingMusic = true
        let lastKey = musicKey
        mediaQueue.async { [weak self] in
            let np = MediaControl.read()
            let key = np.map { "\($0.app)\u{1}\($0.title)\u{1}\($0.artist)\u{1}\($0.duration)" } ?? ""
            // 換歌才抓封面；這次沒抓到下次再試
            let art: NSImage?? = key == lastKey ? .none : .some(np?.app == "com.apple.Music" ? MediaControl.musicArtwork() : nil)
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
                if a != nil || np?.app != "com.apple.Music" { self.musicKey = key }
            }
        }
    }

    private func readIsland() {
        guard !reading, let scr = screen else { return }
        if IslandTracker.drawn(scr) != nil {   // 自己畫的島：不用讀系統的
            readGen = generation
            apply(.items([]), hole: IslandTracker.hole(scr))
            return
        }
        reading = true
        let f = scr.frame, primaryH = NSScreen.screens.first?.frame.maxY ?? 0
        let hole = IslandTracker.hole(scr), gen = generation
        queue.async { [tracker, weak self] in
            let r = tracker.read(screen: f, primaryH: primaryH)
            DispatchQueue.main.async {
                guard let self else { return }
                self.reading = false
                guard gen == self.generation else { return }
                if case .failed = r {} else { self.readGen = gen }      // 這次沒讀到的不算：換螢幕時再讀，讀到才出發（等太久就不等）
                self.apply(r, hole: hole)
            }
        }
    }

    // 系統的島：讀得到就用讀到的，島裡沒東西或沒權限用相機孔，這次讀不到就維持原樣
    private func apply(_ r: IslandRead, hole: CGRect) {
        guard let panel else { return }
        var items: [CGRect]
        switch r {
        case .failed: return
        case .untrusted: items = []
        case .items(let a): items = a
        }
        let c = CGPoint(x: hole.midX, y: hole.midY)
        let main = items.first { $0.insetBy(dx: 0, dy: -4).contains(c) } ?? hole
        if SelfTest.bubble { items.append(CGRect(x: main.maxX + 8, y: main.minY, width: main.height, height: main.height)) }
        let pf = panel.frame
        let local = { (r: CGRect) in CGRect(x: r.minX - pf.minX, y: pf.maxY - r.maxY, width: r.width, height: r.height) }
        island = local(main)
        pieces = [island] + items.map(local)
        // 主島旁的小泡泡（麥克風、現在播放）外緣塞得進最寬的卡片就算一群，卡片整群包住
        let reach = CardLayout.reach - CardLayout.side
        group = pieces.filter { max(island.midX - $0.minX, $0.maxX - island.midX) <= reach }.reduce(island) { $0.union($1) }
        near = Self.near(island, pieces, mic: mic)

        let e = [island.minX, island.minY, island.maxX, island.maxY]
        let ge = [group.minX, group.minY, group.maxX, group.maxY]
        let se = [near.minX, near.maxX]
        let glide = primed && !moving      // 換螢幕的途中讀到島：直接到位（長出來的位置不會一直動，畫面也不用每格重排）
        for i in 0..<4 {
            if glide { edges[i].target = e[i]; groupEdges[i].target = ge[i] } else { edges[i].snap(e[i]); groupEdges[i].snap(ge[i]) }
        }
        for i in 0..<2 { if glide { seenEdges[i].target = se[i] } else { seenEdges[i].snap(se[i]) } }
        primed = true
        publish()
        wake()
    }

    /// 主島加緊貼著它的小泡泡（跟主島同一排、一顆接一顆、中間空不到 20 點）。放音樂時系統會在島旁邊多一顆圓，
    /// 黑條上的電量、時間要讓到它外面。一邊最多長 120 點（讀到怪東西也不會整條橫過螢幕）
    /// mic＝有程式在用麥克風：系統畫的島（約 111 點）比讀到的相機孔寬，以主島中間為準至少算 112 點，小泡泡是接在這個寬度外面
    static func near(_ island: CGRect, _ pieces: [CGRect], mic: Bool) -> CGRect {
        guard island.width > 0, island.height <= 50 else { return island }
        let row = pieces.filter { $0.height <= 50 && $0.minY < island.maxY && $0.maxY > island.minY }
        var lo = island.minX, hi = island.maxX
        if mic { lo = min(lo, island.midX - 56); hi = max(hi, island.midX + 56) }
        for p in row.sorted(by: { $0.minX < $1.minX }) where p.minX >= hi - 1 && p.minX - hi <= 20 { hi = max(hi, p.maxX) }
        for p in row.sorted(by: { $0.maxX > $1.maxX }) where p.maxX <= lo + 1 && lo - p.maxX <= 20 { lo = min(lo, p.minX) }
        lo = max(lo, island.midX - 176); hi = min(hi, island.midX + 176)
        return CGRect(x: lo, y: island.minY, width: hi - lo, height: island.height)
    }

    // Claude 狀態（每秒）、電池（偶爾）
    private func readStatus(battery: Bool) {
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
                if battery { self.readBattery() }
                self.wake()
            }
        }
    }

    private static let batteryQ = DispatchQueue(label: "desk.battery", qos: .utility)
    private static var batteryAsked = 0     // 只在 batteryQ 上動
    private var batteryShown = 0            // 現在顯示的是第幾次讀的：只收比它新的（舊的答案晚到不蓋掉新的）

    private func gotBattery(_ b: Battery?, _ n: Int) {
        guard n > batteryShown else { return }
        batteryShown = n
        if b != state.battery { state.battery = b; wake() }
    }
    private var powerSource: CFRunLoopSource?

    deinit { if let s = powerSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), s, .commonModes) } }    // 它手上的是沒抓住的 self

    /// 插上、拔掉充電線（電源有變）系統會說：馬上讀一次，不等 20 秒那一拍
    private func watchPower() {
        guard powerSource == nil else { return }
        let me = Unmanaged.passUnretained(self).toOpaque()
        guard let src = IOPSNotificationCreateRunLoopSource({ ctx in
            guard let ctx else { return }
            Unmanaged<IslandController>.fromOpaque(ctx).takeUnretainedValue().readBattery()
        }, me)?.takeRetainedValue() else { return }
        CFRunLoopAddSource(CFRunLoopGetMain(), src, .commonModes)
        powerSource = src
    }

    private func readBattery() {
        Self.batteryQ.async { [weak self] in      // 一次讀一個，號碼照讀的先後
            Self.batteryAsked += 1
            let n = Self.batteryAsked, b = Battery.read()
            DispatchQueue.main.async { self?.gotBattery(b, n) }
        }
    }

    private var settled: Bool {
        edges.allSatisfy(\.settled) && groupEdges.allSatisfy(\.settled) && seenEdges.allSatisfy(\.settled) && open.settled && reveal.settled && hover.settled
            && cardHalf.settled && cardBelow.settled
    }

    private func wake() {
        if !settled { link?.isPaused = false }
    }

    @objc private func step(_ l: CADisplayLink) {
        var dt = lastFrame == 0 ? 1.0 / 120 : min(l.timestamp - lastFrame, 1.0 / 20)
        // 卡片剛要打開的頭幾格：畫面第一次把卡片裡的東西排出來會慢一下（20～90 毫秒），那段時間不算進動畫，
        // 不然卡片會一下跳開一大段，看起來像卡住再彈出來
        if expanded && open.value < 0.05 { dt = min(dt, 1.0 / 100) }
        if SelfTest.frames { fputs("FRAME \(String(format: "%.1f", lastFrame == 0 ? 0 : (l.timestamp - lastFrame) * 1000)) open=\(String(format: "%.3f", open.value)) target=\(open.target)\n", stderr) }
        lastFrame = l.timestamp
        for i in 0..<4 {
            edges[i].step(CGFloat(dt))
            groupEdges[i].step(CGFloat(dt))
        }
        for i in 0..<2 { seenEdges[i].step(CGFloat(dt)) }
        open.step(CGFloat(dt))
        reveal.target = !expanded && state.crowd.tuckAt == 0 && open.value < 0.15 ? 1 : 0   // 卡片差不多縮回黑條了，字才淡進來（要換螢幕、小人躲起來時先淡掉）
        reveal.step(CGFloat(dt))
        hover.step(CGFloat(dt))
        cardHalf.step(CGFloat(dt))
        cardBelow.step(CGFloat(dt))
        publish()
        if settled {
            l.isPaused = true
            lastFrame = 0
        }
    }

    private func publish() {
        let rect = { (e: [Spring]) in
            CGRect(x: e[0].value, y: e[1].value, width: e[2].value - e[0].value, height: e[3].value - e[1].value)
        }
        let isl = rect(edges)
        let lift = hover.value * Self.hoverLift
        // 主島加緊貼的小泡泡：左右兩邊另外平滑，上下跟主島
        let lo = min(seenEdges[0].value, isl.minX), hi = max(seenEdges[1].value, isl.maxX)
        let seen = CGRect(x: lo, y: isl.minY, width: hi - lo, height: isl.height)
        var g = IslandGeo(island: isl, group: rect(groupEdges), seen: seen, open: open.value,
                          bar: Crowd.bar(island: seen, vis: state.crowd.half, lift: lift), reveal: reveal.value, lift: lift)
        (g.body, g.bodyW) = roomBody
        let want = CardLayout.fit(island: g.island, group: g.group, bar: g.bar, content: contentWidth(g.bodyW), tabs: tabsWidth())
        if !expanded && open.value < 0.01 {       // 收著：直接換成這一頁的大小，打開時從黑條長到對的大小
            cardHalf.snap(want.half)
            cardBelow.snap(want.below ? 1 : 0)
        } else {
            cardHalf.target = want.half
            cardBelow.target = want.below ? 1 : 0
        }
        g.half = cardHalf.value
        g.below = cardBelow.value
        g.goalHalf = want.half
        g.tabsBelow = want.below
        g.drawn = screen.flatMap(IslandTracker.drawn)
        if g != state.geo { state.geo = g }
        wake()
    }

    /// 卡片下面那排要多寬：每一頁都照最寬那一頁（換頁不變寬變窄；音樂沒在播也算它的位置，歌停了寬度不跳）。
    /// 編輯版面時至少以前那麼寬（下面那排還沒放上去的要排得下），房間分頁照房間要的
    private func contentWidth(_ bodyW: CGFloat) -> CGFloat {
        let widest = state.pagesShown.map { Element.natural($0.items) }.max() ?? 0
        // 編輯版面（下面那排還沒放上去的）、設定卡（兩欄）至少以前那麼寬
        let ui = state.layoutUI
        if !ui.editing { editWide = false } else if ui.holdKey == nil && ui.dragId == nil { editWide = true }
        if editWide || state.tab == .settings { return max(widest, CardLayout.width - CardLayout.pad * 2) }
        return max(widest, bodyW)
    }

    /// 分頁那排最擠的樣子（只有圖示、左右留少一點，CardBody.tabRow 的 tight）大概多寬：一顆圖示約 18，再多留一點。
    /// 放得進就在島左邊（ViewThatFits 會挑放得下最寬鬆的那排）
    private func tabsWidth() -> CGFloat {
        let font = NSFont.systemFont(ofSize: 13, weight: .semibold)
        var w: CGFloat = 0
        for p in state.pagesShown {
            let n = p.items.count, icons = n > 4 ? 3 : n
            var b = CGFloat(icons) * 18 + CGFloat(max(0, icons - 1)) * 5 + 14
            if n > 4 { b += 5 + ceil(("+\(n - 3)" as NSString).size(withAttributes: [.font: font]).width) }
            if p.items.contains("mates") { b += 18 + 14 }      // 左邊接的「房間」
            w += b + 3
        }
        return w + 18 + 14 + 12      // 齒輪
    }
}

/// 島換螢幕：這邊收起來、那邊長出來，中間沒有東西在螢幕之間跑。
/// 躲：島兩邊的小人先滑回島後面（CrowdScreen 照 Crowd.tuckAt 做）
/// → 蓋：在原地疊一塊一樣的黑（看不出來），等它真的上了畫面，才把真的島收掉、搬到新螢幕。
///   搬島很花時間（整個畫面重排），這時畫面上只有一塊不動的黑；等搬完、每一格又準時了才開始動，不然一動就頓
/// → 換：舊螢幕的黑往中間縮到不見，新螢幕的黑同時從一個點長出來、寬度彈一下、邊邊甩出幾顆小水珠；
///   最後一格直接換成真的島（不交叉淡換，淡換會有半透明的灰）。
/// 每台螢幕各一張透明視窗，視窗不動、只改形狀（搬視窗會頓），跟著螢幕更新的節拍畫
final class IslandSwap: NSObject {
    private enum Phase { case tuck, cover, calm, swap, done }
    static let tuck: CFTimeInterval = 0.1          // 小人躲回島後面要多久
    private var wins: [(NSPanel, CAShapeLayer)] = []
    private let from: CGRect
    private let to: () -> CGRect?
    private var link: CADisplayLink?
    private var phase = Phase.tuck
    private let fromPin: CGFloat
    private var toPin: CGFloat = 1
    // 這一段走了多久、過了幾格：一格最多算 1/40 秒（慢一格就慢一點，不跳一大段）
    private var phaseTime: CGFloat = 0, lastTick: CFTimeInterval = 0, frames = 0, steady = 0
    private var drips: [(side: CGFloat, v: CGPoint, r: CGFloat)] = []
    private var prepare: () -> Void = {}
    private var ready: () -> Bool = { true }
    private var landed: () -> Void = {}
    private var finish: () -> Void = {}
    private var ended = false
    private var log: [String] = []                  // 除錯（DESKMATES_FLIGHT）：每一格隔多久

    init(from: CGRect, level: Int, to: @escaping () -> CGRect?) {
        self.from = from
        self.to = to
        fromPin = Self.pin(from)
        super.init()
        // 更新最快的那台排第一個：節拍跟它走。只蓋螢幕上面那一段就夠
        for scr in NSScreen.screens.sorted(by: { $0.maximumFramesPerSecond > $1.maximumFramesPerSecond }) {
            let f = scr.frame, h = min(f.height, 640)
            let w = NSPanel(contentRect: NSRect(x: f.minX, y: f.maxY - h, width: f.width, height: h),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            w.level = NSWindow.Level(rawValue: level)
            w.collectionBehavior = [.canJoinAllSpaces, .transient, .fullScreenAuxiliary, .ignoresCycle]
            w.isOpaque = false
            w.backgroundColor = .clear
            w.hasShadow = false
            w.ignoresMouseEvents = true
            let v = NSView(frame: NSRect(x: 0, y: 0, width: f.width, height: h))
            v.wantsLayer = true
            let s = CAShapeLayer()
            s.fillColor = NSColor.black.cgColor
            s.actions = ["path": NSNull()]
            v.layer?.addSublayer(s)
            w.contentView = v
            wins.append((w, s))
        }
    }

    /// prepare＝把真的島收掉、搬到新螢幕（疊上去的黑上了畫面才叫）；ready＝新螢幕的島讀到了沒；landed＝長好了，真的島出來
    func run(prepare: @escaping () -> Void, ready: @escaping () -> Bool, landed: @escaping () -> Void, done: @escaping () -> Void) {
        self.prepare = prepare
        self.ready = ready
        self.landed = landed
        finish = done
        for (w, _) in wins { w.orderFrontRegardless() }      // 先空的：小人躲好了才蓋上黑
        guard let v = wins.first?.0.contentView else { prepare(); return end() }
        let l = v.displayLink(target: self, selector: #selector(frame(_:)))
        l.add(to: .main, forMode: .common)
        link = l
        // 螢幕中途拔掉、重排，節拍可能就不來了：最久 3 秒一定收掉（島不會卡在看不到）
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in self?.end() }
    }

    @objc private func frame(_ l: CADisplayLink) {
        let now = CACurrentMediaTime(), gap = lastTick > 0 ? now - lastTick : 0
        lastTick = now
        phaseTime += CGFloat(min(gap, 1.0 / 40))
        frames += 1
        if SelfTest.flight { log.append("\(phase):\(String(format: "%.1f", gap * 1000))") }
        let k = phaseTime
        switch phase {
        case .tuck:
            guard k >= CGFloat(Self.tuck) else { return }
            draw([Self.pill(from)])
            next(.cover)
        case .cover:
            guard frames >= 3 else { return }       // 疊上去的黑真的上了畫面，才收掉真的島
            prepare()
            if SelfTest.flight { log.append("prepare:\(String(format: "%.1f", (CACurrentMediaTime() - now) * 1000))") }
            next(.calm)
        case .calm:
            guard let target = to() else { return end() }
            // 搬完島後畫面還會忙幾格、新螢幕的島也要讀一下：等島讀到、連著三格都準時（或等太久）才開始
            steady = gap < (l.targetTimestamp - l.timestamp) * 1.5 ? steady + 1 : 0
            guard (ready() && steady >= 3) || k > 0.35 else { return }
            toPin = Self.pin(target)
            splash(target)
            next(.swap)
        case .swap:
            guard let target = to() else { return end() }
            var shapes: [CGPath] = []
            // 舊的：往中間縮成一個點再不見，越縮越快
            let e = min(k / 0.16, 1), s = 1 - e * e, ow = from.width * s
            if ow > 1 { shapes.append(Self.pill(from, w: ow, h: min(from.height * (0.6 + 0.4 * s), ow), pin: fromPin)) }
            // 新的：晚一點點開始（兩邊疊著），先冒出一個點，寬度用彈簧撐開、衝過頭一點再回來；窄的時候高一點、撐過頭時扁一點
            let t = k - 0.06
            if t > 0 {
                let W = target.width, H = target.height, grow = Self.smooth(t / 0.07)
                let w = max(W + Self.spring(H - W, 0, t, hz: 4.6, damp: 0.6), H)
                let h = H * min(max(pow(W / w, 0.3), 0.8), 1.2)
                let shape = CGMutablePath(), bw = w * grow, bh = h * grow, rad = min(bw, bh) / 2
                let y = target.minY + target.height * toPin - bh * toPin
                shape.addRoundedRect(in: CGRect(x: target.midX - bw / 2, y: y, width: bw, height: bh), cornerWidth: rad, cornerHeight: rad)
                for d in drips {                // 撐開的邊甩出幾顆小水珠：往下掉一點又被吸回去，邊飛邊變小
                    let r = d.r * pow(max(0, 1 - t / 0.26), 0.6)
                    guard r > 0.5, grow >= 1 else { continue }
                    let c = CGPoint(x: target.midX + d.side * (bw / 2 + r) + d.v.x * t, y: target.midY + d.v.y * t + 2600 * t * t / 2)
                    shape.addEllipse(in: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2))    // 跟島同一個方向畫的，疊到也不會挖洞
                }
                shapes.append(shape)
                if t >= 0.3 {
                    draw([Self.pill(target)])
                    landed()                    // 真的島出來；這塊再多蓋三格才收（真的島第一次畫出來可能晚一兩格，兩個都是全黑，疊著看不出來）
                    return next(.done)
                }
            }
            draw(shapes)
        case .done:
            if frames >= 3 { end() }
        }
    }

    private func next(_ ph: Phase) { phase = ph; phaseTime = 0; frames = 0; steady = 0; lastTick = CACurrentMediaTime() }

    /// 小水珠：兩邊各兩顆，大小、快慢不一樣（大小照島的面積）
    private func splash(_ target: CGRect) {
        let R = max(8, sqrt(target.width * target.height / .pi))
        let spec: [(size: CGFloat, out: CGFloat, down: CGFloat)] = [(0.154, 190, 130), (0.091, 310, 190), (0.126, 150, 100), (0.077, 270, 210)]
        drips = spec.enumerated().map { i, s in
            let side: CGFloat = i % 2 == 0 ? 1 : -1, j = CGFloat.random(in: 0.85...1.15)
            return (side, CGPoint(x: side * s.out * j, y: -s.down * j), R * s.size)
        }
    }

    /// 彈簧離終點多遠：從 x0、速度 v0 放開，t 秒後（hz 晃多快，damp 越大停越快）
    private static func spring(_ x0: CGFloat, _ v0: CGFloat, _ t: CGFloat, hz: CGFloat, damp: CGFloat) -> CGFloat {
        let w = 2 * .pi * hz, wd = w * sqrt(1 - damp * damp)
        return exp(-damp * w * t) * (x0 * cos(wd * t) + (v0 + damp * w * x0) / wd * sin(wd * t))
    }

    /// 0→1，兩頭都是慢慢的
    private static func smooth(_ x: CGFloat) -> CGFloat {
        let e = min(max(x, 0), 1)
        return e * e * (3 - 2 * e)
    }

    private func end() {
        guard !ended else { return }
        ended = true
        withExtendedLifetime(self) {      // 停掉節拍、外面把它放掉時，這一段還沒跑完
            link?.invalidate()
            link = nil
            for (w, _) in wins { w.orderOut(nil) }
            wins = []
            if SelfTest.flight { SelfTest.note("deskmates-flight.log", log.joined(separator: " ")) }
            let f = finish
            finish = {}
            f()
        }
    }

    /// 這塊貼著螢幕頂（瀏海那種）＝1：縮放時頂邊不動；浮著的膠囊＝0.5：從中間縮放
    private static func pin(_ r: CGRect) -> CGFloat {
        let c = CGPoint(x: r.midX, y: r.midY)
        guard let top = NSScreen.screens.first(where: { $0.frame.insetBy(dx: -2, dy: -2).contains(c) })?.frame.maxY else { return 0.5 }
        return r.maxY > top - 2 ? 1 : 0.5
    }

    /// 這塊縮放成 w×h 的膠囊
    private static func pill(_ r: CGRect, w: CGFloat, h: CGFloat, pin: CGFloat) -> CGPath {
        pill(CGRect(x: r.midX - w / 2, y: r.minY + r.height * pin - h * pin, width: w, height: h))
    }

    /// 膠囊（圓角是短邊的一半）
    private static func pill(_ r: CGRect) -> CGPath {
        let rad = min(r.height, r.width) / 2
        return CGPath(roundedRect: r, cornerWidth: rad, cornerHeight: rad, transform: nil)
    }

    /// 形狀用螢幕座標算（兩台螢幕各一塊），每台只畫落在自己身上的。圖層只開形狀那麼大（整張螢幕寬的圖層每格重畫很吃力）
    private func draw(_ paths: [CGPath]) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let boxes = paths.map { $0.boundingBoxOfPath.insetBy(dx: -3, dy: -3).integral }
        for (w, s) in wins {
            let area = CGRect(origin: .zero, size: w.frame.size)
            let mine = paths.indices.filter { boxes[$0].offsetBy(dx: -w.frame.minX, dy: -w.frame.minY).intersects(area) }
            guard !mine.isEmpty else { s.isHidden = true; continue }
            let box = mine.reduce(CGRect.null) { $0.union(boxes[$1]) }
            s.isHidden = false
            s.frame = box.offsetBy(dx: -w.frame.minX, dy: -w.frame.minY)
            let t = CGAffineTransform(translationX: -box.minX, y: -box.minY), all = CGMutablePath()
            for i in mine { all.addPath(paths[i], transform: t) }
            s.path = all
        }
        CATransaction.commit()
    }

    deinit {
        link?.invalidate()
        for (w, _) in wins { w.orderOut(nil) }
    }
}

/// 島的面板：樣子一直是「作用中」（跟房子的視窗一樣）。液態玻璃在不是作用中的視窗裡會畫成霧的
final class IslandPanel: NSPanel {
    @objc func hasKeyAppearance() -> Bool { true }
    @objc func hasMainAppearance() -> Bool { true }

    var releaseHold: (CGPoint) -> Bool = { _ in false }

    // 平常不收鍵盤（不搶你正在打字的視窗）。只有創角的名字那一格在打字時收（NameField.swift），打完還回去
    private(set) var typing = false
    override var canBecomeKey: Bool { typing }

    func beginTyping() {
        typing = true
        makeKey()
        SelfTest.log("beginTyping key=\(isKeyWindow)")
    }

    func endTyping() {
        guard typing else { return }
        SelfTest.log("endTyping key=\(isKeyWindow) from \(Thread.callStackSymbols.dropFirst().prefix(5).map { $0.split(separator: " ").dropFirst(3).first.map(String.init) ?? "" }.joined(separator: " < "))")
        typing = false
        if firstResponder is NSText { makeFirstResponder(nil) }
        // 不在這一下點擊的中間還（收起來再放回去會吃掉那一下）：等它處理完、滑鼠放開
        DispatchQueue.main.async { [weak self] in self?.giveBackKeyboard() }
    }

    /// 還握著鍵盤：收起來再放回去，鍵盤就回到原本在用的那個程式
    private func giveBackKeyboard() {
        guard !typing, isKeyWindow else { return }      // 又點回名字那一格了，或已經不在我們這
        if NSEvent.pressedMouseButtons & 1 != 0 {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in self?.giveBackKeyboard() }
            return
        }
        orderOut(nil)
        orderFrontRegardless()
        IslandSpace.shared?.adopt(self)      // 收起來再打開會回到桌面空間，再搬一次
        SelfTest.log("gave the keyboard back key=\(isKeyWindow)")
    }

    override func resignKey() {
        super.resignKey()
        endTyping()         // 點了別的視窗
    }

    /// 這一下點在名字那一格（或它裡面正在打字的地方）嗎
    private func onNameField(_ e: NSEvent) -> Bool {
        var v = contentView?.hitTest(e.locationInWindow)
        while let now = v {
            if now is NameInput { return true }
            v = now.superview
        }
        return false
    }

    /// 長按進編輯版面的那一下放開（LayoutUI.releaseHold 回 true）：把「放開」改成放在卡片外面再交給畫面，
    /// 手下面剛好是按鈕（開 repo、換桌布、開始番茄鐘…）也不會被當成點了一下
    override func sendEvent(_ e: NSEvent) {
        if typing, e.type == .leftMouseDown, !onNameField(e) { endTyping() }      // 打字中點了卡片別的地方
        // 畫面的座標從左上角算（事件的從左下角）
        if e.type == .leftMouseUp, releaseHold(CGPoint(x: e.locationInWindow.x, y: (contentView?.bounds.height ?? frame.height) - e.locationInWindow.y)),
           let far = NSEvent.mouseEvent(with: .leftMouseUp, location: CGPoint(x: -4000, y: -4000), modifierFlags: e.modifierFlags, timestamp: e.timestamp,
                                        windowNumber: e.windowNumber, context: nil, eventNumber: e.eventNumber, clickCount: e.clickCount, pressure: 0) {
            return super.sendEvent(far)
        }
        super.sendEvent(e)
    }
}


// 時間旁邊的角色：預設是你在夥伴裡選的角色（跟島邊走的那隻同一張圖）；可以換成居民、或不放
struct ClockMate: View {
    @ObservedObject var desk: DeskmatesLink
    @ObservedObject var store = ConfigStore.shared
    let compact: Bool
    let fallback: Anim?

    static func pick(_ desk: DeskmatesLink, _ want: String?) -> MateInfo? {
        let me = desk.mates.first { $0.kind == "user" }
        guard let want, want != "user" else { return me }
        return desk.mates.first { $0.id == want && $0.kind == "resident" } ?? me   // 那位居民搬走了：換回你
    }

    var body: some View {
        if store.c.clockMate == "none" {
            EmptyView()
        } else if let m = Self.pick(desk, store.c.clockMate), let sheet = desk.sheets[m.id] {
            // 整數倍放大，只框身體那塊
            let fig = sheet.figure, sz = sheet.size
            let k = max(1, min(4, ((CardLayout.body - 32) * 0.95 / fig.height).rounded(.down), ((compact ? 64 : 130) / fig.width).rounded(.down)))
            MateSprite(sheet: sheet, pose: "rest", dir: 1)
                .frame(width: sz.width, height: sz.height)
                .scaleEffect(k)
                .frame(width: sz.width * k, height: sz.height * k)
                .offset(x: (sz.width / 2 - fig.midX) * k, y: (sz.height / 2 - fig.midY) * k)
                .frame(width: fig.width * k + 2 * k, height: fig.height * k + 2 * k)
        } else if let pet = fallback {
            // 高、寬都塞得進（右邊要留給時間），整數倍不糊
            let k = min(4, ((CardLayout.body - 32) * 0.95 / pet.size.height).rounded(.down), ((compact ? 64 : 130) / pet.size.width).rounded(.down))
            Sprite(pick: { _ in pet }, scale: max(1, k))
        } else {
            Bunbun(awake: true, size: compact ? 72 : 110)      // 旁邊有音樂時小一點，時間才放得下
        }
    }
}

// 時間那格按右鍵：選時間旁邊放誰
struct ClockMateMenu: View {
    @ObservedObject var desk: DeskmatesLink
    @ObservedObject var store = ConfigStore.shared

    var body: some View {
        let now = store.c.clockMate == "none" ? "none" : ClockMate.pick(desk, store.c.clockMate)?.id
        Section(L("時間旁邊放", "Next to the clock")) {
            let me = desk.mates.first { $0.kind == "user" }
            Button { store.update { $0.clockMate = nil } } label: {
                let name = me?.name ?? L("你", "You")
                if now != "none" && (now == nil || now == me?.id) { Label(name, systemImage: "checkmark") } else { Text(name) }
            }
            ForEach(desk.mates.filter { $0.kind == "resident" }, id: \.id) { m in
                Button { store.update { $0.clockMate = m.id } } label: {
                    if now == m.id { Label(m.name, systemImage: "checkmark") } else { Text(m.name) }
                }
            }
            Button { store.update { $0.clockMate = "none" } } label: {
                if now == "none" { Label(L("不放角色", "Nobody"), systemImage: "checkmark") } else { Text(L("不放角色", "Nobody")) }
            }
        }
    }
}
