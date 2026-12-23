import AppKit
import ServiceManagement

/// 開機（登入）時啟動。會讓 Deskmates 自己開的有三種，這裡一起管，任何時候只留一種，不然登入時會開兩次：
/// - 設定卡的開關：SMAppService.mainApp，出現在系統設定「登入項目與延伸功能」的「登入時打開」
/// - tools/login-item.sh 裝的 LaunchAgent（自己編的人用，當掉會自己重開）：開關也算開著，關掉就把它拿掉
/// - 自己在系統設定按「＋」加的：App 拿不掉，關的時候打開那一頁
enum LoginItem {
    struct State: Equatable {
        var agent = false          // LaunchAgent 裝著，下次登入會開
        var stale = false          // LaunchAgent 還在，但不會開了：它指的 App 不見了，或在系統設定被關掉
        var app = false            // 開關登記過、macOS 也允許
        var byHand = false         // 這次是登入時開的，但上面兩個都沒有：自己加的
        var on: Bool { agent || app || byHand }
    }
    enum Step: Equatable { case removeAgent, register, unregister, settings }

    /// 按了開、關要做哪些事。兩種都在的（先開了開關、後來又跑了 login-item.sh）只留 LaunchAgent
    static func steps(_ on: Bool, _ s: State) -> [Step] {
        if on {
            if s.agent { return s.app ? [.unregister] : [] }
            return (s.stale ? [.removeAgent] : []) + (s.on ? [] : [.register])
        }
        return (s.agent || s.stale ? [.removeAgent] : []) + (s.app ? [.unregister] : []) + (s.byHand && !s.app ? [.settings] : [])
    }

    static let agentFile = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(MaintenancePlan.agent)
    /// 這次是登入時開的（登入項目，不是 LaunchAgent）。main.swift 一開好就看
    static var openedAsItem = false

    static func read() -> State {
        var s = State()
        if FileManager.default.fileExists(atPath: agentFile.path) {
            s.agent = runs(try? Data(contentsOf: agentFile)) && SMAppService.statusForLegacyPlist(at: agentFile) != .requiresApproval
            s.stale = !s.agent
        }
        s.app = SMAppService.mainApp.status == .enabled
        s.byHand = openedAsItem && !s.agent && !s.app
        return s
    }

    /// 那份 LaunchAgent 要跑的 App 還在不在
    static func runs(_ plist: Data?) -> Bool {
        guard let plist, let j = try? PropertyListSerialization.propertyList(from: plist, format: nil) as? [String: Any],
              let program = (j["ProgramArguments"] as? [String])?.first else { return false }
        return FileManager.default.isExecutableFile(atPath: program)
    }

    /// 按了開、關。回要跟使用者說的話；沒事回 nil。會等系統回答，在背景叫
    static func set(_ on: Bool) -> String? {
        if on, let why = misplaced(Bundle.main.bundleURL) { return why }
        for step in steps(on, read()) {
            switch step {
            case .removeAgent:
                do { try FileManager.default.removeItem(at: agentFile) }
                catch { return L("拿不掉 \(agentFile.path)", "Couldn't remove \(agentFile.path)") }
                // 現在這隻就是它開的：從 launchd 拿掉會連自己一起關掉，所以留到登出。
                // 這段時間它再把 App 叫起來（例如當掉），main.swift 一開始就會結束（stray）
                if isJob { UserDefaults.standard.set(true, forKey: leftKey) } else { bootOut() }
            case .register:
                UserDefaults.standard.removeObject(forKey: leftKey)
                do { try SMAppService.mainApp.register() } catch {
                    // 以前在系統設定關掉過：要在那裡打開，App 自己打不開
                    if SMAppService.mainApp.status == .requiresApproval { break }
                    return L("macOS 沒有讓 Deskmates 開機時啟動：", "macOS didn't let Deskmates open at login: ") + error.localizedDescription
                }
            case .unregister:
                do { try SMAppService.mainApp.unregister() } catch {
                    if SMAppService.mainApp.status != .enabled { break }
                    return L("關不掉，請到系統設定的「登入項目」拿掉 Deskmates：", "Couldn't turn it off. Remove Deskmates in System Settings › Login Items: ") + error.localizedDescription
                }
            case .settings:
                openedAsItem = false
                openSettings()
                return L("這是在系統設定加的：在「登入時打開」選 Deskmates，再按「－」。", "It was added in System Settings: under Open at Login, select Deskmates and press “–”.")
            }
        }
        if on, SMAppService.mainApp.status == .requiresApproval, !read().on {
            openSettings()
            return L("還差一步：在系統設定的「登入項目」打開 Deskmates。", "One more step: turn on Deskmates in System Settings › Login Items.")
        }
        return nil
    }

    static func openSettings() {
        DispatchQueue.main.async { SMAppService.openSystemSettingsLoginItems() }
    }

    /// 還在下載的地方、dmg 裡的 App 登記下去，下次登入就找不到了
    static func misplaced(_ app: URL) -> String? {
        let readOnly = (try? app.resourceValues(forKeys: [.volumeIsReadOnlyKey]))?.volumeIsReadOnly ?? false
        guard readOnly || app.path.contains("/AppTranslocation/") else { return nil }
        return L("先把 Deskmates 拖進「應用程式」，從那裡打開。", "Move Deskmates to Applications and open it from there first.")
    }

    /// 兩種都在：只留 LaunchAgent（打開時叫，在背景）
    static func tidy() {
        let s = read()
        if s.agent, s.app { _ = set(true) }
    }

    /// 解除安裝時叫：全部拿掉。LaunchAgent 由 AppMaintenance 處理（檔案進垃圾桶，存好檔才從 launchd 拿掉）
    static func forget() {
        if SMAppService.mainApp.status != .notRegistered { try? SMAppService.mainApp.unregister() }
    }

    static func bootOut() {
        let job = Process()
        job.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        job.arguments = ["bootout", "gui/\(getuid())/\(MaintenancePlan.domain)"]
        job.standardError = FileHandle.nullDevice
        if (try? job.run()) != nil, !isJob { job.waitUntilExit() }      // 是它開的：這一下自己就結束了，不等
    }

    // MARK: 這次是怎麼開的

    /// 現在這隻是 LaunchAgent 開的
    static let isJob = job(ProcessInfo.processInfo.environment, parent: getppid())
    static func job(_ env: [String: String], parent: pid_t) -> Bool { parent == 1 && env["XPC_SERVICE_NAME"] == MaintenancePlan.domain }

    /// 開關把 LaunchAgent 拿掉了，launchd 手上那份還把 App 叫起來：不要開
    static var stray: Bool { isJob && UserDefaults.standard.bool(forKey: leftKey) && !FileManager.default.fileExists(atPath: agentFile.path) }
    private static let leftKey = "loginAgentLeft"

    /// 開好時系統送來的那個事件：是不是登入項目開的
    static func isLoginEvent(_ e: NSAppleEventDescriptor?) -> Bool {
        e?.eventID == kAEOpenApplication && e?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
    }

    /// 已經開著又被打開一次：要不要讓島出來。登入時自己開的，頭半分鐘不算：那是另一個登入項目，不是人點的
    static func answers(atLogin: Bool, after seconds: TimeInterval) -> Bool { !atLogin || seconds > 30 }
}
