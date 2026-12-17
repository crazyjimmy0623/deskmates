import AppKit
import Testing
import WebKit
import DeskArt
import DeskCore
@testable import Deskmates

// Run separately in a GUI session, since DeskmatesLink owns a process-wide engine.
@Suite struct CreatorIntegrationTests {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["DESKMATES_CREATOR_TEST"] == "1"))
    @MainActor func creatorWebView() async throws {
        _ = NSApplication.shared
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("profile.json")
        let engine = Desk(store: Store(url: url))
        let link = DeskmatesLink(engine: engine)
        let web = try #require(CharacterCreator.shared.open(link, target: "user", skin: "office", who: "Test", show: false))
        defer { web.window?.close() }
        for _ in 0..<100 {
            if (try? await web.evaluateJavaScript("document.getElementById('target')?.textContent.includes('Test')") as? Bool) == true { break }
            try await Task.sleep(nanoseconds: 100_000_000)
        }
        let script = """
            if (!document.getElementById('target')?.textContent.includes('Test')) return 'init failed: '+document.body.innerText;
            document.querySelector('#actions [value=walk]').click();
            const files=[];
            for (let i=0;i<4;i++) {
              const c=document.createElement('canvas');c.width=48;c.height=44;
              Sprites.drawCharacterAt(c.getContext('2d'),2,-5,-10,'office','walk',i,Sprites.colorsFor('demo'),1,{prop:false});
              files.push(new File([await new Promise(r=>c.toBlob(r))],i+'.png',{type:'image/png'}));
            }
            await load(files);
            document.querySelector('#scenes [value=room]').click();
            if (!$('room').getContext('2d').getImageData(100,100,90,70).data.some(Boolean)) return 'room missing';
            if ($('save').disabled) return $('notice').textContent;
            await output('save');
            return $('notice').textContent;
            """
        let status: String = try await withCheckedThrowingContinuation { done in
            web.callAsyncJavaScript(script, arguments: [:], in: nil, in: .page) { result in
                done.resume(with: result.map { $0 as? String ?? "no response" })
            }
        }
        print("Creator result:", status)
        engine.store.flush()
        let restored = Desk(store: Store(url: url))
        let skin = try #require(restored.store.settings["characters"]["user"]["skin"].string)
        #expect(skin.hasPrefix("draw:"))
        let clip = try #require(Sprites.imported(skin)?.clip("walk"))
        #expect(clip.frames.count == 4)
        #expect(clip.frames[0] != clip.frames[1] || clip.frames[0] != clip.frames[2])
        #expect(clip.index(120) == 1)
        #expect(clip.index(480) == 0)
        withExtendedLifetime(link) {}
    }
}
