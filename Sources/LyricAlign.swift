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
/// rồi dịch cả bài (và từng dòng) cho khớp. Chạy 2 lượt: sớm (~30 giây) chỉ tìm offset
/// toàn cục để sửa ngay; lượt 2 khi đã phát quá nửa bài thì phân tích toàn bộ và tính
/// thêm độ lệch riêng từng dòng (bắt trường hợp lời bị trôi dần). Offset lưu theo bài.
enum LyricsAlign {
    private static let defaults = UserDefaults.standard
    private static let storeKey = "lyrics.autoOffset.v1"
    private static let shiftStoreKey = "lyrics.lineShift.v1"
    private static let onsetStoreKey = "lyrics.whisperOnsets.v1"
    private static let energyOnsetKey = "lyrics.energyOnsets.v1"
    private static var onsetVersion = 0
    /// Tăng mỗi khi onset của bài đổi — view lời nghe để cấu hình lại ô (karaoke neo onset).
    static func onsetsVersion() -> Int {
        lock.lock(); defer { lock.unlock() }
        return onsetVersion
    }
    private static let lock = NSLock()
    private static var pending: (song: Song, lines: [LyricLine])?
    private static var done: Set<String> = []
    private static var analyzing = false
    private static var lastTry: [String: TimeInterval] = [:]
    private static var shiftCache: [String: (times: [Double], shifts: [Double])] = [:]
    private static var shiftStoreLoaded = false
    private static var onsetCache: [String: [Double]]?
    private static var onsetStoreLoaded = false
    private static let whisperDoneKey = "lyrics.whisperDone.v1"
    private static var whisperDoneSet: Set<String>?

    /// Bài đã được Whisper căn (tín hiệu giọng hát đáng tin hơn năng lượng) → bỏ qua phân tích năng lượng.
    static func isWhisperDone(_ videoId: String) -> Bool {
        lock.lock(); defer { lock.unlock() }
        if whisperDoneSet == nil {
            let d = defaults.dictionary(forKey: whisperDoneKey) as? [String: Bool] ?? [:]
            whisperDoneSet = Set(d.keys)
        }
        return whisperDoneSet?.contains(videoId) ?? false
    }

    /// Ghi kết quả căn chỉnh từ Whisper — thay thế kết quả energy, đánh dấu xong cả 2 lượt.
    static func storeWhisper(_ videoId: String, lines: [LyricLine], _ result: Alignment) {
        var map = offsetStore()
        map[videoId] = result.global
        defaults.set(map, forKey: storeKey)
        var smap = defaults.dictionary(forKey: shiftStoreKey) as? [String: [String: Any]] ?? [:]
        smap[videoId] = ["t": lines.map { $0.time }, "s": result.shifts]
        defaults.set(smap, forKey: shiftStoreKey)
        var wmap = defaults.dictionary(forKey: whisperDoneKey) as? [String: Bool] ?? [:]
        wmap[videoId] = true
        defaults.set(wmap, forKey: whisperDoneKey)
        lock.lock()
        shiftCache[videoId] = (lines.map { $0.time }, result.shifts)
        whisperDoneSet?.insert(videoId)
        lock.unlock()
        DispatchQueue.main.async { Toast.show(L("Đã căn giờ lời bằng AI (Whisper)")) }
    }

    /// Lưu mốc bắt đầu từ/cụm do Whisper nghe được (thời gian bài hát) — dùng để neo
    /// timing từng từ cho karaoke ở những bài nguồn lời không có word-timing.
    static func storeOnsets(_ videoId: String, onsets: [Double]) {
        lock.lock()
        if onsetCache == nil { onsetCache = [:] }
        onsetCache?[videoId] = onsets
        var map = defaults.dictionary(forKey: onsetStoreKey) as? [String: [Double]] ?? [:]
        map[videoId] = onsets
        defaults.set(map, forKey: onsetStoreKey)
        onsetVersion += 1
        lock.unlock()
    }

    /// Mốc từ Whisper của bài (giây, thời gian bài hát), nil nếu chưa từng được AI căn.
    static func whisperOnsets(for videoId: String?) -> [Double]? {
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

    /// Onset năng lượng âm thanh của bài (giây, thời gian phát) — fallback khi không có Whisper.
    private static var energyOnsetCache: [String: [Double]]?
    private static var energyOnsetLoaded = false

    static func energyOnsets(for videoId: String?) -> [Double]? {
        guard let vid = videoId else { return nil }
        lock.lock()
        if !energyOnsetLoaded {
            energyOnsetLoaded = true
            energyOnsetCache = defaults.dictionary(forKey: energyOnsetKey) as? [String: [Double]] ?? [:]
        }
        let v = energyOnsetCache?[vid]
        lock.unlock()
        return v
    }

    /// Onset tốt nhất hiện có cho bài: Whisper (giọng hát thật) trước, năng lượng sau.
    static func onsets(for videoId: String?) -> [Double]? {
        if let w = whisperOnsets(for: videoId), !w.isEmpty { return w }
        return energyOnsets(for: videoId)
    }

    /// Lưu đỉnh năng lượng tăng từ envelope — ứng viên "giọng hát cất lên" để neo karaoke.
    static func storeEnergyOnsets(_ videoId: String, onsets: [Double]) {
        guard onsets.count >= 10 else { return }
        // Bài rất dài có thể sinh hàng nghìn đỉnh — lấy mẫu thưa để UserDefaults không phình.
        let arr = onsets.count > 2500
            ? (0..<2500).map { onsets[$0 * onsets.count / 2500] }
            : onsets
        lock.lock()
        if energyOnsetCache == nil { energyOnsetCache = [:] }
        energyOnsetCache?[videoId] = arr
        var map = defaults.dictionary(forKey: energyOnsetKey) as? [String: [Double]] ?? [:]
        map[videoId] = arr
        defaults.set(map, forKey: energyOnsetKey)
        onsetVersion += 1
        lock.unlock()
    }

    /// Trích đỉnh "năng lượng tăng" từ envelope (đệm ~23ms): mức tăng RMS so với 2 đệm
    /// trước, làm mượt, giữ các cực đại vượt 30% đỉnh toàn cục, cách nhau tối thiểu 0.15s.
    static func energyOnsetTimes(_ env: [(t: Double, rms: Float)]) -> [Double] {
        guard env.count > 200 else { return [] }
        var d = [Float](repeating: 0, count: env.count)
        var peak: Float = 0
        for i in 2..<env.count {
            d[i] = max(0, env[i].rms - env[i - 2].rms)
            peak = max(peak, d[i])
        }
        guard peak > 0.001 else { return [] }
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

    private static func offsetStore() -> [String: Double] {
        return defaults.dictionary(forKey: storeKey) as? [String: Double] ?? [:]
    }

    /// Offset tự học đã lưu của bài (giây; dương = lời chạy sớm, cần chậm lại).
    static func storedOffset(for videoId: String) -> Double {
        return offsetStore()[videoId] ?? 0
    }

    private static func hasStored(_ videoId: String) -> Bool {
        return offsetStore()[videoId] != nil
    }

    /// Offset tổng áp cho view lời: chỉnh tay toàn cục + offset tự học của bài.
    static func totalOffset(for videoId: String?) -> Double {
        return AppSettings.lyricOffset + (videoId.map { storedOffset(for: $0) } ?? 0)
    }

    /// Độ lệch riêng của từng dòng so với offset toàn cục (giây), đã được làm mượt.
    /// Trả nil nếu dữ liệu không khớp bản lời đang hiển thị (khác số dòng/khác mốc giờ).
    static func lineShifts(for videoId: String?, count: Int, first: Double, last: Double) -> [Double]? {
        guard let vid = videoId else { return nil }
        lock.lock()
        if !shiftStoreLoaded {
            shiftStoreLoaded = true
            if let smap = defaults.dictionary(forKey: shiftStoreKey) as? [String: [String: Any]] {
                for (key, value) in smap {
                    if let t = value["t"] as? [Double], let s = value["s"] as? [Double] {
                        shiftCache[key] = (t, s)
                    }
                }
            }
        }
        let entry = shiftCache[vid]
        lock.unlock()
        guard let e = entry, e.shifts.count == count, count > 0,
              abs((e.times.first ?? 0) - first) < 0.6,
              abs((e.times.last ?? 0) - last) < 0.6 else { return nil }
        return e.shifts
    }

    /// Ghi nhận bản lời đồng bộ để lát nữa phân tích khi đã đủ dữ liệu âm thanh.
    /// Gọi từ luồng nền của LyricsService.
    static func queue(song: Song, lines: [LyricLine]) {
        guard !lines.isEmpty, !hasStored(song.videoId) else { return }
        lock.lock(); pending = (song, lines); lock.unlock()
    }

    /// Gọi mỗi khung hình khi màn lời đang hiện.
    /// Lượt 1: đủ ~30 giây → chỉ offset toàn cục. Lượt 2: đã phát quá nửa bài → offset
    /// toàn cục tinh chỉnh + độ lệch từng dòng. Phân tích chạy trên luồng nền.
    static func maybeAnalyze() {
        lock.lock()
        let p = pending
        let busy = analyzing
        lock.unlock()
        guard let p = p, !busy else { return }
        let vid = p.song.videoId
        // Whisper (nếu có key) chạy độc lập mỗi khung hình — nó tự kiểm tra đủ audio + key.
        WhisperAlign.maybeRun(song: p.song, lines: p.lines)
        guard !isWhisperDone(vid) else { return }
        let covered = AudioEnergy.shared.coveredSeconds
        let duration = PlayerEngine.shared.duration
        let wantSecond = duration > 0 ? covered > max(90, duration * 0.55) : covered > 150
        lock.lock()
        let didFirst = done.contains(vid + "#1")
        let didSecond = done.contains(vid + "#2")
        let last = lastTry[vid] ?? 0
        lock.unlock()
        guard covered > 30, !didFirst || (!didSecond && wantSecond) else { return }
        // Phân tích thất bại (chưa đủ câu hát trong vùng đã thu) sẽ được thử lại — tiết chế 5 giây/lần.
        let now = Date().timeIntervalSince1970
        guard now - last > 5 else { return }
        let secondPass = didFirst
        lock.lock()
        lastTry[vid] = now
        analyzing = true
        done.insert(vid + (secondPass ? "#2" : "#1"))
        if secondPass { pending = nil }
        lock.unlock()
        let env = AudioEnergy.shared.envelope()
        let lines = p.lines
        DispatchQueue.global(qos: .userInitiated).async {
            defer { lock.lock(); analyzing = false; lock.unlock() }
            // Onset năng lượng lưu kể cả khi phân tích offset thất bại — karaoke từng từ
            // vẫn neo được vào chỗ năng lượng tăng, không cần offset toàn cục.
            storeEnergyOnsets(vid, onsets: energyOnsetTimes(env))
            guard let result = analyze(lines: lines, env: env) else {
                // Lượt 1 thất bại: mở lại cờ để thử lại khi có thêm dữ liệu âm thanh.
                if !secondPass {
                    lock.lock(); done.remove(vid + "#1"); lock.unlock()
                }
                return
            }
            // Whisper về trước trong lúc đang phân tích → kết quả của nó chuẩn hơn, không ghi đè.
            guard !isWhisperDone(vid) else { return }
            var map = offsetStore()
            map[vid] = result.global
            defaults.set(map, forKey: storeKey)
            guard secondPass else { return }
            var smap = defaults.dictionary(forKey: shiftStoreKey) as? [String: [String: Any]] ?? [:]
            smap[vid] = ["t": lines.map { $0.time }, "s": result.shifts]
            defaults.set(smap, forKey: shiftStoreKey)
            lock.lock()
            shiftCache[vid] = (lines.map { $0.time }, result.shifts)
            lock.unlock()
        }
    }

    /// Kết quả phân tích: offset toàn cục + độ lệch riêng từng dòng (so với offset toàn cục).
    struct Alignment {
        var global: Double
        var shifts: [Double]
    }

    /// Tìm độ lệch δ (giây) khiến các điểm bắt đầu câu hát rơi đúng vào chỗ năng lượng tăng,
    /// rồi tinh chỉnh từng dòng trong ±3 giây để bắt lỗi trôi dần. Trả nil nếu offset
    /// toàn cục không đủ tin cậy — giữ nguyên timing gốc.
    static func analyze(lines: [LyricLine], env: [(t: Double, rms: Float)]) -> Alignment? {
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
        best = (best * 100).rounded() / 100

        // Từng dòng: tìm offset riêng trong ±3 giây quanh offset toàn cục. Điểm bắt đầu
        // câu hát có thể trễ hơn timestamp một chút nên chấm tổng onset trong cửa sổ
        // -0.15…+0.45 giây quanh vị trí dự kiến.
        func windowScore(_ t: Double) -> Double {
            var s = 0.0
            var p = t - 0.15
            while p <= t + 0.45 { s += onsetAt(p); p += 0.1 }
            return s
        }
        var raw = [Double](repeating: best, count: lines.count)
        for (i, line) in lines.enumerated() {
            guard line.time >= envStart - 3 && line.time <= envEnd + 3 else { continue }
            var bi = best, bs = -1.0
            var cand = best - 3.0
            while cand <= best + 3.0 {
                let s = windowScore(line.time + cand)
                if s > bs { bs = s; bi = cand }
                cand += 0.1
            }
            raw[i] = bi
        }
        // Làm mượt trung vị 3 dòng rồi kẹp trong ±2.5 giây quanh offset toàn cục —
        // tránh một điểm bắt nhầm onset (trống, vỗ tay) kéo lệch cả cụm.
        var shifts = [Double](repeating: 0, count: lines.count)
        for i in 0..<lines.count {
            let a = raw[max(0, i - 1)], b = raw[i], c = raw[min(lines.count - 1, i + 1)]
            let m = [a, b, c].sorted()[1]
            shifts[i] = min(2.5, max(-2.5, m - best))
        }
        return Alignment(global: best, shifts: shifts)
    }
}
