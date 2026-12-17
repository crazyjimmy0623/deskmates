import AppKit
import CoreAudio
import Darwin
import SwiftUI

// 系統的「正在播放」：MediaRemote 只給蘋果簽名的程式讀，所以叫系統的 osascript（JavaScript）去讀，約 0.07 秒，放背景、限時。
// 讀得到歌名、歌手、播到哪、在不在播、哪個 app，和封面的編號；讀不到封面本身。
// 封面：有編號才叫系統的 perl 載入 app 裡的 mediaremote-adapter 讀（約 0.9 秒，所以只在換歌、換封面時讀）；
// 沒裝（swift run）或讀不到、又是 Music 在播，叫 osascript 問 Music（第一次系統會問要不要讓 Deskmates 控制「音樂」）。
// 上一首／播放暫停／下一首：模擬鍵盤的媒體鍵（要輔助使用權限），哪個 app 在播都能控制
struct NowPlaying: Equatable {
    var title: String
    var artist: String
    var playing: Bool
    var app: String          // 在播的 app（bundle id；網頁播的是瀏覽器或網頁 app）
    var elapsed: Double      // 讀的那一刻播到第幾秒
    var duration: Double     // 0＝不知道
    var stamp: Date          // elapsed 是哪一刻的
    var rate: Double
    var album = ""
    var artId: String? = nil  // 封面的編號：沒有＝這首沒封面；換了＝封面換了

    var musicEffects: Bool {
        let id = app.lowercased()
        let video = ["com.apple.tv", "quicktimeplayer", "iina", "vlc", "mpv", "kodi", "netflix", "disney", "primevideo", "bilibili"]
        if id.isEmpty || video.contains(where: id.contains) { return false }
        let browsers = ["safari", "chrome", "chromium", "edgemac", "firefox", "brave", "opera", "vivaldi", "browser", "company.thebrowser", "duckduckgo"]
        return !browsers.contains(where: id.contains) || !album.isEmpty || (duration > 0 && duration <= 600)
    }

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
      // 網頁播的：client 是 WebKit 的畫面小程式，parent 才是 Safari／網頁 app
      try { const c = R.localNowPlayingPlayerPath.client; app = ObjC.unwrap(c.parentApplicationBundleIdentifier) || ObjC.unwrap(c.bundleIdentifier); } catch (e) {}
      return JSON.stringify({ title: g('kMRMediaRemoteNowPlayingInfoTitle'), artist: g('kMRMediaRemoteNowPlayingInfoArtist'), album: g('kMRMediaRemoteNowPlayingInfoAlbum'),
                              playing: ObjC.unwrap(R.localIsPlaying), app: app,
                              elapsed: g('kMRMediaRemoteNowPlayingInfoElapsedTime'), duration: g('kMRMediaRemoteNowPlayingInfoDuration'),
                              rate: g('kMRMediaRemoteNowPlayingInfoPlaybackRate'),
                              artId: g('kMRMediaRemoteNowPlayingInfoArtworkIdentifier'),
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
                          stamp: j["stamp"] is NSNumber ? Date(timeIntervalSince1970: num("stamp")) : Date(), rate: num("rate"),
                          album: j["album"] as? String ?? "", artId: (j["artId"] as? String) ?? (j["artId"] as? NSNumber)?.stringValue)
    }

    /// 現在那首的封面（背景佇列）。讀不到回 nil，下次再試
    static func artwork(for np: NowPlaying?) -> NSImage? {
        guard let np else { return nil }
        if adapter != nil, np.artId != nil, let a = adapterArtwork(np) { return a }   // 系統說沒封面就不叫 perl
        // Passive artwork refresh must never trigger an Automation prompt.
        guard np.app == "com.apple.Music", AutomationAccess.allowed(np.app) else { return nil }
        return musicArtwork()
    }

    private static let adapter: (pl: String, fw: String)? = {
        guard let dir = Bundle.main.resourceURL?.appendingPathComponent("mediaremote-adapter") else { return nil }
        let pl = dir.appendingPathComponent("mediaremote-adapter.pl").path
        let fw = dir.appendingPathComponent("MediaRemoteAdapter.framework").path
        let fm = FileManager.default
        return fm.fileExists(atPath: pl) && fm.fileExists(atPath: fw + "/MediaRemoteAdapter") ? (pl, fw) : nil
    }()

    // 跟剛剛讀的不是同一首（剛好換歌、換 app）就不要，免得掛錯封面；有時第一次讀圖還沒好，再讀一次
    private static func adapterArtwork(_ np: NowPlaying) -> NSImage? {
        guard let a = adapter else { return nil }
        for _ in 0..<2 {
            guard let r = Proc.run("/usr/bin/perl", [a.pl, a.fw, "get"], timeout: 4), r.ok,
                  let j = try? JSONSerialization.jsonObject(with: r.data) as? [String: Any],
                  j["title"] as? String == np.title, j["artist"] as? String ?? "" == np.artist,
                  np.duration <= 0 || abs(((j["duration"] as? NSNumber)?.doubleValue ?? np.duration) - np.duration) < 1,
                  np.app.isEmpty || j["parentApplicationBundleIdentifier"] == nil    // 它沒查到是誰的（網頁播的）：不比 app
                    || [j["bundleIdentifier"], j["parentApplicationBundleIdentifier"]].contains(where: { $0 as? String == np.app })
            else { return nil }
            if let b64 = j["artworkData"] as? String, let d = Data(base64Encoded: b64) { return NSImage(data: d) }
        }
        return nil
    }

    /// Music 現在那首的封面（osascript 寫到暫存檔再讀）
    private static func musicArtwork() -> NSImage? {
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
        guard let r = Proc.run("/usr/bin/osascript", args, timeout: timeout), r.ok else { return nil }
        return r.data
    }

    /// 跳到第幾秒（背景佇列）：Music、Spotify 用它們自己的 AppleScript；別的叫系統的「正在播放」（osascript 才叫得動）
    private static let seekQueue = DispatchQueue(label: "com.crazyjimmy0623.deskmates.seek")   // 連點兩下照順序送，最後停在後點的

    static func seek(to t: Double, app: String) {
        seekQueue.sync { send(seek: t, app: app) }
    }

    private static func send(seek t: Double, app: String) {
        let sec = String(format: "%.2f", max(0, t))
        if AutomationAccess.players.contains(app), !AutomationAccess.require(app) { return }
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
        guard PrivacySettings.requireAccessibility() else { return }
        for down in [true, false] {
            let ev = NSEvent.otherEvent(with: .systemDefined, location: .zero,
                                        modifierFlags: NSEvent.ModifierFlags(rawValue: down ? 0xa00 : 0xb00),
                                        timestamp: 0, windowNumber: 0, context: nil, subtype: 8,
                                        data1: (k.rawValue << 16) | ((down ? 0xa : 0xb) << 8), data2: -1)
            ev?.cgEvent?.post(tap: .cghidEventTap)
        }
    }
}
