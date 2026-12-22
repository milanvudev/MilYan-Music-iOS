import Foundation
import AVFoundation
import Accelerate

/// Phát hiện nhịp bằng phân tích phổ FFT trên luồng âm thanh realtime.
/// Cứ ~512 mẫu mono (≈12ms ở 44.1kHz) tính phổ của cửa sổ 2048 mẫu gần nhất
/// rồi đo "spectral flux" — tổng mức tăng của phổ so với khung trước. Trống,
/// bass drop, hợp âm đập làm phổ tăng đột ngột ở nhiều tần số cùng lúc → flux vọt.
/// Ngưỡng thích ứng (trung bình + độ lệch chuẩn của ~1.2 giây flux gần nhất)
/// để bài êm hay bài ồn đều bắt được beat.
///
/// Beat tính theo giây phát của bài, lưu theo videoId (gộp qua các lần phát,
/// chịu được seek) — lần phát sau lượng tử hoá hoà âm được cả đoạn chưa nghe.
final class BeatDetector {
    static let shared = BeatDetector()

    private let lock = NSLock()
    private var sampleRate: Double = 44100
    private var interleaved = true
    private var channels = 2
    private var ready = false

    // Vòng trượt 4096 mẫu mono (cửa sổ phân tích 2048 mới nhất).
    private var ring = [Float](repeating: 0, count: 4096)
    private var wpos = 0
    private var wfill = 0
    private var sinceFFT = 0
    private var framesTotal: Int64 = 0    // mẫu mono đã nạp (tích luỹ, không reset)
    private var baseFrame: Int64 = 0      // framesTotal tại mốc anchor
    private var basePosition: Double = 0  // giây phát tại mốc anchor

    // FFT 2048 điểm — tiền cấp phát, luồng realtime không alloc.
    private var fftSetup: FFTSetup?
    private var hann = [Float](repeating: 0, count: 2048)
    private var timeDomain = [Float](repeating: 0, count: 2048)
    private var realBuf = [Float](repeating: 0, count: 2048)
    private var imagBuf = [Float](repeating: 0, count: 2048)
    private var mag = [Float](repeating: 0, count: 1024)
    private var prevMag = [Float](repeating: 0, count: 1024)
    private var prevFlux: Float = 0
    private var candT = -1.0
    private var candFlux: Float = 0

    // Thống kê flux trượt ~100 khung ≈ 1.2 giây.
    private var fluxWin = [Float](repeating: 0, count: 100)
    private var fluxCount = 0
    private var fluxIdx = 0

    private(set) var beats: [Double] = []
    private var lastBeatT = -10.0
    private var songId: String?
    private var storedCount = 0
    private var persistDirty = false

    // Đường bao bass (< ~150Hz), mỗi ô 10ms, đánh dấu theo giây phát → rung đúng lúc nghe.
    private var lowPass: Float = 0
    private var bassSum: Float = 0
    private var bassCount = 0
    private var bassValue = [Float](repeating: 0, count: 2048)
    private var bassTag = [Int](repeating: -1, count: 2048)
    private var bassLatest = -1

    /// Năng lượng bass tại ô `index` (= giây phát × 100). nil nếu tap chưa đo tới.
    func bass(at index: Int) -> Float? {
        lock.lock(); defer { lock.unlock() }
        guard index >= 0, bassTag[index % 2048] == index else { return nil }
        return bassValue[index % 2048]
    }

    var latestBassIndex: Int {
        lock.lock(); defer { lock.unlock() }
        return bassLatest
    }

    private func pushBass(_ s: Float) {
        let a = Float(min(1, 2 * Double.pi * 150 / sampleRate))
        lowPass += a * (s - lowPass)
        bassSum += lowPass * lowPass
        bassCount += 1
        guard bassCount >= Int(sampleRate / 100) else { return }
        let rms = sqrt(bassSum / Float(bassCount))
        bassSum = 0
        bassCount = 0
        lock.lock()
        let index = Int((basePosition + Double(framesTotal - baseFrame) / sampleRate) * 100)
        if index >= 0 {
            bassValue[index % 2048] = rms
            bassTag[index % 2048] = index
            bassLatest = index
        }
        lock.unlock()
    }

    private init() {
        vDSP_hann_window(&hann, vDSP_Length(2048), Int32(vDSP_HANN_NORM))
        fftSetup = vDSP_create_fftsetup(vDSP_Length(11), FFTRadix(kFFTRadix2))   // 2^11 = 2048
    }

    func prepare(sampleRate sr: Double, channels ch: Int, interleaved il: Bool) {
        lock.lock()
        sampleRate = max(8000, sr)
        channels = max(1, ch)
        interleaved = il
        ready = fftSetup != nil
        lock.unlock()
    }

    /// Gọi trên luồng âm thanh cho mỗi đệm tap — chỉ khi feedEnergy bật
    /// (bài cũ trong crossfade ngừng ghi để không lẫn beat của hai bài).
    /// Không lock trong đường nóng: cấu hình chỉ đổi ở prepare() trước khi phát.
    func feed(_ list: UnsafeMutablePointer<AudioBufferList>, frames: Int) {
        guard frames > 0 else { return }
        let buffers = UnsafeMutableAudioBufferListPointer(list)
        if interleaved {
            guard let data = buffers.first?.mData?.assumingMemoryBound(to: Float.self) else { return }
            let step = max(1, Int(buffers.first!.mNumberChannels))
            if step >= 2 {
                for f in 0..<frames {
                    let i = f * step
                    push((data[i] + data[i + 1]) * 0.5)
                }
            } else {
                for f in 0..<frames { push(data[f * step]) }
            }
        } else if buffers.count >= 2,
                  let l = buffers[0].mData?.assumingMemoryBound(to: Float.self),
                  let r = buffers[1].mData?.assumingMemoryBound(to: Float.self) {
            for f in 0..<frames { push((l[f] + r[f]) * 0.5) }
        } else if let d = buffers.first?.mData?.assumingMemoryBound(to: Float.self) {
            for f in 0..<frames { push(d[f]) }
        }
    }

    /// Nạp một mẫu mono vào vòng trượt; cứ 512 mẫu chạy một khung FFT.
    /// Chỉ luồng âm thanh gọi → không cần lock.
    private func push(_ s: Float) {
        ring[wpos] = s
        wpos = (wpos + 1) & 4095
        if wfill < 4096 { wfill += 1 }
        framesTotal += 1
        pushBass(s)
        sinceFFT += 1
        if sinceFFT >= 512 && wfill >= 2048 {
            sinceFFT = 0
            fftFrame()
        }
    }

    /// Giây phát tương ứng với thời điểm hiện tại (dùng cho beat vừa bắt).
    private func positionNow() -> Double {
        basePosition + Double(framesTotal - baseFrame - 1024) / max(1, sampleRate)
    }

    private func fftFrame() {
        guard let setup = fftSetup else { return }
        // 2048 mẫu cũ nhất→mới nhất, nhân cửa sổ Hann.
        var idx = (wpos - 2048) & 4095
        for i in 0..<2048 {
            timeDomain[i] = ring[idx] * hann[i]
            idx = (idx + 1) & 4095
        }
        realBuf = timeDomain
        imagBuf.withUnsafeMutableBufferPointer { ip in
            _ = memset(ip.baseAddress, 0, 2048 * MemoryLayout<Float>.size)
        }

        realBuf.withUnsafeMutableBufferPointer { rp in
            imagBuf.withUnsafeMutableBufferPointer { ip in
                var split = DSPSplitComplex(realp: rp.baseAddress!, imagp: ip.baseAddress!)
                vDSP_fft_zrip(setup, &split, 1, vDSP_Length(11), FFTDirection(kFFTDirection_Forward))
            }
        }

        // Phổ độ lớn các bin dương (tín hiệu real → nửa đầu là tần số dương).
        // Chỉ lấy ~60Hz–10kHz: dưới là rumble, trên là hiss không phải nhạc.
        let lo = 3, hi = 480
        var flux: Float = 0, energy: Float = 0
        realBuf.withUnsafeBufferPointer { rp in
            imagBuf.withUnsafeBufferPointer { ip in
                for i in 1..<1024 {
                    let m = sqrt(rp[i] * rp[i] + ip[i] * ip[i])
                    mag[i] = m
                    if i >= lo && i <= hi {
                        energy += m
                        let d = m - prevMag[i]
                        if d > 0 { flux += d }
                    }
                }
            }
        }
        for i in 1..<1024 { prevMag[i] = mag[i] }
        mag[0] = 0; prevMag[0] = 0
        // Câm/lặng → energy ~0, flux vô nghĩa — bỏ qua.
        guard energy > 1e-3 else { prevFlux = 0; return }
        let fluxN = flux / energy

        lock.lock()
        defer { lock.unlock() }
        let t = positionNow()

        // Cập nhật thống kê trượt.
        if fluxCount < 100 {
            fluxWin[fluxCount] = fluxN
            fluxCount += 1
        } else {
            fluxWin[fluxIdx] = fluxN
            fluxIdx = (fluxIdx + 1) % 100
        }
        var mean: Float = 0
        for i in 0..<fluxCount { mean += fluxWin[i] }
        mean /= Float(max(1, fluxCount))
        var varSum: Float = 0
        for i in 0..<fluxCount { let d = fluxWin[i] - mean; varSum += d * d }
        let std = sqrt(varSum / Float(max(1, fluxCount)))
        let thr = mean + std

        // Beat = đỉnh flux vượt ngưỡng thích ứng, cách beat trước ≥0.18s.
        if fluxN > thr * 1.05 && fluxN >= prevFlux {
            if candT < 0 { candT = t; candFlux = fluxN }
            else if fluxN > candFlux { candT = t; candFlux = fluxN }
        } else if candFlux > 0 {
            // Flux đi xuống → chốt đỉnh ứng viên.
            if candFlux > thr * 1.15 && t - lastBeatT > 0.18 {
                lastBeatT = candT
                beats.append(candT)
                // Seek lùi làm beat mới nhỏ hơn đuôi mảng — giữ sorted cho nextBeat.
                if beats.count > 1, candT < beats[beats.count - 2] { beats.sort() }
                if beats.count - storedCount >= 16 { persistDirty = true }
            }
            candT = -1; candFlux = 0
        }
        prevFlux = fluxN
    }

    /// Mốc thời gian phát mới (seek / bài mới) — giữ nguyên beats đã học.
    func anchor(position: Double) {
        lock.lock()
        baseFrame = framesTotal
        basePosition = max(0, position)
        candT = -1; candFlux = 0; prevFlux = 0
        lock.unlock()
    }

    /// Bài mới: xoá beat cũ, nạp bản đã lưu của bài này (nếu có).
    func loadSong(_ vid: String?) {
        lock.lock()
        songId = vid
        bassTag = [Int](repeating: -1, count: 2048)
        bassLatest = -1
        beats = Self.persistedBeats(vid)
        storedCount = beats.count
        lastBeatT = -10
        candT = -1; candFlux = 0; prevFlux = 0
        lock.unlock()
    }

    /// Beat kế tiếp sau `t` trong vòng `window` giây — ưu tiên beat thật đã
    /// biết (kể cả từ bản ghi lưu), không thì dự đoán theo chu kỳ trung vị.
    /// nil nếu chưa đủ dữ liệu hoặc không có beat nào trong tầm.
    func nextBeat(after t: Double, window: Double) -> Double? {
        lock.lock(); defer { lock.unlock() }
        maybePersist()
        if let b = beats.first(where: { $0 > t + 0.04 && $0 <= t + window }) { return b }
        // Beat đã biết gần `t` nhất — beats sorted nên lastIndex(where:) là đúng.
        guard let li = beats.lastIndex(where: { $0 <= t + 0.05 }), li >= 1 else { return nil }
        let last = beats[li]
        // Chu kỳ ước lượng từ ~12 beat quanh vị trí đó (không phải đuôi mảng —
        // sau seek lùi, đuôi mảng là đoạn cuối bài chứ không phải chỗ đang đứng).
        var diffs: [Double] = []
        for i in max(1, li - 12)...min(li, beats.count - 1) {
            diffs.append(beats[i] - beats[i - 1])
        }
        guard !diffs.isEmpty else { return nil }
        diffs.sort()
        let interval = diffs[diffs.count / 2]
        guard interval > 0.15, interval < 1.6 else { return nil }
        var k = ((t - last) / interval).rounded(.up)
        if k < 1 { k = 1 }
        let pred = last + k * interval
        return (pred > t + 0.04 && pred <= t + window) ? pred : nil
    }

    /// Khoảng cách beat trung vị quanh vị trí `t` — lượng tử hoá độ dài hoà âm
    /// để fade kết thúc tròn nhịp thay vì cắt giữa chừng.
    func beatInterval(at t: Double) -> Double? {
        lock.lock(); defer { lock.unlock() }
        guard let li = beats.lastIndex(where: { $0 <= t + 0.05 }), li >= 1 else { return nil }
        var diffs: [Double] = []
        for i in max(1, li - 12)...min(li, beats.count - 1) { diffs.append(beats[i] - beats[i - 1]) }
        guard !diffs.isEmpty else { return nil }
        diffs.sort()
        let iv = diffs[diffs.count / 2]
        return (iv > 0.2 && iv < 1.6) ? iv : nil
    }

    // MARK: - Lưu theo bài hát

    private static let storeKey = "player.beats.v1"

    private static func persistedBeats(_ vid: String?) -> [Double] {
        guard let vid = vid,
              let map = UserDefaults.standard.dictionary(forKey: storeKey) as? [String: [Double]] else { return [] }
        return map[vid] ?? []
    }

    /// Ghi xuống đĩa khi có ≥16 beat mới (gọi từ luồng âm thanh lẫn main).
    private func flushPersist() {
        guard persistDirty, let vid = songId, !beats.isEmpty else { return }
        persistDirty = false
        storedCount = beats.count
        var map = UserDefaults.standard.dictionary(forKey: Self.storeKey) as? [String: [Double]] ?? [:]
        var merged = (map[vid] ?? []) + beats
        merged.sort()
        var deduped: [Double] = []
        deduped.reserveCapacity(merged.count)
        for t in merged where deduped.last.map({ abs($0 - t) > 0.06 }) ?? true {
            deduped.append(t)
        }
        if deduped.count > 4000 {
            deduped = (0..<4000).map { deduped[$0 * deduped.count / 4000] }
        }
        map[vid] = deduped
        UserDefaults.standard.set(map, forKey: Self.storeKey)
    }

    /// Bài dừng/đổi → ép ghi nốt beat còn chờ.
    func flush() {
        lock.lock(); defer { lock.unlock() }
        maybePersist()
    }

    private func maybePersist() {
        guard persistDirty || beats.count - storedCount >= 16 else { return }
        flushPersist()
    }
}
