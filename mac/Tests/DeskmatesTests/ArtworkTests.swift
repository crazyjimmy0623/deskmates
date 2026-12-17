import SwiftUI
import Testing
import DeskArt
import CoreGraphics
@testable import Deskmates
@testable import DeskCore

@Suite struct ArtworkTests {
    @Test func accessoryThumbnails() throws {
        for item in Catalog.items where item.type == "accessory" {
            let image = try #require(Painter.accessoryIcon(String(item.id.dropFirst(4))))
            #expect(image.width == 64 && image.height == 56)
            let ctx = try #require(Painter.context(64, 56))
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: 64, height: 56))
            let bytes = try #require(ctx.data).assumingMemoryBound(to: UInt8.self)
            let rows = (0..<56).filter { y in
                (0..<64).contains { x in bytes[y * ctx.bytesPerRow + x * 4 + 3] > 128 }
            }
            let first = try #require(rows.first)
            let last = try #require(rows.last)
            #expect(first > 0 && last < 55)
            #expect(abs(first + last - 55) <= 2)
        }
        #expect(Painter.accessoryIcon("missing") == nil)
    }

    /// The pictures outside the game's sheets (src/art/ui): the capsule machine at two pixels an art
    /// pixel, the build shelf's icons, the campfire's camp with where it sits from the fire.
    @Test func uiPictures() throws {
        let machine = try #require(DeskArt.Art.uiImage("machine"))
        #expect(machine.width == 64 && machine.height == 80)
        for name in ["stairs", "spiral", "rail"] {
            let pic = try #require(DeskArt.Art.ui(name))
            #expect(pic.w == 32 && pic.h == 32 && pic.data.contains { $0 != 0 })
        }
        let camp = try #require(DeskArt.Art.ui("camp"))
        #expect(camp.dx < 0 && camp.dy < 0)
        #expect(DeskArt.Art.ui("missing") == nil)
    }

    /// The recruit page's machine as SwiftUI draws it: 96 x 120 points, the red stand where it was drawn.
    @MainActor @Test func capsuleMachineView() throws {
        let r = ImageRenderer(content: CapsuleMachine())
        r.scale = 1
        let img = try #require(r.cgImage)
        #expect(img.width == 96 && img.height == 120)
        let ctx = try #require(Painter.context(96, 120))
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: 96, height: 120))
        let bytes = try #require(ctx.data).assumingMemoryBound(to: UInt8.self)
        func at(_ x: Int, _ y: Int) -> [UInt8] { (0..<4).map { bytes[y * ctx.bytesPerRow + x * 4 + $0] } }
        #expect(at(5 * 3 + 1, 30 * 3 + 1) == [0xe2, 0x56, 0x4a, 255])   // the stand, art pixel (5, 30)
        #expect(at(1, 1)[3] == 0)                                       // nothing in the corner
    }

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
