import WidgetKit
import SwiftUI
import ActivityKit

@main
struct MilYanWidgetBundle: WidgetBundle {
    var body: some Widget {
        MilYanLiveActivity()
    }
}

/// Giao diện Live Activity: compact/minimal = ảnh bìa nhỏ, expanded =
/// ảnh bìa + tên bài + nghệ sĩ + tiến trình + nút phát/dừng (chỉ hiển thị).
private struct MilYanLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: MilYanActivityAttributes.self) { context in
            HStack(spacing: 12) {
                artwork(context.state.artworkURL, size: 44)
                VStack(alignment: .leading, spacing: 3) {
                    Text(context.state.title)
                        .font(.headline)
                        .lineLimit(1)
                    Text(context.state.artist)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    progress(context.state)
                }
                Spacer(minLength: 4)
                Image(systemName: context.state.isPlaying ? "pause.fill" : "play.fill")
                    .font(.title3)
                    .foregroundStyle(.tint)
            }
            .padding(12)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    artwork(context.state.artworkURL, size: 52)
                }
                DynamicIslandExpandedRegion(.center) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(context.state.title)
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                        Text(context.state.artist)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Image(systemName: context.state.isPlaying ? "pause.fill" : "play.fill")
                        .font(.title3)
                        .foregroundStyle(.tint)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    progress(context.state)
                }
            } compactLeading: {
                artwork(context.state.artworkURL, size: 22)
            } compactTrailing: {
                Image(systemName: context.state.isPlaying ? "waveform" : "pause.fill")
                    .font(.caption.weight(.semibold))
            } minimal: {
                artwork(context.state.artworkURL, size: 18)
            }
        }
    }

    /// Vị trí phát hiện tại: đang phát thì cộng dồn từ `anchor`, dừng thì đứng yên.
    private func position(_ s: MilYanActivityAttributes.ContentState) -> Double {
        let pos = s.isPlaying ? s.elapsed + Date().timeIntervalSince(s.anchor) : s.elapsed
        return min(max(pos, 0), max(s.duration, pos))
    }

    private func mmss(_ seconds: Double) -> String {
        let t = Int(max(0, seconds))
        return String(format: "%d:%02d", t / 60, t % 60)
    }

    @ViewBuilder
    private func progress(_ s: MilYanActivityAttributes.ContentState) -> some View {
        let pos = position(s)
        let remain = max(0, s.duration - pos)
        HStack(spacing: 6) {
            if s.isPlaying, s.duration > 0 {
                // Đếm ngược thời gian còn lại — tự tick mỗi giây trong Live Activity.
                Text(timerInterval: Date()...Date().addingTimeInterval(remain), countsDown: true)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            } else {
                Text(mmss(pos))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            if s.duration > 0 {
                ProgressView(value: min(1, pos / s.duration))
                    .progressViewStyle(.linear)
                    .tint(.secondary)
            }
        }
    }

    @ViewBuilder
    private func artwork(_ urlString: String, size: CGFloat) -> some View {
        AsyncImage(url: URL(string: urlString)) { image in
            image.resizable().aspectRatio(contentMode: .fill)
        } placeholder: {
            ZStack {
                Color.secondary.opacity(0.2)
                Image(systemName: "music.note")
                    .font(.system(size: size * 0.4))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.22, style: .continuous))
    }
}
