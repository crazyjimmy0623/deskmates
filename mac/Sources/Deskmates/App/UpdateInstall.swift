import CryptoKit
import Foundation
import Security

/// 把下載的新版核對過、換到現在這份的位置。只有計算和檔案；什麼時候做、畫面上怎麼說在 UpdateCheck
enum UpdateInstall {
    enum Trouble: Error { case badHash, unpack, notOurs, readOnly }

    /// 下載好的放這裡，一個版本一個資料夾（系統空間不夠時會自己清掉，那就再下載一次）
    static let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("com.crazyjimmy0623.deskmates/Update")
    static func app(_ version: String) -> URL { dir.appendingPathComponent(version).appendingPathComponent("Deskmates.app") }

    /// 別的版本留下的清掉
    static func tidy(keep: String?) {
        for d in (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? [] where d.lastPathComponent != keep {
            try? FileManager.default.removeItem(at: d)
        }
    }

    /// 這個位置的 App 換得掉嗎：不是從 dmg、還在隔離的地方打開的，資料夾也寫得進去
    static func canReplace(_ app: URL) -> Bool {
        app.pathExtension == "app" && LoginItem.misplaced(app) == nil
            && FileManager.default.isWritableFile(atPath: app.deletingLastPathComponent().path) && FileManager.default.isWritableFile(atPath: app.path)
    }

    // ---- 簽名 ----

    /// 現在這份的簽名要求：同一個 App、同一張憑證（系統記權限也是看這個）
    private static let mine: SecRequirement? = {
        var me: SecCode?, code: SecStaticCode?, req: SecRequirement?
        guard SecCodeCopySelf([], &me) == errSecSuccess, let me,
              SecCodeCopyStaticCode(me, [], &code) == errSecSuccess, let code,
              SecCodeCopyDesignatedRequirement(code, [], &req) == errSecSuccess else { return nil }
        return req
    }()

    /// 用固定憑證簽的嗎。臨時簽的（自己編、沒有憑證）要求裡只有這一份的雜湊，新版一定對不上，不用白下載
    static let signedForGood: Bool = {
        var text: CFString?
        guard let mine, SecRequirementCopyString(mine, [], &text) == errSecSuccess, let text = text as String? else { return false }
        return text.contains("certificate")
    }()

    /// 這份真的是我們的這個版本：簽名完整（每個架構、裡面每個檔）、跟現在這份同一張憑證、版本號對得上
    ///（對版本：有人拿舊的正版換掉下載檔，也不會被換回去）
    static func genuine(_ app: URL, version: String, requirement: SecRequirement? = mine) -> Bool {
        guard let requirement else { return false }
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code else { return false }
        let how = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSStrictValidate | kSecCSCheckNestedCode)
        guard SecStaticCodeCheckValidity(code, how, requirement) == errSecSuccess else { return false }
        let plist = try? PropertyListSerialization.propertyList(from: Data(contentsOf: app.appendingPathComponent("Contents/Info.plist")), format: nil) as? [String: Any]
        return plist?["CFBundleShortVersionString"] as? String == version
    }

    // ---- 解開、換上去 ----

    static func sha256(_ file: URL) throws -> String {
        SHA256.hash(data: try Data(contentsOf: file, options: .mappedIfSafe)).map { String(format: "%02x", $0) }.joined()
    }

    static func unpack(_ zip: URL, sha256 want: String?, version: String) throws {
        if let want, try sha256(zip) != want.lowercased() { throw Trouble.badHash }
        let fm = FileManager.default, home = dir.appendingPathComponent(version)
        try? fm.removeItem(at: home)
        try fm.createDirectory(at: home, withIntermediateDirectories: true)
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        p.arguments = ["-x", "-k", zip.path, home.path]
        p.standardError = FileHandle.nullDevice
        try p.run()
        p.waitUntilExit()
        guard p.terminationStatus == 0, genuine(app(version), version: version) else {
            try? fm.removeItem(at: home)
            throw p.terminationStatus == 0 ? Trouble.notOurs : Trouble.unpack
        }
    }

    /// 換上去：先在同一顆磁碟放好、再核對一次，最後一步是系統一次對調，不會有換到一半的 App。
    /// 跑著的這隻不受影響（檔案還開著），接著重新啟動
    static func swap(_ new: URL, into app: URL, version: String, requirement: SecRequirement? = mine) throws {
        let fm = FileManager.default
        guard canReplace(app) else { throw Trouble.readOnly }
        let tmp = try fm.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: app, create: true)
        defer { try? fm.removeItem(at: tmp) }
        let staged = tmp.appendingPathComponent(app.lastPathComponent)
        try fm.copyItem(at: new, to: staged)
        guard genuine(staged, version: version, requirement: requirement) else { throw Trouble.notOurs }
        _ = try fm.replaceItemAt(app, withItemAt: staged, options: .usingNewMetadataOnly)
    }
}
