import AppKit
import ApplicationServices
import IOKit.ps
import SwiftUI
import UniformTypeIdentifiers
import Combine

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
            CrowdLobes(crowd: s.crowd, g: g, size: size)     // 黑條不跟角色淡掉：卡片從它長出來、縮回它，上面的字自己淡進來
                .opacity(g.orb || g.peeling ? 0 : 1)
            if let d = g.drawn, p <= 0.002, !g.peeling {   // 沒有瀏海：自己畫的島（角色畫在它前面，走進去時淡掉）
                drawnIsland(d, g.island)
            }
            // 小人畫在島前面（走進島裡時自己淡掉，CrowdScreen）；變成圓球時淡出（圓球上站著一隻）
            CrowdScreenView(s: s, g: g).frame(width: size.width, height: size.height)
                .opacity(g.orb ? 0 : 1)
                .animation(.easeOut(duration: 0.25), value: g.orb)
            if g.peeling { PeelLayer(box: s.peelBox, mid: g.bar.midX) }      // 正在拉下來：拉長的那團
            if p > 0.002 {
                RoundedRectangle(cornerRadius: r, style: .continuous)
                    .fill(Color.black.opacity(1 - fade))   // 打開後黑底讓開：玻璃要直接看到底下的桌布（上面的黑由 CardBackdrop 自己畫）
                    .frame(width: cur.width, height: cur.height)
                    .overlay(CardBackdrop(black: g.orb ? 0 : g.island.maxY + 1.5 + g.lift - cur.minY, radius: r, tint: CardBackdrop.tint(s.config.c.cardBack))   // 島的高度內純黑（滑鼠碰到系統的島、島長大時跟著多黑幾點），再往下是玻璃
                        .opacity(fade)
                        .clipShape(RoundedRectangle(cornerRadius: r, style: .continuous)))
                    .offset(x: cur.minX, y: cur.minY)
                    .contextMenu { menu }
                // 卡片裡的東西，都用面板座標擺：左上分頁、右上狀態、下面那一頁
                // 分頁：卡片夠寬時在島左邊，窄的時候搬到島正下方一排、置中
                let bar = (y: g.island.minY - g.shift, h: g.island.height), row = g.group.maxY + CardLayout.gap - g.shift
                let low = g.tabsBelow
                let tabsL = g.orb ? card.minX : max(card.minX, g.island.midX - g.tabsHalf)      // 分頁照一般頁面的卡片排
                CardBody(s: s, size: size,
                         left: low ? CGRect(x: tabsL + CardLayout.pad, y: row, width: max(0, (g.orb ? card.maxX : min(card.maxX, g.island.midX + g.tabsHalf)) - tabsL - CardLayout.pad * 2), height: CardLayout.rowH)
                                   : CGRect(x: tabsL + CardLayout.barPad, y: bar.y,
                                            width: max(0, g.group.minX - 12 - tabsL - CardLayout.barPad), height: bar.h),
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
        .offset(g.carry)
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
