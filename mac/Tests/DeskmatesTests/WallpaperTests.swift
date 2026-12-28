import AppKit
import Testing
@testable import Deskmates

// 桌布：你自己的那張（Wallpaper/OwnWallpaper.swift）。不換桌面、不開視窗

@Suite struct OwnWallpaperTests {
    /// 更新之後桌面不會自己變：沒選過的還是他自己的。以前選了內建營火的（拿掉了）換回他自己的
    @Test func whatIsUp() {
        #expect(WallpaperChoice.resolve(nil) == "system")
        #expect(WallpaperChoice.resolve("pixel") == "system")
        #expect(WallpaperChoice.resolve("/a/b.mp4") == "/a/b.mp4")
        #expect(WallpaperChoice.resolve("system") == "system")
    }

    @Test func whoseAndWhetherItCanComeBack() throws {
        let fm = FileManager.default
        let home = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: home) }
        let own = home.appendingPathComponent("Pictures/海邊 1.jpg"), still = home.appendingPathComponent(".deskmates/system-wallpaper/ab.jpg")
        for f in [own, still, home.appendingPathComponent("Pictures/A.madesktop")] {
            try fm.createDirectory(at: f.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data([1]).write(to: f)
        }
        try fm.createSymbolicLink(at: home.appendingPathComponent(".knightnotch"), withDestinationURL: home.appendingPathComponent(".deskmates"))
        func shown(_ p: String?, _ store: Set<String>? = nil) -> OwnWallpaper.Shown { OwnWallpaper.shown(p, home: home.path, store: { store }) }
        #expect(shown(own.path) == .file)
        #expect(shown(own.path, [OwnWallpaper.real(own.path)]) == .file)
        #expect(shown(own.path, ["/other.jpg"]) == .unreadable)                    // 換成會動的了，問到的還是舊的
        #expect(shown(still.path) == .ours)
        #expect(shown(home.path + "/.knightnotch/system-wallpaper/ab.jpg") == .ours)      // 以前的名字
        #expect(shown(home.path + "/.deskmates/system-wallpaper/gone.jpg") == .ours)      // 檔案清掉了也是我們的
        #expect(shown(home.path + "/Pictures") == .unreadable)                     // 一個資料夾輪流換
        #expect(shown(home.path + "/Pictures/A.madesktop") == .unreadable)
        #expect(shown(home.path + "/Pictures/gone.jpg") == .unreadable)
        #expect(shown("/System/Library/CoreServices/DefaultDesktop.heic") == .unreadable)
        #expect(shown(nil) == .unreadable)
    }

    /// macOS 自己記桌布的那個檔：只要選了「圖檔」、沒有輪流換的
    @Test func readsWhatMacOSKeeps() throws {
        func plist(_ v: Any) throws -> Data { try PropertyListSerialization.data(fromPropertyList: v, format: .binary, options: 0) }
        func content(_ provider: String, _ url: String?, shuffle: Any = "$null") throws -> [String: Any] {
            let config = try plist(url.map { ["type": "imageFile", "url": ["relative": $0]] as [String: Any] } ?? [:])
            return ["Content": ["Choices": [["Provider": provider, "Files": [], "Configuration": config] as [String: Any]], "Shuffle": shuffle] as [String: Any]]
        }
        let image = "com.apple.wallpaper.choice.image"
        let data = try plist(["SystemDefault": ["Desktop": content(image, "file:///Pictures/a%20b.jpg")],
                              "Spaces": ["x": ["Default": ["Desktop": content("com.apple.wallpaper.choice.aerials", nil)]],
                                         "y": ["Default": ["Desktop": content(image, "file:///Pictures/c.jpg", shuffle: ["Interval": 60])]]]])
        #expect(OwnWallpaper.files(data) == ["/Pictures/a b.jpg"])
        #expect(OwnWallpaper.files(try plist(["a": content("com.apple.wallpaper.choice.aerials", nil)])) == [])
        #expect(OwnWallpaper.files(try plist(["a": content(image, nil)])) == nil)      // 格式變了、看不懂：不拿它來說不行
        #expect(OwnWallpaper.files(nil) == nil && OwnWallpaper.files(Data("?".utf8)) == nil)
    }

    @Test func rememberedAsItWas() throws {
        let o: [NSWorkspace.DesktopImageOptionKey: Any] = [.imageScaling: NSNumber(value: NSImageScaling.scaleNone.rawValue), .allowClipping: NSNumber(value: false),
                                                           .fillColor: NSColor(srgbRed: 0.25, green: 0.5, blue: 1, alpha: 1)]
        let p = OwnWallpaper.Picture(URL(fileURLWithPath: "/Pictures/a b.jpg"), o)
        let back = try PropertyListSerialization.propertyList(from: PropertyListSerialization.data(fromPropertyList: p.saved, format: .binary, options: 0), format: nil)
        let q = try #require(OwnWallpaper.Picture(saved: back))
        #expect(q == p && q.path == "/Pictures/a b.jpg")
        #expect((q.options[.imageScaling] as? NSNumber)?.uintValue == NSImageScaling.scaleNone.rawValue)
        #expect((q.options[.allowClipping] as? NSNumber)?.boolValue == false)
        #expect((q.options[.fillColor] as? NSColor)?.blueComponent == 1)
        #expect(OwnWallpaper.Picture(saved: ["scaling": 3]) == nil)
        #expect(OwnWallpaper.Picture(path: "/a.jpg").options.isEmpty)
    }

    @Test func aThumbnailNeverAsksForAFolder() {
        #expect(OwnWallpaper.asksFirst("/Users/x/Downloads/a.jpg", home: "/Users/x"))
        #expect(OwnWallpaper.asksFirst("/Volumes/Disk/a.jpg", home: "/Users/x"))
        #expect(!OwnWallpaper.asksFirst("/Users/x/Pictures/a.jpg", home: "/Users/x"))
        #expect(!OwnWallpaper.asksFirst("/System/Library/Desktop Pictures/iMac Blue.heic", home: "/Users/x"))
    }

    /// 重設之後，還沒切過去的桌面空間要靠它換回來；解除安裝、不留桌布就一起清掉
    @Test func resetKeepsWhatItNeedsToPutBack() {
        let saved: [String: Any] = [OwnWallpaper.key: ["d": ["path": "/a.jpg"]], "videoPath": "pixel"]
        var plan = MaintenancePlan(mode: .reset)
        #expect(!plan.restoresWallpaper)
        plan.keepWallpaper = false
        #expect(plan.restoresWallpaper && plan.preferences(saved)[OwnWallpaper.key] != nil && plan.preferences(saved)["videoPath"] == nil)
        plan = MaintenancePlan(mode: .uninstall)
        #expect(plan.restoresWallpaper && plan.preferences(saved)[OwnWallpaper.key] != nil)
        plan.keepWallpaper = false
        #expect(plan.preferences(saved)[OwnWallpaper.key] == nil)
    }
}
