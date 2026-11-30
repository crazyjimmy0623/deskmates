import AppKit

// 島放在自己的一層「空間」裡，蓋在所有桌面空間上面：四指切換空間時，島跟系統的瀏海一樣不動（不會被帶著滑走、也不會消失一下）。
// 用的是系統沒公開的 SkyLight（boring.notch、SketchyBar 也這樣做）；找不到這些函式就照舊（每個空間各放一份）。
// 這層比鎖定畫面還高：鎖螢幕時把整層藏起來，解鎖、醒來再打開
final class IslandSpace {
    private typealias Connection = @convention(c) () -> Int32
    private typealias SpaceCreate = @convention(c) (Int32, UInt32, CFDictionary?) -> UInt64
    private typealias SpaceSetLevel = @convention(c) (Int32, UInt64, Int32) -> Void
    private typealias SpacesOp = @convention(c) (Int32, CFArray) -> Void
    private typealias WindowsOp = @convention(c) (Int32, CFArray, CFArray) -> Void
    private typealias CopySpaces = @convention(c) (Int32, Int32, CFArray) -> Unmanaged<CFArray>?

    static let shared = IslandSpace()

    private let cid: Int32
    private let space: UInt64
    private let show: SpacesOp
    private let hide: SpacesOp
    private let add: WindowsOp
    private let remove: WindowsOp
    private let copySpaces: CopySpaces
    private var windows: [NSWindow] = []      // 搬進來過的（醒來、解鎖時再搬一次）
    private var screenLocked = false          // 鎖定畫面
    private var away = false                  // 切到別的使用者（快速切換使用者）
    var hidden: Bool { screenLocked || away }      // 島現在藏著（IslandController 這時不走路、不重畫）
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []

    private init?() {
        guard let h = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY) else { return nil }
        func sym(_ a: String, _ b: String) -> UnsafeMutableRawPointer? { dlsym(h, a) ?? dlsym(h, b) }
        guard let c = sym("SLSMainConnectionID", "_CGSDefaultConnection"),
              let create = sym("SLSSpaceCreate", "CGSSpaceCreate"),
              let level = sym("SLSSpaceSetAbsoluteLevel", "CGSSpaceSetAbsoluteLevel"),
              let show = sym("SLSShowSpaces", "CGSShowSpaces"),
              let hide = sym("SLSHideSpaces", "CGSHideSpaces"),
              let add = sym("SLSAddWindowsToSpaces", "CGSAddWindowsToSpaces"),
              let remove = sym("SLSRemoveWindowsFromSpaces", "CGSRemoveWindowsFromSpaces"),
              let copy = sym("SLSCopySpacesForWindows", "CGSCopySpacesForWindows") else { return nil }
        cid = unsafeBitCast(c, to: Connection.self)()
        space = unsafeBitCast(create, to: SpaceCreate.self)(cid, 1, nil)
        guard space != 0 else { return nil }
        self.show = unsafeBitCast(show, to: SpacesOp.self)
        self.hide = unsafeBitCast(hide, to: SpacesOp.self)
        self.add = unsafeBitCast(add, to: WindowsOp.self)
        self.remove = unsafeBitCast(remove, to: WindowsOp.self)
        copySpaces = unsafeBitCast(copy, to: CopySpaces.self)
        unsafeBitCast(level, to: SpaceSetLevel.self)(cid, space, Int32.max)
        // 打開時就已經鎖著、或不在這個使用者：先藏著（錯過了鎖定的通知）
        if let d = CGSessionCopyCurrentDictionary() as? [String: Any] {
            screenLocked = (d["CGSSessionScreenIsLocked"] as? Bool) ?? false
            away = !((d[kCGSessionOnConsoleKey as String] as? Bool) ?? true)
        }
        if !hidden { self.show(cid, ids) }
        let dn = DistributedNotificationCenter.default(), ws = NSWorkspace.shared.notificationCenter
        observers = [
            (dn, dn.addObserver(forName: .init("com.apple.screenIsLocked"), object: nil, queue: .main) { [weak self] _ in self?.set { $0.screenLocked = true } }),
            (dn, dn.addObserver(forName: .init("com.apple.screenIsUnlocked"), object: nil, queue: .main) { [weak self] _ in self?.set { $0.screenLocked = false } }),
            (ws, ws.addObserver(forName: NSWorkspace.sessionDidResignActiveNotification, object: nil, queue: .main) { [weak self] _ in self?.set { $0.away = true } }),
            (ws, ws.addObserver(forName: NSWorkspace.sessionDidBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in self?.set { $0.away = false } }),
            (ws, ws.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in self?.refresh() }),
        ]
    }

    private var ids: CFArray { [NSNumber(value: space)] as CFArray }

    /// 把視窗搬進這層、拿出原本的桌面空間（視窗編號要等它第一次出現在畫面上才有；收起來再打開也要再叫一次）
    func adopt(_ w: NSWindow) {
        if !windows.contains(where: { $0 === w }) { windows.append(w) }
        let n = w.windowNumber
        guard n > 0 else { return }
        let wid = [NSNumber(value: n)] as CFArray
        add(cid, wid, ids)
        if let others = copySpaces(cid, 0x7, wid)?.takeRetainedValue() as? [NSNumber] {
            let rest = others.filter { $0.uint64Value != space }
            if !rest.isEmpty { remove(cid, wid, rest as CFArray) }
        }
    }

    // 鎖定、切使用者各記各的：兩個都解開了才打開
    private var changedAt = 0.0     // 上次照通知改的時間

    private func set(_ change: (IslandSpace) -> Void) {
        changedAt = CACurrentMediaTime()
        let was = hidden
        change(self)
        guard hidden != was else { return }
        if hidden { hide(cid, ids) } else { refresh() }
    }

    /// 照系統現在說的重新對一次鎖定、切使用者（解鎖的通知漏掉了也回得來）
    func recheck() {
        // 通知可能比系統的狀態先到（切使用者時先說要走、過一下才真的換人）：剛改過的先不對
        guard CACurrentMediaTime() - changedAt > 5, let d = CGSessionCopyCurrentDictionary() as? [String: Any] else { return }
        let gone = !((d[kCGSessionOnConsoleKey as String] as? Bool) ?? true)
        let locked = gone ? screenLocked : (d["CGSSessionScreenIsLocked"] as? Bool) ?? false    // 不在螢幕前時這格不準
        guard locked != screenLocked || gone != away else { return }
        set { $0.screenLocked = locked; $0.away = gone }
        changedAt = 0
    }

    private func refresh() {
        guard !hidden else { return }
        show(cid, ids)
        windows.filter(\.isVisible).forEach(adopt)
    }
}
