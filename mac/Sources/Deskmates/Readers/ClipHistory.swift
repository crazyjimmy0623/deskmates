import AppKit
import DeskArt
import DeskCore
import Carbon.HIToolbox
import SwiftUI

// 最近複製的幾段文字（只放記憶體、不存檔；密碼管理員標成機密的不記）
final class ClipHistory: ObservableObject {
    @Published private(set) var items: [String] = []
    @Published var copied: String?            // 剛點的那段（打勾一下下）
    private var count = NSPasteboard.general.changeCount
    private var timer: Timer?
    private var selfSet = -1
    var limit: Int { max(0, Config.shared.clipboardHistory ?? 8) }

    /// 照設定開或關（關掉時清空）
    func start() {
        if limit == 0 {
            timer?.invalidate()
            timer = nil
            items = []
            return
        }
        if items.count > limit { items.removeLast(items.count - limit) }
        guard timer == nil else { return }
        count = NSPasteboard.general.changeCount
        let t = Timer(timeInterval: 0.7, repeats: true) { [weak self] _ in self?.poll() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func poll() {
        let pb = NSPasteboard.general
        guard pb.changeCount != count else { return }
        count = pb.changeCount
        guard count != selfSet else { return }
        let secret = ["org.nspasteboard.ConcealedType", "org.nspasteboard.TransientType", "com.agilebits.onepassword"]
        if pb.types?.contains(where: { secret.contains($0.rawValue) }) ?? false { return }
        // 原樣記（縮排、前後空白都留著，點回去才一模一樣）；太大的不記
        guard let s = pb.string(forType: .string), !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, s.utf16.count <= 200_000 else { return }
        if SyncCode.normalize(s) != nil { return }      // 同步碼（從別台複製過來要貼的）：存檔的鑰匙，不記
        push(s)
    }

    private func push(_ s: String) {
        items.removeAll { $0 == s }
        items.insert(s, at: 0)
        if items.count > limit { items.removeLast(items.count - limit) }
    }

    /// 點一下：再複製一次（排到最前面）
    func copy(_ s: String) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(s, forType: .string)
        selfSet = pb.changeCount
        count = pb.changeCount
        push(s)
        copied = s
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in if self?.copied == s { self?.copied = nil } }
    }

    func clear() { items = [] }
}
