import AppKit
import DeskArt
import DeskCore
import Carbon.HIToolbox
import SwiftUI

// 系統截圖會標 kMDItemIsScreenCapture，用 Spotlight 找打開以後新拍的（不管存到哪、系統語言是什麼）
final class ScreenshotWatch {
    private let query = NSMetadataQuery()
    private var seen = Set<String>()
    private var started = Date()
    var found: ([URL]) -> Void = { _ in }

    private var running = false

    /// 照設定開或關
    func start() {
        let want = Config.shared.screenshotsToTray ?? true
        if !want, running { query.stop(); NotificationCenter.default.removeObserver(self); running = false }
        guard want, !running else { return }
        running = true
        started = Date()        // 從現在開始拍的才算（關著那段時間拍的不補進來）
        query.predicate = NSPredicate(format: "kMDItemIsScreenCapture == 1 AND kMDItemContentCreationDate > %@", started as NSDate)
        query.searchScopes = [NSMetadataQueryLocalComputerScope]
        NotificationCenter.default.addObserver(self, selector: #selector(update), name: .NSMetadataQueryDidUpdate, object: query)
        NotificationCenter.default.addObserver(self, selector: #selector(update), name: .NSMetadataQueryDidFinishGathering, object: query)
        query.start()
    }

    @objc private func update() {
        query.disableUpdates()
        defer { query.enableUpdates() }
        var fresh: [URL] = []
        for case let item as NSMetadataItem in query.results {
            guard let path = item.value(forAttribute: NSMetadataItemPathKey) as? String, !seen.contains(path) else { continue }
            seen.insert(path)
            fresh.append(URL(fileURLWithPath: path))
        }
        if !fresh.isEmpty { found(fresh) }
    }
}
