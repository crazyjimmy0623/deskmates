import AppKit
import SwiftUI

final class DragHint: ObservableObject {
    @Published var pointsRight = true
    @Published var dragging = false
    var onDrop: (() -> Void)?
}

final class PermissionPanel: NSPanel {
    let hint = DragHint()
    private(set) var cardSize = CGSize.zero
    private var card: NSView?
    private var closing = false
    private var motion: Timer?

    static func fade(_ windows: [NSWindow], to alpha: CGFloat, then completion: @escaping () -> Void = {}) {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.16
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            windows.forEach { $0.animator().alphaValue = alpha }
        } completionHandler: { completion() }
    }

    func dismiss() {
        guard !closing else { return }
        closing = true
        motion?.invalidate()
        ignoresMouseEvents = true
        Self.fade([self], to: 0) { [weak self] in self?.close() }
    }

    func move(to point: CGPoint) {
        motion?.invalidate()
        let start = frame.origin
        guard start != point else { return }
        if !isVisible || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            setFrameOrigin(point)
            return
        }
        // A pending frame animation also writes the old height. Animate only the
        // origin so a quick consent reply cannot shrink the next card.
        let began = ProcessInfo.processInfo.systemUptime
        let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] timer in
            guard let self else { timer.invalidate(); return }
            let t = min(1, (ProcessInfo.processInfo.systemUptime - began) / 0.26)
            let progress = 1 - pow(1 - t, 3)
            self.setFrameOrigin(NSPoint(x: start.x + (point.x - start.x) * progress,
                                        y: start.y + (point.y - start.y) * progress))
            if t >= 1 { timer.invalidate() }
        }
        motion = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    enum Placement { case center, side, current, prompt }

    func display(_ view: PermissionCard, at placement: Placement) {
        guard let contentView, !closing else { return }
        motion?.invalidate()
        if alphaValue == 0 && isVisible { alphaValue = 1 }
        let host = NSHostingView(rootView: view)
        let size = host.fittingSize
        let area = (screen ?? NSScreen.main)?.visibleFrame.insetBy(dx: 10, dy: 10) ?? frame
        let before = card
        card = host
        cardSize = size
        var origin = NSPoint(x: frame.minX, y: frame.midY - size.height / 2)
        if placement != .current {
            origin.x = placement == .side ? area.minX : area.midX - size.width / 2
            origin.y = area.midY - size.height / 2
            hint.pointsRight = true
            if placement == .prompt {
                // macOS asks in the middle of the screen (about 300 points wide): wait just right of where it
                // comes up, where PermissionHighlight puts the card once it's there (no trip to a corner).
                origin.x = area.midX + 150 + 12
                hint.pointsRight = false
            }
        }
        origin.y = max(area.minY, min(origin.y, area.maxY - size.height))
        origin.x = max(area.minX, min(origin.x, area.maxX - size.width))
        if before == nil {
            setFrame(NSRect(origin: origin, size: size), display: false)
            alphaValue = 0
        } else if frame.size != size {
            // Size the window before fading in a taller card. Otherwise a fast Apple Events
            // reply can leave the app list clipped to the short consent hint.
            let y = max(area.minY, min(frame.midY - size.height / 2, area.maxY - size.height))
            setFrame(NSRect(x: frame.minX, y: y, width: size.width, height: size.height), display: false)
        }
        host.frame = NSRect(x: 0, y: (contentView.bounds.height - size.height) / 2, width: size.width, height: size.height)
        host.autoresizingMask = [.minYMargin, .maxYMargin]
        host.alphaValue = before == nil ? 1 : 0
        contentView.addSubview(host)
        if let before {
            move(to: origin)
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.18
                before.animator().alphaValue = 0
                host.animator().alphaValue = 1
            } completionHandler: { [weak self] in
                before.removeFromSuperview()
                self?.invalidateShadow()
            }
        } else {
            orderFrontRegardless()
            Self.fade([self], to: 1)
        }
    }
}
