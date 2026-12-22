import AppKit
import DeskArt
import DeskCore
import Carbon.HIToolbox
import SwiftUI

// ~/.deskmates/config.json（沒有就全用預設；範例在 repo 的 config.example.json）。
// 第一次打開時島上長出設定卡，改了就存、馬上生效；之後從分頁最右邊的齒輪進去改
struct Config: Codable, Equatable {
    var layout: [[String]]? = nil             // 版面：一頁一個陣列，裡面是那一頁放的元素、照順序。能放的：music clock battery ai tray shortcuts shot wallpaper pomodoro git mates
    var pages: [String]? = nil                // 以前的寫法（分頁一排 pages／tabs、主頁的小卡一排 home）：還讀得懂，改版面時換成 layout
    var tabs: [String]? = nil
    var home: [String]? = nil
    var shortcuts: [String]? = nil            // 捷徑那一格，照順序：App、檔案、資料夾的路徑（可以寫 ~）、"terminal"＝終端機、"terminal:com.apple.Terminal"＝指定哪一個；不寫＝只有終端機（第一次用的寫成空的）
    var gitRoots: [String]? = nil             // Git 分頁掃哪些資料夾底下一層的 repo
    var gitApp: String? = nil                 // 點 repo 用什麼開（app 名字；沒裝就在 Finder 打開）
    var hotkey: String? = nil                 // 打開／收起卡片的快捷鍵，例："ctrl+option+space"、"cmd+shift+k"；"" 關掉
    var screenshotsToTray: Bool? = nil        // 截圖自動放進托盤
    var clipboardHistory: Int? = nil          // 托盤記最近幾段複製的文字；0 關掉
    var pomodoroQuiet: Bool? = nil            // 專注中小人站著不亂跑
    var rememberTabMinutes: Double? = nil     // 收起來幾分鐘內再打開，停在上次的分頁
    var language: String? = nil               // "zh"、"en"；不寫＝跟系統（系統第一個語言是中文就中文）
    var islandStyle: String? = nil            // 沒有瀏海的螢幕自己畫哪種：「island」浮起來的膠囊（預設）、「notch」貼著頂端
    var islandScreen: String? = nil           // 島放哪個螢幕：沒寫＝有瀏海那台（沒有就主螢幕）、「main」主螢幕、「mouse」跟著滑鼠
    var theme: String? = nil                  // 主題色：amber（預設）、rose、sky、mint、violet、mono，或自己調的 "#rrggbb"
    var cardBack: String? = nil               // 卡片背景：不寫＝清透、"frost" 霧面、"dark" 深色（桌布很亂時字比較清楚）
    var roomFps: String? = nil                // 房間流暢度（設定的「效能」，RoomPlayer.rate）：平常一秒幾張，不寫＝60、"30"、"max" 跟螢幕一樣快
    var roomFpsBattery: String? = nil         // 用電池（或低電量模式）時：不寫＝30、"0" 暫停、"60"、"max"
    var roomFpsFull: String? = nil            // 有 App 全螢幕時（另一個螢幕上的遊戲、影片、終端機）：不寫＝60，其他同上
    var roomFpsAway: String? = nil            // 5 分鐘沒動時：同上
    var name: String? = nil                   // 你的名字（房間裡你頭上那塊牌子）；不寫＝「你」
    var orbTrigger: String? = nil             // 拖曳模式的圓球怎麼打開卡片：不寫＝滑過去停一下、"click" 點一下
    var mates: Bool? = nil                    // false＝只用工具列：島邊、時間旁、圓球上不放小人，沒有夥伴頁和房間，升級成就也不說
    var clockMate: String? = nil              // 時間旁邊放誰：不寫＝你的角色、居民的 id、"none" 不放（在時間那格按右鍵選）

    // 沒寫時的預設
    static let defaultHotkey = "ctrl+option+space"
    static let defaultClips = 8
    var hotkeySpec: String { hotkey ?? Self.defaultHotkey }
    var shotsToTray: Bool { screenshotsToTray ?? true }
    var matesOn: Bool { mates ?? true }
    var shortcutList: [String] { Shortcuts.clean(shortcuts ?? Shortcuts.standard) }
    var clipCount: Int { max(0, clipboardHistory ?? Self.defaultClips) }

    static let file = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".deskmates/config.json")
    static var shared: Config { ConfigStore.shared.c }
    static let allElements = Element.specs.map(\.id)

    /// 每一頁放什麼。每個元素只放一個地方（重複的留第一個）；沒有 layout 的舊設定照 pages、home 換過來
    var pageLists: [[String]] {
        var seen = Set<String>()
        func clean(_ l: [String]) -> [String] { l.filter { Config.allElements.contains($0) && seen.insert($0).inserted } }
        var out: [[String]] = []
        if let layout {
            for l in layout { out.append(clean(l)) }
        } else {
            var names = pages ?? tabs.map { $0 + ["mates"] } ?? ["home", "tray", "wallpaper", "pomodoro", "git", "mates"]
            if !names.contains("home") { names.insert("home", at: 0) }
            var first = clean(home ?? ["music", "clock", "battery", "ai"])      // 以前的主頁先拿：兩邊都有的（托盤…）留在主頁
            if !first.contains(where: { $0 != "music" }) { first += clean(["clock"]) }
            for n in names { out.append(n == "home" ? first : clean([n])); if n == "home" { first = [] } }
            if !out.contains(where: { $0.contains("shot") }), let i = out.firstIndex(where: { $0.contains("tray") }) { out[i] += clean(["shortcuts", "shot"]) }   // 捷徑、截圖跟托盤同一頁
        }
        out.removeAll { $0.isEmpty }
        return out.isEmpty ? [["clock"]] : out
    }
    var gitFolders: [URL] {
        (gitRoots ?? ["~/Documents/GitHub"]).map { URL(fileURLWithPath: NSString(string: $0).expandingTildeInPath) }
    }
}

// 設定：讀一次，改了寫回檔案並通知大家（快捷鍵、截圖、剪貼簿跟著開關）
final class ConfigStore: ObservableObject {
    static let shared = ConfigStore()
    @Published private(set) var c: Config
    @Published private(set) var pages: [LayoutPage] = []      // 版面：一頁一頁，每頁放哪些元素（Layout.swift）
    private var lastPage = 0
    let firstRun: Bool                        // 打開時還沒有設定檔：島上長出設定卡
    private(set) var broken = false           // 設定檔讀不懂：不存（不把使用者寫的蓋成預設）
    var onChange: () -> Void = {}

    private init() {
        if let d = try? Data(contentsOf: Config.file) {
            firstRun = false
            do { c = try JSONDecoder().decode(Config.self, from: d) } catch {
                NSLog("Deskmates: config.json 讀不懂，全用預設：\(error)")
                c = Config()
                broken = true
            }
        } else {
            var fresh = Config()
            fresh.shortcuts = []          // 第一次用：捷徑那一格是空的，自己放（Shortcuts.standard）
            c = fresh
            firstRun = true
        }
        // 截圖、捷徑是後來才有的：自己排過版面的，第一次放進托盤那一頁（沒有托盤、放不下就自己一頁），之後拿掉就不再放回去
        for (e, flag) in [("shot", "shotPlaced"), ("shortcuts", "shortcutsPlaced")] where !UserDefaults.standard.bool(forKey: flag) {
            if var l = c.layout, !l.contains(where: { $0.contains(e) }) {
                let room = CardLayout.width - CardLayout.pad * 2
                if let i = l.firstIndex(where: { $0.contains("tray") }), Element.need(l[i] + [e]) <= room { l[i].append(e) } else { l.append([e]) }
                c.layout = l
                save()
            }
            UserDefaults.standard.set(true, forKey: flag)
        }
        pages = c.pageLists.map { LayoutPage(id: newPageID(), items: $0) }
        Words.english = Lang.english(c)
    }

    func update(_ f: (inout Config) -> Void) {
        var n = c
        f(&n)
        let renamed = n.name != c.name
        if n != c { c = n }
        Words.english = Lang.english(c)       // 引擎那邊的字（物品名、提示、角色說的話）跟著換
        if renamed { DeskmatesLink.applyName(c.name) }      // 名字真的改了才寫進存檔（不然改別的設定會把另一台改的名字蓋回去）
        save()
        onChange()
    }

    /// 按著拖在調的（主題色）：畫面先跟著換；放開再 update 一次才存檔、通知
    func preview(_ f: (inout Config) -> Void) {
        var n = c
        f(&n)
        if n != c { c = n }
    }

    func save() {
        guard !broken else { return }
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let d = try? enc.encode(c) else { return }
        try? FileManager.default.createDirectory(at: Config.file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? d.write(to: Config.file, options: .atomic)
    }

    // 版面（Layout.swift 的編輯）：整份照新的存。空的頁不留；一頁都沒有就不存
    func newPageID() -> Int { lastPage += 1; return lastPage }
    func setLayout(_ list: [LayoutPage]) {
        let list = list.filter { !$0.items.isEmpty }
        guard !list.isEmpty, list != pages else { return }
        pages = list
        update { $0.layout = list.map(\.items); $0.pages = nil; $0.tabs = nil; $0.home = nil }
    }
}
