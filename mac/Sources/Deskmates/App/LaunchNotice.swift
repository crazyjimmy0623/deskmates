import AppKit
import SwiftUI

/// A short, click-through confirmation, including launches that resume permission setup.
enum LaunchNotice {
    static func show(on screen: NSScreen?, avoiding guide: CGRect?) {
        guard let screen else { return }
        let frame = placement(in: screen.visibleFrame, avoiding: guide)
        let panel = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        let restarted = CommandLine.arguments.contains("--deskmates-restarted")
        let reduced = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let view = LaunchBadge(restarted: restarted, reduced: reduced)
        panel.contentView = NSHostingView(rootView: view)
        panel.orderFrontRegardless()
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.35) {
            panel.close()
        }
    }

    static func placement(in area: CGRect, avoiding guide: CGRect?) -> CGRect {
        let top = CGRect(x: area.midX - 160, y: area.maxY - 118, width: 320, height: 96)
        guard let guide, top.intersects(guide) else { return top }
        let right = CGRect(x: area.maxX - top.width - 8, y: top.minY, width: top.width, height: top.height)
        if !right.intersects(guide) { return right }
        return CGRect(x: top.minX, y: area.minY + 8, width: top.width, height: top.height)
    }
}

private struct LaunchBadge: View {
    let restarted: Bool
    let reduced: Bool
    private let start = Date()

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60)) { context in
            badge(at: max(0, context.date.timeIntervalSince(start)))
        }
    }

    private func badge(at t: Double) -> some View {
        let pose = LaunchPose(time: t, reduced: reduced)
        return HStack(spacing: 10) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable().interpolation(.none).frame(width: 34, height: 34)
                .rotationEffect(.degrees(-12 * pose.hop))
                .offset(y: -10 * pose.hop)
                .overlay {
                    if !reduced {
                        ForEach(0..<3, id: \.self) { i in
                            Image(systemName: "sparkle").font(.system(size: i == 1 ? 12 : 8))
                                .foregroundStyle(Palette.accent)
                                .offset(x: CGFloat(i - 1) * (19 + 9 * pose.burst), y: (i == 1 ? -25 : -10) - pose.burst * 14)
                                .opacity(pose.sparkle)
                        }
                    }
                }
            Text(restarted ? L("Deskmates 已重新啟動", "Deskmates restarted")
                           : L("Deskmates 已開啟", "Deskmates is open"))
                .font(.ui(.sub, true)).foregroundStyle(.white)
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 19, weight: .bold)).foregroundStyle(Palette.green)
                .scaleEffect(pose.check)
        }
        .padding(.leading, 12).padding(.trailing, 17).frame(height: 54)
        .background(Capsule().fill(Color(white: 0.075)))
        .padding(1)
        .background(Capsule().fill(Color(white: 0.24)).shadow(color: .black.opacity(0.32), radius: 6, y: 4))
        .scaleEffect(0.74 + 0.26 * pose.progress, anchor: .top)
        .offset(y: -20 * (1 - pose.progress))
        .opacity(pose.opacity)
        .frame(width: 320, height: 96)
    }
}

struct LaunchPose {
    let progress, opacity, hop, burst, sparkle, check: Double

    init(time t: Double, reduced: Bool) {
        func ramp(_ start: Double, _ duration: Double) -> Double {
            min(1, max(0, (t - start) / duration))
        }
        let exit = ramp(2, 0.22)
        opacity = ramp(0, 0.14) * (1 - exit)
        let entry = ramp(0, 0.39) - 1
        progress = reduced ? 1 : 1 + 2.7 * entry * entry * entry + 1.7 * entry * entry - exit * exit
        let jump = ramp(0.17, 0.40)
        hop = reduced ? 0 : 4 * jump * (1 - jump)
        burst = ramp(0.21, 0.48)
        sparkle = reduced ? 0 : 4 * burst * (1 - burst)
        check = reduced ? 1 : 1 - pow(1 - ramp(0.39, 0.26), 3)
    }
}
