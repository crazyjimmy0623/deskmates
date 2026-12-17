import CoreGraphics
import DeskArt
import Testing
@testable import Deskmates

// 抓著小人晃、甩出去、倒下（Carry.swift）。數字跟 Windows 的 common.js、isle.js 同一份
@Suite struct CarryTests {
    private let box = CarryBox(left: -500, right: 500, low: 400, high: 0, outer: 480)
    private func mate() -> Walker { Walker(id: "mate:a", kind: .mate, state: .working, since: .distantPast) }

    @Test func swingHangsStillUnderAStillHand() {
        var s = Swing()
        var deg = 0.0
        for _ in 0..<120 { deg = s.step(100, 1.0 / 60) }
        #expect(deg == 0)
    }

    @Test func swingLagsBehindAMovingHandThenSettles() {
        var s = Swing()
        var x = 0.0, most = 0.0
        for _ in 0..<30 { x += 12; most = max(most, abs(s.step(x, 1.0 / 60))) }      // 手每秒 720 往右
        #expect(most > 10)
        var deg = 0.0
        for _ in 0..<600 { deg = s.step(x, 1.0 / 60) }                               // 手停 10 秒
        #expect(abs(deg) < 1)
    }

    @Test func swingStaysWithinOneTurn() {
        var s = Swing()
        var x = 0.0
        for i in 0..<600 {
            x += i % 20 < 10 ? 60 : -60
            let deg = s.step(x, 1.0 / 60)
            #expect(deg >= -180 && deg <= 180)
        }
    }

    @Test func toppleFallsToNinetyAndGetsUp() {
        var a = 0.0, w = 120.0
        for _ in 0..<90 { (a, w) = Topple.step(a: a, w: w, side: 1, dt: 1.0 / 60, down: true) }
        #expect(a == 90)
        for _ in 0..<30 { (a, w) = Topple.step(a: a, w: w, side: 1, dt: 1.0 / 60, down: false) }
        #expect(a == 0)
        (a, w) = Topple.step(a: 0, w: -150, side: -1, dt: 1.0 / 60, down: true)
        #expect(a < 0)
    }

    @Test func tiltSnapsToSixDegrees() {
        var m = mate()
        m.ang = 2.9
        #expect(m.tilt == nil)
        m.ang = 20
        #expect(m.tilt?.step == 18 && m.tilt?.px == 14 && m.tilt?.py == 12)
        m.fall = -90
        #expect(m.tilt?.step == -90 && m.tilt?.px == 7 && m.tilt?.py == 46)
    }

    @Test func putDownGentlyLandsStanding() {
        var m = mate()
        m.x = 200
        m.grab()
        var now = 0.0
        for _ in 0..<60 { _ = m.carryStep(1.0 / 60, hand: CGPoint(x: 200, y: 100), box: box, now: now); now += 1.0 / 60 }
        #expect(m.dy > 90)
        #expect(m.letGo(now: now) == nil)
        var said: [CarrySay] = []
        for _ in 0..<240 { said += m.carryStep(1.0 / 60, hand: nil, box: box, now: now); now += 1.0 / 60 }
        #expect(!m.air && m.dy == 0 && m.knockUntil == 0 && m.fall == 0)
        #expect(said.isEmpty)
    }

    @Test func thrownHardShoutsFallsOverSlidesAndGetsUp() {
        var m = mate()
        m.x = 0
        m.grab()
        var now = 0.0, x: CGFloat = 0
        for _ in 0..<12 { x += 25; _ = m.carryStep(1.0 / 60, hand: CGPoint(x: x, y: 60), box: box, now: now); now += 1.0 / 60 }   // 每秒 1500 往右
        #expect(m.letGo(now: now) == .whee)
        #expect(m.thrown && m.dizzy && m.flingDir == 1)
        var said: [CarrySay] = [], slid = false, most = 0.0
        for _ in 0..<600 {
            said += m.carryStep(1.0 / 60, hand: nil, box: box, now: now)
            now += 1.0 / 60
            slid = slid || m.slide != 0
            most = max(most, m.fall)
        }
        #expect(said.contains(.oof))
        #expect(slid)
        #expect(most == 90)
        #expect(!m.carried && m.fall == 0 && m.ang == 0)       // 爬起來了，都停了
        #expect(abs(m.x) <= box.outer)
    }

    @Test func hitHardKnocksTheOtherOver() {
        var a = mate(), b = Walker(id: "mate:b", kind: .mate, state: .working, since: .distantPast)
        a.x = 200; a.slide = 900
        b.x = 215
        var all = [a, b]
        let says = Walker.collide(&all, at: 0, dragID: nil, now: 5, shown: { _ in true }, size: { _ in CGSize(width: 30, height: 40) })
        #expect(says.count == 1 && says[0].id == "mate:b" && says[0].say == .ow)
        #expect(all[0].slide == 900 * 0.2 && all[1].slide == 900 * 0.8)          // 一樣重、恢復係數 0.6
        #expect(all[1].x == 200 + 30 * 0.7)
        #expect(all[1].knockUntil == 5 + 1.3 && all[1].fallSide == 1)
        #expect(Walker.collide(&all, at: 0, dragID: nil, now: 5, shown: { _ in true }, size: { _ in CGSize(width: 30, height: 40) }).isEmpty)   // 已經在分開
    }
}
