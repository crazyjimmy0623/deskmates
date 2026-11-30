import AppKit
import CoreAudio
import Darwin
import SwiftUI

// 拖到島上的檔案先放這裡（只記路徑，不複製）；檔案被搬走或刪掉就從清單拿掉（外接碟沒插著的留著）
final class Tray: ObservableObject {
    @Published private(set) var items: [URL] = []

    init() {
        items = (UserDefaults.standard.stringArray(forKey: "tray") ?? []).map { URL(fileURLWithPath: $0) }
        prune()
    }

    func add(_ urls: [URL]) {
        for u in urls where !items.contains(u) { items.append(u) }
        save()
    }

    func remove(_ u: URL) {
        items.removeAll { $0 == u }
        save()
    }

    func clear() {
        items = []
        save()
    }

    func prune() {
        let fm = FileManager.default
        let alive = items.filter { fm.fileExists(atPath: $0.path) || !fm.fileExists(atPath: $0.deletingLastPathComponent().path) }
        if alive != items { items = alive; save() }
    }

    private func save() { UserDefaults.standard.set(items.map(\.path), forKey: "tray") }
}

// 托盤分頁：一排檔案（圖示＋名字）。點一下打開、拖出去放到別的地方、右鍵在 Finder 顯示或拿掉
struct TrayView: View {
    @ObservedObject var tray: Tray
    let target: Bool          // 檔案正拖在卡片上
    @ObservedObject private var store = ConfigStore.shared

    // 托盤自己的兩個開關：截圖自動進來、右邊記剛剛複製的文字。寬的寫字，窄的只留圖示
    private func switches(words: Bool) -> some View {
        let shots = store.c.screenshotsToTray ?? true, clips = (store.c.clipboardHistory ?? 8) > 0
        return HStack(spacing: 5) {
            FeatureChip(icon: "camera.viewfinder", title: words ? L("截圖", "Shots") : nil, on: shots,
                        tip: shots ? L("截圖會自動放進托盤。按一下關掉", "Screenshots land in the tray. Click to turn off") : L("截圖不進托盤。按一下打開", "Screenshots stay out of the tray. Click to turn on")) {
                store.update { $0.screenshotsToTray = !shots }
            }
            FeatureChip(icon: "doc.on.clipboard", title: words ? L("剪貼簿", "Clipboard") : nil, on: clips,
                        tip: clips ? L("記著剛剛複製的文字（托盤夠寬時在右邊）。按一下關掉", "Keeps the text you copied (on the right when the tray is wide). Click to turn off")
                            : L("不記複製的文字。按一下打開", "Copied text isn't kept. Click to turn on")) {
                store.update { $0.clipboardHistory = clips ? 0 : 8 }
            }
        }
        .fixedSize()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "tray.full.fill").foregroundStyle(Palette.accent)
                Text(tray.items.isEmpty ? L("托盤", "Tray") : L("托盤（\(tray.items.count)）", "Tray (\(tray.items.count))")).foregroundStyle(Palette.dim).lineLimit(1).fixedSize()
                Spacer(minLength: 4)
                ViewThatFits(in: .horizontal) {
                    switches(words: true)
                    switches(words: false)
                }
                if !tray.items.isEmpty {
                    Button(L("清空", "Clear")) { tray.clear() }
                        .buttonStyle(PressScale())
                        .foregroundStyle(.white.opacity(0.7))
                }
            }
            .font(.system(size: 13, weight: .semibold, design: .rounded))
            ZStack {
                if tray.items.isEmpty || target {
                    VStack(spacing: 6) {
                        Image(systemName: target ? "arrow.down.circle.fill" : "tray.and.arrow.down")
                            .font(.system(size: 30, weight: .semibold))
                        Text(target ? L("放開就收進托盤", "Drop to keep it in the tray") : L("把檔案拖到島上先放著，之後再拖出去", "Drag files onto the island to keep them here, drag them out later"))
                            .font(.system(size: 14, design: .rounded))
                    }
                    .foregroundStyle(.white.opacity(target ? 0.95 : 0.5))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(style: StrokeStyle(lineWidth: 2, dash: [7, 5]))
                        .foregroundStyle(.white.opacity(target ? 0.7 : 0.2)))
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            ForEach(tray.items, id: \.self) { item($0).transition(Motion.pop) }
                        }
                    }
                }
            }
            .frame(maxHeight: .infinity)
            .animation(Motion.fade, value: target)
            .animation(Motion.glide, value: tray.items)       // 第一個放進來、清空也有過場（掛在一直都在的這層）
        }
    }

    private func item(_ url: URL) -> some View {
        VStack(spacing: 4) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                .resizable()
                .frame(width: 60, height: 60)
            Text(url.lastPathComponent)
                .font(.system(size: 11, design: .rounded))
                .foregroundStyle(.white.opacity(0.85))
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .frame(width: 84)
        }
        .frame(width: 88)
        .hoverGlow("tray." + url.path, RoundedRectangle(cornerRadius: 10, style: .continuous).inset(by: -4))
        .contentShape(Rectangle())
        .onTapGesture { NSWorkspace.shared.open(url) }
        .onDrag { NSItemProvider(object: url as NSURL) }
        .contextMenu {
            Button(L("在 Finder 顯示", "Show in Finder")) { NSWorkspace.shared.activateFileViewerSelecting([url]) }
            Button(L("從托盤拿掉", "Remove from tray")) { tray.remove(url) }
        }
    }
}
