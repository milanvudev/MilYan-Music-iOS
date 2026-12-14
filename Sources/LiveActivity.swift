import Foundation
import ActivityKit

/// Live Activity (Dynamic Island) cho bài đang phát — iOS 16.1+.
/// Khác Now Playing của hệ thống (chỉ hiện khi app ở nền), Live Activity hiện
/// cả khi đang mở app → island cập nhật ngay khi bấm phát.
/// Mọi thứ bên trong Impl đều @available(iOS 16.1); sync() tự no-op trên máy cũ.
enum LiveActivity {
    static func sync(song: Song?, isPlaying: Bool, elapsed: Double, duration: Double) {
        guard #available(iOS 16.1, *) else { return }
        Impl.shared.sync(song: song, isPlaying: isPlaying, elapsed: elapsed, duration: duration)
    }
}

@available(iOS 16.1, *)
private final class Impl {
    static let shared = Impl()
    private init() {}

    private var activity: Activity<MilYanActivityAttributes>?

    func sync(song: Song?, isPlaying: Bool, elapsed: Double, duration: Double) {
        // Người dùng tắt Live Activities trong Cài đặt → dọn và thôi.
        // (ActivityAuthorizationInfo chỉ có từ iOS 16.2; 16.1 luôn coi như bật.)
        if #available(iOS 16.2, *), !ActivityAuthorizationInfo().areActivitiesEnabled {
            if activity != nil { end(); activity = nil }
            return
        }
        guard let song = song else {
            end()
            activity = nil
            return
        }
        let state = MilYanActivityAttributes.ContentState(
            title: song.title,
            artist: song.artist,
            artworkURL: song.thumbnailURL?.absoluteString ?? "",
            isPlaying: isPlaying,
            elapsed: elapsed,
            duration: duration,
            anchor: Date())
        if activity == nil {
            activity = try? Activity.request(
                attributes: MilYanActivityAttributes(),
                content: ActivityContent(state: state, staleDate: nil),
                pushType: nil)
        } else {
            let act = activity
            Task { await act?.update(ActivityContent(state: state, staleDate: nil)) }
        }
    }

    private func end() {
        let act = activity
        Task { await act?.end(nil, dismissalPolicy: .immediate) }
    }
}
