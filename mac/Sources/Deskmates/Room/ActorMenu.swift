import AppKit

extension Notification.Name {
    static let deskOpenWardrobe = Notification.Name("deskOpenWardrobe")    // 房間裡按了「換角色…」（object 是誰）：島打開卡片、停在換裝
}

/// 房間裡在角色身上按右鍵的選單：名字、開專案資料夾、換角色，居民可以請他搬走，AI 可以叫他下班。
/// 你自己只有換角色（番茄鐘在卡片上）。Windows 是 src/main/index.js 的 'actor:menu'
enum ActorMenu {
    enum Act: Equatable { case folder(String), wardrobe(String), moveOut(String), sendHome(String) }
    struct Entry: Equatable { let title: String; let act: Act }

    /// 這個角色有哪幾項。folder：他在做的專案資料夾（沒有、或已經不在了＝nil）
    static func entries(id: String, kind: String, name: String, folder: String?) -> [Entry] {
        var list: [Entry] = []
        if let folder { list.append(Entry(title: L("開啟專案資料夾", "Open project folder"), act: .folder(folder))) }
        // 換裝頁上他的那一格：AI 照專案分（Cast.collection 的 people）；沒有名字的穿「AI 夥伴」那套
        let who = kind == "user" ? "user" : kind == "resident" ? id : name.isEmpty ? "ai" : "project:\(name)"
        list.append(Entry(title: L("換角色…", "Change character…"), act: .wardrobe(who)))
        if kind == "resident" { list.append(Entry(title: L("請他搬走", "Ask to move out"), act: .moveOut(String(id.dropFirst("resident:".count))))) }
        else if kind != "user" { list.append(Entry(title: L("叫他下班", "Send home"), act: .sendHome(id))) }
        return list
    }

    /// 真的在這台電腦上的資料夾才開得了：要整個路徑；網路上的（//host/…）不去問，會卡住
    static func folder(_ cwd: String) -> String? {
        var dir: ObjCBool = false
        guard cwd.hasPrefix("/"), !cwd.hasPrefix("//"), FileManager.default.fileExists(atPath: cwd, isDirectory: &dir), dir.boolValue else { return nil }
        return cwd
    }

    /// 在滑鼠的地方打開他的選單
    static func show(for id: String, desk: DeskmatesLink) {
        guard let a = desk.engine?.actors.map[id] else { return }
        let list = entries(id: a.id, kind: a.kind, name: a.name, folder: folder(a.cwd))
        PopMenu.show([PopMenu.Item(title: a.name.isEmpty ? "Deskmate" : a.name, image: nil, go: nil)]
            + list.map { e in PopMenu.Item(title: e.title, image: nil) { run(e.act, desk) } })
    }

    private static func run(_ act: Act, _ desk: DeskmatesLink) {
        switch act {
        case .folder(let path): NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: path)      // 在 Finder 裡打開（資料夾剛好是 .app 也不會執行它）
        case .wardrobe(let who): NotificationCenter.default.post(name: .deskOpenWardrobe, object: who)
        case .moveOut(let resident): desk.moveOut(resident)
        case .sendHome(let id): desk.sendHome(id)
        }
    }
}
