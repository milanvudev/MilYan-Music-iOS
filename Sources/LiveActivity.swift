import Foundation
import UIKit
import ActivityKit

/// Live Activity (Dynamic Island) cho bài đang phát — iOS 16.2+.
/// Chỉ hiện khi app đã ra nền: đang mở app thì island trống trơn.
/// Mọi thứ bên trong Impl đều @available(iOS 16.2); sync() tự no-op trên máy cũ.
enum LiveActivity {
    static func sync(song: Song?, isPlaying: Bool, elapsed: Double, duration: Double) {
        guard #available(iOS 16.2, *) else { return }
        Impl.shared.sync(song: song, isPlaying: isPlaying, elapsed: elapsed, duration: duration)
    }
}

@available(iOS 16.2, *)
private final class Impl {
    static let shared = Impl()

    private init() {
        let nc = NotificationCenter.default
        nc.addObserver(self, selector: #selector(didEnterBackground),
                       name: UIApplication.didEnterBackgroundNotification, object: nil)
        nc.addObserver(self, selector: #selector(willEnterForeground),
                       name: UIApplication.willEnterForegroundNotification, object: nil)
    }

    private var activity: Activity<MilYanActivityAttributes>?
    /// true = app đang mở (foreground) → island không hiện gì.
    private var inForeground = true
    /// State phát gần nhất — replay khi app vừa ra nền.
    private var lastSong: Song?
    private var lastIsPlaying = false
    private var lastElapsed = 0.0
    private var lastDuration = 0.0

    @objc private func didEnterBackground() {
        inForeground = false
        guard let song = lastSong else { return }
        apply(song: song, isPlaying: lastIsPlaying,
              elapsed: lastElapsed, duration: lastDuration)
    }

    @objc private func willEnterForeground() {
        inForeground = true
        end()
        activity = nil
    }

    func sync(song: Song?, isPlaying: Bool, elapsed: Double, duration: Double) {
        // Người dùng tắt Live Activities trong Cài đặt → dọn và thôi.
        guard ActivityAuthorizationInfo().areActivitiesEnabled else {
            lastSong = nil
            if activity != nil { end(); activity = nil }
            return
        }
        lastSong = song
        lastIsPlaying = isPlaying
        lastElapsed = elapsed
        lastDuration = duration
        guard let song = song else {
            end()
            activity = nil
            return
        }
        // Đang mở app → không hiện Live Activity. Quét luôn activity "xác
        // sống" sót lại từ phiên trước (app kill lúc đang phát) → end hết.
        guard !inForeground else {
            if activity != nil { end(); activity = nil }
            for act in Activity<MilYanActivityAttributes>.activities {
                Task { await act.end(nil, dismissalPolicy: .immediate) }
            }
            return
        }
        apply(song: song, isPlaying: isPlaying, elapsed: elapsed, duration: duration)
    }

    private func apply(song: Song, isPlaying: Bool, elapsed: Double, duration: Double) {
        let state = MilYanActivityAttributes.ContentState(
            title: song.title,
            artist: song.artist,
            artworkURL: song.thumbnailURL?.absoluteString ?? "",
            isPlaying: isPlaying,
            elapsed: elapsed,
            duration: duration,
            anchor: Date())
        // Activity cũ còn sống (app bị kill lúc đang phát thì Live Activity
        // vẫn tồn tại trên island) → nhận lại thay vì tạo cái thứ hai chồng
        // lên; phần dư end ngay để island chỉ còn 1 layer.
        if activity == nil {
            let existing = Activity<MilYanActivityAttributes>.activities
            activity = existing.first
            for extra in existing.dropFirst() {
                Task { await extra.end(nil, dismissalPolicy: .immediate) }
            }
        }
        // Activity tham chiếu đã bị hệ thống kết thúc → tạo mới.
        if let act = activity, act.activityState == .ended || act.activityState == .dismissed {
            activity = nil
        }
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
