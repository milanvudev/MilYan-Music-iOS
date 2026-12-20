import Foundation
import ActivityKit

/// Dynamic Island giờ dùng Now Playing của hệ thống (MPNowPlayingInfoCenter)
/// — iOS tự bay lên khi thoát app, app không cần Live Activity riêng nữa.
/// sync() chỉ còn nhiệm vụ dọn activity cũ sót lại trên island từ các bản
/// trước (chúng render thành ô đen), một lần duy nhất.
enum LiveActivity {
    static func sync(song: Song?, isPlaying: Bool, elapsed: Double, duration: Double) {
        guard #available(iOS 16.2, *) else { return }
        Impl.shared.sweep()
    }
}

@available(iOS 16.2, *)
private final class Impl {
    static let shared = Impl()
    private var swept = false

    /// End toàn bộ Live Activity của app đang sống — không bao giờ tạo mới.
    func sweep() {
        guard !swept else { return }
        swept = true
        for act in Activity<MilYanActivityAttributes>.activities {
            Task { await act.end(nil, dismissalPolicy: .immediate) }
        }
    }
}
