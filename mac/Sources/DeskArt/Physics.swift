import Foundation

// 抓著小人晃、倒下、殘影的數字：島邊和房間用同一份。跟 Windows 同一份
// （src/renderer/common.js 的 swing、topple、TRAIL；規格在 docs/mac-sync.md 第 2、3.3、3.6 節）

/// 抓著頭的小人：單擺。x＝手在哪（約一個美術像素一單位），回傳傾斜幾度（順時針為正，-180…180）
public struct Swing: Equatable {
    public static let w0 = 6.5, damp = 1.4, settle = 9.0, reach = 34.0
    public var x: Double?
    public var v = 0.0                 // 平滑過的手速
    public var a = 0.0                 // 角度（弧度）
    public var w = 0.0                 // 角速度

    public init() {}

    /// held＝還抓著；false＝放開了，很快回正
    public mutating func step(_ hand: Double, _ step: Double, held: Bool = true) -> Double {
        let dt = min(0.05, max(0.001, step))
        guard let last = x else { x = hand; return 0 }
        var acc = 0.0
        if held {
            // 手的速度先平滑一點（滑鼠是一格一格來的），再看它變多快
            let nv = v + ((hand - last) / dt - v) * (1 - exp(-dt * 30))
            acc = max(-12000, min(12000, (nv - v) / dt))
            v = nv
        } else {
            v = 0
        }
        x = hand
        w += (-(Self.w0 * Self.w0) * sin(a) + (acc / Self.reach) * cos(a) - (held ? Self.damp : Self.settle) * w) * dt
        a += w * dt
        // 甩得夠用力會整圈轉過去：留在一圈裡
        if a > .pi { a -= 2 * .pi } else if a < -.pi { a += 2 * .pi }
        return a * 180 / .pi
    }
}

/// 倒下：繞著那一側的腳轉。a＝倒了幾度、w＝每秒幾度、side＝往哪邊（1 或 -1）。
/// down＝還倒著：越倒越快（重力），到 90 度在地上小彈一下；時間到了以每秒 260 度爬起來
public enum Topple {
    public static func step(a: Double, w: Double, side: Double, dt: Double, down: Bool) -> (a: Double, w: Double) {
        if !down { return (a - side * min(abs(a), 260 * dt), w) }
        var w = w + side * (160 + 1500 * sin(abs(a) * .pi / 180)) * dt
        var a = a + w * dt
        if abs(a) >= 90 { a = side * 90; w = abs(w) > 60 ? -w * 0.28 : 0 }
        return (a, w)
    }
}

/// 殘影：每 every 毫秒留一張，最多 keep 張，每張 ms 毫秒淡掉
public enum TrailRule {
    public static let ms = 260.0, every = 30.0, keep = 12
}

/// 歪著畫的角度：6 度一級（0＝照平常畫）
public func tiltStep(_ deg: Double) -> Int { Int((deg / 6 + 0.5).rounded(.down)) * 6 }
