import Foundation

/// Vòng đệm năng lượng âm thanh (RMS theo thời gian phát) — nuôi tính năng tự căn giờ lời,
/// không cần AI. Tap âm thanh ghi vào đây mỗi đệm; LyricsAlign đọc ra để khớp điểm
/// bắt đầu câu hát với chỗ năng lượng tăng.
final class AudioEnergy {
    static let shared = AudioEnergy()
    private let lock = NSLock()
    private var sampleRate: Double = 44100
    private var framesTotal: Double = 0
    private var baseFrame: Double = 0
    private var basePosition: Double = 0
    private var buf: [(t: Double, rms: Float)] = []
    private let maxSamples = 40000   // ~15 phút ở nhịp ~23 ms/đệm

    func prepare(sampleRate: Double) {
        lock.lock(); self.sampleRate = max(1, sampleRate); lock.unlock()
    }

    /// Gọi trên luồng âm thanh cho mỗi đệm: cộng dồn frame, ghi RMS tại mốc thời gian phát.
    func record(rms: Float, frames: Int) {
        lock.lock(); defer { lock.unlock() }
        framesTotal += Double(frames)
        let t = basePosition + (framesTotal - baseFrame) / sampleRate
        buf.append((t, rms))
        // Cắt theo cụm 1000 mẫu: removeFirst từng phần tử sẽ là O(n) mỗi đệm trên luồng realtime.
        if buf.count > maxSamples + 1000 { buf.removeFirst(1000) }
    }

    /// Đánh dấu vị trí phát hiện tại làm mốc của bài; xoá dữ liệu bài trước.
    func anchor(position: Double) {
        lock.lock()
        baseFrame = framesTotal
        basePosition = max(0, position)
        buf.removeAll(keepingCapacity: true)
        lock.unlock()
    }

    /// Số giây đã ghi kể từ mốc anchor (rẻ, gọi mỗi khung hình được).
    var coveredSeconds: Double {
        lock.lock(); defer { lock.unlock() }
        guard let last = buf.last else { return 0 }
        return last.t - basePosition
    }

    /// Toàn bộ (thời gian phát, RMS) đã ghi của bài hiện tại.
    func envelope() -> [(t: Double, rms: Float)] {
        lock.lock(); defer { lock.unlock() }
        return buf
    }
}

/// Tự căn giờ lời theo nhạc: so timestamp các dòng lời với điểm năng lượng âm thanh tăng
/// rồi dịch cả bài cho khớp. Offset học được lưu theo từng bài (UserDefaults) và cộng
/// với mức chỉnh tay toàn cục.
enum LyricsAlign {
    private static let defaults = UserDefaults.standard
    private static let storeKey = "lyrics.autoOffset.v1"
    private static let lock = NSLock()
    private static var pending: (song: Song, lines: [LyricLine])?
    private static var analyzed: Set<String> = []

    private static func store() -> [String: Double] {
        return defaults.dictionary(forKey: storeKey) as? [String: Double] ?? [:]
    }

    /// Offset tự học đã lưu của bài (giây; dương = lời chạy sớm, cần chậm lại).
    static func storedOffset(for videoId: String) -> Double {
        return store()[videoId] ?? 0
    }

    private static func hasStored(_ videoId: String) -> Bool {
        return store()[videoId] != nil
    }

    /// Offset tổng áp cho view lời: chỉnh tay toàn cục + offset tự học của bài.
    static func totalOffset(for videoId: String?) -> Double {
        return AppSettings.lyricOffset + (videoId.map { storedOffset(for: $0) } ?? 0)
    }

    /// Ghi nhận bản lời đồng bộ để lát nữa phân tích khi đã đủ dữ liệu âm thanh.
    /// Gọi từ luồng nền của LyricsService.
    static func queue(song: Song, lines: [LyricLine]) {
        guard !lines.isEmpty, !hasStored(song.videoId) else { return }
        lock.lock(); pending = (song, lines); lock.unlock()
    }

    /// Gọi mỗi khung hình khi màn lời đang hiện: đủ ~30 giây âm thanh thì phân tích một lần.
    static func maybeAnalyze() {
        lock.lock()
        let p = pending
        lock.unlock()
        guard let p = p, !analyzed.contains(p.song.videoId),
              AudioEnergy.shared.coveredSeconds > 30 else { return }
        lock.lock()
        analyzed.insert(p.song.videoId)
        pending = nil
        lock.unlock()
        let env = AudioEnergy.shared.envelope()
        DispatchQueue.global(qos: .userInitiated).async {
            guard let offset = analyze(lines: p.lines, env: env) else { return }
            var map = store()
            map[p.song.videoId] = offset
            defaults.set(map, forKey: storeKey)
        }
    }

    /// Tìm độ lệch δ (giây) khiến các điểm bắt đầu câu hát rơi đúng vào chỗ năng lượng tăng.
    /// Trả nil nếu khớp không đủ tin cậy — giữ nguyên timing gốc.
    static func analyze(lines: [LyricLine], env: [(t: Double, rms: Float)]) -> Double? {
        guard env.count > 800, let envStart = env.first?.t, let envEnd = env.last?.t,
              envEnd - envStart > 20 else { return nil }

        // Độ mạnh "onset": mức tăng năng lượng so với đệm trước, làm mượt 3 đệm.
        var onset = [Float](repeating: 0, count: env.count)
        for i in 1..<env.count { onset[i] = max(0, env[i].rms - env[i - 1].rms) }
        for i in 1..<onset.count - 1 { onset[i] = (onset[i - 1] + onset[i] * 2 + onset[i + 1]) * 0.25 }

        // Giá trị onset tại thời điểm tuỳ ý (nội suy tuyến tính).
        func onsetAt(_ t: Double) -> Double {
            var lo = 0, hi = env.count - 1
            while lo + 1 < hi {
                let m = (lo + hi) / 2
                if env[m].t < t { lo = m } else { hi = m }
            }
            let a = env[lo], b = env[hi]
            let f = b.t > a.t ? (t - a.t) / (b.t - a.t) : 0
            return Double(onset[lo]) * (1 - f) + Double(onset[hi]) * f
        }

        // Chỉ chấm các dòng có timestamp nằm trong đoạn âm thanh đã thu.
        let usable = lines.filter { $0.time >= envStart - 12 && $0.time <= envEnd + 12 }
        guard usable.count >= 15 else { return nil }

        func score(_ offset: Double) -> Double {
            var s = 0.0
            for line in usable {
                let p = line.time + offset
                if p >= envStart && p <= envEnd { s += onsetAt(p) }
            }
            return s / Double(usable.count)
        }

        // Quét thô ±12 giây bước 0.2 giây, rồi tinh chỉnh ±0.25 giây bước 0.02 giây.
        var best = 0.0, bestScore = score(0)
        var o = -12.0
        while o <= 12.0 {
            let s = score(o)
            if s > bestScore { bestScore = s; best = o }
            o += 0.2
        }
        var fine = best - 0.25
        while fine <= best + 0.25 {
            let s = score(fine)
            if s > bestScore { bestScore = s; best = fine }
            fine += 0.02
        }
        let base = score(0)
        // Chỉ chấp nhận khi khớp rõ hơn timing gốc ít nhất ~8% và lệch đủ lớn.
        guard bestScore > base * 1.08 + 1e-5, abs(best) > 0.08 else { return nil }
        return (best * 100).rounded() / 100
    }
}
