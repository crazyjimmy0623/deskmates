import Foundation

/// 這個 app 以前叫 KnightNotch：資料夾是 ~/.knightnotch，設定存在 com.knightnotch.app，單一實例的鎖也是那個名字。
/// 第一次用現在的名字打開時搬過來，只搬一次。
enum Migration {
    private static let oldDomain = "com.knightnotch.app"
    private static let doneKey = "movedFromKnightNotch"

    /// 握住舊名字那隻的鎖。握不到＝它還開著（回 nil）：兩隻會搶同一個埠、同一份存檔，資料夾也不能從它腳下搬走。
    /// 握著不放，之後舊的那隻想開也開不起來。
    static func holdOldLock() -> Int32? {
        let fd = open(NSTemporaryDirectory() + oldDomain + ".lock", O_CREAT | O_RDWR, 0o600)
        guard fd >= 0 else { return -1 }          // 開不了鎖檔不是「它還開著」，照常往下
        if flock(fd, LOCK_EX | LOCK_NB) != 0 { close(fd); return nil }
        return fd
    }

    /// 要在握到舊鎖之後叫（舊的那隻沒在跑）
    static func fromKnightNotch() {
        let d = UserDefaults.standard
        guard !d.bool(forKey: doneKey) else { return }
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser
        let old = home.appendingPathComponent(".knightnotch"), new = home.appendingPathComponent(".deskmates")

        // 資料夾：改名（同一顆硬碟，桌布不用複製），舊路徑留一個連結指過來——系統桌布、別的工具記著的舊路徑照樣找得到。
        // 新資料夾已經在了就不動（兩邊都留著，記著的舊路徑也不改）
        var inNew = (try? fm.destinationOfSymbolicLink(atPath: old.path)) != nil   // 之前搬過了
        if !inNew, fm.fileExists(atPath: old.path), !fm.fileExists(atPath: new.path) {
            do {
                try fm.moveItem(at: old, to: new)
            } catch {
                NSLog("Deskmates: ~/.knightnotch 搬不過來，下次打開再試：\(error)")
                return
            }
            inNew = true
            do { try fm.createSymbolicLink(at: old, withDestinationURL: new) }
            catch { NSLog("Deskmates: ~/.knightnotch 的連結做不出來，記著舊路徑的東西會找不到檔案：\(error)") }
        }

        // 設定：舊的那一份照抄（這邊已經有的不蓋）。資料夾搬過來了，記著的路徑才跟著換
        let mine = d.persistentDomain(forName: Bundle.main.bundleIdentifier ?? "") ?? [:]
        let moved = { (s: String) in inNew ? s.replacingOccurrences(of: "/.knightnotch/", with: "/.deskmates/") : s }
        for (key, value) in d.persistentDomain(forName: oldDomain) ?? [:] where mine[key] == nil && !key.hasPrefix("NS") {
            if let s = value as? String { d.set(moved(s), forKey: key) }
            else if let list = value as? [String] { d.set(list.map(moved), forKey: key) }
            else { d.set(value, forKey: key) }
        }
        d.set(true, forKey: doneKey)
    }
}
