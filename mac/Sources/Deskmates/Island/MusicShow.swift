import AppKit
import SwiftUI

/// Only the play button starts a show. Polling Now Playing must never replay it.
/// 按鈕跳一下、噴音符（PlayBurst）；時鐘旁的小人跳舞，時間那一行換成「🎶 HIT IT!」一下（CardBody.clock、ClockMate）。
/// 跟 Windows 的 isle.js（isle:hitit）一樣
final class MusicShow: ObservableObject {
    static let hitTime = 2.6
    @Published private(set) var burst: Date?
    @Published private(set) var hit: Date?

    func start() {
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        let now = Date()
        burst = now
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
            if self?.burst == now { self?.burst = nil }
        }
        guard Config.shared.matesOn else { return }
        hit = now
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.hitTime) { [weak self] in
            if self?.hit == now { self?.hit = nil }
        }
    }

    /// 暫停了、卡片收起來：不用再說
    func finish() { hit = nil }
}

struct PlayBurst: ViewModifier {
    @ObservedObject var show: MusicShow
    func body(content: Content) -> some View {
        if let start = show.burst {
            TimelineView(.animation) { tick in
                let t = max(0, tick.date.timeIntervalSince(start))
                let kick = t < 0.17 ? 0.7 + 0.65 * t / 0.17 : 1 + 0.35 * max(0, 1 - (t - 0.17) / 0.28)
                content.scaleEffect(kick).overlay {
                    ZStack {
                        Circle().stroke(.white, lineWidth: 2).frame(width: 40, height: 40)
                            .scaleEffect(0.5 + 2.3 * min(1, t / 0.55)).opacity(max(0, 1 - t / 0.55))
                        ForEach(0..<9, id: \.self) { i in note(i, t) }
                    }.allowsHitTesting(false).accessibilityHidden(true)
                }
            }
        } else { content }
    }

    private func note(_ i: Int, _ t: Double) -> some View {
        let colors: [Color] = [.white, Palette.accent, .pink, .cyan, .yellow]
        let f = min(1, max(0, (t - Double(i) * 0.022) / 0.9))
        let angle = (Double(i) - 4) * .pi * 3 / 16
        let r = (60 + Double(i * 31 % 71)) * (1 - pow(1 - f, 3))
        return Image(systemName: i % 2 == 0 ? "music.note" : "music.quarternote.3")
            .foregroundStyle(colors[i % colors.count]).rotationEffect(.radians(angle * 0.28))
            .scaleEffect(0.8 + Double(i % 4) * 0.2)
            .offset(x: sin(angle) * r, y: -cos(angle) * r).opacity(f > 0 ? 1 - f * f : 0)
    }
}

/// 按了播放：時鐘那一行換成「🎶 HIT IT!」一下（MusicShow.hit），白字粗體、彈出來。跟 Windows 的 .clock .msg.hit 一樣
struct ClockHit<Content: View>: View {
    @ObservedObject var show: MusicShow
    @ViewBuilder let content: () -> Content

    var body: some View {
        Group {
            if show.hit != nil {
                Glyphs.text("🎶 HIT IT!")
                    .font(.ui(.title, true))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .fixedSize()
                    .transition(.scale(scale: 0.2, anchor: .leading).combined(with: .opacity))
            } else {
                content()
            }
        }
        .animation(.spring(response: 0.36, dampingFraction: 0.55), value: show.hit)
    }
}
