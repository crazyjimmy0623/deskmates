import Testing
@testable import Deskmates

@Suite struct PixelPerfectTests {
    private func stroke(_ d: Drawing, _ points: [(Int, Int)]) {
        for (x,y) in points { d.press(x, y) }
        d.end()
    }

    private func at(_ x: Int, _ y: Int) -> Int { y * Drawing.w + x }

    @Test func diagonalAndSwitch() {
        let d = Drawing()
        d.mirror = false
        let path = [(2,2), (3,2), (3,2), (3,3), (4,3), (4,4)]
        #expect(d.pixelPerfect)
        stroke(d, path)
        #expect(d.px.indices.filter { d.px[$0] != nil } == [at(2,2), at(3,3), at(4,4)])
        d.undo()
        #expect(d.empty)
        d.pixelPerfect = false
        stroke(d, path)
        #expect(d.px.compactMap { $0 }.count == 5)
        d.undo()
        d.pixelPerfect = true
        stroke(d, [(2,2), (3,2)])
        stroke(d, [(3,2), (3,3)])
        #expect(d.px.compactMap { $0 }.count == 3)
    }

    @Test func coloursAndEraser() {
        let d = Drawing()
        d.px[at(6,5)] = "#123456"
        d.px[at(41,5)] = "#abcdef"
        let initial = d.px
        stroke(d, [(5,5),(6,5),(6,6)])
        #expect(d.px[at(6,5)] == "#123456")
        #expect(d.px[at(41,5)] == "#abcdef")
        #expect(d.px[at(41,6)] == d.color)
        let painted = d.px
        d.tool = .erase
        stroke(d, [(5,5),(6,5),(6,6)])
        #expect(d.px == initial)
        d.undo()
        #expect(d.px == painted)
        d.undo()
        #expect(d.px == initial)
    }

    @Test func crossingMirrorAndEdges() {
        let d = Drawing()
        stroke(d, [(23,0),(24,0),(24,1)])
        #expect(d.px.compactMap { $0 }.count == 4)
        d.undo()
        d.mirror = false
        stroke(d, [(0,0), (47,0), (47,43)])
        #expect(d.px[at(47,0)] == nil)
        #expect(d.px.compactMap { $0 }.count == 90)
        d.undo()
        stroke(d, [(1,1),(2,1),(1,1)])
        #expect(d.px.compactMap { $0 }.count == 2)
        d.undo()
        stroke(d, [(46,43),(47,43),(48,43),(48,42),(47,42)])
        #expect(d.px.compactMap { $0 }.count == 3)
        d.undo()
        d.tool = .fill
        stroke(d, [(5,5)])
        #expect(d.px.allSatisfy { $0 == d.color })
    }
}
