import AppKit
import DeskArt
import DeskCore
import Carbon.HIToolbox
import SwiftUI

enum Volume {
    /// 調系統音量（step 正＝大聲）
    static func nudge(_ step: Int) {
        let src = "set volume output volume ((output volume of (get volume settings)) + (\(step)))"
        _ = MediaControl.osascript(["-e", src], timeout: 2)
    }
}
