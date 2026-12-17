import CryptoKit
import Foundation

// A sync code, and what is worked out from it. The Windows app does exactly the same
// (src/main/sync-code.js): a save locked on one opens on the other.
//
//   code  20 letters and digits (no 0 1 I O), shown as XXXXX-XXXXX-XXXXX-XXXXX: 100 bits of chance
//   pass  HMAC-SHA256(code, "deskmates-sync-pass-v1"), in hex: sent with every request, kept nowhere
//   id    the first 16 bytes of SHA-256("deskmates-sync-id-v1:" + pass), in hex: names the save on the server,
//         which checks that the pass hashes to it (so an id alone opens, replaces and reserves nothing)
//   key   HMAC-SHA256(code, "deskmates-sync-key-v1"): never leaves the computer
//   blob  base64(nonce 12 bytes | AES-256-GCM ciphertext | tag 16 bytes) of the save as UTF-8 JSON
public enum SyncCode {
    static let alphabet = Array("23456789ABCDEFGHJKLMNPQRSTUVWXYZ")
    static let length = 20

    public static func create() -> String {
        var bytes = [UInt8](repeating: 0, count: length)
        guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else {
            return String((0..<length).map { _ in alphabet[Int.random(in: 0..<32)] })     // SystemRandomNumberGenerator is also a secure source
        }
        return String(bytes.map { alphabet[Int($0 & 31)] })
    }

    /// What someone typed or pasted: any case, with or without dashes and spaces. nil if it isn't a code.
    public static func normalize(_ text: String) -> String? {
        let s = text.uppercased().filter { !$0.isWhitespace && $0 != "-" }
        return s.count == length && s.allSatisfy { alphabet.contains($0) } ? s : nil
    }

    public static func pretty(_ code: String) -> String {
        stride(from: 0, to: code.count, by: 5).map { i -> String in
            let a = code.index(code.startIndex, offsetBy: i), b = code.index(a, offsetBy: min(5, code.count - i))
            return String(code[a..<b])
        }.joined(separator: "-")
    }

    private static func mac(_ code: String, _ label: String) -> Data {
        Data(HMAC<SHA256>.authenticationCode(for: Data(label.utf8), using: SymmetricKey(data: Data(code.utf8))))
    }
    public static func id(of code: String) -> String {
        SHA256.hash(data: Data("deskmates-sync-id-v1:\(pass(of: code))".utf8)).prefix(16).map { String(format: "%02x", $0) }.joined()
    }
    /// Sent with every request.
    public static func pass(of code: String) -> String { mac(code, "deskmates-sync-pass-v1").map { String(format: "%02x", $0) }.joined() }
    private static func key(of code: String) -> SymmetricKey { SymmetricKey(data: mac(code, "deskmates-sync-key-v1")) }

    public static func seal(_ code: String, _ doc: JSON) -> String? {
        guard let plain = try? doc.data(pretty: false), let box = try? AES.GCM.seal(plain, using: key(of: code)) else { return nil }
        return box.combined?.base64EncodedString()
    }

    /// nil when the blob was not locked with this code or has been changed on the way.
    public static func open(_ code: String, _ blob: String) -> JSON? {
        guard let raw = Data(base64Encoded: blob), let box = try? AES.GCM.SealedBox(combined: raw),
              let plain = try? AES.GCM.open(box, using: key(of: code)) else { return nil }
        return try? JSON.parse(plain)
    }
}
