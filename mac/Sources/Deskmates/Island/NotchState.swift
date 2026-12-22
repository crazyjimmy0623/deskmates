import AppKit
import ApplicationServices
import IOKit.ps
import SwiftUI
import UniformTypeIdentifiers
import Combine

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
    var half = CardLayout.width / 2   // 卡片半寬（變的時候彈簧慢慢變）
    var below: CGFloat = 0     // 分頁那排搬到島下面（0 在島左邊、1 在島下面，彈簧慢慢變）
    var goalHalf = CardLayout.width / 2   // 卡片最後會停的半寬：裡面的東西照這個排，長大縮小的途中不用每格重排
    var tabsBelow = false      // 最後分頁在不在島下面
    var orb = false            // 拖曳模式：島是圓球那條黑的（小人、兩邊的電量時間不畫，卡片全是玻璃）
    var peeling = false        // 島正被拉下來（畫拉長的那團，原本的黑條先藏起來）
    var shift: CGFloat = 0     // 卡片往上挪多少（圓球在螢幕下面，往下放不下）
    var clampW: CGFloat = 0    // 卡片左右不超出這麼寬（拖曳模式：圓球靠邊時卡片不跑出螢幕）
    var carry = CGSize.zero    // 拖曳模式：卡片開著時直接拖走圓球，收起來的卡片跟著手（圓球）挪這麼多
}

/// 卡片下半現在是什麼：版面上的某一頁（號碼是 LayoutPage.id，Layout.swift）、設定卡、房子畫在卡片裡（除錯用，平常房子是自己的視窗）、
/// 解鎖路線（點時鐘下面的等級打開，沒有分頁鈕）
enum CardTab: Equatable { case page(Int), settings, room, route }

/// 島和卡片的位置。開合、島長大縮小時每一格都在變，所以獨立一個：只有 IslandView 最外面那層在看，卡片裡的東西不跟著重算
final class GeoBox: ObservableObject {
    @Published var geo = IslandGeo()
}

final class NotchState: ObservableObject {
    let geoBox = GeoBox()
    let peelBox = PeelBox()         // 把島從頂部扯下來的那團（IslandController+Orb.swift）
    var geo: IslandGeo {
        get { geoBox.geo }
        set { geoBox.geo = newValue }
    }
    @Published var message: String?
    @Published var sessions: [ClaudeSession] = []   // 每個 Claude 在幹嘛：卡片裡列清單
    let musicShow = MusicShow()
    let crowd = Crowd()                             // 島兩邊走來走去的小騎士（Crowd/Crowd.swift）
    @Published var battery: Battery?
    @Published var touchMode = false                // 用手點開的：點卡片外面才收（觸控沒有「滑鼠離開」）
    @Published var orbMode = false                  // 拖曳模式：島是一顆圓球（設定卡多一列「圓球開啟方式」）
    var dismissTap: () -> Void = {}
    var focusSession: (ClaudeSession) -> Void = { _ in }   // 點清單裡的 Claude：跳到它的視窗
    var openTerminal: (CGDirectDisplayID, String) -> Void = { _, _ in }   // 捷徑的「終端機」：在那個螢幕開新桌面＋全螢幕終端
    var openShortcut: (URL) -> Void = { _ in }      // 點捷徑：打開那個 App、檔案（Card/Shortcuts.swift）
    var seekTarget: (snap: NowPlaying, at: Date)?        // 剛點進度條後畫面上的樣子：系統的「正在播放」要一下下才更新，這段時間讀到舊位置先不蓋掉
    @Published var scrub: Double? = nil             // 按著進度條：拖到哪（0…1），放開才跳
    @Published var tab = CardTab.page(0) {          // 卡片下半停在哪一頁，每次打開回到第一頁（號碼對不到＝第一頁）
        didSet { if tab != oldValue { tabChanged() } }
    }
    var tabChanged: () -> Void = {}                 // 換頁的同一格：控制器把卡片換成那一頁的高（IslandController.bodyNow）
    @Published var unity = UnityStatus()            // Unity 在編譯／在 Play（右上角）
    @Published var music: NowPlaying?               // 正在播的歌（主頁左邊）
    @Published var artwork: NSImage?
    @Published var dropTarget = false               // 檔案拖到卡片上了
    @Published var dropShortcut = false             // 拖到捷徑那一格上了
    let heldApp = HeldApp()                         // 從 Dock 拖過來的 App，跟著滑鼠
    @Published var dropTray = false                 // 拖到托盤那一格上了
    @Published var dragApp = false                  // 正在拖的都是 App：放在卡片哪裡都做成捷徑（除了托盤那一格）；檔案就收進托盤（除了捷徑那一格）
    /// 現在放開會進哪一格（那一格亮起來）
    var trayLit: Bool { dropTray || (dropTarget && !dragApp) }
    var shortcutLit: Bool { dropShortcut || (dropTarget && dragApp) }
    @Published var batteries: [DeviceBattery] = []  // 所有裝置的電量（右上角）
    let tray = Tray()
    let shot = ShotTool()          // 島上的截圖、錄影（Screenshot.swift）
    let git = GitWatch()                            // Git 分頁（Readers/GitWatch.swift、Card/GitPage.swift）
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
    let deskIcons = DeskIcons.shared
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
        // 房間分頁、夥伴跟著出現、消失。只看接手了沒：角色名單（AI 每換一件事就變）由用到的畫面自己看（ClockMate、MatesView），整張卡片不跟著重算
        deskLink = desk.$active.removeDuplicates().dropFirst().sink { [weak self] _ in self?.objectWillChange.send() }
        pomodoroLink = crowd.pomodoro.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }   // 時間小卡換成倒數
        gitLink = git.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }   // Git 分頁上的數字
        configLink = config.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }   // 分頁、語言
        let lift = layoutUI.lift      // 進出編輯版面；拿著一塊時的版面
        layoutLink = layoutUI.$editing.map { _ in }.merge(with: lift.$now.map { _ in }, lift.$draft.map { _ in }, lift.$merge.map { _ in })
            .sink { [weak self] _ in self?.objectWillChange.send() }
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
    func visible(_ e: String) -> Bool { e != "mates" || (desk.active && config.c.matesOn) }   // 夥伴關掉（只用工具列）也不畫

    /// 看得到的頁（每頁只留看得到的元素；整頁都看不到的不算）
    /// 分頁那排最擠的樣子（tight）實際排出來多寬，跟是哪幾頁一起記（CardBody 量、IslandController.tabsWidth 用）：
    /// 估的寬度比實際窄時，分頁會長進瀏海底下，所以以量到的為準
    var tabsTight: (key: String, width: CGFloat)?
    var relayout: () -> Void = {}
    var tabsKey: String { pagesShown.map { "\($0.id):" + $0.items.joined(separator: ",") }.joined(separator: "|") }

    var pagesShown: [LayoutPage] {
        // 編輯中拿著一塊：照放開後的樣子（拿空了的那頁先留著，分頁才不會在手底下跑掉）
        (layoutUI.lift.draft ?? config.pages).compactMap { p in
            let items = p.items.filter(visible)
            return items.isEmpty && !(layoutUI.lift.draft != nil && p.items.isEmpty) ? nil : LayoutPage(id: p.id, items: items)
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
