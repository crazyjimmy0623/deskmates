import AppKit
import DeskArt
import DeskCore
import Carbon.HIToolbox
import SwiftUI

struct ClipColumn: View {
    @ObservedObject var clips: ClipHistory

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "doc.on.clipboard").foregroundStyle(Palette.green)
                Text(L("剛剛複製的", "Recently copied")).foregroundStyle(Palette.label2)
                Spacer()
                if !clips.items.isEmpty {
                    Button(L("清空", "Clear")) { clips.clear() }.buttonStyle(PressScale()).foregroundStyle(Palette.label2)
                }
            }
            .font(.ui(.body, true))
            if clips.items.isEmpty {
                Text(L("複製的文字會出現在這裡，點一下再複製一次", "Text you copy shows up here. Click to copy it again"))
                    .font(.ui(.body))
                    .foregroundStyle(Palette.label3)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(clips.items, id: \.self) { s in
                            Button {
                                clips.copy(s)
                            } label: {
                                HStack {
                                    Text(String(s.trimmingCharacters(in: .whitespacesAndNewlines).prefix(200)).replacingOccurrences(of: "\n", with: " ⏎ "))
                                        .lineLimit(1)
                                        .foregroundStyle(Palette.label)
                                    Spacer(minLength: 4)
                                    if clips.copied == s { Image(systemName: "checkmark").foregroundStyle(Palette.green).transition(Motion.pop) }
                                }
                                .font(.ui(.body))
                                .padding(.horizontal, 8)
                                .frame(height: 24)
                                .background(Plate(radius: 7))
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(PressScale(to: 0.985))
                            .hoverGlow("clip." + s, RoundedRectangle(cornerRadius: Radius.thumb, style: .continuous))
                            .transition(Motion.pop)
                        }
                    }
                    .animation(Motion.snap, value: clips.copied)
                }
                .transition(.opacity)
            }
        }
        .animation(Motion.glide, value: clips.items)      // 掛在一直都在的這層：第一條進來、清空也有過場
    }
}
