import Foundation
import Testing
@testable import Deskmates

@Suite struct UpdateCheckTests {
    private func release(_ tag: String, assets: [String]) -> Data {
        let list = assets.map { ["name": $0, "browser_download_url": "https://github.com/crazyjimmy0623/deskmates/releases/download/\(tag)/\($0)"] }
        return try! JSONSerialization.data(withJSONObject: [
            "tag_name": tag,
            "html_url": "https://github.com/crazyjimmy0623/deskmates/releases/tag/\(tag)",
            "assets": list,
        ])
    }

    @Test func readsTheMacDownload() throws {
        let r = try #require(UpdateCheck.parse(release("v0.1.14", assets: ["Deskmates-Setup-0.1.14.exe", "latest.yml", "Deskmates-0.1.14-mac.dmg", "Deskmates-0.1.14-mac.zip"])))
        #expect(r.version == "0.1.14")
        #expect(r.dmg.lastPathComponent == "Deskmates-0.1.14-mac.dmg")
        #expect(r.page.absoluteString.hasSuffix("/releases/tag/v0.1.14"))
    }

    @Test func readsWhatItCanPutInItself() throws {
        func one(_ tag: String, _ digest: Any) throws -> UpdateCheck.Release {
            let url = "https://github.com/crazyjimmy0623/deskmates/releases/download/x/"
            return try #require(UpdateCheck.parse(JSONSerialization.data(withJSONObject: ["tag_name": tag, "html_url": url, "assets": [
                ["name": "D-mac.dmg", "browser_download_url": url + "D-mac.dmg"], ["name": "D-mac.zip", "browser_download_url": url + "D-mac.zip", "digest": digest]]])))
        }
        let r = try one("v0.1.18", "sha256:ab12")
        #expect(r.zip?.lastPathComponent == "D-mac.zip" && r.sha256 == "ab12")
        #expect(try one("v0.1.18", NSNull()).sha256 == nil)
        #expect(try one("v../../x", "sha256:ab12").zip == nil)      // 版本會變成資料夾的名字
        #expect(try one("v0..1", "sha256:ab12").zip == nil)
    }

    @Test func windowsOnlyReleaseIsNoUpdate() {
        #expect(UpdateCheck.parse(release("v0.1.14", assets: ["Deskmates-Setup-0.1.14.exe", "latest.yml"])) == nil)
        #expect(UpdateCheck.parse(Data("{\"message\":\"Not Found\"}".utf8)) == nil)
        #expect(UpdateCheck.parse(Data("not json".utf8)) == nil)
    }

    @Test func comparesVersionsByNumber() {
        #expect(UpdateCheck.isNewer("0.1.14", than: "0.1.13"))
        #expect(UpdateCheck.isNewer("0.1.10", than: "0.1.9"))
        #expect(UpdateCheck.isNewer("0.2", than: "0.1.13"))
        #expect(UpdateCheck.isNewer("1.0.0", than: "0.9.99"))
        #expect(!UpdateCheck.isNewer("0.1.13", than: "0.1.13"))
        #expect(!UpdateCheck.isNewer("0.1.13", than: "0.1.13.0"))
        #expect(!UpdateCheck.isNewer("0.1.12", than: "0.1.13"))
        #expect(!UpdateCheck.isNewer("0.1.9", than: "0.1.10"))
    }
}
