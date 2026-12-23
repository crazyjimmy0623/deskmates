import AppKit
import SwiftUI

final class MaintenanceGuide: NSObject, ObservableObject, NSWindowDelegate {
    static let shared = MaintenanceGuide()
    @Published var plan = MaintenancePlan(mode: .reset)
    @Published var confirming = false { didSet { acknowledged = false } }
    @Published var acknowledged = false
    @Published var opensAtLogin = false        // 有「開機時啟動」可以拿掉（設定的開關或 login-item.sh 裝的）
    @Published var ownWallpaper: Bool?         // 桌面現在是 Deskmates 的圖：換得回你原本的嗎；nil＝不是我們的圖
    private var panel: NSPanel?

    func show(_ mode: MaintenanceMode) {
        if let panel { panel.orderFrontRegardless(); return }
        plan = MaintenancePlan(mode: mode)
        confirming = false
        let login = LoginItem.read()
        opensAtLogin = login.agent || login.stale || login.app
        ownWallpaper = OwnWallpaper.replaced ? OwnWallpaper.ready : nil
        let window = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 420, height: 500),
                             styleMask: [.titled, .closable, .nonactivatingPanel], backing: .buffered, defer: false)
        window.title = mode.title
        window.appearance = NSAppearance(named: .darkAqua)
        window.hidesOnDeactivate = false
        window.isReleasedWhenClosed = false
        window.level = .floating
        window.delegate = self
        window.contentView = NSHostingView(rootView: MaintenanceCard(guide: self))
        panel = window
        window.center()
        window.orderFrontRegardless()
    }

    func windowWillClose(_ notification: Notification) { panel = nil }
    func close() { panel?.close() }
    func apply() {
        guard confirming, acknowledged, panel != nil else { return }
        let selection = plan
        close()
        AppMaintenance.run(selection)
    }
}

struct MaintenanceCard: View {
    @ObservedObject var guide: MaintenanceGuide
    private var uninstall: Bool { guide.plan.mode == .uninstall }
    private var save: String { L("角色、房間與遊戲進度", "Characters, room and progress") }
    private var wallpaper: String { L("桌布與輪播設定", "Wallpapers and rotation") }
    private var settings: String { L("個人設定與版面", "Preferences and layout") }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 38, height: 38)
                VStack(alignment: .leading, spacing: 3) {
                    Text(guide.confirming ? L("確認變更", "Review changes") : L("要保留哪些資料？", "What do you want to keep?"))
                        .font(.ui(.head, true))
                    Text(L("只影響這台 Mac，雲端存檔會保留。", "Only this Mac is affected. Cloud saves stay intact."))
                        .foregroundStyle(Palette.label2)
                }
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    VStack(spacing: 0) {
                        item(save, "person.2", $guide.plan.keepSave)
                        Divider()
                        item(wallpaper, "photo", $guide.plan.keepWallpaper)
                        Divider()
                        item(settings, "slider.horizontal.3", $guide.plan.keepSettings)
                    }.padding(.horizontal, 14).background(Plate(radius: 17))
                    if uninstall {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(L("移除 Deskmates.app", "Remove Deskmates.app")).fontWeight(.bold)
                            removal(L("清除系統權限", "Reset permissions"), $guide.plan.resetPermissions)
                            if guide.opensAtLogin {
                                removal(L("移除開機自動啟動", "Remove automatic launch"), $guide.plan.removeAgent)
                            }
                            Text(L("只影響目前帳號的 Deskmates。手動加入的登入項目請另行移除。",
                                   "Only Deskmates in this account is affected. Remove manual login items separately."))
                                .foregroundStyle(Palette.label2)
                        }.padding(12).frame(maxWidth: .infinity, alignment: .leading).background(Plate(radius: 17))
                    }
                    if guide.plan.restoresWallpaper, guide.ownWallpaper == true {
                        Text(L("桌面會換回你原本的桌布。別的桌面空間如果還是 Deskmates 的圖，請到系統設定換一張。",
                               "Your own wallpaper comes back. If another Space still shows a Deskmates image, change it in System Settings."))
                            .foregroundStyle(Palette.accent)
                    } else if !guide.plan.keepWallpaper {
                        Text(L("如果正在使用 Deskmates 桌布，請先到系統設定換一張。", "If your desktop uses a Deskmates image, change it in System Settings first."))
                            .foregroundStyle(Palette.accent)
                    }
                    if guide.confirming {
                        Text(uninstall
                             ? L("Deskmates 和未保留的檔案會移到垃圾桶。要重新使用，請先安裝 App。", "Deskmates and the files marked above for removal will move to Trash. Reinstall to use the app again.")
                             : L("未保留的檔案會移到垃圾桶。App 會重新啟動，從權限設定開始。", "Unselected files move to Trash. Deskmates will restart with permission setup."))
                        Text(L("這台 Mac 會停止同步、中斷 AI 連接並清除快取。未保留的偏好設定會直接重設。",
                               "Sync and AI connections will stop on this Mac. Caches will be cleared and unselected preferences reset."))
                    } else {
                        Text(L("同步和 AI 連接會中斷。未保留的檔案會移到垃圾桶。", "Sync and AI connections will stop. Unselected files will move to Trash."))
                        if uninstall {
                            link(L("管理登入項目", "Manage login items")) {
                                if let url = URL(string: "x-apple.systempreferences:com.apple.LoginItems-Settings.extension") {
                                    NSWorkspace.shared.open(url)
                                }
                            }
                        }
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
            if guide.confirming {
                Toggle(L("我已確認要保留和移除的項目", "I reviewed what to keep and remove"), isOn: $guide.acknowledged)
                    .toggleStyle(.checkbox).tint(Palette.accent)
            }
            HStack(spacing: 10) {
                link(guide.confirming ? L("上一步", "Back") : L("取消", "Cancel")) {
                    if guide.confirming { guide.confirming = false } else { guide.close() }
                }
                Button {
                    if guide.confirming { guide.apply() } else { guide.confirming = true }
                } label: {
                    Text(guide.confirming ? (uninstall ? L("移到垃圾桶並結束", "Move to Trash and quit") : L("重設並重新啟動", "Reset and restart")) : L("下一步", "Continue"))
                        .fontWeight(.bold).foregroundStyle(guide.confirming ? Color.white : .black)
                        .frame(width: 210, height: 36).background(Capsule().fill(guide.confirming ? Color(red: 0.73, green: 0.16, blue: 0.16) : Palette.accent))
                }
                .disabled(guide.confirming && !guide.acknowledged)
                .opacity(guide.confirming && !guide.acknowledged ? 0.55 : 1)
            }
        }
        .font(.ui(.body))
        .buttonStyle(.plain).foregroundStyle(.white)
        .padding(20).frame(width: 420, height: 500)
        .background(Color.black.opacity(0.82)).environment(\.colorScheme, .dark)
    }

    @ViewBuilder private func removal(_ title: String, _ selected: Binding<Bool>) -> some View {
        if guide.confirming {
            Label(title, systemImage: selected.wrappedValue ? "checkmark.square.fill" : "square")
                .foregroundStyle(selected.wrappedValue ? Palette.accent : Palette.label2)
        } else {
            Toggle(title, isOn: selected).toggleStyle(.checkbox).tint(Palette.accent)
        }
    }

    private func item(_ title: String, _ symbol: String, _ keep: Binding<Bool>) -> some View {
        HStack {
            Image(systemName: symbol).frame(width: 19).foregroundStyle(Palette.accent)
            Text(title)
            Spacer()
            if guide.confirming {
                Text(keep.wrappedValue ? L("保留", "Keep") : L("移除", "Remove"))
                    .foregroundStyle(keep.wrappedValue ? Palette.green : Color(red: 1, green: 0.58, blue: 0.5))
            } else {
                Toggle(title, isOn: keep).labelsHidden().toggleStyle(.switch).tint(Palette.accent)
            }
        }.frame(height: 40)
    }

    private func link(_ title: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).frame(maxWidth: .infinity).frame(height: 30)
                .background(Capsule().fill(Palette.fill))
        }
    }
}
