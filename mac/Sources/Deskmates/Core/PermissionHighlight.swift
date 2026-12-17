import AppKit

private final class ShadeView: NSView {
    var holes: [CGRect] = [] {
        didSet { if oldValue != holes { needsDisplay = true } }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.setFillColor(NSColor.black.withAlphaComponent(0.48).cgColor)
        ctx.clear(bounds)
        ctx.fill(bounds)
        for rect in holes { ctx.clear(rect) }
    }
}

final class PermissionHighlight {
    private var shades: [NSWindow] = []
    private var lastTarget: CGRect?
    private var lastSize = CGSize.zero

    static func position(for target: CGRect, size: CGSize, in area: CGRect, prompting: Bool) -> CGPoint? {
        let gap: CGFloat = 12
        let left = target.minX - area.minX
        let right = area.maxX - target.maxX
        let x = min(max(area.minX, target.midX - size.width / 2), area.maxX - size.width)
        let y = min(max(area.minY, target.midY - size.height / 2), area.maxY - size.height)
        if max(left, right) >= size.width + gap {
            return CGPoint(x: left > right ? target.minX - size.width - gap : target.maxX + gap, y: y)
        }
        if prompting {
            if target.minY - area.minY >= size.height + gap {
                return CGPoint(x: x, y: target.minY - size.height - gap)
            }
            if area.maxY - target.maxY >= size.height + gap {
                return CGPoint(x: x, y: target.maxY + gap)
            }
            return nil
        }
        // Prefer the Settings sidebar over covering the switches.
        return CGPoint(x: area.minX, y: y)
    }

    // Only use window geometry. Keep Settings sheets visible and let clicks and drops pass through.
    func update(_ panel: PermissionPanel, prompting: Bool) {
        let settings = "com.apple.systempreferences"
        let dialogs = ["com.apple.SecurityAgent", "com.apple.UserNotificationCenter", "com.apple.CoreServicesUIAgent"]
        guard let app = NSWorkspace.shared.frontmostApplication,
              let id = app.bundleIdentifier,
              prompting || id == settings || dialogs.contains(id),
              let top = NSScreen.screens.first?.frame.maxY,
              let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]] else { clearShades(); panel.alphaValue = 1; return }
        let owners = NSWorkspace.shared.runningApplications.filter {
            guard let owner = $0.bundleIdentifier else { return false }
            return dialogs.contains(owner) || (owner == settings && !prompting)
        }
        let pids = Set(owners.map { Int($0.processIdentifier) })
        let frames = list.compactMap { info -> CGRect? in
            guard let pid = info[kCGWindowOwnerPID as String] as? Int, pids.contains(pid),
                  (info[kCGWindowLayer as String] as? Int ?? 0) >= 0,
                  let bounds = info[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: bounds), rect.width > 120, rect.height > 60,
                  (info[kCGWindowAlpha as String] as? Double ?? 1) > 0 else { return nil }
            return CGRect(x: rect.minX, y: top - rect.maxY, width: rect.width, height: rect.height)
        }
        let screens = NSScreen.screens
        func area(_ rect: CGRect) -> CGFloat { rect.width * rect.height }
        guard let target = frames.max(by: { area($0) < area($1) }),
              let screen = screens.max(by: {
                  area($0.frame.intersection(target)) < area($1.frame.intersection(target))
              }), screen.frame.intersects(target) else { clearShades(); panel.alphaValue = 1; return }
        if (target != lastTarget || panel.cardSize != lastSize) && !panel.hint.dragging {
            lastTarget = target
            lastSize = panel.cardSize
            let area = screen.visibleFrame.insetBy(dx: 10, dy: 10)
            if let point = Self.position(for: target, size: panel.cardSize, in: area, prompting: prompting) {
                panel.alphaValue = 1
                panel.hint.pointsRight = point.x < target.midX
                panel.move(to: point)
            } else {
                // Give macOS the entire screen when the dialog and hint cannot fit together.
                panel.alphaValue = 0
            }
        }
        if shades.map({ $0.frame }) != screens.map({ $0.frame }) {
            clearShades()
            lastTarget = target
            shades = screens.map { screen in
                let shade = NSWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
                shade.isOpaque = false
                shade.backgroundColor = .clear
                shade.hasShadow = false
                shade.ignoresMouseEvents = true
                shade.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
                shade.level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue - 1)
                shade.contentView = ShadeView(frame: NSRect(origin: .zero, size: screen.frame.size))
                shade.alphaValue = 0
                shade.orderFrontRegardless()
                return shade
            }
            PermissionPanel.fade(shades, to: 1)
        }
        for shade in shades {
            (shade.contentView as? ShadeView)?.holes = frames.map { shade.convertFromScreen($0.insetBy(dx: -6, dy: -6)) }
        }
    }

    func clearShades() {
        lastTarget = nil
        guard !shades.isEmpty else { return }
        let outgoing = shades
        shades.removeAll()
        PermissionPanel.fade(outgoing, to: 0) { outgoing.forEach { $0.orderOut(nil) } }
    }

}
