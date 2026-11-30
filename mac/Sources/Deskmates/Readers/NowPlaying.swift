import AppKit
import CoreAudio
import Darwin
import SwiftUI

// 系統的「正在播放」：MediaRemote 只給蘋果簽名的程式讀，所以叫系統的 osascript（JavaScript）去讀，約 0.07 秒，放背景、限時。
// 讀得到歌名、歌手、播到哪、在不在播、哪個 app；讀不到封面。封面：Music 在播時叫 osascript 問 Music（第一次系統會問要不要讓 Deskmates 控制「音樂」）。
// 上一首／播放暫停／下一首：模擬鍵盤的媒體鍵（要輔助使用權限），哪個 app 在播都能控制
struct NowPlaying: Equatable {
    var title: String
    var artist: String
    var playing: Bool
    var app: String          // 在播的 app（bundle id）
    var elapsed: Double      // 讀的那一刻播到第幾秒
    var duration: Double     // 0＝不知道
    var stamp: Date          // elapsed 是哪一刻的
    var rate: Double

    /// 現在播到第幾秒（在播卻沒給速度的 app 當一倍速）
    func position(at d: Date) -> Double {
        let p = elapsed + (playing ? d.timeIntervalSince(stamp) * (rate > 0 ? rate : 1) : 0)
        return duration > 0 ? min(max(p, 0), duration) : max(p, 0)
    }
}

enum MediaControl {
    private static let script = """
    ObjC.import('Foundation');
    function run() {
      $.NSBundle.bundleWithPath('/System/Library/PrivateFrameworks/MediaRemote.framework/').load;
      const R = $.NSClassFromString('MRNowPlayingRequest');
      if (!R || R.isNil()) return '{}';
      const item = R.localNowPlayingItem;
      if (!item || item.isNil()) return '{}';
      const info = item.nowPlayingInfo;
      const g = k => { const v = info.objectForKey(k); return (v && !v.isNil()) ? ObjC.unwrap(v) : null; };
      const ts = info.objectForKey('kMRMediaRemoteNowPlayingInfoTimestamp');
      let app = null;
      try { app = ObjC.unwrap(R.localNowPlayingPlayerPath.client.bundleIdentifier); } catch (e) {}
      return JSON.stringify({ title: g('kMRMediaRemoteNowPlayingInfoTitle'), artist: g('kMRMediaRemoteNowPlayingInfoArtist'),
                              playing: ObjC.unwrap(R.localIsPlaying), app: app,
                              elapsed: g('kMRMediaRemoteNowPlayingInfoElapsedTime'), duration: g('kMRMediaRemoteNowPlayingInfoDuration'),
                              rate: g('kMRMediaRemoteNowPlayingInfoPlaybackRate'),
                              stamp: (ts && !ts.isNil()) ? ts.timeIntervalSince1970 : null });
    }
    """

    /// 背景佇列上叫；讀不到（沒在播、osascript 卡住）回 nil
    static func read() -> NowPlaying? {
        guard let data = osascript(["-l", "JavaScript", "-e", script], timeout: 3),
              let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let title = j["title"] as? String, !title.isEmpty else { return nil }
        let num = { (k: String) in (j[k] as? NSNumber)?.doubleValue ?? 0 }
        return NowPlaying(title: title, artist: j["artist"] as? String ?? "",
                          playing: j["playing"] as? Bool ?? false, app: j["app"] as? String ?? "",
                          elapsed: num("elapsed"), duration: num("duration"),
                          stamp: j["stamp"] is NSNumber ? Date(timeIntervalSince1970: num("stamp")) : Date(), rate: num("rate"))
    }

    /// Music 現在那首的封面（背景佇列，osascript 寫到暫存檔再讀）
    static func musicArtwork() -> NSImage? {
        guard !NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Music").isEmpty else { return nil }
        let path = NSTemporaryDirectory() + "deskmates-artwork.bin"
        try? FileManager.default.removeItem(atPath: path)
        let src = """
        tell application "Music"
            if (count of artworks of current track) is 0 then return ""
            set d to raw data of artwork 1 of current track
        end tell
        set f to open for access (POSIX file "\(path)") with write permission
        set eof f to 0
        write d to f
        close access f
        return "ok"
        """
        guard let out = osascript(["-e", src], timeout: 4), String(decoding: out, as: UTF8.self).hasPrefix("ok"),
              let data = try? Data(contentsOf: URL(fileURLWithPath: path)) else { return nil }
        return NSImage(data: data)
    }

    // 跑系統的 osascript，限時；超時就收掉
    static func osascript(_ args: [String], timeout: Double) -> Data? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        p.arguments = args
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return nil }
        final class Box: @unchecked Sendable { var data = Data() }
        let box = Box(), done = DispatchGroup()
        done.enter()
        DispatchQueue.global(qos: .utility).async {
            box.data = out.fileHandleForReading.readDataToEndOfFile()
            done.leave()
        }
        if done.wait(timeout: .now() + timeout) == .timedOut {
            p.terminate()
            _ = done.wait(timeout: .now() + 1)
            return nil
        }
        p.waitUntilExit()
        return p.terminationStatus == 0 ? box.data : nil
    }

    /// 跳到第幾秒（背景佇列）：Music、Spotify 用它們自己的 AppleScript；別的叫系統的「正在播放」（osascript 才叫得動）
    private static let seekQueue = DispatchQueue(label: "com.crazyjimmy0623.deskmates.seek")   // 連點兩下照順序送，最後停在後點的

    static func seek(to t: Double, app: String) {
        seekQueue.sync { send(seek: t, app: app) }
    }

    private static func send(seek t: Double, app: String) {
        let sec = String(format: "%.2f", max(0, t))
        switch app {
        case "com.apple.Music":
            _ = osascript(["-e", "tell application \"Music\" to set player position to \(sec)"], timeout: 3)
        case "com.spotify.client":
            _ = osascript(["-e", "tell application \"Spotify\" to set player position to \(sec)"], timeout: 3)
        default:
            let js = """
            ObjC.import('Foundation');
            $.NSBundle.bundleWithPath('/System/Library/PrivateFrameworks/MediaRemote.framework/').load;
            ObjC.bindFunction('MRMediaRemoteSetElapsedTime', ['void', ['double']]);
            $.MRMediaRemoteSetElapsedTime(\(sec));
            """
            _ = osascript(["-l", "JavaScript", "-e", js], timeout: 3)
        }
    }

    enum Key: Int { case toggle = 16, next = 17, previous = 18 }   // NX_KEYTYPE_PLAY／NEXT／PREVIOUS

    static func send(_ k: Key) {
        for down in [true, false] {
            let ev = NSEvent.otherEvent(with: .systemDefined, location: .zero,
                                        modifierFlags: NSEvent.ModifierFlags(rawValue: down ? 0xa00 : 0xb00),
                                        timestamp: 0, windowNumber: 0, context: nil, subtype: 8,
                                        data1: (k.rawValue << 16) | ((down ? 0xa : 0xb) << 8), data2: -1)
            ev?.cgEvent?.post(tap: .cghidEventTap)
        }
    }
}
