import Foundation
import UIKit
import AVFoundation

/// Cài đặt bộ chỉnh âm theo SimpMusic: 10 dải peaking biquad (31Hz–16kHz, Q=√2)
/// + preamp chỉ cắt (−30…0 dB) + preset (có sẵn + tự lưu) + AutoEq.
/// Lưu trong UserDefaults; nhân đôi khi đổi để kernel âm thanh biết mà tính lại hệ số.
enum EQManager {
    static let changed = Notification.Name("MochyEQChanged")

    private static let d = UserDefaults.standard

    static var enabled: Bool {
        get { return d.bool(forKey: "eq.enabled") }
        set { d.set(newValue, forKey: "eq.enabled"); bump() }
    }

    /// Profile AutoEq đang chọn ("" = không dùng). Chạy cùng tap với các dải EQ bên dưới.
    static var autoEqId: String {
        get { return d.string(forKey: "eq.autoEq") ?? "" }
        set { d.set(newValue, forKey: "eq.autoEq"); bump() }
    }

    /// 10 dải tần số cuối cùng, dB nguyên trong ±12 — đúng curve SimpMusic.
    static var bandsDb: [Float] {
        get {
            migrateIfNeeded()
            guard let s = d.string(forKey: "eq.bands") else { return Self.zeroBands }
            let v = s.split(separator: ",").compactMap { Float($0) }
            return v.count == Self.zeroBands.count ? v : Self.zeroBands
        }
        set {
            // %.1f giữ nguyên nửa dB của preset (1.5, 3.5…) — curve kéo tay luôn ra số nguyên.
            d.set(newValue.map { String(format: "%.1f", $0) }.joined(separator: ","), forKey: "eq.bands")
            bump()
        }
    }

    /// Preamp chỉ cắt (headroom): −30…0 dB, số nguyên.
    static var preampDb: Float {
        get { return max(-30, min(0, d.object(forKey: "eq.preamp") as? Float ?? 0)) }
        set {
            d.set(max(-30, min(0, (newValue * 10).rounded() / 10)), forKey: "eq.preamp")
            bump()
        }
    }

    /// Preset do người dùng lưu — mỗi mục "tên\tgainsCsv\tpreamp".
    static var savedPresets: [(name: String, bands: [Float], preamp: Float)] {
        get {
            let raw = d.stringArray(forKey: "eq.savedPresets") ?? []
            return raw.compactMap { item in
                let parts = item.components(separatedBy: "\t")
                guard parts.count == 3, !parts[0].isEmpty else { return nil }
                let bands = parts[1].split(separator: ",").compactMap { Float($0) }
                guard bands.count == zeroBands.count, let pre = Float(parts[2]) else { return nil }
                return (name: parts[0], bands: bands, preamp: pre)
            }
        }
        set {
            d.set(newValue.map { "\($0.name)\t\($0.bands.map { String(format: "%.1f", $0) }.joined(separator: ","))\t\($0.preamp)" },
                  forKey: "eq.savedPresets")
            bump()
        }
    }

    static let zeroBands = [Float](repeating: 0, count: EQBands.frequencies.count)

    /// Tăng mỗi khi cài đặt đổi — kernel so sánh để tính lại hệ số.
    private(set) static var revision = 0
    private static func bump() {
        revision += 1
        NotificationCenter.default.post(name: changed, object: nil)
    }

    // MARK: - Preset

    /// Preset có sẵn khớp đúng curve hiện tại (±0.01 dB), nil nếu là Custom.
    static func builtInPreset(for bands: [Float]) -> EQPreset? {
        return EQPresets.all.first { $0.hasCurve(bands) }
    }

    /// Preset tự lưu khớp cả curve lẫn preamp.
    static func savedPreset(for bands: [Float], preamp: Float) -> (name: String, bands: [Float], preamp: Float)? {
        return savedPresets.first { p in
            abs(p.preamp - preamp) < 0.01 && p.bands.indices.allSatisfy { i in
                abs(p.bands[i] - (i < bands.count ? bands[i] : 0)) < 0.01
            }
        }
    }

    /// Tên preset đang hiển thị: preset tự lưu > preset có sẵn > "Tùy chỉnh".
    static var activePresetName: String {
        let bands = bandsDb, pre = preampDb
        if let s = savedPreset(for: bands, preamp: pre) { return s.name }
        if let b = builtInPreset(for: bands) { return b.name }
        return L("Tùy chỉnh")
    }

    /// Áp một preset: set cả curve lẫn preamp của nó.
    static func apply(_ preset: EQPreset) {
        bandsDb = preset.bands
        preampDb = preset.preamp
    }

    /// Về flat: curve về 0, preamp về 0.
    static func reset() {
        bandsDb = zeroBands
        preampDb = 0
    }

    /// Lưu curve hiện tại thành preset tên `name` (trùng tên thì ghi đè — cách đổi preset).
    static func savePreset(named name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        var list = savedPresets
        list.removeAll { $0.name == trimmed }
        list.append((trimmed, bandsDb, preampDb))
        savedPresets = list
    }

    static func deletePreset(named name: String) {
        savedPresets = savedPresets.filter { $0.name != name }
    }

    // MARK: - Di trú từ bản cũ (preset + bass/treble + bandOffsets)

    private static var migrated = false
    private static func migrateIfNeeded() {
        guard !migrated else { return }
        migrated = true
        guard d.string(forKey: "eq.bands") == nil else { return }
        // Bản cũ lưu presetId + bass/treble + offsets — quy về curve 10 dải một lần.
        let legacy: [String: [Float]] = [
            "flat":      [0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
            "bass":      [6, 5, 4, 2, 1, 0, 0, 0, 0, 0],
            "treble":    [0, 0, 0, 0, 0, 1, 2, 4, 5, 6],
            "vocal":     [-2, -1, 0, 2, 4, 4, 3, 1, 0, -1],
            "rock":      [5, 4, 2, 0, -1, -1, 0, 2, 4, 5],
            "pop":       [-1, 1, 3, 4, 3, 0, -1, -1, 0, 1],
            "jazz":      [3, 2, 1, 2, 0, -1, 0, 1, 2, 3],
            "classical": [4, 3, 2, 1, 0, 0, 0, 1, 3, 4]
        ]
        var b = legacy[d.string(forKey: "eq.preset") ?? "flat"] ?? zeroBands
        let bass = d.object(forKey: "eq.bass") as? Float ?? 0
        let treble = d.object(forKey: "eq.treble") as? Float ?? 0
        b[0] = max(-12, min(12, b[0] + bass * 0.6))
        b[1] = max(-12, min(12, b[1] + bass * 0.4))
        b[8] = max(-12, min(12, b[8] + treble * 0.4))
        b[9] = max(-12, min(12, b[9] + treble * 0.6))
        if let s = d.string(forKey: "eq.bandOffsets") {
            let offs = s.split(separator: ",").compactMap { Float($0) }
            for i in 0..<min(b.count, offs.count) { b[i] = max(-12, min(12, b[i] + offs[i])) }
        }
        // Curve mới chỉ nhận dB nguyên — làm tròn cho khớp.
        d.set(b.map { String(format: "%.0f", $0) }.joined(separator: ","), forKey: "eq.bands")
        ["eq.preset", "eq.bass", "eq.treble", "eq.bandOffsets"].forEach { d.removeObject(forKey: $0) }
    }
}

/// Preset có sẵn của SimpMusic — tên theo thứ tự Spotify, gains tự viết theo nghĩa tên,
/// preamp = headroom (kéo boost cao nhất xuống 0).
struct EQPreset {
    let name: String
    let bands: [Float]   // 10 dải 31Hz…16kHz, dB nguyên ±12
    let preamp: Float

    func hasCurve(_ other: [Float]) -> Bool {
        return bands.indices.allSatisfy { i in abs(bands[i] - (i < other.count ? other[i] : 0)) < 0.01 }
    }
}

enum EQPresets {
    private static func preset(_ name: String, _ bands: [Float]) -> EQPreset {
        let loudest = bands.max() ?? 0
        return EQPreset(name: name, bands: bands, preamp: loudest > 0 ? -loudest : 0)
    }

    /// Thứ tự hiển thị — giữ nguyên list của SimpMusic.
    static let all: [EQPreset] = [
        preset("Flat",          [0, 0, 0, 0, 0, 0, 0, 0, 0, 0]),
        preset("Acoustic",      [4, 4, 3, 1, 1.5, 1.5, 3, 3.5, 3, 1.5]),
        preset("Bass booster",  [6, 5.5, 4.5, 2.5, 0.5, 0, 0, 0, 0, 0]),
        preset("Bass reducer",  [-6, -5.5, -4.5, -2.5, -0.5, 0, 0, 0, 0, 0]),
        preset("Classical",     [4.5, 3.5, 3, 2.5, -1.5, -1.5, 0, 2, 3, 3.5]),
        preset("Dance",         [5, 6, 3.5, 0, 2, 3, 4, 4, 3, 0]),
        preset("Deep",          [6, 5, 3, 1.5, 3, 2, 0.5, -2.5, -4, -5]),
        preset("Electronic",    [5, 4.5, 1.5, 0, -1.5, 2, 1, 1.5, 4.5, 5]),
        preset("HipHop",        [6, 5, 1.5, 3, -1, -1, 1.5, -1, 2, 3]),
        preset("Jazz",          [4, 3, 1.5, 2, -1.5, -1.5, 0, 1.5, 3, 4]),
        preset("Latin",         [5, 3, 0, 0, -1.5, -1.5, -1.5, 0, 3, 5]),
        preset("Loudness",      [6, 5, 0, 0, -2, 0, -1, -5, 5, 1]),
        preset("Lounge",        [-3, -1.5, -0.5, 1.5, 4, 2.5, 0, -1.5, 2, 1]),
        preset("Piano",         [3, 2, 0, 2.5, 3, 1, 2, 4, 3, 3]),
        preset("Pop",           [-1.5, -1, 0, 2, 4, 4, 2, 0, -1, -1.5]),
        preset("RnB",           [5.5, 6, 4.5, 1, -2.5, -1, 2.5, 3, 3.5, 4]),
        preset("Rock",          [5, 4, 3, 1.5, -0.5, -1, 0.5, 3, 4, 4.5]),
        preset("Small speakers",[6, 5, 3.5, 2, 0, -0.5, 0, 1.5, 2.5, 2]),
        preset("Spoken word",   [-4, -3.5, -2, 0, 3, 4.5, 5, 4, 2, -1]),
        preset("Treble booster",[0, 0, 0, 0, 0, 0, 2.5, 4.5, 5.5, 6]),
        preset("Treble reducer",[0, 0, 0, 0, 0, 0, -2.5, -4.5, -5.5, -6]),
        preset("Vocal booster", [-2.5, -3, -2.5, 1.5, 4, 4, 3.5, 2, 0, -1.5])
    ]
}

/// Nhãn tần số ngắn cho 10 dải — khớp EQUALIZER_BAND_LABELS của SimpMusic.
enum EQBands {
    static let frequencies: [Double] = [31, 62, 125, 250, 500, 1000, 2000, 4000, 8000, 16000]
    static let labels: [String] = ["31", "62", "125", "250", "500", "1k", "2k", "4k", "8k", "16k"]
    /// Q = √2 — khớp `width=1.41` của ffmpeg/AutoEq bên SimpMusic.
    static let q: Double = 1.4142135623730951
}

/// Nhân EQ 10 dải (peaking, công thức RBJ) chạy trực tiếp trên buffer float của audio tap.
/// Mỗi kênh một chuỗi 10 biquad nối tiếp (direct form I) — nhẹ CPU, không cần framework thêm.
/// Preamp (chỉ cắt) đặt trước chuỗi filter — giống desktop SimpMusic (volume trước equalizer).
final class EQKernel {
    private static let q = EQBands.q

    private struct Biquad {
        var b0: Double = 1, b1: Double = 0, b2: Double = 0
        var a1: Double = 0, a2: Double = 0
        var x1: Double = 0, x2: Double = 0, y1: Double = 0, y2: Double = 0
    }

    private let sampleRate: Double
    private let channels: Int
    private var filters: [Biquad]     // AutoEq (nếu có) + 10 dải graphic — hệ số chung mọi kênh
    private var states: [[Biquad]]    // [kênh][filter] — trạng thái từng kênh
    private var preamp: Double = 1    // preamp người dùng × preamp profile AutoEq
    private var bypass = true         // curve phẳng → bỏ qua xử lý, buffer đi thẳng
    private var lastRevision = -1

    init?(sampleRate: Double, channels: Int) {
        guard sampleRate > 0, channels > 0, channels <= 8 else { return nil }
        self.sampleRate = sampleRate
        self.channels = channels
        filters = []
        states = []
    }

    /// Gọi đầu mỗi buffer: tính lại hệ số khi cài đặt đổi (rẻ, ~20 biquad).
    private func syncIfNeeded() {
        let rev = EQManager.revision
        guard rev != lastRevision else { return }
        lastRevision = rev
        var specs: [(kind: AutoEqFilter.Kind, freq: Double, gainDB: Double, q: Double)] = []
        var autoEqPreamp = 1.0
        if let profile = AutoEq.profile(id: EQManager.autoEqId) {
            autoEqPreamp = profile.preampGain
            for f in profile.filters {
                specs.append((f.kind, f.freq, f.gainDB, f.q))
            }
        }
        let bands = EQManager.bandsDb
        for i in 0..<min(EQBands.frequencies.count, bands.count) {
            specs.append((.peaking, EQBands.frequencies[i], Double(bands[i]), EQKernel.q))
        }
        filters = specs.map { EQKernel.design(kind: $0.kind, frequency: $0.freq, gainDB: $0.gainDB, q: $0.q, sampleRate: sampleRate) }
        if states.count != channels || (states.first?.count ?? 0) != filters.count {
            states = [[Biquad]](repeating: [Biquad](repeating: Biquad(), count: filters.count), count: channels)
        }
        let userPreamp = pow(10.0, Double(EQManager.preampDb) / 20.0)
        preamp = userPreamp * autoEqPreamp
        // Curve phẳng (không AutoEq, mọi dải = 0, preamp = 0 dB) → bypass hẳn.
        let flat = EQManager.autoEqId.isEmpty
            && bands.allSatisfy { $0 == 0 }
            && EQManager.preampDb == 0
        if flat {
            if !bypass { states = [[Biquad]](repeating: [Biquad](repeating: Biquad(), count: filters.count), count: channels) }
            bypass = true
        } else {
            bypass = false
        }
    }

    /// RBJ Audio EQ Cookbook — peaking / low-shelf / high-shelf.
    private static func design(kind: AutoEqFilter.Kind, frequency f0: Double, gainDB: Double, q: Double, sampleRate fs: Double) -> Biquad {
        var b = Biquad()
        guard gainDB != 0, f0 > 0, f0 < fs / 2 else { return b }
        let A = pow(10.0, gainDB / 40.0)
        let w0 = 2.0 * Double.pi * f0 / fs
        let cosw = cos(w0)
        // Shelf theo RBJ dùng độ dốc S = 1 (không phải Q): alpha = sin(w0)/2 * sqrt(2).
        let alpha = sin(w0) / (2.0 * q)
        let shelfAlpha = sin(w0) * 0.7071067811865476
        let a0: Double, b0: Double, b1: Double, b2: Double, a1: Double, a2: Double
        switch kind {
        case .lowShelf:
            let t = 2.0 * sqrt(A) * shelfAlpha
            b0 = A * ((A + 1) - (A - 1) * cosw + t)
            b1 = 2 * A * ((A - 1) - (A + 1) * cosw)
            b2 = A * ((A + 1) - (A - 1) * cosw - t)
            a0 = (A + 1) + (A - 1) * cosw + t
            a1 = -2 * ((A - 1) + (A + 1) * cosw)
            a2 = (A + 1) + (A - 1) * cosw - t
        case .highShelf:
            let t = 2.0 * sqrt(A) * shelfAlpha
            b0 = A * ((A + 1) + (A - 1) * cosw + t)
            b1 = -2 * A * ((A - 1) - (A + 1) * cosw)
            b2 = A * ((A + 1) + (A - 1) * cosw - t)
            a0 = (A + 1) - (A - 1) * cosw + t
            a1 = 2 * ((A - 1) - (A + 1) * cosw)
            a2 = (A + 1) - (A - 1) * cosw - t
        default:
            let a0p = 1.0 + alpha / A
            b0 = (1.0 + alpha * A) / a0p
            b1 = (-2.0 * cosw) / a0p
            b2 = (1.0 - alpha * A) / a0p
            a0 = a0p
            a1 = (-2.0 * cosw) / a0p
            a2 = (1.0 - alpha / A) / a0p
        }
        b.b0 = b0 / a0; b.b1 = b1 / a0; b.b2 = b2 / a0
        b.a1 = a1 / a0; b.a2 = a2 / a0
        return b
    }

    private func run(_ x0: Double, channel c: Int) -> Double {
        var y = x0 * preamp
        for i in 0..<filters.count {
            var s = states[c][i]
            let coef = filters[i]
            let out = coef.b0 * y + coef.b1 * s.x1 + coef.b2 * s.x2 - coef.a1 * s.y1 - coef.a2 * s.y2
            s.x2 = s.x1; s.x1 = y
            s.y2 = s.y1; s.y1 = out
            states[c][i] = s
            y = out
        }
        return y
    }

    /// Xử lý buffer float32 (interleaved hoặc planar) in-place.
    func process(_ list: UnsafeMutablePointer<AudioBufferList>, frames: Int, interleaved: Bool) {
        syncIfNeeded()
        if bypass { return }
        let buffers = UnsafeMutableAudioBufferListPointer(list)
        if interleaved {
            guard let data = buffers.first?.mData?.assumingMemoryBound(to: Float.self),
                  buffers.first != nil else { return }
            let step = max(1, Int(buffers.first!.mNumberChannels))
            let n = min(step, channels)
            for f in 0..<frames {
                let base = f * step
                for c in 0..<n {
                    data[base + c] = Float(run(Double(data[base + c]), channel: c))
                }
            }
        } else {
            for (c, buffer) in buffers.enumerated() where c < channels {
                guard let data = buffer.mData?.assumingMemoryBound(to: Float.self) else { continue }
                for f in 0..<frames {
                    data[f] = Float(run(Double(data[f]), channel: c))
                }
            }
        }
    }
}
