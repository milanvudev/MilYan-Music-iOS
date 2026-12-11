import Foundation

/// Vòng đệm năng lượng âm thanh (RMS theo thời gian phát) — tap âm thanh ghi vào đây
/// mỗi đệm; LyricsAlign đọc ra để tìm điểm năng lượng tăng, neo timing từng từ karaoke
/// vào chỗ giọng hát thật cất lên thay vì chia đều.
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

/// Karaoke chạy theo giọng hát: phát hiện các điểm năng lượng âm thanh tăng (onset —
/// xấp xỉ chỗ giọng hát/cụm nhạc cất lên) rồi cho timing từng từ bám vào đó.
/// Onset lưu theo bài hát (thời gian phát) nên phát lại bài cũ là có ngay.
/// Không căn lại giờ cả dòng — chỉ vị trí từng từ trong dòng.
enum LyricsAlign {
    private static let defaults = UserDefaults.standard
    private static let onsetStoreKey = "lyrics.energyOnsets.v1"
    private static var onsetVersion = 0
    /// Tăng mỗi khi onset của bài đổi — view lời nghe để cấu hình lại ô (karaoke neo onset).
    static func onsetsVersion() -> Int {
        lock.lock(); defer { lock.unlock() }
        return onsetVersion
    }
    private static let lock = NSLock()
    private static var onsetCache: [String: [Double]]?
    private static var onsetStoreLoaded = false
    private static var lastTry: [String: TimeInterval] = [:]

    /// Offset tự động theo bài (giây): so onset năng lượng thật với mốc thời gian lời,
    /// lấy trung vị độ lệch — sửa trường hợp lời (vd TTML) căn theo bản phát hành khác
    /// nên chạy trước/sau giọng hát YouTube. Lưu "lyrics.autoOffset.v1".
    private static let autoOffsetKey = "lyrics.autoOffset.v1"
    private static var autoOffsets: [String: Double]?
    private static var autoOffsetsLoaded = false

    private static func storedAutoOffset(_ vid: String) -> Double {
        lock.lock(); defer { lock.unlock() }
        if !autoOffsetsLoaded {
            autoOffsetsLoaded = true
            autoOffsets = defaults.dictionary(forKey: autoOffsetKey) as? [String: Double] ?? [:]
        }
        return autoOffsets?[vid] ?? 0
    }

    /// Chỉnh tay trong Cài đặt + offset tự động của bài (nếu đã phân tích được).
    static func totalOffset(for videoId: String?) -> Double {
        guard let vid = videoId else { return AppSettings.lyricOffset }
        return AppSettings.lyricOffset + storedAutoOffset(vid)
    }

    /// Không còn độ lệch riêng từng dòng.
    static func lineShifts(for videoId: String?, count: Int, first: Double, last: Double) -> [Double]? {
        return nil
    }

    /// Onset năng lượng của bài (giây, thời gian phát) — nil nếu chưa phân tích đủ.
    static func onsets(for videoId: String?) -> [Double]? {
        guard let vid = videoId else { return nil }
        lock.lock()
        if !onsetStoreLoaded {
            onsetStoreLoaded = true
            onsetCache = defaults.dictionary(forKey: onsetStoreKey) as? [String: [Double]] ?? [:]
        }
        let v = onsetCache?[vid]
        lock.unlock()
        return v
    }

    /// Lưu đỉnh năng lượng tăng — ứng viên "giọng hát cất lên" để neo karaoke.
    private static func storeOnsets(_ videoId: String, onsets: [Double]) {
        guard onsets.count >= 10 else { return }
        // Bài rất dài có thể sinh hàng nghìn đỉnh — lấy mẫu thưa để UserDefaults không phình.
        let arr = onsets.count > 2500
            ? (0..<2500).map { onsets[$0 * onsets.count / 2500] }
            : onsets
        lock.lock()
        if !onsetStoreLoaded {
            onsetStoreLoaded = true
            onsetCache = defaults.dictionary(forKey: onsetStoreKey) as? [String: [Double]] ?? [:]
        }
        let old = onsetCache?[videoId] ?? []
        // Gộp với danh sách cũ thay vì ghi đè: seek làm envelope chỉ còn đoạn sau seek,
        // ghi đè sẽ làm mất onset của phần đầu bài.
        var merged = old
        merged.append(contentsOf: arr)
        merged.sort()
        var deduped: [Double] = []
        deduped.reserveCapacity(merged.count)
        for t in merged where deduped.last.map({ abs($0 - t) > 0.08 }) ?? true {
            deduped.append(t)
        }
        if deduped.count > 2500 {
            deduped = (0..<2500).map { deduped[$0 * deduped.count / 2500] }
        }
        onsetCache?[videoId] = deduped
        // Chỉ ghi đĩa + báo view khi danh sách tăng đủ nhiều — bài đang hát thì onset
        // mọc dần ở đuôi, ghi mỗi 8 giây sẽ làm view lời reloadData liên tục.
        let added = deduped.count - old.count
        guard old.isEmpty || added >= max(8, old.count / 12) else { lock.unlock(); return }
        var map = defaults.dictionary(forKey: onsetStoreKey) as? [String: [Double]] ?? [:]
        map[videoId] = deduped
        defaults.set(map, forKey: onsetStoreKey)
        onsetVersion += 1
        lock.unlock()
    }

    /// Trích đỉnh "năng lượng tăng" từ envelope (đệm ~23ms): độ tăng RMS so với nền
    /// cục bộ ~1 giây, chia cho nền đó — giọng hát nhỏ trong đoạn nhạc cụ lớn vẫn
    /// được ghi nhận (bản cũ so tuyệt đối nên đoạn ồn bỏ sót gần hết onset của giọng,
    /// còn đoạn trầm thì bắt cả tiếng trống). Giữ cực đại vượt 30% đỉnh, cách ≥0.15s.
    static func energyOnsetTimes(_ env: [(t: Double, rms: Float)]) -> [Double] {
        guard env.count > 200 else { return [] }
        let win = 43   // ~1 giây ở nhịp ~23ms/đệm
        var base = [Float](repeating: 0, count: env.count)
        var acc: Float = 0
        for i in 0..<env.count {
            acc += env[i].rms
            if i >= win { acc -= env[i - win].rms }
            base[i] = acc / Float(min(i + 1, win))
        }
        var d = [Float](repeating: 0, count: env.count)
        var peak: Float = 0
        for i in 2..<env.count {
            // Tăng so với 2 đệm trước, nhưng không tính phần đã nằm trong nền nhạc.
            let rise = env[i].rms - max(env[i - 2].rms, base[i - 2] * 0.9)
            d[i] = max(0, rise) / (base[i] + 0.02)
            peak = max(peak, d[i])
        }
        guard peak > 0.08 else { return [] }
        var s = [Float](repeating: 0, count: env.count)
        for i in 1..<env.count - 1 { s[i] = (d[i - 1] + d[i] * 2 + d[i + 1]) * 0.25 }
        let thr = peak * 0.3
        var out: [Double] = []
        var lastT = -1.0
        for i in 1..<env.count - 1 where s[i] > thr && s[i] >= s[i - 1] && s[i] >= s[i + 1] {
            if env[i].t - lastT > 0.15 { out.append(env[i].t); lastT = env[i].t }
        }
        return out
    }

    /// Gọi mỗi khung hình khi màn lời đang hiện. Cứ ~8 giây tính lại danh sách onset
    /// từ envelope hiện có (bài đang hát dần thì onset phủ dần cả bài) rồi lưu cho bài đó.
    /// Phân tích chạy trên luồng nền, rẻ (vài chục nghìn mẫu).
    static func maybeAnalyze() {
        guard let vid = PlayerEngine.shared.currentSong?.videoId,
              PlayerEngine.shared.isPlaying else { return }
        let covered = AudioEnergy.shared.coveredSeconds
        guard covered > 12 else { return }
        let now = Date().timeIntervalSince1970
        let last = lastTry[vid] ?? 0
        guard now - last > 8 else { return }
        lock.lock(); lastTry[vid] = now; lock.unlock()
        let env = AudioEnergy.shared.envelope()
        guard env.count > 400 else { return }
        DispatchQueue.global(qos: .userInitiated).async {
            storeOnsets(vid, onsets: energyOnsetTimes(env))
            autoAlign(vid)
        }
    }

    /// Sau khi có đủ onset, ước lượng offset toàn cục của bài rồi lưu. Chạy lại mỗi
    /// ~8s trong lúc phát — onset mọc dần nên ước lượng càng lúc càng chuẩn; chỉ ghi
    /// đĩa khi giá trị đổi đủ lớn.
    private static func autoAlign(_ vid: String) {
        let onsets = onsets(for: vid) ?? []
        guard onsets.count >= 30,
              let r = LyricsService.shared.cached(vid), r.synced.count >= 15 else { return }
        let times = r.synced.map { $0.time }
        guard let delta = estimateOffset(lyricTimes: times, onsets: onsets) else { return }
        guard abs(delta - storedAutoOffset(vid)) > 0.05 else { return }
        lock.lock()
        if !autoOffsetsLoaded {
            autoOffsetsLoaded = true
            autoOffsets = defaults.dictionary(forKey: autoOffsetKey) as? [String: Double] ?? [:]
        }
        autoOffsets?[vid] = delta
        var map = defaults.dictionary(forKey: autoOffsetKey) as? [String: Double] ?? [:]
        map[vid] = delta
        defaults.set(map, forKey: autoOffsetKey)
        lock.unlock()
    }

    /// Tìm offset δ (giây cộng vào giờ phát để khớp lời) sao cho nhiều mốc dòng lời
    /// nhất rơi trúng onset năng lượng. Quét δ ∈ [-12, +12] bước 0.1s rồi tinh chỉnh
    /// bằng trung vị residual — robust trước onset giả (trống, hiệu ứng).
    /// offset = lyricTime − audioOnset: lời sớm hơn giọng (TTML lệch bản) → offset âm
    /// → display trễ lại đúng chỗ hát.
    static func estimateOffset(lyricTimes: [Double], onsets: [Double]) -> Double? {
        let ons = onsets.sorted()
        guard ons.count >= 20 else { return nil }
        // Chỉ xét dòng lời nằm trong vùng audio đã phân tích được.
        let coveredEnd = ons.last! + 2
        let lines = lyricTimes.filter { $0 >= 0 && $0 <= coveredEnd }.sorted()
        guard lines.count >= 12 else { return nil }

        func nearest(_ target: Double, tol: Double) -> Double? {
            var lo = 0, hi = ons.count - 1, best: Double? = nil, bestD = tol
            while lo <= hi {
                let mid = (lo + hi) / 2
                let d = abs(ons[mid] - target)
                if d < bestD { bestD = d; best = ons[mid] }
                if ons[mid] < target { lo = mid + 1 } else { hi = mid - 1 }
            }
            return best
        }

        func score(_ delta: Double, tol: Double) -> Int {
            var n = 0
            // Ứng viên onset cho dòng t khi offset = delta là t − delta.
            for t in lines where nearest(t - delta, tol: tol) != nil { n += 1 }
            return n
        }

        // Điểm ở offset = 0: nếu lời đã khớp sẵn thì mọi δ khác chỉ ngang/hơn chút
        // (onset trống dày đặc khớp lung tung) — chỉ nhận offset khi thắng rõ.
        let zeroScore = score(0, tol: 0.25)
        var bestDelta = 0.0, bestScore = zeroScore
        // Quét ±30s: bản lời của video khác (live/extended) có thể lệch intro hàng chục giây.
        var d = -30.0
        while d <= 30.001 {
            let s = score(d, tol: 0.25)
            if s > bestScore { bestScore = s; bestDelta = d }
            d += 0.1
        }
        guard bestScore >= max(8, Int(Double(lines.count) * 0.3)),
              bestScore > zeroScore + max(4, lines.count / 6) else { return 0 }

        var res: [Double] = []
        for t in lines {
            if let o = nearest(t - bestDelta, tol: 0.3) { res.append(t - o) }
        }
        guard res.count >= 8 else { return 0 }
        res.sort()
        let delta = res[res.count / 2]
        // Offset nhỏ hơn ~0.4s không đáng dịch (rung động onset ±0.3s) — trả 0 cho sạch.
        return abs(delta) < 0.4 ? 0 : delta
    }
}
