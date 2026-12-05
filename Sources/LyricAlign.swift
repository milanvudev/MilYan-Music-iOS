import Foundation

/// Chỉnh giờ lời: chỉ offset thủ công đồng đều (Cài đặt ▸ Chỉnh thời gian lời).
/// Không còn tự căn giờ bằng năng lượng âm thanh hay Whisper.
enum LyricsAlign {
    /// Tổng offset áp cho mọi dòng: chỉ mức chỉnh tay trong Cài đặt.
    static func totalOffset(for videoId: String?) -> Double {
        return AppSettings.lyricOffset
    }

    /// Không còn độ lệch riêng từng dòng.
    static func lineShifts(for videoId: String?, count: Int, first: Double, last: Double) -> [Double]? {
        return nil
    }

    /// Không còn mốc từ Whisper/năng lượng — timing từng từ chia đều trong câu.
    static func onsets(for videoId: String?) -> [Double]? {
        return nil
    }

    static func onsetsVersion() -> Int {
        return 0
    }

    static func queue(song: Song, lines: [LyricLine]) {}

    static func maybeAnalyze() {}
}
