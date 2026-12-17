import AppKit
import SwiftUI

private struct DragIcon: NSViewRepresentable {
    let hint: DragHint
    func makeNSView(context: Context) -> AppDragIcon {
        let view = AppDragIcon()
        view.hint = hint
        view.image = NSWorkspace.shared.icon(forFile: Bundle.main.bundlePath)
        view.imageScaling = .scaleProportionallyUpOrDown
        view.setAccessibilityLabel(L("可拖曳的 Deskmates 圖示", "Draggable Deskmates icon"))
        return view
    }
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: AppDragIcon, context: Context) -> CGSize? {
        CGSize(width: 64, height: 64)
    }
    func updateNSView(_ view: AppDragIcon, context: Context) {}
}

struct PermissionCard: View {
    enum Action { case advance, finish, settings, copy, restart, repair(PermissionReset), verify, showIcon, authorize(String) }
    @ObservedObject var hint: DragHint
    let step: PermissionSetup
    let check: PermissionCheck
    let attempted: Set<PermissionSetup>
    let wizard, access, capture: Bool
    let apps: [String]
    let allowed: Set<String>
    let asking, denied: String?
    let failed, copied: Bool
    let send: (Action) -> Void

    private var index: Int? {
        guard wizard else { return nil }
        switch step {
        case .accessibility: return 1
        case .automation: return 2
        case .screen: return 3
        default: return nil
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 8) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 30, height: 30)
                Text("Deskmates").font(.ui(.sub, true))
                Spacer()
                if let index {
                    HStack(spacing: 4) {
                        ForEach(1...3, id: \.self) { i in
                            Capsule().fill(i <= index ? Palette.accent : Palette.fill)
                                .frame(width: 18, height: 5)
                        }
                    }
                    Text("\(index) / 3").monospacedDigit().foregroundStyle(Palette.label2)
                }
                if !wizard {
                    Button { send(.finish) } label: {
                        Image(systemName: "xmark").frame(width: 26, height: 26).background(Plate(radius: 13))
                    }.accessibilityLabel(L("關閉", "Close"))
                }
            }
            switch step {
            case .welcome, .summary: overview
            case .accessibility, .screen: permission
            case .automation: automation
            case .finished: EmptyView()
            }
        }
        .padding(22)
        .frame(width: 360)
        .fixedSize(horizontal: false, vertical: true)
        .font(.ui(.body))
        .foregroundStyle(.white)
        .buttonStyle(.plain)
        .background {
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .fill(.ultraThinMaterial)
                .overlay(LinearGradient(colors: [Palette.accent.opacity(0.10), Color.black.opacity(0.36)],
                                        startPoint: .topLeading, endPoint: .bottomTrailing)
                    .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous)))
                .overlay(Plate(radius: 28))
        }
        .environment(\.colorScheme, .dark)
    }

    private func heading(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.ui(.head, true))
            Text(detail).foregroundStyle(Palette.label2).lineSpacing(3)
        }.fixedSize(horizontal: false, vertical: true)
    }

    private func pill(_ label: String, _ action: Action, primary: Bool = false) -> some View {
        Button {
            send(action)
        } label: {
            Text(label).frame(maxWidth: .infinity).pill(primary ? .primary : .action)
        }
    }

    private func info(_ symbol: String, _ title: String, _ detail: String, _ granted: Bool) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).font(.system(size: 17, weight: .semibold))
                .foregroundStyle(Palette.accent).frame(width: 28)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).fontWeight(.bold)
                Text(detail).font(.ui(.small)).foregroundStyle(Palette.label2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            if granted {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(Palette.green)
                    .accessibilityLabel(L("已允許", "Allowed"))
            }
        }
    }

    private var overview: some View {
        let summary = step == .summary
        let later = L("稍後設定", "Set up later")
        let granted = L("已允許", "Allowed")
        let pending = L("尚未確認", "Not confirmed")
        let needsRestart = (attempted.contains(.screen) && !capture) || (attempted.contains(.accessibility) && !access)
        return VStack(alignment: .leading, spacing: 16) {
            if summary {
                heading(L("權限設定", "Permission summary"), L("之後也能在 Deskmates 的「設定」裡調整。", "You can change permissions in Settings at any time."))
            } else {
                heading(L("歡迎使用 Deskmates", "Welcome to Deskmates"),
                        L("可以先跳過，用到時再跟著提示設定。", "Skip now and we'll guide you when a feature needs access."))
            }
            VStack(spacing: 12) {
                info("accessibility", L("輔助使用", "Accessibility"),
                     summary ? (access ? granted : attempted.contains(.accessibility) ? pending : later) : L("控制播放、切換視窗", "Playback and window controls"), access)
                Divider()
                info("slider.horizontal.3", L("自動化", "Automation"),
                     summary ? (allowed.isEmpty ? later : allowed.sorted().map(AutomationAccess.name).joined(separator: ", "))
                            : L("調整播放進度、切換分頁", "Seek and switch tabs"), !allowed.isEmpty)
                Divider()
                info("viewfinder", L("螢幕錄製", "Screen Recording"),
                     summary ? (capture ? granted : attempted.contains(.screen) ? pending : later) : L("截圖、錄影", "Capture and record. May need a restart."), capture)
            }.padding(14).background(Plate(radius: 18))
            VStack(spacing: 8) {
                pill(summary ? L("開始使用 Deskmates", "Start using Deskmates") : L("開始設定", "Get started"), .advance, primary: true)
                if !summary { pill(later, .finish) }
                if summary && needsRestart {
                    Text(L("開關已打開但還沒生效？重新啟動 Deskmates 後會再檢查。", "If a switch is on but access is still pending, restart Deskmates to check again."))
                        .foregroundStyle(Palette.label2).fixedSize(horizontal: false, vertical: true)
                    pill(L("重新啟動 Deskmates", "Restart Deskmates"), .restart)
                }
            }
        }
    }

    private var dragCue: some View {
        HStack(spacing: 8) {
            if !hint.pointsRight { arrow }
            DragIcon(hint: hint).frame(width: 64, height: 64).clipped()
                .background(RoundedRectangle(cornerRadius: Radius.tile, style: .continuous).strokeBorder(Palette.accent,
                    style: StrokeStyle(lineWidth: 1.5, dash: [4, 3])))
            if hint.pointsRight { arrow }
        }
    }

    private var arrow: some View {
        let still = hint.dragging || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        return TimelineView(.animation(minimumInterval: 1.0 / 30, paused: still)) { time in
            let phase = time.date.timeIntervalSinceReferenceDate * 4
            let pulse = still ? 1 : (1 - cos(phase)) / 2
            Image(systemName: hint.pointsRight ? "arrow.right" : "arrow.left")
                .font(.system(size: 22, weight: .bold, design: .rounded))
                .foregroundStyle(Palette.accent)
                .opacity(0.62 + 0.38 * pulse)
                .offset(x: (hint.pointsRight ? 1 : -1) * (pulse - 0.5) * 9)
        }
        .frame(width: 30, height: 32)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    @ViewBuilder private var permission: some View {
        let screen = step == .screen
        let enabled = screen ? capture : access
        let name = screen ? L("螢幕錄製", "Screen Recording") : L("輔助使用", "Accessibility")
        heading(name, screen ? L("截圖和錄影需要這項權限。", "Capture screenshots and record your screen.")
                             : L("從動態島切歌、暫停或切換視窗。", "Control playback and windows from the island."))
        if enabled {
            Label(L("已允許", "Allowed"), systemImage: "checkmark.circle.fill").foregroundStyle(Palette.green)
        } else {
            if check == .instructions {
                HStack(spacing: 12) {
                    if !hint.pointsRight { dragCue }
                    VStack(alignment: .leading, spacing: 5) {
                        Text(L("清單裡有 Deskmates 嗎？", "See Deskmates in the list?")).fontWeight(.bold)
                        Text(L("有的話，打開開關就好。找不到才需要拖入圖示。", "Turn on its switch. Drag the icon in only if the app is missing."))
                            .foregroundStyle(Palette.label2)
                    }.fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    if hint.pointsRight { dragCue }
                }.padding(14).background(Plate(radius: 18))
            } else {
                VStack(alignment: .leading, spacing: 7) {
                    Label(check == .pending ? L("還沒偵測到權限", "Access not confirmed yet")
                                            : L("確認 Deskmates 的開關", "Check the Deskmates switch"),
                          systemImage: "switch.2").fontWeight(.bold).foregroundStyle(Palette.accent)
                    Text(check == .pending
                         ? L("開關已打開？先重啟 Deskmates。仍沒生效，再按「修復權限」重新授權。",
                             "If the switch is on, restart Deskmates. Still blocked? Choose Repair access to grant permission again.")
                         : L("打開清單中 Deskmates 旁的開關。已經開啟就不用再拖了。", "Turn on the switch next to Deskmates. If it’s already on, you don’t need to drag again."))
                        .fixedSize(horizontal: false, vertical: true)
                }.padding(14).frame(maxWidth: .infinity, alignment: .leading).background(Plate(radius: 18))
            }
            VStack(spacing: 8) {
                HStack {
                    pill(L("開啟系統設定", "Open Settings"), .settings)
                    if check == .instructions {
                        pill(copied ? L("已複製路徑", "Copied ✓") : L("複製 App 路徑", "Copy app path"), .copy)
                    } else {
                        pill(L("顯示拖曳圖示", "Show app icon"), .showIcon)
                    }
                }
                if copied {
                    Text(L("在清單下方按「＋」，再按 ⇧⌘G 貼上路徑。", "Click + below the list, then press ⇧⌘G and paste the path."))
                        .foregroundStyle(Palette.label2).fixedSize(horizontal: false, vertical: true)
                }
                if screen || check == .pending {
                    if screen {
                        Text(L("若 macOS 詢問，選「結束並重新打開」。", "If macOS asks, choose Quit & Reopen."))
                            .foregroundStyle(Palette.label2).fixedSize(horizontal: false, vertical: true)
                    }
                    HStack {
                        pill(L("重新啟動", "Restart app"), .restart)
                        if check == .pending {
                            pill(L("修復權限", "Repair access"), .repair(screen ? .screen : .accessibility))
                        }
                    }
                }
            }
        }
        VStack(spacing: 7) {
            if !enabled {
                Text(wizard ? L("可以先繼續，尚未允許的功能之後再設定。", "You can continue and grant access later.")
                            : L("權限生效後，這個視窗會自動關閉。", "This window closes when access is confirmed."))
                    .font(.ui(.small)).foregroundStyle(Palette.label2).fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                if !enabled { pill(L("重新檢查", "Check again"), .verify) }
                pill(wizard ? L("下一步", "Next") : L("關閉", "Close"), .advance, primary: true)
            }
        }
    }

    private func automationReason(_ id: String) -> String {
        if AutomationAccess.browsers.contains(id) {
            return L("允許 Deskmates 切換到正在播放的分頁。", "Let Deskmates switch to the tab playing audio.")
        } else if AutomationAccess.players.contains(id) {
            return L("允許 Deskmates 調整播放進度。", "Let Deskmates change the playback position.")
        } else {
            return L("允許 Deskmates 切換終端機視窗。", "Let Deskmates switch terminal windows.")
        }
    }

    @ViewBuilder private var automation: some View {
        if let asking {
            let name = AutomationAccess.name(asking)
            heading(name, L("在 macOS 的提示視窗按「允許」。", "Click Allow in the macOS dialog."))
            if wizard { pill(L("先跳過", "Skip this step"), .advance) }
        } else {
            if let denied {
                heading(L("自動化", "Automation"),
                        L("在系統設定展開 Deskmates，再打開 \(AutomationAccess.name(denied)) 旁的開關。",
                          "Expand Deskmates in System Settings and enable \(AutomationAccess.name(denied))."))
            } else if !wizard, apps.count == 1, let id = apps.first {
                let name = AutomationAccess.name(id)
                heading(name, automationReason(id))
            } else {
                heading(L("自動化", "Automation"),
                        L("點選要控制的 App，再按「允許」。", "Choose an app, then click Allow when prompted."))
            }
            VStack(spacing: 3) {
                ForEach(apps, id: \.self) { id in
                    Button { send(denied == id ? .settings : .authorize(id)) } label: {
                        HStack(spacing: 10) {
                            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
                                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(width: 24, height: 24)
                            }
                            Text(AutomationAccess.name(id)).fontWeight(.semibold)
                            Spacer()
                            if allowed.contains(id) {
                                Image(systemName: "checkmark.circle.fill").foregroundStyle(Palette.green)
                            } else {
                                Text(denied == id ? L("開啟設定", "Settings") : L("設定", "Set up")).foregroundStyle(Palette.accent)
                            }
                        }.padding(.horizontal, 8).frame(height: 32).contentShape(Rectangle())
                    }.disabled(allowed.contains(id))
                }
            }.padding(8).background(Plate(radius: 18))
            if failed { Text(L("先打開 App，再試一次。", "Open the app and try again.")).foregroundStyle(Palette.accent) }
            VStack(spacing: 8) {
                pill(wizard ? L("下一步", "Next") : L("關閉", "Close"), .advance, primary: true)
                if denied != nil { pill(L("修復自動化權限", "Repair Automation"), .repair(.automation)) }
                if wizard || apps.count > 1 { pill(L("開啟系統設定", "Open Settings"), .settings) }
            }
        }
    }
}
