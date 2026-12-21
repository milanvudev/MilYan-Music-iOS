import Foundation
import AVFoundation
import AudioToolbox

// MARK: - TrackStructure (port từ SimpMusic TrackStructure.kt)

/// Hình dạng một bài hát mà AutoMix dùng để đặt điểm chuyển, đo từ chính audio của bài
/// bởi TrackStructureAnalyzer. Mọi mốc thời gian tính bằng mili-giây trên timeline bài hát.
struct TrackStructure: Codable {
    var version: Int = TrackStructure.versionCurrent
    var bpm: Double
    var beatMs: Double
    /// Beat đầu tiên của mỗi bar, theo thứ tự.
    var downbeatsMs: [Int64]
    /// Các bar mà độ lớn 4 bar kế tiếp khác 4 bar trước quá 3 dB.
    var sections: [SectionChange]
    /// Điểm đầu và cuối trên -60 dBFS (ngưỡng lặng của Mixxx).
    var firstSoundMs: Int64
    var lastSoundMs: Int64
    /// Đường bar khép bar cuối còn phát ở mức gần độ lớn thường của bài (trong 10 dB của trung vị).
    var musicEndMs: Int64
    /// Intro kết thúc ở đâu, nhận diện bằng độ lớn. Nil khi độ lớn không tách được intro.
    var introEndMs: Int64?
    /// Điểm bắt đầu điệp khúc cuối (run các part trong 2 dB của part to nhất). Nil khi không tách được.
    var lastChorusStartMs: Int64?
    /// Điểm kết thúc điệp khúc cuối, khi có part nhỏ hơn (outro) theo sau. Nil khi bài kết trên điệp khúc.
    var lastChorusEndMs: Int64?
    /// Điểm bắt đầu nửa sau của drop cuối: beat đầu tiên sau quãng nghỉ (mất kick+bass ≥1 beat)
    /// chia đôi drop. Nil khi không tìm thấy quãng nghỉ trong drop.
    var lastDropSecondHalfMs: Int64?

    static let versionCurrent = 4
}

struct SectionChange: Codable {
    var timeMs: Int64
    /// Độ lớn 4 bar sau trừ 4 bar trước; dương là tăng (một drop).
    var deltaDb: Double
}

// MARK: - TrackStructureAnalyzer (port từ TrackStructureAnalyzer.kt)

/// Đo tempo, bar, section và mép lặng của bài từ audio 8 kHz mono 16-bit.
enum TrackStructureAnalyzer {
    static let sampleRate = 8000
    private static let hop = sampleRate / 100          // 80 mẫu = 10 ms
    private static let fps = Double(sampleRate) / Double(hop)  // 100 frame/giây

    private static let silenceDb = -60.0
    private static let minSoundSeconds = 30.0
    private static let lowBandHz = 200.0
    private static let minBpm = 60.0
    private static let maxBpm = 200.0
    private static let tightness = 100.0
    private static let sectionDb = 3.0
    private static let sectionBars = 4
    private static let musicEndDb = 10.0
    private static let chorusDb = 2.0
    private static let maxIntroMs: Int64 = 45_000
    private static let restDb = 10.0
    private static let minHalfBars = 4

    /// Nil khi bài có dưới 30 giây tiếng hoặc quá ít beat để tìm bar.
    static func analyze(pcm: [Int16]) -> TrackStructure? {
        let frames = pcm.count / hop
        guard frames > 0 else { return nil }
        var full = [Double](repeating: 0, count: frames)
        var low = [Double](repeating: 0, count: frames)
        frameEnergies(pcm: pcm, full: &full, low: &low)
        guard let first = full.firstIndex(where: { toDb($0) > silenceDb }),
              let last = full.lastIndex(where: { toDb($0) > silenceDb }),
              Double(last - first) >= minSoundSeconds * fps else { return nil }

        let onset = onsetEnvelope(full: full, low: low)
        let (bpm, period) = combTempo(onset: onset, first: first, last: last)
        let beats = beatTrack(onset: onset, period: period).filter { $0 >= first && $0 <= last }
        if beats.count < 4 * sectionBars * 2 { return nil }
        let downbeats = downbeats(beats: beats, full: full, low: low)
        // Thêm một đường bar nữa, khép bar cuối: beat dừng theo tiếng nên bar kết bài
        // sẽ không có điểm kết và không có mức nếu thiếu dòng này.
        var barLines = downbeats
        barLines.append(downbeats.last! + Int((period * 4).rounded()))
        let levels = barLevels(barLines: barLines, full: full)
        let changes = sections(barLines: barLines, levels: levels)
        let endBar = musicEndBar(levels: levels)
        let musicEndMs = toMs(barLines[endBar + 1])
        let edges = partEdges(changeBars: changes.map { $0.0 }, levels: levels, endBar: endBar)
        var secondHalf: Int? = nil
        if let chorusStart = edges.1 {
            let untilBar = edges.2 ?? (endBar + 1)
            secondHalf = secondHalfFrame(beats: beats, low: low,
                                         from: barLines[chorusStart], until: barLines[untilBar], period: period)
        }
        return TrackStructure(
            bpm: (bpm * 100).rounded() / 100,
            beatMs: period / fps * 1000,
            downbeatsMs: downbeats.map { toMs($0) },
            sections: changes.map { $0.1 },
            firstSoundMs: toMs(first),
            lastSoundMs: toMs(last),
            musicEndMs: musicEndMs,
            introEndMs: edges.0.flatMap { toMs(barLines[$0]) }.flatMap { $0 <= maxIntroMs ? $0 : nil },
            lastChorusStartMs: edges.1.map { toMs(barLines[$0]) },
            lastChorusEndMs: edges.2.map { toMs(barLines[$0]) },
            lastDropSecondHalfMs: secondHalf.map { toMs($0) }
        )
    }

    /// Frame nơi nửa sau của drop trong [from, until] bắt đầu. Rest là beat có dải trầm
    /// (kick+bass) thấp hơn [restDb] so với trung vị beat của drop.
    private static func secondHalfFrame(beats: [Int], low: [Double], from: Int, until: Int, period: Double) -> Int? {
        let inDrop = (0..<max(0, beats.count - 1)).filter { beats[$0] >= from && beats[$0 + 1] <= until }
        if inDrop.count < 8 { return nil }
        var beatDb: [Int: Double] = [:]
        for i in inDrop {
            var sum = 0.0
            for f in beats[i]..<beats[i + 1] { sum += low[f] }
            beatDb[i] = toDb(sum / Double(beats[i + 1] - beats[i]))
        }
        let restBelow = beatDb.values.sorted()[beatDb.count / 2] - restDb
        let minGap = period * 4 * Double(minHalfBars)
        for i in inDrop.reversed() {
            guard let db = beatDb[i], db <= restBelow else { continue }
            // Chỉ beat cuối của một run nghỉ: nửa sau bắt đầu ở beat sau cả quãng nghỉ.
            if (beatDb[i + 1] ?? .greatestFiniteMagnitude) <= restBelow { continue }
            let next = beats[i + 1]
            if Double(next - from) >= minGap && Double(until - next) >= minGap { return next }
        }
        return nil
    }

    private static func toMs(_ frame: Int) -> Int64 { Int64(frame) * 1000 / Int64(fps) }
    private static func toDb(_ energy: Double) -> Double { 10 * log10(energy + 1e-12) }

    /// Trung bình bình phương mỗi frame 10 ms, của tín hiệu và của dải dưới [lowBandHz].
    private static func frameEnergies(pcm: [Int16], full: inout [Double], low: inout [Double]) {
        // Low-pass RBJ cookbook, Q = 1/sqrt(2), chạy hai lần cho dốc 24 dB/octave.
        let w0 = 2 * Double.pi * lowBandHz / Double(sampleRate)
        let alpha = sin(w0) / sqrt(2.0)
        let cosW = cos(w0)
        let a0 = 1 + alpha
        let b0 = (1 - cosW) / 2 / a0
        let b1 = (1 - cosW) / a0
        let a1 = -2 * cosW / a0
        let a2 = (1 - alpha) / a0
        var x1 = 0.0, x2 = 0.0, y1 = 0.0, y2 = 0.0, z1 = 0.0, z2 = 0.0
        for f in full.indices {
            var sumFull = 0.0
            var sumLow = 0.0
            for j in (f * hop)..<min((f + 1) * hop, pcm.count) {
                let x = Double(pcm[j]) / 32768.0
                let y = b0 * x + b1 * x1 + b0 * x2 - a1 * y1 - a2 * y2
                x2 = x1; x1 = x
                let z = b0 * y + b1 * y1 + b0 * y2 - a1 * z1 - a2 * z2
                y2 = y1; y1 = y
                z2 = z1; z1 = z
                sumFull += x * x
                sumLow += z * z
            }
            let n = Double(min(hop, pcm.count - f * hop))
            full[f] = sumFull / max(n, 1)
            low[f] = sumLow / max(n, 1)
        }
    }

    private static func onsetEnvelope(full: [Double], low: [Double]) -> [Double] {
        let n = full.count
        var rises = [Double](repeating: 0, count: n)
        for i in 1..<n {
            rises[i] = max(0, log1p(1000 * low[i]) - log1p(1000 * low[i - 1]))
                + 0.5 * max(0, log1p(1000 * full[i]) - log1p(1000 * full[i - 1]))
        }
        // Trừ trung bình trượt 0.4 s phía sau, để một đoạn to không đọc thành chuỗi onset.
        let window = Int(fps * 0.4)
        var onset = [Double](repeating: 0, count: n)
        var sum = 0.0
        for i in 0..<n {
            sum += rises[i]
            if i >= window { sum -= rises[i - window] }
            onset[i] = max(0, rises[i] - sum / Double(min(i + 1, window)))
        }
        let rms = sqrt(onset.reduce(0) { $0 + $1 * $1 } / Double(n))
        let norm = rms > 0 ? rms : 1.0
        for i in 0..<n { onset[i] /= norm }
        return onset
    }

    /// Điểm onset trung bình tốt nhất trên lưới beat của [bpm], qua mọi pha của lưới.
    private static func combScore(onset: [Double], bpm: Double, start: Int, end: Int) -> Double {
        let period = 60 * fps / bpm
        var best = 0.0
        for phase in 0..<Int(period) {
            var sum = 0.0
            var count = 0
            var t = Double(start + phase)
            while t < Double(end - 2) {
                let i = Int(t.rounded())
                sum += max(onset[i - 1], max(onset[i], onset[i + 1]))
                count += 1
                t += period
            }
            if count > 0 { best = max(best, sum / Double(count)) }
        }
        return best
    }

    /// Tempo tính bằng BPM và chu kỳ beat tính bằng frame: quét 0.5 BPM, rồi tinh chỉnh 0.05 BPM.
    private static func combTempo(onset: [Double], first: Int, last: Int) -> (Double, Double) {
        let start = max(first, 1)
        var top = minBpm
        var topScore = -1.0
        for step in 0...Int((maxBpm - minBpm) * 2) {
            let bpm = minBpm + Double(step) * 0.5
            let score = combScore(onset: onset, bpm: bpm, start: start, end: last)
            if score > topScore { topScore = score; top = bpm }
        }
        var bpm = top
        var bestScore = -1.0
        for step in -12...12 {
            let candidate = top + Double(step) * 0.05
            let score = combScore(onset: onset, bpm: candidate, start: start, end: last)
            if score > bestScore { bestScore = score; bpm = candidate }
        }
        while bpm < 100 { bpm *= 2 }
        return (bpm, 60 * fps / bpm)
    }

    /// Ellis (2007): đường đi beat tốt nhất của mỗi frame cách nhau khoảng [period], lần ngược từ cuối.
    private static func beatTrack(onset: [Double], period: Double) -> [Int] {
        let n = onset.count
        let shortest = Int((period / 2).rounded())
        let longest = Int((period * 2).rounded())
        var penalty = [Double](repeating: 0, count: longest + 1)
        for gap in 1...longest {
            penalty[gap] = tightness * pow(log(Double(gap) / period), 2)
        }
        var score = [Double](repeating: 0, count: n)
        var back = [Int](repeating: -1, count: n)
        for t in 0..<n {
            var best = 0.0
            var arg = -1
            let lo = max(0, t - longest)
            let hi = t - shortest
            if hi >= lo {
                for p in lo...hi {
                    let value = score[p] - penalty[t - p]
                    if arg < 0 || value > best { best = value; arg = p }
                }
            }
            score[t] = onset[t] + (arg >= 0 ? best : 0)
            back[t] = arg
        }
        var t = -1
        var bestScore = -Double.infinity
        let startT = max(0, n - Int(period))
        if startT < n {
            for i in startT..<n where score[i] > bestScore { bestScore = score[i]; t = i }
        }
        guard t >= 0 else { return [] }
        var beats: [Int] = []
        while t >= 0 {
            beats.append(t)
            t = back[t]
        }
        return beats.reversed()
    }

    /// Beat mở đầu mỗi bar. Trong 4 pha, pha mà bass đánh mạnh nhất, cộng nửa phiếu
    /// cho chỗ độ lớn đổi giữa các bar: section bắt đầu ở beat đầu của bar.
    private static func downbeats(beats: [Int], full: [Double], low: [Double]) -> [Int] {
        let n = full.count
        var bassHits = [Double](repeating: 0, count: n)
        for i in 1..<n { bassHits[i] = max(0, log1p(1000 * low[i]) - log1p(1000 * low[i - 1])) }

        func strength(_ beat: Int) -> Double {
            var strongest = 0.0
            let lo = max(0, beat - 3)
            let hi = min(n - 1, beat + 3)
            if hi >= lo {
                for i in lo...hi { strongest = max(strongest, bassHits[i]) }
            }
            return strongest
        }

        func barDb(_ startBeat: Int) -> Double {
            let a = beats[startBeat]
            let b = beats[min(startBeat + 4, beats.count - 1)]
            if b <= a { return -90 }
            var sum = 0.0
            for i in a..<b { sum += full[i] }
            return toDb(sum / Double(b - a))
        }

        var hitScores = [Double](repeating: 0, count: 4)
        var jumpScores = [Double](repeating: 0, count: 4)
        for phase in 0..<4 {
            var sum = 0.0
            var k = phase
            while k < beats.count { sum += strength(beats[k]); k += 4 }
            hitScores[phase] = sum
        }
        for phase in 0..<4 {
            var sum = 0.0
            var previous = Double.nan
            var k = phase
            while k < beats.count - 4 {
                let level = barDb(k)
                if !previous.isNaN { sum += abs(level - previous) }
                previous = level
                k += 4
            }
            jumpScores[phase] = sum
        }
        let maxHits = (hitScores.max() ?? 0) > 0 ? (hitScores.max() ?? 1) : 1
        let maxJumps = (jumpScores.max() ?? 0) > 0 ? (jumpScores.max() ?? 1) : 1
        var phase = 0
        var bestScore = -Double.infinity
        for p in 0..<4 {
            let s = hitScores[p] / maxHits + 0.5 * jumpScores[p] / maxJumps
            if s > bestScore { bestScore = s; phase = p }
        }
        var result: [Int] = []
        var k = phase
        while k < beats.count { result.append(beats[k]); k += 4 }
        return result
    }

    /// Độ lớn mỗi bar tính bằng dB: một giá trị cho mỗi cặp [barLines] kề nhau.
    private static func barLevels(barLines: [Int], full: [Double]) -> [Double] {
        var levels = [Double](repeating: 0, count: barLines.count - 1)
        for i in 0..<(barLines.count - 1) {
            let a = barLines[i]
            let b = min(barLines[i + 1], full.count)
            if b <= a { levels[i] = -90; continue }
            var sum = 0.0
            for j in a..<b { sum += full[j] }
            levels[i] = toDb(sum / Double(b - a))
        }
        return levels
    }

    /// Bar cuối còn phát trong 10 dB của bar trung vị.
    private static func musicEndBar(levels: [Double]) -> Int {
        let median = levels.sorted()[levels.count / 2]
        var idx = -1
        for i in levels.indices where levels[i] >= median - musicEndDb { idx = i }
        return max(idx, 0)
    }

    /// Cuối intro và đầu/cuối điệp khúc cuối, nhận diện bằng độ lớn. Trả (introEnd, chorusStart, chorusEnd)
    /// dưới dạng chỉ số bar; mỗi giá trị nil khi độ lớn không tách được.
    private static func partEdges(changeBars: [Int], levels: [Double], endBar: Int) -> (Int?, Int?, Int?) {
        var edges = [0] + changeBars.filter { $0 >= 1 && $0 <= endBar } + [endBar + 1]
        var seen = Set<Int>()
        edges = edges.filter { seen.insert($0).inserted }
        if edges.count < 3 { return (nil, nil, nil) }
        let partLevels = (0..<(edges.count - 1)).map { i in
            var sum = 0.0
            for j in edges[i]..<edges[i + 1] { sum += levels[j] }
            return sum / Double(edges[i + 1] - edges[i])
        }
        let loudest = partLevels.max() ?? 0
        let isChorus = partLevels.map { $0 >= loudest - chorusDb }
        let after = Array(partLevels.dropFirst().prefix(2))
        let introEnd: Int? = (!isChorus[0] && partLevels[0] <= (after.min() ?? 0) - sectionDb) ? edges[1] : nil
        var lastChorus = -1
        for i in isChorus.indices where isChorus[i] { lastChorus = i }
        var runStart = lastChorus
        while runStart > 0 && isChorus[runStart - 1] { runStart -= 1 }
        let lastChorusEnd: Int? = lastChorus < partLevels.count - 1 ? edges[lastChorus + 1] : nil
        // Run từ part đầu tiên nghĩa là độ lớn không tách được part nhỏ nào trước nó.
        let chorusStart: Int? = runStart > 0 ? edges[runStart] : nil
        return (introEnd, chorusStart, lastChorusEnd)
    }

    /// Các điểm đổi section kèm bar bắt đầu. Mỗi vùng lân cận 4 bar chỉ giữ thay đổi mạnh nhất.
    private static func sections(barLines: [Int], levels: [Double]) -> [(Int, SectionChange)] {
        var found: [(Int, SectionChange)] = []
        guard levels.count >= 2 * sectionBars else { return found }
        for bar in sectionBars...(levels.count - sectionBars) {
            var before = 0.0
            var after = 0.0
            for j in (bar - sectionBars)..<bar { before += levels[j] }
            for j in bar..<(bar + sectionBars) { after += levels[j] }
            let delta = (after - before) / Double(sectionBars)
            if abs(delta) <= sectionDb { continue }
            let change = SectionChange(timeMs: toMs(barLines[bar]), deltaDb: (delta * 10).rounded() / 10)
            if let prev = found.last, bar - prev.0 < sectionBars {
                if abs(delta) > abs(prev.1.deltaDb) { found[found.count - 1] = (bar, change) }
            } else {
                found.append((bar, change))
            }
        }
        return found
    }
}

// MARK: - TransitionPlanner (port từ TransitionPlanner.kt)

/// Vị trí một pha chuyển AutoMix, tính bằng mili-giây trên timeline của từng bài.
struct TransitionPlan {
    /// Vị trí bài đang phát khi blend bắt đầu.
    var outgoingStartMs: Int64
    /// Vị trí bài đang phát khi blend kết thúc: cuối phần nhạc của nó.
    var outgoingEndMs: Int64
    /// Độ dài fade do công thức tempo/key của adapter quyết định.
    var durationMs: Int64
    /// Bài mới phát từ giây nào.
    var incomingStartMs: Int64

    /// Plan điều chỉnh khi blend bắt đầu muộn ở [outgoingPositionMs]: giữ đuôi drop trên
    /// điểm kết phrase bằng cách đẩy bài mới vào muộn tương ứng và rút ngắn blend.
    /// Nil khi chỉ còn dưới 1 giây, hoặc vị trí không gần cửa sổ (seek, hết file) → caller dùng cách cũ.
    func startingAt(outgoingPositionMs: Int64) -> TransitionPlan? {
        if outgoingPositionMs < outgoingStartMs - 1_000 { return nil }
        let late = max(0, outgoingPositionMs - outgoingStartMs)
        if durationMs - late < 1_000 { return nil }
        return TransitionPlan(outgoingStartMs: outgoingStartMs + late,
                              outgoingEndMs: outgoingEndMs,
                              durationMs: durationMs - late,
                              incomingStartMs: incomingStartMs + late)
    }
}

enum TransitionPlanner {
    /// Fade kết thúc nơi nhạc bài cũ kết thúc (outro), không bao giờ bắt đầu trước nửa sau
    /// của drop cuối; bài mới phát từ chỗ hết intro rơi đúng cuối fade, hoặc từ 0.
    /// - Parameter durationMs: độ dài công thức tempo/key cho cặp này, dùng nguyên.
    /// - Parameter outgoingSpeedRatio: tốc độ ramp của bài cũ (1.0 = không ramp).
    /// - Returns: nil khi bài cũ quá ngắn để chứa fade.
    static func plan(outgoing: TrackStructure, incoming: TrackStructure,
                     durationMs: Int64, outgoingSpeedRatio: Double) -> TransitionPlan? {
        // Bài cũ đi được bao nhiêu timeline của nó trong fade: smoothstep qua 60% đầu
        // rồi giữ nguyên tốc độ đích (mirror RAMP_PORTION của SimpMusic).
        let outgoingAdvance = Int64((Double(durationMs) * (1 + (outgoingSpeedRatio - 1) * (1 - 0.6 / 2))).rounded())
        let secondHalf = outgoing.lastDropSecondHalfMs
            ?? outgoing.lastChorusStartMs.map { dropStart in
                dropStart + ((outgoing.lastChorusEndMs ?? outgoing.musicEndMs) - dropStart) / 2
            }
        let start = max(outgoing.musicEndMs - outgoingAdvance, secondHalf ?? Int64.min)
        if start <= outgoing.firstSoundMs { return nil }
        return TransitionPlan(
            outgoingStartMs: start,
            outgoingEndMs: start + outgoingAdvance,
            durationMs: durationMs,
            incomingStartMs: incoming.introEndMs.map { max(0, $0 - durationMs) } ?? 0
        )
    }
}

// MARK: - AutoMixEngine (port IosAutoMix.kt: đo structure + plan + công thức độ dài fade)

/// Đo cấu trúc bài trong nền (decode 8 kHz qua AVAssetReader), cache theo videoId,
/// và tính TransitionPlan cho cặp bài — y hệt IosAutoMix của SimpMusic.
final class AutoMixEngine {
    static let shared = AutoMixEngine()

    private let lock = NSLock()
    private var structures: [String: TrackStructure] = [:]
    private var attempts: [String: Int] = [:]
    private var retryAt: [String: Date] = [:]
    private var inflight: Set<String> = []
    private var pending: [(videoId: String, url: URL?, headers: [String: String]?, stream: StreamInfo?, loader: ChunkedLoader?, expected: Double)] = []
    private var working = false
    private var plans: [String: TransitionPlan] = [:]
    private var noPlan: Set<String> = []
    private let workQueue = DispatchQueue(label: "milyan.automix.work", qos: .utility)
    private var storeLoaded = false

    private static let storeKey = "automix.structures.v1"
    private static let maxStored = 600
    private static let retryInterval: TimeInterval = 30
    private static let maxAttempts = 3

    // MARK: - Truy vấn

    func structure(for videoId: String) -> TrackStructure? {
        lock.lock(); defer { lock.unlock() }
        loadStoreIfNeeded()
        return structures[videoId]
    }

    /// Plan cho cặp (bài đang phát → bài kế), nil khi chưa đo đủ 2 bên hoặc cặp không có plan.
    func transitionPlan(current: String, next: String) -> TransitionPlan? {
        lock.lock(); defer { lock.unlock() }
        loadStoreIfNeeded()
        guard let out = structures[current], let inc = structures[next] else { return nil }
        let key = "\(current)>\(next)"
        if let p = plans[key] { return p }
        if noPlan.contains(key) { return nil }
        let plan = TransitionPlanner.plan(outgoing: out, incoming: inc,
                                        durationMs: fadeDurationMs(outgoing: out, incoming: inc),
                                        outgoingSpeedRatio: 1.0)
        if let plan = plan { plans[key] = plan } else { noPlan.insert(key) }
        return plan
    }

    // MARK: - Đo structure

    /// Xếp hàng đo structure của một bài. Gọi khi bài bắt đầu phát và khi bài kế được chuẩn bị.
    /// expectedSeconds: độ dài bài theo metadata — decode thiếu hơn ~10% nghĩa là stream bị cắt,
    /// structure đo được sẽ sai musicEnd nên bị loại.
    func measure(videoId: String, url: URL?, headers: [String: String]?, stream: StreamInfo?, loader: ChunkedLoader? = nil, expectedSeconds: Double = 0) {
        guard !videoId.isEmpty, AutomixSettings.enabled, CrossfadeSettings.enabled else { return }
        lock.lock()
        loadStoreIfNeeded()
        if structures[videoId] != nil || inflight.contains(videoId) || pending.contains(where: { $0.videoId == videoId }) { lock.unlock(); return }
        let now = Date()
        if (attempts[videoId] ?? 0) >= Self.maxAttempts || (retryAt[videoId] ?? .distantPast) > now { lock.unlock(); return }
        inflight.insert(videoId)
        pending.append((videoId, url, headers, stream, loader, expectedSeconds))
        let start = !working
        if start { working = true }
        lock.unlock()
        if start { workQueue.async { self.pump() } }
    }

    /// Chạy trên workQueue: xử lý hết hàng đợi, mỗi bài một lần decode.
    private func pump() {
        while true {
            lock.lock()
            guard !pending.isEmpty else { working = false; lock.unlock(); return }
            let job = pending.removeFirst()
            lock.unlock()
            measureOne(job)
        }
    }

    private func measureOne(_ job: (videoId: String, url: URL?, headers: [String: String]?, stream: StreamInfo?, loader: ChunkedLoader?, expected: Double)) {
        lock.lock()
        attempts[job.videoId] = (attempts[job.videoId] ?? 0) + 1
        retryAt[job.videoId] = Date().addingTimeInterval(Self.retryInterval)
        lock.unlock()
        let pcm = decodePCM(url: job.url, headers: job.headers, stream: job.stream, loader: job.loader, expectedSeconds: job.expected)
        guard let pcm = pcm, let structure = TrackStructureAnalyzer.analyze(pcm: pcm) else {
            lock.lock(); inflight.remove(job.videoId); lock.unlock()
            return
        }
        lock.lock()
        structures[job.videoId] = structure
        inflight.remove(job.videoId)
        persistStore()
        lock.unlock()
    }

    // MARK: - Decode → PCM 8 kHz mono Int16

    /// Giải toàn bộ audio của asset về PCM mono 8 kHz. Tối đa ~15 phút.
    private func decodePCM(url: URL?, headers: [String: String]?, stream: StreamInfo?, loader: ChunkedLoader?, expectedSeconds: Double) -> [Int16]? {
        let asset: AVAsset?
        var keepAlive: AnyObject?
        if let loader = loader {
            let a = AVURLAsset(url: loader.assetURL)
            a.resourceLoader.setDelegate(loader, queue: loader.delegateQueue)
            asset = a
            keepAlive = loader
        } else if let stream = stream, let l = ChunkedLoader(stream: stream) {
            let a = AVURLAsset(url: l.assetURL)
            a.resourceLoader.setDelegate(l, queue: l.delegateQueue)
            asset = a
            keepAlive = l
        } else if let url = url {
            var options: [String: Any]? = nil
            if let headers = headers { options = ["AVURLAssetHTTPHeaderFieldsKey": headers] }
            asset = AVURLAsset(url: url, options: options)
        } else {
            asset = nil
        }
        defer { _ = keepAlive }
        guard let asset = asset,
              let track = asset.tracks(withMediaType: .audio).first,
              let reader = try? AVAssetReader(asset: asset) else { return nil }
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsNonInterleaved: false,
        ])
        guard reader.canAdd(output) else { return nil }
        reader.add(output)
        guard reader.startReading() else { return nil }
        var resampler: MonoResampler?
        var pcm = [Int16]()
        pcm.reserveCapacity(TrackStructureAnalyzer.sampleRate * 60 * 4)
        let limit = TrackStructureAnalyzer.sampleRate * 60 * 15
        while pcm.count < limit {
            guard let sb = output.copyNextSampleBuffer() else { break }
            // Buffer lạ (format khác thường) thì bỏ qua, không bỏ cả bài.
            guard let mono = Self.monoSamples(from: sb) else { continue }
            if resampler == nil {
                resampler = MonoResampler(inputRate: mono.rate)
            }
            pcm.append(contentsOf: resampler!.push(mono.samples))
            if pcm.count > limit { pcm.removeLast(pcm.count - limit) }
        }
        // Bài dài hơn cap: musicEnd sẽ rơi giữa bài → structure sai, bỏ không đo.
        let truncated = pcm.count >= limit && output.copyNextSampleBuffer() != nil
        reader.cancelReading()
        if truncated { return nil }
        if let r = resampler { pcm.append(contentsOf: r.finish()) }
        let seconds = Double(pcm.count) / Double(TrackStructureAnalyzer.sampleRate)
        if seconds < 30 { return nil }
        // Decode thiếu hơn ~10% độ dài thật: stream bị cắt → structure sai, bỏ.
        if expectedSeconds > 30, seconds < expectedSeconds * 0.9 { return nil }
        return pcm
    }

    /// Trộn mọi kênh của một sample buffer về mono Float tại sample rate gốc.
    private static func monoSamples(from sb: CMSampleBuffer) -> (samples: [Float], rate: Double)? {
        guard let formatDesc = CMSampleBufferGetFormatDescription(sb),
              let asbdPtr = CMAudioFormatDescriptionGetStreamBasicDescription(formatDesc) else { return nil }
        let asbd = asbdPtr.pointee
        let frames = Int(CMSampleBufferGetNumSamples(sb))
        guard frames > 0 else { return nil }
        var size = 0
        var blockQuery: CMBlockBuffer?
        guard CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(
            sb, bufferListSizeNeededOut: &size, bufferListOut: nil, bufferListSize: 0,
            blockBufferAllocator: kCFAllocatorDefault, blockBufferMemoryAllocator: kCFAllocatorDefault,
            flags: 0, blockBufferOut: &blockQuery) == noErr, size > 0 else { return nil }
        let raw = UnsafeMutableRawPointer.allocate(byteCount: size, alignment: MemoryLayout<AudioBufferList>.alignment)
        defer { raw.deallocate() }
        var blockOut: CMBlockBuffer?
        guard CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(
            sb, bufferListSizeNeededOut: nil,
            bufferListOut: raw.assumingMemoryBound(to: AudioBufferList.self),
            bufferListSize: size,
            blockBufferAllocator: kCFAllocatorDefault, blockBufferMemoryAllocator: kCFAllocatorDefault,
            flags: 0, blockBufferOut: &blockOut) == noErr else { return nil }
        // mData trỏ vào block buffer — phải giữ nó sống tới khi đọc xong.
        return withExtendedLifetime((blockQuery, blockOut)) {
            Self.parseAudioBuffers(raw: raw, asbd: asbd, frames: frames)
        }
    }

    /// Parse AudioBufferList thành mono Float. `raw` phải trỏ tới buffer do
    /// CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer điền vào.
    private static func parseAudioBuffers(raw: UnsafeMutableRawPointer,
                                          asbd: AudioStreamBasicDescription,
                                          frames: Int) -> (samples: [Float], rate: Double)? {
        let channels = max(1, Int(asbd.mChannelsPerFrame))
        let list = UnsafeMutableAudioBufferListPointer(raw.assumingMemoryBound(to: AudioBufferList.self))
        let isFloat = (asbd.mFormatFlags & kAudioFormatFlagIsFloat) != 0
        let nonInterleaved = (asbd.mFormatFlags & kAudioFormatFlagIsNonInterleaved) != 0
        let bits = Int(asbd.mBitsPerChannel)
        guard (isFloat && bits == 32) || (!isFloat && (bits == 16 || bits == 32)) else { return nil }
        let bytesPer = isFloat ? 4 : (bits / 8)

        func sample(_ data: UnsafeMutableRawPointer, _ i: Int) -> Float {
            // loadUnaligned: mData của CMSampleBuffer không đảm bảo canh đúng byte.
            if isFloat {
                return data.loadUnaligned(fromByteOffset: i * 4, as: Float.self)
            }
            if bits == 16 {
                return Float(Int16(bitPattern: UInt16(data.loadUnaligned(fromByteOffset: i * 2, as: UInt16.self)))) / 32768
            }
            return Float(Int32(bitPattern: UInt32(data.loadUnaligned(fromByteOffset: i * 4, as: UInt32.self)))) / 2147483648
        }

        var mono = [Float](repeating: 0, count: frames)
        if nonInterleaved {
            // Mỗi AudioBuffer là một kênh, chứa `frames` giá trị liên tiếp.
            for ch in 0..<min(channels, list.count) {
                let buf = list[ch]
                guard let data = buf.mData else { continue }
                let count = Int(buf.mDataByteSize) / bytesPer
                for f in 0..<min(frames, count) { mono[f] += sample(data, f) }
            }
        } else {
            // Interleaved: các buffer chứa liên tiếp stream frame*channels đan xen.
            var element = 0
            for buf in list {
                let count = Int(buf.mDataByteSize) / bytesPer
                defer { element += count }
                guard let data = buf.mData else { continue }
                for v in 0..<count {
                    let f = (element + v) / channels
                    if f < frames { mono[f] += sample(data, v) }
                }
            }
        }
        for i in mono.indices { mono[i] /= Float(channels) }
        return (mono, asbd.mSampleRate)
    }

    // MARK: - Công thức độ dài fade (port IosAutoMix.kt)

    /// Độ dài fade tự động theo BPM: mục tiêu 30s ở 70 BPM co dần còn 7s ở 170 BPM,
    /// kéo giãn theo khoảng BPM (×2) và hệ số key (MilYan không có metadata key → 1.25),
    /// lượng tử về bội số beat của bài cũ, kẹp 15–45 giây.
    private func fadeDurationMs(outgoing: TrackStructure, incoming: TrackStructure) -> Int64 {
        let currentBpm = Int(outgoing.bpm.rounded())
        let nextBpm = Int(incoming.bpm.rounded())
        guard currentBpm > 0, nextBpm > 0 else { return 24_000 }
        let beatMs = 60_000.0 / Double(currentBpm)
        let clamped = min(170, max(70, currentBpm))
        let baseTarget = 30_000.0 - Double(clamped - 70) * 230.0
        var ratio = Double(nextBpm) / Double(currentBpm)
        while ratio > 1.5 { ratio /= 2 }
        while ratio < 0.67 { ratio *= 2 }
        let bpmGap = 1.0 + abs(1.0 - ratio) * 2.0
        let keyGap = 1.25   // UNKNOWN_GAP_DEFAULT_FACTOR: không có metadata key
        let target = baseTarget * bpmGap * keyGap
        let options = [8, 16, 24, 32, 40, 48, 64, 80, 96]
        let best = options.min(by: { abs(Double($0) * beatMs - target) < abs(Double($1) * beatMs - target) }) ?? 32
        return Int64(min(45_000, max(15_000, Double(best) * beatMs)))
    }

    // MARK: - Lưu trữ

    private func loadStoreIfNeeded() {
        guard !storeLoaded else { return }
        storeLoaded = true
        guard let map = UserDefaults.standard.dictionary(forKey: Self.storeKey) as? [String: String] else { return }
        for (vid, json) in map {
            if let data = json.data(using: .utf8),
               let s = try? JSONDecoder().decode(TrackStructure.self, from: data),
               s.version == TrackStructure.versionCurrent {
                structures[vid] = s
            }
        }
    }

    private func persistStore() {
        var map: [String: String] = [:]
        for (vid, s) in structures {
            if let data = try? JSONEncoder().encode(s), let json = String(data: data, encoding: .utf8) {
                map[vid] = json
            }
        }
        if map.count > Self.maxStored {
            // Cắt bớt entry cũ tuỳ ý — dict không có thứ tự, đủ để giới hạn kích thước.
            map = Dictionary(uniqueKeysWithValues: map.prefix(Self.maxStored).map { ($0.key, $0.value) })
        }
        UserDefaults.standard.set(map, forKey: Self.storeKey)
    }
}

/// Resample mono Float về 8 kHz Int16 bằng nội suy tuyến tính, chạy streaming qua các buffer.
private final class MonoResampler {
    private let ratio: Double          // frame vào / frame ra (inRate / 8000)
    private var pos: Double = 0        // vị trí frame vào của mẫu ra kế tiếp (tuyệt đối)
    private var totalIn = 0
    private var tail: Float = 0
    private var flushed = false

    init(inputRate: Double) {
        ratio = max(0.01, inputRate / Double(TrackStructureAnalyzer.sampleRate))
    }

    /// Nhận chunk mono Float tại rate gốc, trả về mẫu 8 kHz Int16 tương ứng.
    func push(_ mono: [Float]) -> [Int16] {
        guard !mono.isEmpty else { return [] }
        let chunkBase = totalIn
        totalIn += mono.count
        if let last = mono.last { tail = last }
        var out: [Int16] = []
        while pos + 1 < Double(chunkBase + mono.count) {
            let local = pos - Double(chunkBase)
            let i = max(0, Int(local))
            let frac = max(0, local - Double(i))
            guard i + 1 < mono.count else { break }
            let v = mono[i] * Float(1 - frac) + mono[i + 1] * Float(frac)
            out.append(Self.toInt16(v))
            pos += ratio
        }
        return out
    }

    /// Gọi sau buffer cuối: phát nốt các mẫu còn thiếu, giữ giá trị mẫu cuối.
    func finish() -> [Int16] {
        guard !flushed else { return [] }
        flushed = true
        var out: [Int16] = []
        while pos < Double(totalIn) {
            out.append(Self.toInt16(tail))
            pos += ratio
        }
        return out
    }

    private static func toInt16(_ v: Float) -> Int16 {
        Int16(max(-1, min(1, v)) * 32767)
    }
}
