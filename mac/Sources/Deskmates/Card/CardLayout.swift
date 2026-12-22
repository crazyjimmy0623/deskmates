import AppKit
import ApplicationServices
import IOKit.ps
import SwiftUI
import UniformTypeIdentifiers
import Combine

// 展開的卡片（排法參考 NotchNook）：最上面一排跟島同高，島在正中間，左邊分頁（主頁／托盤／桌布）、右邊 Unity 狀態和電池；
// 下面一排小卡：主頁＝正在播的歌、角色和時間、Claude 清單；托盤＝拖進來放著的檔案；桌布＝輪播開關和一排桌布小圖。
// 系統的島永遠畫在所有視窗上面（視窗層級開到最高也一樣），卡片墊在它底下；OLED 的純黑＝不發光，卡片用純黑跟島接起來。
// 島裡有東西（音樂、麥克風）時系統會在島外描一圈 2.5 點的灰框，選單列看得到時才描（全螢幕、選單列藏起來時不描），
// 改卡片底色、島底下墊亮色都擋不掉（11-26 實測）
enum CardLayout {
    static let width: CGFloat = 1060   // 每一頁、設定、編輯時都一樣寬：分頁不換位置，編輯時看到的就是最後的樣子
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
    static func card(island: CGRect, group: CGRect, body: CGFloat = body, half want: CGFloat, below: CGFloat, shift: CGFloat = 0, clampW: CGFloat = 0) -> CGRect {
        let half = min(max(want, island.midX - group.minX + side, group.maxX - island.midX + side), maxHalf)
        let top = max(1, group.minY - margin)
        let bottom = group.maxY + gap + below * (rowH + gap) + body + pad
        var x = island.midX - half
        if clampW > 0 { x = min(max(x, 8), clampW - half * 2 - 8) }      // 拖曳模式：靠邊的圓球，卡片不跑出螢幕
        return CGRect(x: x, y: top - shift, width: half * 2, height: bottom - top)
    }

    /// 現在的大小（換頁時還在變）
    static func card(for g: IslandGeo) -> CGRect { card(island: g.island, group: g.group, body: g.body, half: g.half, below: g.below, shift: g.shift, clampW: g.clampW) }
    /// 最後會停的大小：卡片裡的東西照這個擺
    static func goal(for g: IslandGeo) -> CGRect { card(island: g.island, group: g.group, body: g.body, half: g.goalHalf, below: g.tabsBelow ? 1 : 0, shift: g.shift, clampW: g.clampW) }

    /// 卡片要多寬（半寬）、分頁要不要搬到島下面。固定 width 那麼寬，螢幕窄就縮到放得下；元素自己放大縮小補滿。
    /// 只有島旁的小泡泡或分頁（tabs＝那排最擠時要多寬）真的塞不進島左邊時：差一點點撐寬一點，差很多分頁搬到島下面
    /// stretch：分頁一定要在島旁邊那排，放不下就把卡片撐寬（最寬到螢幕）
    /// keepBelow：拖著一塊時分頁那排留在原來的地方（true＝島下面、false＝島左邊），不在手底下跑掉
    static func fit(island: CGRect, group: CGRect, bar: CGRect, tabs: CGFloat, stretch: Bool = false, keepBelow: Bool? = nil) -> (half: CGFloat, below: Bool) {
        let base = min(max(bar.width / 2, width / 2, island.midX - group.minX + side, group.maxX - island.midX + side), maxHalf)
        let left = island.midX - group.minX + 12 + tabs + barPad
        if let keepBelow { return (min(max(base, keepBelow ? tabs / 2 + pad : left), maxHalf), keepBelow) }
        if left <= base + 40 || (stretch && left <= maxHalf) { return (min(max(base, left), maxHalf), false) }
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
