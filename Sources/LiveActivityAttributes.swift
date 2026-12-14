import Foundation
import ActivityKit

/// Thuộc tính Live Activity — file này được compile vào CẢ app lẫn widget
/// extension (widget/Sources build script trỏ về đây), nên không được dùng
/// kiểu dữ liệu riêng của app (Song, StreamInfo...).
@available(iOS 16.2, *)
struct MilYanActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var title: String
        var artist: String
        var artworkURL: String
        /// true = đang phát, widget tự cộng dồn từ `anchor` để thanh tiến trình chạy mượt.
        var isPlaying: Bool
        /// Vị trí phát (giây) tại thời điểm `anchor`.
        var elapsed: Double
        /// Tổng độ dài (giây), 0 nếu chưa rõ.
        var duration: Double
        /// Thời điểm `elapsed` được chụp — widget tính vị trí hiện tại từ đây.
        var anchor: Date
    }
}
