import Foundation
import Testing
@testable import Deskmates

@Suite struct LaunchNoticeTests {
    @Test func placementOnSecondaryDisplay() {
        let area = CGRect(x: -1440, y: 100, width: 1440, height: 850)
        let frame = LaunchNotice.placement(in: area, avoiding: nil)
        #expect(frame.midX == area.midX)
        #expect(area.contains(frame))
        let guide = CGRect(x: area.midX - 180, y: area.maxY - 540, width: 360, height: 500)
        let moved = LaunchNotice.placement(in: area, avoiding: guide)
        #expect(area.contains(moved))
        #expect(!moved.intersects(guide))
        let wide = CGRect(x: area.minX, y: area.maxY - 200, width: area.width, height: 200)
        #expect(!LaunchNotice.placement(in: area, avoiding: wide).intersects(wide))
    }
}

@Suite struct LaunchPoseTests {
    @Test func timing() {
        #expect(LaunchPose(time: 0, reduced: false).opacity == 0)
        let jump = LaunchPose(time: 0.37, reduced: false)
        #expect(jump.hop > 0.99 && jump.sparkle > 0)
        let still = LaunchPose(time: 0.37, reduced: true)
        #expect(still.hop == 0 && still.sparkle == 0 && still.check == 1 && still.progress == 1)
        for reduced in [true, false] {
            let ready = LaunchPose(time: 1, reduced: reduced)
            #expect(ready.opacity == 1 && ready.check == 1 && ready.hop == 0)
            #expect(LaunchPose(time: 2.3, reduced: reduced).opacity == 0)
        }
    }
}
