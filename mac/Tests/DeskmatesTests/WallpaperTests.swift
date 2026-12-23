import AppKit
import DeskArt
import Testing
@testable import Deskmates

// 桌布：內建的營火（Wallpaper/Campfire.swift）、你自己的那張（Wallpaper/OwnWallpaper.swift）。不換桌面、不開視窗

@Suite struct CampfireTests {
    @Test func paintedToTheScreen() throws {
        let art = try #require(CampfireArt.paint(for: CGSize(width: 1512, height: 982)))
        #expect(art.w == 378 && art.h == 246 && art.pixels.count == 378 * 246 * 4)
        #expect(stride(from: 3, to: art.pixels.count, by: 4).allSatisfy { art.pixels[$0] == 255 })      // 每一格都有畫到
        #expect(art.layout["fire"] as? [Int] == [302, 212])
        #expect((art.layout["stars"] as? [[Any]] ?? []).count > 50)
        #expect((art.layout["fireflies"] as? [String: Int])?["count"] == 15)
        // 帳篷、木頭、鍋子（camp.png）也在：左上角那一格的顏色照圖
        let camp = try #require(DeskArt.Art.ui("camp"))
        let at = try #require((0..<camp.w * camp.h).first { camp.data[$0 * 4 + 3] == 255 })
        let x = 302 + camp.dx + at % camp.w, y = 212 + camp.dy + at / camp.w, i = (y * art.w + x) * 4
        #expect(Array(art.pixels[i..<i + 3]) == Array(camp.data[at * 4..<at * 4 + 3]))
    }

    @Test func fillsAnyPicture() throws {
        let art = try #require(CampfireArt.paint(for: CGSize(width: 1512, height: 982)))
        #expect(Campfire.bunbun.count == 8)
        for size in [CGSize(width: 320, height: 180), CGSize(width: 3024, height: 1964), CGSize(width: 600, height: 900)] {
            let img = try #require(Wallpaper(art).picture(size))
            #expect(img.width == Int(size.width) && img.height == Int(size.height))
        }
    }

    @Test func aStillPerScreenSize() {
        let dir = URL(fileURLWithPath: "/x")
        let a = WallpaperLibrary.campfireStill(CGSize(width: 3024, height: 1964), scale: 2, in: dir, version: "0.1.15")
        #expect(a == WallpaperLibrary.campfireStill(CGSize(width: 3024, height: 1964), scale: 2, in: dir, version: "0.1.15"))
        #expect(a != WallpaperLibrary.campfireStill(CGSize(width: 1920, height: 1080), scale: 1, in: dir, version: "0.1.15"))
        #expect(a != WallpaperLibrary.campfireStill(CGSize(width: 3024, height: 1964), scale: 2, in: dir, version: "0.1.16"))
        #expect(a.pathExtension == "jpg")
    }
}

@Suite struct OwnWallpaperTests {
    /// 更新之後桌面不會自己變：有以前那份營火的照舊，沒選過的還是他自己的
    @Test func nobodysChoiceChanges() {
        #expect(WallpaperChoice.resolve(nil, oldCampfire: true) == "pixel")
        #expect(WallpaperChoice.resolve(nil, oldCampfire: false) == "system")
        #expect(WallpaperChoice.resolve("/a/b.mp4", oldCampfire: true) == "/a/b.mp4")
        #expect(WallpaperChoice.resolve("pixel", oldCampfire: false) == "pixel")
        #expect(WallpaperChoice.resolve("system", oldCampfire: true) == "system")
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
