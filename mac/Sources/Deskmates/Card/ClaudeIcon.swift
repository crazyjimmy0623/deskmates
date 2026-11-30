import AppKit
import ApplicationServices
import IOKit.ps
import SwiftUI
import UniformTypeIdentifiers
import Combine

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
