import AppKit
import SwiftUI

// 房間不在卡片裡：卡片上那排的「房間」點了直接開成自己的視窗（RoomWindow.swift）；
// 蓋房子的狀態也在這。視窗裡的畫面和按鈕在 RoomStage.swift 的 EngineRoomView

struct BuildState: Decodable, Equatable {
    struct Tool: Decodable, Equatable { let type: String; let moving: Bool }
    struct Item: Decodable, Equatable { let type, name: String; let price: Int }
    struct Shelf: Decodable, Equatable { let id, name: String; let items: [Item] }
    struct Land: Decodable, Equatable { let n: Int; let on, have: Bool }
    struct Plan: Decodable, Equatable {
        let id, name, desc: String
        let need, missing, total, pay, back: Int
        let fits, on: Bool
    }
    struct House: Decodable, Equatable { let lands: [Land]; let plans: [Plan] }
    /// 方塊、樓梯或一種地板、牆
    struct Piece: Decodable, Equatable { let kind, id, name: String; let price: Int; let have, on: Bool }
    struct Build: Decodable, Equatable { let blocks, floor, wall: [Piece] }
    let editing: Bool
    let mode: String
    let tab: String?            // 引擎現在在哪一層架子（從房子裡拿起家具、選了方塊時跟著換）
    let tool: Tool?
    let hint: String
    let coins: Int
    let shelves: [Shelf]
    let house: House?
    let note: String?           // 換地、蓋藍圖的結果（金幣不夠、還沒解鎖…）
    let build: Build?
}

final class RoomUI: ObservableObject {
    @Published var shelf = "furniture"      // "house"＝土地和藍圖
    @Published var confirm: String?         // 按了哪張藍圖，等第二下「確定」
    @Published var chrome = true            // 房子的視窗看不看得到（滑鼠不在上面時整個透明，只剩房子；RoomWindow.swift）
    @Published var level = 0                // 房子一格畫幾個螢幕像素（RoomWindow 照視窗大小決定；RoomStage 照這個畫、換級時銜接）
    var hand = false                        // 游標現在是我們換的手（RoomStage）：只有這時才還給箭頭，不蓋掉系統在視窗邊緣給的縮放箭頭
}

enum RoomPage {
    static let barH: CGFloat = 40
    /// 卡片上的房間分頁（平常進不來，只剩一顆開視窗的按鈕）
    static let height: CGFloat = 120
}

/// 卡片上那排的「房間」：不是分頁，點一下房子開成自己的視窗（開著時亮著），再點一下收起來
struct RoomTabButton: View {
    @ObservedObject var desk: DeskmatesLink
    let ui: RoomUI
    let title: String
    let compact: Bool
    var tight = false           // 最擠的那一排：左右留少一點
    var seg: TabSeg = .none     // 跟「夥伴」排在一起時是同一顆膠囊的半邊
    var locked = false          // 編輯版面中：點了不開房子
    private static var pinned = false

    var body: some View {
        let on = desk.roomInWindow
        Button { if !locked { RoomWindow.shared.toggle(desk: desk, ui: ui) } } label: {
            HStack(spacing: 5) {
                Image(systemName: "house.lodge.fill")
                if !compact { Text(title).lineLimit(1) }
            }
            .font(.system(size: 13, weight: .semibold, design: .rounded))
            .foregroundStyle(on ? Color.black : Color.white.opacity(0.75))
            .padding(.horizontal, tight ? 7 : 12)
            .frame(height: 26)
            .background(TabBack(on: on, seg: seg, key: locked ? nil : "tab.room"))
            .contentShape(Capsule())
        }
        .buttonStyle(PressScale())
        .onHover { Hover.shared.set("tab.room", $0) }
        .animation(Motion.snap, value: on)
        .onAppear {
            // 除錯：DESKMATES_ROOMWINDOW=1 視窗直接開著（截圖用），=edit 開著編輯
            if let v = ProcessInfo.processInfo.environment["DESKMATES_ROOMWINDOW"], !Self.pinned {
                Self.pinned = true
                RoomWindow.shared.open(desk: desk, ui: ui)
                // 等視窗長好、房子算好大小再按「編輯」（跟真的用的時候一樣的順序）
                if v == "edit" { DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { desk.buildOp("edit", ["on": true]) } }
            }
        }
    }
}

struct RoomPageView: View {
    @ObservedObject var desk: DeskmatesLink
    @ObservedObject var ui: RoomUI

    var body: some View {
        Button { RoomWindow.shared.open(desk: desk, ui: ui) } label: {
            VStack(spacing: 6) {
                Image(systemName: "macwindow").font(.system(size: 22, weight: .medium))
                Text(desk.roomInWindow ? L("房間開在視窗裡", "Room is open in its window") : L("打開房間", "Open room")).font(.system(size: 12, weight: .medium))
            }
            .foregroundStyle(.white.opacity(0.55))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressScale(to: 0.985))
        .onAppear { if desk.build?.editing == true { RoomWindow.shared.open(desk: desk, ui: ui) } }
    }
}
