import Foundation
import UIKit
import AVFoundation

/// Cài đặt bộ chỉnh âm (EQ): công tắc, preset và hai thanh Bass/Treble.
/// Lưu trong UserDefaults; nhân đôi khi đổi để kernel âm thanh biết mà tính lại hệ số.
enum EQManager {
    static let changed = Notification.Name("MochyEQChanged")

    private static let d = UserDefaults.standard

    static var enabled: Bool {
        get { return d.bool(forKey: "eq.enabled") }
        set {
            d.set(newValue, forKey: "eq.enabled")
            bump()
        }
    }

    static var presetId: String {
        get { return d.string(forKey: "eq.preset") ?? "flat" }
        set { d.set(newValue, forKey: "eq.preset"); bump() }
    }

    /// Bass/Treble ±12 dB — cộng dồn vào các dải biên của preset.
    static var bass: Float {
        get { return d.object(forKey: "eq.bass") as? Float ?? 0 }
        set { d.set(newValue, forKey: "eq.bass"); bump() }
    }
    static var treble: Float {
        get { return d.object(forKey: "eq.treble") as? Float ?? 0 }
        set { d.set(newValue, forKey: "eq.treble"); bump() }
    }

    /// Độ lệch từng dải do người dùng kéo tay trên graphic EQ — cộng dồn lên preset + bass/treble.
    static var bandOffsets: [Float] {
        get {
            guard let s = d.string(forKey: "eq.bandOffsets") else { return Self.zeroBands }
            let v = s.split(separator: ",").compactMap { Float($0) }
            return v.count == Self.zeroBands.count ? v : Self.zeroBands
        }
        set {
            d.set(newValue.map { String(format: "%.1f", $0) }.joined(separator: ","), forKey: "eq.bandOffsets")
            bump()
        }
    }

    static let zeroBands = [Float](repeating: 0, count: EQPreset.flat.bands.count)

    /// Tăng mỗi khi cài đặt đổi — kernel so sánh để tính lại hệ số.
    private(set) static var revision = 0
    private static func bump() {
        revision += 1
        NotificationCenter.default.post(name: changed, object: nil)
    }

    static var preset: EQPreset {
        return EQPreset.all.first { $0.id == presetId } ?? .flat
    }

    /// 10 dải tần số cuối cùng (preset + bass/treble), clamp ±12 dB.
    static func bands() -> [Float] {
        var b = preset.bands
        b[0] = clamp(b[0] + bass * 0.6)
        b[1] = clamp(b[1] + bass * 0.4)
        b[8] = clamp(b[8] + treble * 0.4)
        b[9] = clamp(b[9] + treble * 0.6)
        for i in 0..<min(b.count, bandOffsets.count) {
            b[i] = clamp(b[i] + bandOffsets[i])
        }
        return b
    }

    private static func clamp(_ v: Float) -> Float { return max(-12, min(12, v)) }
}

struct EQPreset {
    let id: String
    let name: String
    let icon: String
    let bands: [Float]   // 10 dải 32Hz…16kHz, đơn vị dB

    static let flat      = EQPreset(id: "flat",      name: L("Phẳng"),        icon: "equal",              bands: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0])
    static let bassBoost = EQPreset(id: "bass",      name: L("Bass mạnh"),    icon: "speaker.wave.3.fill", bands: [6, 5, 4, 2, 1, 0, 0, 0, 0, 0])
    static let treble    = EQPreset(id: "treble",    name: L("Treble mạnh"),  icon: "waveform",            bands: [0, 0, 0, 0, 0, 1, 2, 4, 5, 6])
    static let vocal     = EQPreset(id: "vocal",     name: L("Giọng hát"),     icon: "mic.fill",            bands: [-2, -1, 0, 2, 4, 4, 3, 1, 0, -1])
    static let rock      = EQPreset(id: "rock",      name: L("Rock"),          icon: "guitars.fill",        bands: [5, 4, 2, 0, -1, -1, 0, 2, 4, 5])
    static let pop       = EQPreset(id: "pop",       name: L("Pop"),           icon: "music.note",          bands: [-1, 1, 3, 4, 3, 0, -1, -1, 0, 1])
    static let jazz      = EQPreset(id: "jazz",      name: L("Jazz"),          icon: "pianokeys",           bands: [3, 2, 1, 2, 0, -1, 0, 1, 2, 3])
    static let classical = EQPreset(id: "classical", name: L("Cổ điển"),       icon: "music.note.list",     bands: [4, 3, 2, 1, 0, 0, 0, 1, 3, 4])

    static let all: [EQPreset] = [.flat, .bassBoost, .treble, .vocal, .rock, .pop, .jazz, .classical]
}

/// Nhân EQ 10 dải (peaking, công thức RBJ) chạy trực tiếp trên buffer float của audio tap.
/// Mỗi kênh một chuỗi 10 biquad nối tiếp (direct form I) — nhẹ CPU, không cần framework thêm.
final class EQKernel {
    static let frequencies: [Double] = [32, 64, 125, 250, 500, 1000, 2000, 4000, 8000, 16000]
    private static let q: Double = 1.1

    private struct Biquad {
        var b0: Double = 1, b1: Double = 0, b2: Double = 0
        var a1: Double = 0, a2: Double = 0
        var x1: Double = 0, x2: Double = 0, y1: Double = 0, y2: Double = 0
    }

    private let sampleRate: Double
    private let channels: Int
    private var bands: [Biquad]      // hệ số chung cho mọi kênh
    private var states: [[Biquad]]   // [kênh][dải] — trạng thái từng kênh
    private var lastRevision = -1

    init?(sampleRate: Double, channels: Int) {
        guard sampleRate > 0, channels > 0, channels <= 8 else { return nil }
        self.sampleRate = sampleRate
        self.channels = channels
        bands = [Biquad](repeating: Biquad(), count: EQPreset.flat.bands.count)
        states = [[Biquad]](repeating: [Biquad](repeating: Biquad(), count: bands.count), count: channels)
    }

    /// Gọi đầu mỗi buffer: tính lại hệ số khi cài đặt đổi (rẻ, ~10 biquad).
    private func syncIfNeeded() {
        let rev = EQManager.revision
        guard rev != lastRevision else { return }
        lastRevision = rev
        let gains = EQManager.bands()
        for i in 0..<min(bands.count, gains.count) {
            bands[i] = EQKernel.design(frequency: EQKernel.frequencies[i], gainDB: Double(gains[i]),
                                       q: EQKernel.q, sampleRate: sampleRate)
        }
    }

    /// RBJ Audio EQ Cookbook — peaking EQ.
    private static func design(frequency f0: Double, gainDB: Double, q: Double, sampleRate fs: Double) -> Biquad {
        var b = Biquad()
        guard gainDB != 0, f0 > 0, f0 < fs / 2 else { return b }
        let A = pow(10.0, gainDB / 40.0)
        let w0 = 2.0 * Double.pi * f0 / fs
        let cosw = cos(w0)
        let alpha = sin(w0) / (2.0 * q)
        let a0 = 1.0 + alpha / A
        b.b0 = (1.0 + alpha * A) / a0
        b.b1 = (-2.0 * cosw) / a0
        b.b2 = (1.0 - alpha * A) / a0
        b.a1 = (-2.0 * cosw) / a0
        b.a2 = (1.0 - alpha / A) / a0
        return b
    }

    private func run(_ x: Double, channel c: Int) -> Double {
        var y = x
        for i in 0..<bands.count {
            var s = states[c][i]
            let coef = bands[i]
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
