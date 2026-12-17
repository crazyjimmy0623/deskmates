import AppKit
import ApplicationServices
import IOKit.ps
import SwiftUI
import UniformTypeIdentifiers
import Combine

// 時間旁邊的角色：預設是你在夥伴裡選的角色（跟島邊走的那隻同一張圖）；可以換成居民、或不放
struct ClockMate: View {
    @ObservedObject var desk: DeskmatesLink
    @ObservedObject var store = ConfigStore.shared
    @ObservedObject var show: MusicShow         // 按了播放：跳舞、跟著節拍跳（時間那一行說 HIT IT）
    let compact: Bool
    let fallback: Anim?

    static func pick(_ desk: DeskmatesLink, _ want: String?) -> MateInfo? {
        let me = desk.mates.first { $0.kind == "user" }
        guard let want, want != "user" else { return me }
        return desk.mates.first { $0.id == want && $0.kind == "resident" } ?? me   // 那位居民搬走了：換回你
    }

    var body: some View {
        if store.c.clockMate == "none" || !store.c.matesOn {
            EmptyView()
        } else if let m = Self.pick(desk, store.c.clockMate), let sheet = desk.sheets[m.id] {
            // 整數倍放大，只框身體那塊
            let fig = sheet.figure, sz = sheet.size
            let k = max(1, min(4, ((CardLayout.body - 32) * 0.95 / fig.height).rounded(.down), ((compact ? 64 : 130) / fig.width).rounded(.down)))
            let pose = show.hit == nil ? "rest" : sheet.has("dance") ? "dance" : "done"
            MateSprite(sheet: sheet, pose: pose, dir: 1)
                .frame(width: sz.width, height: sz.height)
                .scaleEffect(k)
                .frame(width: sz.width * k, height: sz.height * k)
                .offset(x: (sz.width / 2 - fig.midX) * k, y: (sz.height / 2 - fig.midY) * k)
                .frame(width: fig.width * k + 2 * k, height: fig.height * k + 2 * k)
                .modifier(BeatHop(since: show.hit, height: fig.height * k))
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
        if store.c.matesOn { menu(now) }      // 夥伴關掉：沒有可選的
    }

    @ViewBuilder private func menu(_ now: String?) -> some View {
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

/// 跟著節拍跳：0.5055 秒一拍（約 119 BPM），30% 處往上 9% 拉長 (0.96, 1.05)，55% 處壓扁 (1.06, 0.95)，腳底不動。
/// 跟 Windows 的 isle.css clock-hop 一樣
private struct BeatHop: ViewModifier {
    let since: Date?
    let height: CGFloat

    func body(content: Content) -> some View {
        if let since {
            TimelineView(.animation) { t in
                let b = t.date.timeIntervalSince(since).truncatingRemainder(dividingBy: 0.5055) / 0.5055
                let p = Self.pose(b)
                content.scaleEffect(x: p.sx, y: p.sy, anchor: .bottom).offset(y: -p.up * height)
            }
        } else {
            content
        }
    }

    /// 一拍裡的這一刻：往上多少（身高的幾成）、橫、直放大多少。關鍵格之間 ease-in-out
    static func pose(_ b: Double) -> (up: CGFloat, sx: CGFloat, sy: CGFloat) {
        let keys: [(at: Double, up: Double, sx: Double, sy: Double)] = [(0, 0, 1, 1), (0.3, 0.09, 0.96, 1.05), (0.55, 0, 1.06, 0.95), (1, 0, 1, 1)]
        let i = max(0, (keys.lastIndex { $0.at <= b } ?? 0))
        let a = keys[i], z = keys[min(i + 1, keys.count - 1)]
        let f = z.at > a.at ? (b - a.at) / (z.at - a.at) : 0
        let e = f * f * (3 - 2 * f)
        func mix(_ x: Double, _ y: Double) -> CGFloat { CGFloat(x + (y - x) * e) }
        return (mix(a.up, z.up), mix(a.sx, z.sx), mix(a.sy, z.sy))
    }
}
