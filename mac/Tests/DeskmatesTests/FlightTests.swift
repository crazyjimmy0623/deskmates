import CoreGraphics
import Testing
@testable import Deskmates

/// 打開、關掉房間時大家飛到哪（CarryLayer；Windows 是 room/carry.js、isle.js landingSpot，同一套）
@Suite struct FlightTests {
    @Test func standSideBySideHalfOnEachSide() {
        for n in 1...12 {
            let at = (0..<n).map { IslandController.landingX(CarryLayer.side($0, of: n), inner: 186, far: 700, step: 32) }
            #expect(at == at.sorted(), "\(n)：由左到右不交叉")
            #expect(Set(at).count == n, "\(n)：沒有人站在同一個地方")
            #expect(at.allSatisfy { abs($0) >= 186 && abs($0) <= 700 })
            #expect(abs(at.filter { $0 < 0 }.count - at.filter { $0 > 0 }.count) <= 1)
        }
    }

    /// 小螢幕站不下：從島邊再排一輪，不會排到螢幕外面
    @Test func narrowScreensWrapAround() {
        let at = (0..<20).map { IslandController.landingX($0, inner: 186, far: 260, step: 32) }
        #expect(at.allSatisfy { abs($0) >= 186 && abs($0) <= 260 })
        #expect(IslandController.landingX(0, inner: 186, far: 186, step: 32) == 186)
    }

    @Test func comeDownInsideTheRoom() {
        for n in 1...30 {
            let at = (0..<n).map { CarryLayer.roomSpot($0, of: n) }
            #expect(at.allSatisfy { $0.0 > 0.2 && $0.0 < 0.8 && $0.1 > 0.1 && $0.1 <= 0.62 })
            #expect(Set(at.map { "\($0.0) \($0.1)" }).count == n)
        }
        #expect(CarryLayer.roomSpot(0, of: 1) == (0.5, 0.62))
    }
}
