import Testing
import Foundation
import DeskArt

@Suite struct ImportedMotionTests {
    let frame = ##"{"ms":100,"pal":["#ffaabb80","#102030"],"px":"2110.AB"}"##
    func parse(_ f: String) -> ImportedMotion? {
        let text = #"{"rest":{"mode":"loop","frames":[\#(f)]},"work":{"mode":"pingpong","frames":[\#(f),\#(f),\#(f)]},"jump":{"mode":"once","frames":[\#(f),\#(f)]}}"#
        return ImportedMotion(Data(text.utf8))
    }
    @Test func roundTripFromJavaScript() throws {
        let motion = try #require(parse(frame))
        #expect(motion.front[2110] == "#ffaabb80")
        #expect(motion.front[2111] == "#102030")
        #expect(motion.clip("rest") == nil)
        #expect(motion.clip("type")?.index(300) == 3)
        #expect(motion.clip("type")?.index(400) == 0)
        #expect(motion.clip("jump")?.index(1000) == 1)
    }
    @Test func invalidInput() {
        for px in ["2111.AB","2110.AC","2110.A","0.2110.AB"] {
            #expect(parse(frame.replacingOccurrences(of: "2110.AB", with: px)) == nil)
        }
    }
}
