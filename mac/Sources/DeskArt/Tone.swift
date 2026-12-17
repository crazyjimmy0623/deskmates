import Foundation

// Colors as Deskmates wrote them (CSS strings: #hex, rgb(), rgba(), hsl(); a leading * glows),
// and the shading steps it derives from them. The numbers follow Deskmates' sprites.js exactly,
// so a shade comes out as the same "rgb(R, G, B)" string.

/// JS Math.round: halves go up.
@inline(__always) func jsRound(_ v: Double) -> Double { (v + 0.5).rounded(.down) }

enum Tone {
    static func parse(_ c: String) -> (Double, Double, Double) {
        if let rgba = rgbaOf(c) { return (rgba.0, rgba.1, rgba.2) }
        return (40, 30, 50)
    }

    /// r, g, b in 0...255 and alpha 0...1, or nil when the string is not a color.
    static func rgbaOf(_ c: String) -> (Double, Double, Double, Double)? {
        let s = c.hasPrefix("*") ? String(c.dropFirst()) : c
        if s.hasPrefix("#") {
            var h = String(s.dropFirst()).lowercased()
            guard h.count == 3 || h.count == 6 || h.count == 8, h.allSatisfy({ $0.isHexDigit }) else { return nil }
            if h.count == 3 { h = h.map { "\($0)\($0)" }.joined() }
            let alpha = h.count == 8 ? Double(UInt8(h.suffix(2), radix: 16) ?? 255) / 255 : 1
            let v = UInt32(h.prefix(6), radix: 16) ?? 0
            return (Double(v >> 16 & 0xff), Double(v >> 8 & 0xff), Double(v & 0xff), alpha)
        }
        let nums = numbers(s)
        if s.hasPrefix("hsl"), nums.count >= 3 {
            let (r, g, b) = hslToRgb(nums[0], nums[1] / 100, nums[2] / 100)
            return (r, g, b, nums.count >= 4 ? nums[3] : 1)
        }
        if s.hasPrefix("rgb"), nums.count >= 3 {
            return (nums[0], nums[1], nums[2], nums.count >= 4 ? nums[3] : 1)
        }
        return nil
    }

    private static func numbers(_ s: String) -> [Double] {
        var out: [Double] = []
        var cur = ""
        for ch in s {
            if ch.isNumber || ch == "." { cur.append(ch) } else if !cur.isEmpty { out.append(Double(cur) ?? 0); cur = "" }
        }
        if !cur.isEmpty { out.append(Double(cur) ?? 0) }
        return out
    }

    static func hslToRgb(_ h: Double, _ s: Double, _ l: Double) -> (Double, Double, Double) {
        func k(_ n: Double) -> Double { (n + h / 30).truncatingRemainder(dividingBy: 12) }
        let a = s * min(l, 1 - l)
        func f(_ n: Double) -> Double { l - a * max(-1, min(k(n) - 3, 9 - k(n), 1)) }
        return (f(0) * 255, f(8) * 255, f(4) * 255)
    }

    private static var cache: [String: String] = [:]
    private static let lock = NSLock()

    static func tone(_ color: String, toward: Double, maxShift: Double, key: String, _ sF: (Double) -> Double, _ lF: (Double) -> Double) -> String {
        let ck = "\(color)|\(key)"
        lock.lock(); defer { lock.unlock() }
        if let hit = cache[ck] { return hit }
        let (r0, g0, b0) = parse(color)
        let r = r0 / 255, g = g0 / 255, b = b0 / 255
        let mx = max(r, g, b), mn = min(r, g, b)
        var h = 0.0
        let l = (mx + mn) / 2
        let d = mx - mn
        let s = d == 0 ? 0 : d / (1 - abs(2 * l - 1))
        if d != 0 {
            if mx == r { h = 60 * ((g - b) / d).truncatingRemainder(dividingBy: 6) }
            else if mx == g { h = 60 * ((b - r) / d + 2) }
            else { h = 60 * ((r - g) / d + 4) }
        }
        if h < 0 { h += 360 }
        let diff = (toward - h + 540).truncatingRemainder(dividingBy: 360) - 180
        let sign: Double = diff > 0 ? 1 : diff < 0 ? -1 : 0
        let nh = (h + sign * min(abs(diff), maxShift) + 360).truncatingRemainder(dividingBy: 360)
        let (R, G, B) = hslToRgb(nh, min(1, sF(s)), min(1, lF(l)))
        let out = "rgb(\(Int(jsRound(R))), \(Int(jsRound(G))), \(Int(jsRound(B))))"
        cache[ck] = out
        return out
    }

    /// The edge shade: hue drifts toward violet-blue, darker, keeping some colour in the dark.
    static func shade(_ color: String) -> String {
        tone(color.hasPrefix("*") ? String(color.dropFirst()) : color, toward: 255, maxShift: 10, key: "shade",
             { min(1, $0 * 0.7 + 0.06) }, { max(0.09, $0 * 0.48) })
    }
    static func dark(_ color: String) -> String { tone(color, toward: 255, maxShift: 8, key: "dark", { $0 * 0.9 + 0.05 }, { $0 * 0.76 }) }
    static func lite(_ color: String) -> String { tone(color, toward: 55, maxShift: 8, key: "lite", { $0 * 0.95 }, { $0 + (1 - $0) * 0.3 }) }
}

/// Main and dark colours for an actor: a hue number directly, or any id hashed (FNV-1a + avalanche).
public struct ActorColors: Equatable {
    public let main: String
    public let dark: String
    public init(main: String, dark: String) { self.main = main; self.dark = dark }

    public static func hue(_ h: Int) -> ActorColors { ActorColors(main: "hsl(\(h), 65%, 55%)", dark: "hsl(\(h), 60%, 38%)") }

    public static func of(_ id: String) -> ActorColors {
        var h: UInt32 = 0x811c9dc5
        for u in id.unicodeScalars {
            let code = u.value > 0xFFFF ? UInt32(String(u).utf16.first ?? 0) : u.value
            h ^= code
            h = h &* 0x01000193
        }
        h ^= h >> 16
        h = h &* 0x45d9f3b
        h ^= h >> 16
        return hue(Int(h % 360))
    }
}
