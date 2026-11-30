import AppKit
import DeskArt
import DeskCore
import Carbon.HIToolbox
import SwiftUI

// Git 分頁：每個 repo 一列，有改動、沒推的在前面；點一下用 GitHub Desktop 打開
struct GitPage: View {
    @ObservedObject var git: GitWatch
    var columns = 2           // 窄的時候排一欄

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "arrow.triangle.branch").foregroundStyle(Palette.accentDeep)
                Text(header).foregroundStyle(Palette.dim)
                Spacer()
                Button { git.refresh(force: true) } label: { Image(systemName: "arrow.clockwise") }
                    .buttonStyle(PressScale())
                    .foregroundStyle(.white.opacity(0.7))
                    .help(L("重新讀", "Refresh"))
            }
            .font(.system(size: 13, weight: .semibold, design: .rounded))
            if git.repos.isEmpty {
                Text(git.loaded ? L("找不到 repo（設定檔的 gitRoots）", "No repos found (gitRoots in config.json)") : L("讀取中…", "Loading…"))
                    .font(.system(size: 15, design: .rounded))
                    .foregroundStyle(Palette.dim)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: columns), spacing: 6) {
                        ForEach(git.repos) { row($0) }
                    }
                }
            }
        }
        .onAppear { git.refresh(force: true) }
    }

    private var header: String {
        let d = git.dirtyCount
        return d == 0 ? L("Git：全部乾淨", "Git: all clean") : L("Git：\(d) 個 repo 有東西", "Git: \(d) repo\(d == 1 ? "" : "s") with changes")
    }

    private func row(_ r: RepoStatus) -> some View {
        Button { GitWatch.open(r) } label: {
            HStack(spacing: 8) {
                Circle().fill(r.ahead > 0 ? Palette.orange : r.changed > 0 ? Palette.yellow : Palette.green.opacity(0.6))
                    .frame(width: 8, height: 8)
                Text(r.name).foregroundStyle(r.dirty ? .white : .white.opacity(0.55)).lineLimit(1)
                Text(r.branch).foregroundStyle(Palette.dim).lineLimit(1)
                Spacer(minLength: 4)
                if r.changed > 0 { Text(L("\(r.changed) 改動", "\(r.changed) changed")).foregroundStyle(Palette.yellow) }
                if r.ahead > 0 { Text("↑\(r.ahead)").foregroundStyle(Palette.orange) }
                if r.behind > 0 { Text("↓\(r.behind)").foregroundStyle(Palette.dim) }
            }
            .font(.system(size: 13, weight: .medium, design: .rounded))
            .padding(.horizontal, 10)
            .frame(height: 28)
            .background(Plate(radius: 9))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressScale(to: 0.985))
        .hoverGlow("git." + r.id, RoundedRectangle(cornerRadius: 9, style: .continuous))
        .contextMenu {
            Button(L("在 Finder 顯示", "Show in Finder")) { NSWorkspace.shared.activateFileViewerSelecting([r.url]) }
            Button(L("在終端機打開", "Open in Terminal")) {
                let app = ["com.mitchellh.ghostty", "com.apple.Terminal"].lazy.compactMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }.first
                if let app { NSWorkspace.shared.open([r.url], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration()) }
            }
        }
        .help(r.id)
    }
}
