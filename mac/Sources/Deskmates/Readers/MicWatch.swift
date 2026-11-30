import AppKit
import CoreAudio
import Darwin
import SwiftUI

// 有程式在用麥克風時，系統的島會亮一顆橘點、變寬（約 111 點），但輔助使用讀不到那塊。
// 問 CoreAudio 每個程式有沒有在收音（系統亮橘點看的也是這個，只讀狀態，不會跳權限）
enum MicWatch {
    static func inUse() -> Bool {
        guard #available(macOS 14.2, *) else { return false }
        let sys = AudioObjectID(kAudioObjectSystemObject)
        var a = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyProcessObjectList,
                                           mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(sys, &a, 0, nil, &size) == noErr, size > 0 else { return false }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(sys, &a, 0, nil, &size, &ids) == noErr else { return false }
        let me = getpid()
        return ids.prefix(Int(size) / MemoryLayout<AudioObjectID>.size).contains { id in
            var input: UInt32 = 0, pid: pid_t = 0
            var n = UInt32(MemoryLayout<UInt32>.size)
            var q = AudioObjectPropertyAddress(mSelector: kAudioProcessPropertyIsRunningInput,
                                               mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
            guard AudioObjectGetPropertyData(id, &q, 0, nil, &n, &input) == noErr, input != 0 else { return false }
            n = UInt32(MemoryLayout<pid_t>.size)
            q.mSelector = kAudioProcessPropertyPID
            return AudioObjectGetPropertyData(id, &q, 0, nil, &n, &pid) != noErr || pid != me
        }
    }
}
