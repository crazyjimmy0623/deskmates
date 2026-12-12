import Testing
@testable import Deskmates
@testable import DeskCore

@Suite struct ArtworkTests {
    @Test func roundTripAcrossRows() {
        let ink = "#123456"
        var canvas = [String?](repeating: nil, count: 48 * 44)
        canvas[8] = ink
        canvas[39] = ink
        canvas[48 + 8] = ink
        let legacy = Cast.encodeArt(canvas)
        #expect(legacy["w"].double == nil)
        #expect(legacy["px"].string == "a30.2a1375.")
        #expect(Cast.pixels(legacy) == canvas)
        for x in [0, 7, 40, 47] {
            canvas[43 * 48 + x] = ink
            let wide = Cast.encodeArt(canvas)
            #expect(wide["w"].double == 48)
            #expect(Cast.pixels(wide) == canvas)
            canvas[43 * 48 + x] = nil
        }
    }
}


@Suite struct RevealTests {
    @Test func timedFlips() {
        let batch = RevealPlan(ranks: [0, 3, 4, 2])
        #expect(batch.times == [0.720, 1.295, 2.170, 2.405])
        #expect(batch.celebration == 3.030)
        #expect(RevealPlan(ranks: [1]).times == [0.260])
        #expect(RevealPlan(ranks: [5]).times == [0.900])
    }
}
