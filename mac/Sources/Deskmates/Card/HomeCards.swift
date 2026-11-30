import SwiftUI

// 元素窄的時候的樣子（小卡）：番茄鐘、桌布。夠寬時畫整頁那種（CardBody.swift 的 element 照寬度挑）。

/// 番茄鐘小卡：一圈倒數，下面開始／停止
struct PomodoroCard: View {
    @ObservedObject var p: Pomodoro
    var locked = false        // 編輯版面中：按鈕不算點

    var body: some View {
        VStack(spacing: 8) {
            TimelineView(.periodic(from: .now, by: 1)) { ctx in
                ZStack {
                    Circle().stroke(Color.black.opacity(0.3), lineWidth: 8)
                    Circle()
                        .trim(from: 0, to: p.progress(at: ctx.date))
                        .stroke(p.color, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .animation(.linear(duration: 1), value: p.progress(at: ctx.date))
                    VStack(spacing: 0) {
                        Text(p.running ? (p.phase == .rest ? L("休息中", "Break") : L("專注中", "Focus")) : L("番茄鐘", "Pomodoro"))
                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                            .foregroundStyle(p.running ? p.color : Palette.dim)
                        Text(Pomodoro.text(p.running ? p.left(at: ctx.date) : p.focusMinutes * 60))
                            .font(.system(size: 24, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .contentTransition(.numericText(countsDown: true))
                            .animation(Motion.snap, value: p.running ? p.left(at: ctx.date) : p.focusMinutes * 60)
                            .foregroundStyle(p.running ? p.color : .white)
                    }
                }
                .frame(width: 102, height: 102)
            }
            PomodoroButton(p: p, locked: locked)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .topTrailing) { QuietChip(store: ConfigStore.shared, words: false).disabled(locked) }
        .onAppear { p.refreshToday() }
    }
}

/// 桌布小卡：現在這張的小圖，左右換一張，右下角開關輪播
struct WallpaperCard: View {
    @ObservedObject var lib = WallpaperLibrary.shared
    var locked = false        // 編輯版面中：按鈕不算點

    var body: some View {
        let item = lib.items.first { $0.id == lib.current }
        VStack(spacing: 6) {
            ZStack {
                Color.black.opacity(0.3)
                if let item, let t = lib.thumbs[item.id] {
                    Image(nsImage: t)
                        .resizable()
                        .interpolation(item.kind == .pixel ? .none : .medium)
                        .aspectRatio(contentMode: .fill)
                        .id(item.id)
                        .transition(.opacity)
                } else {
                    Image(systemName: "photo.on.rectangle").font(.system(size: 26)).foregroundStyle(Palette.dim)
                }
            }
            .frame(maxWidth: 218, maxHeight: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .animation(.easeInOut(duration: 0.3), value: lib.current)
            .overlay(alignment: .leading) { arrow("chevron.left") { if !locked { lib.step(-1) } } }
            .overlay(alignment: .trailing) { arrow("chevron.right") { if !locked { lib.step(1) } } }
            HStack(spacing: 6) {
                Text(item?.name ?? L("桌布", "Wallpaper"))
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.9))
                    .lineLimit(1)
                Spacer(minLength: 0)
                Button { if !locked { lib.setCarousel(!lib.carousel) } } label: {
                    HStack(spacing: 4) {
                        Image(systemName: lib.carousel ? "play.circle.fill" : "play.circle")
                        Text(lib.carousel ? L("輪播中", "Rotating") : L("輪播", "Rotate"))
                    }
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .foregroundStyle(lib.carousel ? Color.black : .white)
                    .padding(.horizontal, 8)
                    .frame(height: 22)
                    .background(Capsule().fill(lib.carousel ? Palette.accent : Palette.chip))
                    .contentShape(Capsule())
                }
                .buttonStyle(PressScale())
                .animation(Motion.snap, value: lib.carousel)
            }
            .frame(maxWidth: 218)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear { lib.refresh() }
    }

    private func arrow(_ symbol: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 24, height: 24)
                .background(Circle().fill(Color.black.opacity(0.5)))
                .contentShape(Circle())
                .padding(6)
        }
        .buttonStyle(PressScale())
        .disabled(lib.items.count < 2)
        .opacity(lib.items.count < 2 ? 0.3 : 1)
    }
}
