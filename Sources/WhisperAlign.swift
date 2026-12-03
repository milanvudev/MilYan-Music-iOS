import Foundation
import AVFoundation

/// Ghi âm thanh đang phát (~3 phút đầu bài) để gửi Whisper căn lời.
/// Tín hiệu "giọng hát cất lên" từ Whisper sạch hơn đo năng lượng vì không lẫn
/// tiếng trống/nhạc cụ. Tap âm thanh nạp vào vòng đệm; chỉ memcpy trên luồng realtime.
final class AudioCapture {
    static let shared = AudioCapture()
    static let maxSeconds = 170.0
    private let lock = NSLock()
    private var ring: UnsafeMutablePointer<Int16>?
    private var capacity = 0
    private var writePos = 0
    private var filled = 0
    private var basePosition = 0.0
    private var sampleRate = 44100.0
    private var capturing = false

    func prepare(sampleRate: Double) {
        lock.lock(); self.sampleRate = max(1, sampleRate); lock.unlock()
    }

    /// Bắt đầu ghi từ vị trí phát hiện tại; xoá dữ liệu bài trước.
    func anchor(position: Double) {
        lock.lock()
        if ring == nil {
            capacity = Int(sampleRate * AudioCapture.maxSeconds) + 4096
            ring = UnsafeMutablePointer<Int16>.allocate(capacity: capacity)
        }
        writePos = 0
        filled = 0
        basePosition = max(0, position)
        capturing = true
        lock.unlock()
    }

    /// Số giây audio đã ghi (rẻ, gọi mỗi khung hình được).
    var capturedSeconds: Double {
        lock.lock(); defer { lock.unlock() }
        return sampleRate > 0 ? Double(filled) / sampleRate : 0
    }

    /// Downmix về mono 16-bit rồi đẩy vào vòng đệm; đầy thì dừng (giữ ~3 phút đầu bài).
    func ingest(_ list: UnsafeMutablePointer<AudioBufferList>, frames: Int, interleaved: Bool, channels: Int) {
        guard frames > 0, channels > 0 else { return }
        lock.lock(); defer { lock.unlock() }
        guard capturing, let ring = ring else { return }
        func push(_ v: Float) {
            let s = max(-1, min(1, v))
            ring[writePos] = Int16(s * 32767)
            writePos += 1
            if writePos >= capacity { writePos = 0 }
            if filled < capacity { filled += 1 }
            if filled >= capacity { capturing = false }
        }
        let buffers = UnsafeMutableAudioBufferListPointer(list)
        if interleaved {
            guard let data = buffers.first?.mData?.assumingMemoryBound(to: Float.self) else { return }
            let stride = max(1, channels)
            for f in 0..<frames {
                var sum: Float = 0
                let i = f * stride
                for c in 0..<channels { sum += data[i + c] }
                push(sum / Float(channels))
            }
        } else {
            var ptrs: [UnsafeMutablePointer<Float>] = []
            for b in buffers { if let d = b.mData { ptrs.append(d.assumingMemoryBound(to: Float.self)) } }
            guard !ptrs.isEmpty else { return }
            let n = min(channels, ptrs.count)
            for f in 0..<frames {
                var sum: Float = 0
                for c in 0..<n { sum += ptrs[c][f] }
                push(sum / Float(n))
            }
        }
    }

    struct Snapshot {
        var pcm: [Int16]
        var sampleRate: Double
        var basePosition: Double
    }

    /// Bản sao PCM theo đúng thứ tự thời gian (bài hát hiện tại).
    func snapshot() -> Snapshot? {
        lock.lock(); defer { lock.unlock() }
        guard let ring = ring, filled > Int(sampleRate * 30) else { return nil }
        var out = [Int16](repeating: 0, count: filled)
        var s = writePos - filled
        if s < 0 { s += capacity }
        for i in 0..<filled { out[i] = ring[(s + i) % capacity] }
        return Snapshot(pcm: out, sampleRate: sampleRate, basePosition: basePosition)
    }
}

/// Căn lời bằng Whisper (Groq API): gửi ~3 phút audio đầu bài, nhận mốc thời gian
/// từng từ/cụm mà model nghe được → căn timestamp lời theo đúng chỗ giọng hát cất lên.
/// Cần API key miễn phí từ console.groq.com, nhập ở Cài đặt ▸ Nguồn nâng cao.
enum WhisperAlign {
    private static let defaults = UserDefaults.standard
    static let keyName = "whisper.groqKey"
    private static let lock = NSLock()
    private static var running = false
    private static var sent: Set<String> = []
    private static var fails: [String: Int] = [:]
    private static var lastFail: [String: TimeInterval] = [:]

    static var apiKey: String {
        let custom = (defaults.string(forKey: keyName) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return custom.isEmpty ? BundledSecrets.groqAPIKey : custom
    }

    /// Gọi mỗi khung hình từ LyricsAlign.maybeAnalyze khi đang có lời đồng bộ.
    static func maybeRun(song: Song, lines: [LyricLine]) {
        guard !apiKey.isEmpty, !lines.isEmpty else { return }
        lock.lock()
        if running || sent.contains(song.videoId) { lock.unlock(); return }
        let nf = fails[song.videoId] ?? 0
        let lf = lastFail[song.videoId] ?? 0
        lock.unlock()
        guard nf < 3, Date().timeIntervalSince1970 - lf > 60 else { return }
        guard PlayerEngine.shared.currentSong?.videoId == song.videoId else { return }
        guard AudioCapture.shared.capturedSeconds >= 55 else { return }
        lock.lock(); running = true; lock.unlock()
        DispatchQueue.global(qos: .userInitiated).async {
            defer { lock.lock(); running = false; lock.unlock() }
            guard let snap = AudioCapture.shared.snapshot(), snap.pcm.count > 16000 * 30 else { return }
            let key = apiKey
            guard !key.isEmpty else { return }
            guard let onsets = transcribe(pcm: snap.pcm, rate: snap.sampleRate, key: key) else {
                lock.lock()
                fails[song.videoId] = nf + 1
                lastFail[song.videoId] = Date().timeIntervalSince1970
                lock.unlock()
                return
            }
            lock.lock(); sent.insert(song.videoId); lock.unlock()
            // Onset tính từ lúc bắt đầu ghi → quy về thời gian bài.
            let shifted = onsets.map { $0 + snap.basePosition }
            let audioEnd = snap.basePosition + Double(snap.pcm.count) / snap.sampleRate
            // Lưu onsets kể cả khi align() từ chối — karaoke từng từ chỉ cần mốc cục bộ,
            // và bài vốn đã đúng giờ sẽ bị align() loại (abs(best) > 0.08) dù onset vẫn chuẩn.
            LyricsAlign.storeOnsets(song.videoId, onsets: shifted)
            if let result = align(lines: lines, onsets: shifted, audioEnd: audioEnd) {
                LyricsAlign.storeWhisper(song.videoId, lines: lines, result)
            }
        }
    }

    // MARK: - Whisper API

    /// Gửi WAV 16kHz mono lên Groq, trả về các mốc bắt đầu từ/cụm (giây, tính từ đầu file).
    private static func transcribe(pcm: [Int16], rate: Double, key: String) -> [Double]? {
        guard let wav = wav16k(pcm, fromRate: rate) else { return nil }
        let boundary = "MilYanBoundary\(UUID().uuidString)"
        var body = Data()
        func field(_ name: String, _ value: String) {
            body.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(name)\"\r\n\r\n\(value)\r\n".utf8))
        }
        body.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"audio.wav\"\r\nContent-Type: audio/wav\r\n\r\n".utf8))
        body.append(wav)
        body.append(Data("\r\n".utf8))
        field("model", "whisper-large-v3-turbo")
        field("response_format", "verbose_json")
        field("timestamp_granularities[]", "word")
        field("timestamp_granularities[]", "segment")
        body.append(Data("--\(boundary)--\r\n".utf8))
        guard let url = URL(string: "https://api.groq.com/openai/v1/audio/transcriptions") else { return nil }
        var req = URLRequest(url: url, timeoutInterval: 180)
        req.httpMethod = "POST"
        req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        req.setValue("MilYan-iOS", forHTTPHeaderField: "User-Agent")
        req.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        req.httpBody = body
        let sem = DispatchSemaphore(value: 0)
        var out: [Double]?
        URLSession.shared.dataTask(with: req) { data, _, _ in
            defer { sem.signal() }
            guard let data = data,
                  let json = try? JSONSerialization.jsonObject(with: data, options: []) as? [String: Any] else { return }
            var times: [Double] = []
            if let words = json["words"] as? [[String: Any]] {
                times = words.compactMap { $0["start"] as? Double }
            }
            if times.isEmpty, let segs = json["segments"] as? [[String: Any]] {
                times = segs.compactMap { $0["start"] as? Double }
            }
            out = times.filter { $0 >= 0 }.sorted()
        }.resume()
        sem.wait()
        return out
    }

    /// Resample box-average về 16kHz rồi gói WAV PCM 16-bit chuẩn.
    private static func wav16k(_ pcm: [Int16], fromRate: Double) -> Data? {
        let outRate = 16000.0
        let ratio = fromRate / outRate
        let n = Int(Double(pcm.count) / ratio)
        guard n > 16000 else { return nil }
        var out = [Int16](repeating: 0, count: n)
        for s in 0..<n {
            let lo = Int(Double(s) * ratio), hi = min(Int(Double(s + 1) * ratio), pcm.count)
            guard lo < hi else { continue }
            var sum = 0
            for k in lo..<hi { sum += Int(pcm[k]) }
            out[s] = Int16(max(-32768, min(32767, sum / (hi - lo))))
        }
        var data = Data(capacity: 44 + n * 2)
        func append32(_ v: UInt32) { var x = v.littleEndian; withUnsafeBytes(of: &x) { data.append(contentsOf: $0) } }
        func append16(_ v: UInt16) { var x = v.littleEndian; withUnsafeBytes(of: &x) { data.append(contentsOf: $0) } }
        data.append(contentsOf: "RIFF".utf8); append32(UInt32(36 + n * 2))
        data.append(contentsOf: "WAVE".utf8)
        data.append(contentsOf: "fmt ".utf8); append32(16); append16(1); append16(1)
        append32(UInt32(outRate)); append32(UInt32(outRate * 2)); append16(2); append16(16)
        data.append(contentsOf: "data".utf8); append32(UInt32(n * 2))
        out.withUnsafeBytes { data.append(contentsOf: $0) }
        return data
    }

    // MARK: - Căn lời theo onset của Whisper

    /// onsets (mốc bắt đầu từ/cụm do Whisper trả) đã quy về thời gian bài.
    /// Chấm mỗi offset δ theo mật độ onset quanh vị trí dòng hát: điểm bắt đầu câu hát
    /// trùng với chỗ giọng hát "bùng" onset — mật độ onset cao hơn hẳn nền.
    /// (Không dùng "onset gần nhất" vì word timestamps dày đặc khiến mọi vị trí đều "gần".)
    static func align(lines: [LyricLine], onsets: [Double], audioEnd: Double) -> LyricsAlign.Alignment? {
        guard onsets.count >= 10 else { return nil }
        let usable = lines.filter { $0.time >= 0 && $0.time <= audioEnd + 5 }
        guard usable.count >= 15 else { return nil }

        // Mật độ onset quanh t: số mốc trong cửa sổ -0.1…+0.4s (onset có thể trễ hơn timestamp dòng).
        func density(_ t: Double) -> Double {
            var lo = 0, hi = onsets.count
            while lo < hi { let m = (lo + hi) / 2; if onsets[m] < t - 0.1 { lo = m + 1 } else { hi = m } }
            let a = lo
            lo = 0; hi = onsets.count
            while lo < hi { let m = (lo + hi) / 2; if onsets[m] <= t + 0.4 { lo = m + 1 } else { hi = m } }
            return Double(lo - a)
        }
        func score(_ offset: Double) -> Double {
            var s = 0.0
            for l in usable { s += density(l.time + offset) }
            return s / Double(usable.count)
        }

        var best = 0.0, bestScore = score(0)
        var o = -12.0
        while o <= 12.0 {
            let s = score(o)
            if s > bestScore { bestScore = s; best = o }
            o += 0.1
        }
        var fine = best - 0.15
        while fine <= best + 0.15 {
            let s = score(fine)
            if s > bestScore { bestScore = s; best = fine }
            fine += 0.02
        }
        let base = score(0)
        // Phải khớp rõ hơn timing gốc và lệch đủ lớn — tránh dịch nhầm khi Whisper nghe rác.
        guard bestScore > base * 1.1 + 0.03, abs(best) > 0.08 else { return nil }
        best = (best * 100).rounded() / 100

        // Từng dòng: tìm vị trí có mật độ onset cao nhất trong ±3s quanh offset toàn cục.
        var raw = [Double](repeating: best, count: lines.count)
        for (i, l) in lines.enumerated() {
            guard l.time >= 0 && l.time <= audioEnd + 5 else { continue }
            var bi = best, bs = -1.0
            var c = best - 3.0
            while c <= best + 3.0 {
                let s = density(l.time + c)
                if s > bs { bs = s; bi = c }
                c += 0.1
            }
            raw[i] = bi
        }
        var shifts = [Double](repeating: 0, count: lines.count)
        for i in 0..<lines.count {
            let a = raw[max(0, i - 1)], b = raw[i], c = raw[min(lines.count - 1, i + 1)]
            let m = [a, b, c].sorted()[1]
            shifts[i] = min(2.5, max(-2.5, m - best))
        }
        return LyricsAlign.Alignment(global: best, shifts: shifts)
    }
}
