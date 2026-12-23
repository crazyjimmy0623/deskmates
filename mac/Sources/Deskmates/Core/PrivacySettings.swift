import AppKit
import SwiftUI
import ApplicationServices

enum PrivacySettings {
    enum Pane: String {
        case accessibility = "Privacy_Accessibility"
        case screenRecording = "Privacy_ScreenCapture"
        case automation = "Privacy_Automation"
    }

    static func open(_ pane: Pane) {
        PermissionGuide.shared.show(pane)
    }

    static func reveal(_ pane: Pane) {
        let base = "x-apple.systempreferences:com.apple.preference.security"
        if !NSWorkspace.shared.open(URL(string: "\(base)?\(pane.rawValue)")!) {
            _ = NSWorkspace.shared.open(URL(string: base)!)
        }
    }

    // Called only from a user action on the main thread. Background island tracking stays passive.
    static func requireAccessibility() -> Bool {
        guard !AXIsProcessTrusted() else { return true }
        open(.accessibility)
        return false
    }
}

final class AppDragIcon: NSImageView, NSDraggingSource {
    weak var hint: DragHint?
    private let appURL = Bundle.main.bundleURL
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { }
    override func mouseDragged(with event: NSEvent) {
        hint?.dragging = true
        let item = NSDraggingItem(pasteboardWriter: appURL as NSURL)
        item.setDraggingFrame(bounds, contents: image)
        beginDraggingSession(with: [item], event: event, source: self)
    }
    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        hint?.dragging = false
        // Wait until AppKit releases the source view. Esc leaves the icon available.
        guard !operation.isEmpty, let onDrop = hint?.onDrop else { return }
        DispatchQueue.main.async { onDrop() }
    }
    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        context == .outsideApplication ? .copy : []
    }
}

final class PermissionGuide: NSObject, NSWindowDelegate {
    static let shared = PermissionGuide()
    private let highlight = PermissionHighlight()
    private var panel: PermissionPanel?
    private var timer: Timer?
    private var step = PermissionSetup.welcome
    private var wizard = false
    private var onFinish: (() -> Void)?
    private var watched: PrivacySettings.Pane?
    private var target: String?
    private var asking: String?
    private var allowed = Set<String>()
    private var denied: String?
    private var failed = false
    private var copied = false
    private var checking = false
    private var lastCheck = Date.distantPast
    private var generation = 0
    private var check = PermissionCheck.instructions
    private var attempted = Set<PermissionSetup>()
    private var cardRevision = 0
    private var displayedAccess = false
    private var displayedCapture = false


    func launch(_ start: @escaping () -> Void) {
        let saved = UserDefaults.standard.string(forKey: PermissionSetup.key)
        let initial = PermissionSetup.initial(saved: saved, existingInstall: !ConfigStore.shared.firstRun)
        guard initial != .finished else { start(); return }
        onFinish = start
        let savedAttempts = UserDefaults.standard.stringArray(forKey: PermissionSetup.attemptsKey) ?? []
        attempted = Set(savedAttempts.compactMap(PermissionSetup.init(rawValue:)))
        if initial == .screen || initial == .accessibility { attempted.insert(initial) }
        begin(initial)
    }

    func begin(_ initial: PermissionSetup = .welcome) {
        guard panel == nil else { panel?.orderFrontRegardless(); return }
        wizard = true
        if initial == .screen || initial == .summary {
            allowed = Set(UserDefaults.standard.stringArray(forKey: PermissionSetup.appsKey) ?? [])
        }
        present(initial)
    }

    func offer(_ id: String) {
        guard panel == nil, AutomationAccess.targets.contains(id) else { return }
        target = id
        show(.automation)
    }

    func show(_ pane: PrivacySettings.Pane) {
        guard panel == nil else { panel?.orderFrontRegardless(); return }
        wizard = false
        switch pane {
        case .accessibility: present(.accessibility)
        case .screenRecording: present(.screen)
        case .automation: present(.automation)
        }
    }

    private func saveAttempts() {
        guard wizard else { return }
        UserDefaults.standard.set(attempted.map(\.rawValue).sorted(), forKey: PermissionSetup.attemptsKey)
    }

    private func present(_ page: PermissionSetup) {
        generation += 1
        step = page
        check = .review
        asking = nil
        copied = false
        denied = nil
        failed = false
        watched = nil
        highlight.clearShades()
        if wizard {
            saveAttempts()
            UserDefaults.standard.set(allowed.sorted(), forKey: PermissionSetup.appsKey)
            UserDefaults.standard.set(page.rawValue, forKey: PermissionSetup.key)
            if (page == .accessibility && AXIsProcessTrusted()) || (page == .screen && CGPreflightScreenCaptureAccess()) {
                advance()
                return
            }
        }
        if panel == nil {
            let w = PermissionPanel(contentRect: NSRect(x: 0, y: 0, width: 350, height: 300),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            w.title = L("Deskmates 權限設定", "Deskmates Permissions")
            w.isOpaque = false
            w.backgroundColor = .clear
            w.isMovableByWindowBackground = true
            w.hasShadow = true
            w.level = .floating
            w.hidesOnDeactivate = false
            w.isReleasedWhenClosed = false
            w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            w.delegate = self
            panel = w
            timer = Timer.scheduledTimer(withTimeInterval: 0.35, repeats: true) { [weak self] _ in self?.tick() }
        }
        render(at: page == .accessibility || page == .screen ? .side : .center)
        switch page {
        case .accessibility: prepare(.accessibility)
        case .screen: prepare(.screenRecording)
        case .automation:
            refreshAutomation()
            if !wizard && target == nil { reveal(.automation) }
        default: break
        }
    }

    /// Not allowed yet: first clear what macOS may still keep from an older Deskmates (a switch that
    /// looks on but no longer counts; nothing is lost, as it isn't allowed now), once a launch, then open
    /// the pane. Both permissions go the same way: the card's icon is dragged into the list, which adds
    /// Deskmates switched on. No macOS prompt on top (it only opens the same pane). Once a launch; for
    /// screen recording once a build, as a switch turned on there counts only after a restart: until then
    /// it looks like not allowed, and clearing it would take back what the user just gave.
    private var cleaned = Set<String>()
    private func prepare(_ pane: PrivacySettings.Pane) {
        let allowed = pane == .accessibility ? AXIsProcessTrusted() : CGPreflightScreenCaptureAccess()
        guard !allowed, !cleaned.contains(pane.rawValue) else { reveal(pane); return }
        cleaned.insert(pane.rawValue)
        if pane == .screenRecording {
            let made = (try? FileManager.default.attributesOfItem(atPath: Bundle.main.executablePath ?? "")[.modificationDate] as? Date).map { "\($0.timeIntervalSince1970)" } ?? "-"
            guard UserDefaults.standard.string(forKey: "screenCleanedFor") != made else { reveal(pane); return }
            UserDefaults.standard.set(made, forKey: "screenCleanedFor")
        }
        let token = generation
        (pane == .accessibility ? PermissionReset.accessibility : .screen).quietly { [weak self] in
            guard let self, self.generation == token else { return }
            self.reveal(pane)
        }
    }

    private func reveal(_ pane: PrivacySettings.Pane) {
        watched = pane
        PrivacySettings.reveal(pane)
    }

    private func advance() {
        guard wizard, step != .summary else { finish(); return }
        present(step.next(access: AXIsProcessTrusted(), capture: CGPreflightScreenCaptureAccess()))
    }

    private func finish() {
        if wizard {
            UserDefaults.standard.set(PermissionSetup.finished.rawValue, forKey: PermissionSetup.key)
            UserDefaults.standard.removeObject(forKey: PermissionSetup.appsKey)
            UserDefaults.standard.removeObject(forKey: PermissionSetup.attemptsKey)
        }
        generation += 1
        timer?.invalidate()
        panel?.hint.onDrop = nil
        highlight.clearShades()
        panel?.dismiss()
    }

    func windowWillClose(_ notification: Notification) {
        timer?.invalidate()
        timer = nil
        generation += 1
        highlight.clearShades()
        panel = nil
        target = nil
        asking = nil
        allowed.removeAll()
        wizard = false
        let start = onFinish
        onFinish = nil
        start?()
    }

    private func tick() {
        guard let panel, !panel.hint.dragging else { return }
        if step == .summary {
            if displayedAccess != AXIsProcessTrusted() || displayedCapture != CGPreflightScreenCaptureAccess() { render() }
            return
        }
        if let watched {
            let granted = watched == .accessibility ? AXIsProcessTrusted() :
                watched == .screenRecording && CGPreflightScreenCaptureAccess()
            if granted {
                attempted.remove(step)
                if wizard || check != .granted { advance(); return }
            } else if check == .granted && watched != .automation {
                check = .review
                render()
            }
            if watched == .automation && Date().timeIntervalSince(lastCheck) > 1 { refreshAutomation() }
        }
        if watched != nil || asking != nil { highlight.update(panel, prompting: asking != nil) }
    }

    private func verify(dropped: Bool) {
        guard step == .screen || step == .accessibility else { return }
        let granted = step == .screen ? CGPreflightScreenCaptureAccess() : AXIsProcessTrusted()
        check = PermissionCheck.status(granted: granted, dropped: dropped, checked: !dropped)
        if check == .granted {
            attempted.remove(step)
            advance()
        } else {
            attempted.insert(step)
            saveAttempts()
            copied = false
            render()
        }
    }

    private var choices: [String] {
        if let target { return [target] }
        return AutomationAccess.targets.filter { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) != nil }
    }

    private func refreshAutomation() {
        guard !checking, asking == nil else { return }
        lastCheck = Date()
        checking = true
        let ids = choices, token = generation
        DispatchQueue.global(qos: .utility).async {
            let granted = Set(ids.filter(AutomationAccess.allowed))
            DispatchQueue.main.async {
                self.checking = false
                guard self.generation == token, self.asking == nil, self.step == .automation else { return }
                if let target = self.target, granted.contains(target) { self.finish(); return }
                if self.wizard && !ids.isEmpty && granted.count == ids.count {
                    self.allowed = granted
                    self.advance()
                    return
                }
                if granted != self.allowed {
                    self.allowed = granted
                    if let id = self.denied, granted.contains(id) { self.denied = nil }
                    self.render()
                }
            }
        }
    }

    private func request(_ id: String) {
        guard asking == nil else { return }
        generation += 1
        let token = generation
        asking = id
        denied = nil
        failed = false
        watched = nil
        highlight.clearShades()
        render(at: .prompt)
        AutomationAccess.request(id) { [weak self] status in
            guard let self, self.generation == token else { return }
            self.asking = nil
            self.highlight.clearShades()
            if status == noErr {
                self.allowed.insert(id)
                if self.target != nil { self.finish(); return }
                if self.wizard && self.choices.allSatisfy(self.allowed.contains) { self.advance(); return }
            } else if status == errAEEventNotPermitted {
                self.denied = id
                self.reveal(.automation)
            } else { self.failed = true }
            self.render(at: self.denied == nil ? .center : .side)
        }
    }

    private func reopen() { if let watched { reveal(watched) } }
    private func copyPath() {
        NSPasteboard.general.clearContents()
        copied = NSPasteboard.general.setString(Bundle.main.bundlePath, forType: .string)
        render()
    }

    private func restart() {
        do {
            try AppMaintenance.scheduleRestart()
            if step == .screen || step == .accessibility { attempted.insert(step) }
            saveAttempts()
            if wizard && step == .screen {
                UserDefaults.standard.set(PermissionSetup.summary.rawValue, forKey: PermissionSetup.key)
            }
            NSApp.terminate(nil)
        }
        catch { NSAlert(error: error).runModal() }
    }

    private func render(at placement: PermissionPanel.Placement = .current) {
        guard let panel else { return }
        let access = AXIsProcessTrusted()
        let capture = CGPreflightScreenCaptureAccess()
        displayedAccess = access
        displayedCapture = capture
        if access { attempted.remove(.accessibility) }
        if capture { attempted.remove(.screen) }
        if step == .screen || step == .accessibility {
            if step == .screen ? capture : access { check = .granted }
        }
        cardRevision += 1
        let revision = cardRevision, token = generation
        panel.hint.onDrop = { [weak self] in
            guard let self, self.generation == token, self.cardRevision == revision else { return }
            self.verify(dropped: true)
        }
        let card = PermissionCard(hint: panel.hint, step: step, check: check, attempted: attempted, wizard: wizard, access: access, capture: capture,
                                  apps: step == .automation ? choices : [], allowed: allowed,
                                  asking: asking, denied: denied, failed: failed, copied: copied) { [weak self] action in
            guard let self, self.generation == token, self.cardRevision == revision else { return }
            switch action {
            case .repair(let scope): scope.confirmAndRestart()
            case .verify: self.verify(dropped: false)
            case .showIcon:
                self.check = .instructions
                self.copied = false
                self.render()
            case .advance:
                if self.step == .screen || self.step == .accessibility { self.attempted.insert(self.step) }
                self.advance()
            case .finish: self.finish()
            case .copy: self.copyPath()
            case .settings: self.step == .automation ? self.reveal(.automation) : self.reopen()
            case .authorize(let id): self.request(id)
            case .restart: self.restart()
            }
        }
        panel.display(card, at: placement)
    }
}
