import Foundation
import AVFoundation
import MediaToolbox
import UIKit
import MilyanCore

extension Notification.Name {
    static let reverbChanged = Notification.Name("MochyiOSReverbChanged")
}

/// Kiểu phòng vang.
enum ReverbPreset: Int, CaseIterable {
    case small = 0, hall, cathedral
    var title: String {
        switch self {
        case .small: return L("Phòng nhỏ")
        case .hall: return L("Hội trường")
        case .cathedral: return L("Nhà thờ")
        }
    }
    /// Kích thước phòng (độ dài đuôi vang) và độ hút cao tần.
    var room: Float {
        switch self {
        case .small: return 0.45
        case .hall: return 0.75
        case .cathedral: return 0.93
        }
    }
    var damping: Float {
        switch self {
        case .small: return 0.55
        case .hall: return 0.40
        case .cathedral: return 0.25
        }
    }
}

/// Cài đặt reverb (lưu UserDefaults). Bộ xử lý âm thanh đọc trực tiếp các giá trị này nên chỉnh thanh là nghe thay đổi ngay.
enum ReverbSettings {
    private static let defaults = UserDefaults.standard

    static var enabled: Bool {
        get { return defaults.bool(forKey: "reverb.enabled") }
        set { defaults.set(newValue, forKey: "reverb.enabled"); sync(); NotificationCenter.default.post(name: .reverbChanged, object: nil) }
    }
    /// Độ vang 0...1.
    static var amount: Float {
        get { return defaults.object(forKey: "reverb.amount") == nil ? 0.35 : defaults.float(forKey: "reverb.amount") }
        set { defaults.set(min(1, max(0, newValue)), forKey: "reverb.amount"); sync() }
    }
    static var preset: ReverbPreset {
        get { return ReverbPreset(rawValue: defaults.integer(forKey: "reverb.preset")) ?? .hall }
        set { defaults.set(newValue.rawValue, forKey: "reverb.preset"); sync() }
    }

    /// Đẩy giá trị sang vùng nhớ mà luồng âm thanh đọc.
    static func sync() {
        // Reverb chỉ thật sự "ướt" khi được bật — tap có thể được gắn chỉ để đo mức cho cảm ứng nhạc.
        ReverbParams.shared.wet = enabled ? amount : 0
        ReverbParams.shared.room = preset.room
        ReverbParams.shared.damping = preset.damping
    }
}

/// Cài đặt "Hát karaoke" (nhỏ lời, nổi nhạc): giảm kênh giữa stereo — giọng hát thường nằm giữa,
/// nhạc cụ trải rộng hai bên nên vẫn đầy đặn. Giá trị 0…1 = độ nhỏ lời.
enum KaraokeSettings {
    private static let defaults = UserDefaults.standard

    static var amount: Float {
        get { return defaults.object(forKey: "karaoke.amount") == nil ? 0 : defaults.float(forKey: "karaoke.amount") }
        set {
            defaults.set(min(1, max(0, newValue)), forKey: "karaoke.amount")
            NotificationCenter.default.post(name: .karaokeChanged, object: nil)
        }
    }

    static var enabled: Bool { return amount > 0.01 }
}

extension Notification.Name {
    static let karaokeChanged = Notification.Name("MochyiOSKaraokeChanged")
    static let spatialChanged = Notification.Name("MochyiOSSpatialChanged")
}

/// Cài đặt "Không gian" (spatial widening): nới rộng sân khấu nổi, giữ giọng hát neo giữa.
/// Chạy trên cùng tap với EQ/reverb nên áp dụng ngay khi đang phát.
enum SpatialSettings {
    private static let defaults = UserDefaults.standard

    static var enabled: Bool {
        get { return defaults.bool(forKey: "spatial.enabled") }
        set {
            defaults.set(newValue, forKey: "spatial.enabled")
            ReverbParams.shared.spatial = newValue ? amount : 0
            NotificationCenter.default.post(name: .spatialChanged, object: nil)
        }
    }

    /// Độ rộng 0…1.
    static var amount: Float {
        get { return defaults.object(forKey: "spatial.amount") == nil ? 0.65 : defaults.float(forKey: "spatial.amount") }
        set {
            defaults.set(min(1, max(0, newValue)), forKey: "spatial.amount")
            ReverbParams.shared.spatial = enabled ? newValue : 0
        }
    }

    /// Đẩy giá trị sang vùng nhớ luồng âm thanh đọc (gọi khi gắn tap).
    static func sync() {
        ReverbParams.shared.spatial = enabled ? amount : 0
    }
}

/// Tham số dùng chung giữa giao diện và luồng âm thanh (đọc/ghi số đơn giản, lệch một nhịp cũng không sao).
final class ReverbParams {
    static let shared = ReverbParams()
    var wet: Float = 0.35
    var room: Float = 0.75
    var damping: Float = 0.4
    /// Trạng thái hiển thị cho người dùng (để biết reverb có đang chạy trên bài này không).
    var status: String = L("Chưa gắn vào bài nào")
    var frames: Int = 0
    /// Mức năng lượng tức thời (RMS ~0…1) đo trên luồng âm thanh — điều khiển cảm ứng nhạc.
    var level: Float = 0
    /// Tổng số frame đã đo — PlayerEngine dùng để biết tap có thật sự đang chạy.
    var levelFrames: Int64 = 0
    /// Độ rộng hiệu ứng không gian 0…1 (0 = tắt). Luồng âm thanh đọc trực tiếp.
    var spatial: Float = 0
}

/// Reverb kiểu Freeverb (Schroeder/Moorer): 8 bộ lọc lược song song + 4 bộ lọc thông-tất qua mỗi kênh.
/// Lõi DSP chạy bằng Rust (milyan-core); lớp này chỉ chuyển buffer qua lại với C.
final class ReverbDSP {
    private var dsp: OpaquePointer?
    private(set) var ready = false
    /// Định dạng Float32 → được phép đo mức năng lượng cho cảm ứng nhạc.
    private var levelOK = false
    private var interleaved = false
    private var channels = 2
    /// Bộ chỉnh âm 10 dải chạy chung tap này (LovelyMusic-style EQ).
    private var eq: EQKernel?
    /// Tap của bài đang hòa âm nhỏ dần (outgoing) phải ngừng ghi năng lượng — nếu không
    /// hai tap cùng ghi làm mốc thời gian onset chạy nhanh gấp đôi suốt thời gian fade.
    var feedEnergy = true

    /// Bộ lọc DJ khi AutoMix chuyển bài (port SimpMusic): 0 tắt, 1 low-pass, 2 high-pass.
    var djType = 0
    var djCutoff: Float = 20000
    var djBassCut: Float = 0     // 0…1: rút bass bài cũ (bass swap)
    var djEcho: Float = 0        // 0…1: độ to tiếng vọng đuôi bài
    var djEchoSeconds = 0.5      // một beat của bài cũ
    private var lowState = [Float](repeating: 0, count: 4)
    private var echoRing: [Float] = []   // 4 kênh, mỗi kênh tối đa 1.5 giây
    private var echoLength = 0
    private var echoPos = 0
    private var djRate = 44100.0
    private var djState = [Float](repeating: 0, count: 8)   // z1, z2 cho tối đa 8/2 kênh

    private func applyDJ(_ list: UnsafeMutablePointer<AudioBufferList>, frames: Int) {
        let type = djType
        guard type != 0, levelOK else { return }
        // Biquad RBJ, Q = 0.707.
        let f = min(Double(djCutoff), djRate * 0.45)
        let w = 2 * Double.pi * max(10, f) / djRate
        let c = cos(w), alpha = sin(w) / (2 * 0.7071), a0 = 1 + alpha
        let edge = type == 1 ? (1 - c) / 2 : (1 + c) / 2
        let b0 = Float(edge / a0)
        let b1 = Float((type == 1 ? 1 - c : -(1 + c)) / a0)
        let a1 = Float(-2 * c / a0), a2 = Float((1 - alpha) / a0)
        let bassCut = djBassCut, echo = djEcho
        let lowA = Float(min(1, 2 * Double.pi * 180 / djRate))
        let delay = max(1, min(echoLength - 1, Int(djEchoSeconds * djRate)))
        var channel = 0
        for buffer in UnsafeMutableAudioBufferListPointer(list) {
            guard let data = buffer.mData?.assumingMemoryBound(to: Float.self) else { continue }
            let step = max(1, Int(buffer.mNumberChannels))
            for ch in 0..<step where channel < 4 {
                var z1 = djState[channel * 2], z2 = djState[channel * 2 + 1]
                for i in 0..<frames {
                    let x = data[i * step + ch]
                    let y = b0 * x + z1
                    z1 = b1 * x - a1 * y + z2
                    z2 = b0 * x - a2 * y
                    var out = y
                    if type == 1, echoLength > 1 {   // chỉ bài đang ra
                        lowState[channel] += lowA * (out - lowState[channel])
                        out -= bassCut * lowState[channel]
                        let w = (echoPos + i) % echoLength
                        let r = (w - delay + echoLength) % echoLength
                        let tail = echoRing[channel * echoLength + r]
                        echoRing[channel * echoLength + w] = out + tail * 0.45
                        out += tail * echo
                    }
                    data[i * step + ch] = out
                }
                djState[channel * 2] = z1
                djState[channel * 2 + 1] = z2
                channel += 1
            }
        }
        if echoLength > 1 { echoPos = (echoPos + frames) % echoLength }
    }
    /// Vòng đệm kênh side cho hiệu ứng không gian (~12ms trễ).
    private var spatialRing: [Float] = []
    private var spatialPos = 0

    init() { dsp = milyan_reverb_create() }
    deinit { milyan_reverb_destroy(dsp) }

    /// Gọi khi biết định dạng âm thanh. Chỉ hỗ trợ Float32 (định dạng thường gặp trên iOS); khác thì bỏ qua (nghe như cũ).
    func prepare(_ asbd: AudioStreamBasicDescription) {
        let isFloat = (asbd.mFormatFlags & kAudioFormatFlagIsFloat) != 0 && asbd.mBitsPerChannel == 32
        levelOK = isFloat
        djRate = asbd.mSampleRate
        echoLength = max(1, Int(djRate * 1.5))
        echoRing = [Float](repeating: 0, count: echoLength * 4)
        echoPos = 0
        guard isFloat else {
            ready = false
            ReverbParams.shared.status = Lf("Không áp dụng được: định dạng âm thanh %@-bit không hỗ trợ", asbd.mBitsPerChannel)
            return
        }
        guard let dsp = dsp else { ready = false; return }
        interleaved = (asbd.mFormatFlags & kAudioFormatFlagIsNonInterleaved) == 0
        channels = Int(asbd.mChannelsPerFrame)
        eq = EQKernel(sampleRate: asbd.mSampleRate, channels: channels)
        spatialRing = [Float](repeating: 0, count: max(16, Int(asbd.mSampleRate * 0.012)))
        spatialPos = 0
        AudioEnergy.shared.prepare(sampleRate: asbd.mSampleRate)
        BeatDetector.shared.prepare(sampleRate: asbd.mSampleRate, channels: channels, interleaved: interleaved)
        ready = milyan_reverb_prepare(dsp, asbd.mSampleRate, Int32(channels), interleaved ? 1 : 0) != 0
        ReverbParams.shared.status = ready ? Lf("Đang hoạt động (%@ Hz, %@ kênh)", Int(asbd.mSampleRate), channels) : Lf("Không áp dụng được: %@ kênh", channels)
    }

    /// Đo RMS trên luồng âm thanh (lấy mẫu thưa ~256 điểm/đệm để nhẹ CPU trên luồng realtime).
    /// Luôn chạy kể cả khi reverb tắt — cảm ứng nhạc cần mức năng lượng.
    private func measureLevel(_ list: UnsafeMutablePointer<AudioBufferList>, frames: Int) {
        let buffers = UnsafeMutableAudioBufferListPointer(list)
        var sum: Float = 0
        var n = 0
        let stride = max(1, frames / 256)
        for buffer in buffers {
            guard let data = buffer.mData?.assumingMemoryBound(to: Float.self) else { continue }
            var i = 0
            while i < frames {
                let v = data[i]
                sum += v * v
                n += 1
                i += stride
            }
        }
        if n > 0 {
            let rms = sqrt(sum / Float(n))
            ReverbParams.shared.level = rms
            ReverbParams.shared.levelFrames &+= Int64(frames)
            if feedEnergy {
                AudioEnergy.shared.record(rms: rms, frames: frames)
                BeatDetector.shared.feed(list, frames: frames)
            }
        }
    }

    /// Giảm giọng hát bằng mid/side: giọng thường ở kênh giữa, nhạc cụ ở hai bên.
    /// amount 0…1 → kênh giữa bị nén tới 85%, hai bên giữ nguyên → lời nhỏ đi, nhạc nổi lên.
    private static func vocalReduce(_ list: UnsafeMutablePointer<AudioBufferList>, frames: Int,
                                    interleaved: Bool, channels: Int, amount: Float) {
        guard channels >= 2 else { return }
        let midGain = 1.0 - 0.85 * Double(amount)
        let buffers = UnsafeMutableAudioBufferListPointer(list)
        if interleaved {
            guard let data = buffers.first?.mData?.assumingMemoryBound(to: Float.self) else { return }
            let step = max(1, Int(buffers.first!.mNumberChannels))
            for f in 0..<frames {
                let i = f * step
                let l = Double(data[i]), r = Double(data[i + 1])
                let mid = (l + r) * 0.5, side = (l - r) * 0.5
                let m = mid * midGain
                data[i] = Float(m + side)
                data[i + 1] = Float(m - side)
            }
        } else {
            guard buffers.count >= 2,
                  let left = buffers[0].mData?.assumingMemoryBound(to: Float.self),
                  let right = buffers[1].mData?.assumingMemoryBound(to: Float.self) else { return }
            for f in 0..<frames {
                let l = Double(left[f]), r = Double(right[f])
                let mid = (l + r) * 0.5, side = (l - r) * 0.5
                let m = mid * midGain
                left[f] = Float(m + side)
                right[f] = Float(m - side)
            }
        }
    }

    /// Hiệu ứng "không gian": khuếch đại kênh side (mid/giọng hát giữ nguyên ở giữa)
    /// rồi trộn thêm thành phần side trễ ~12ms — hai kênh tai nghe nhận tín hiệu hơi
    /// lệch pha nên sân khấu nghe rộng và có chiều sâu hơn. Chỉ chạy trên stereo.
    private func spatialWiden(_ list: UnsafeMutablePointer<AudioBufferList>, frames: Int,
                              interleaved: Bool, amount: Float) {
        guard !spatialRing.isEmpty else { return }
        let width = 1.0 + 0.9 * Double(amount)
        let decor = 0.35 * Double(amount)
        let buffers = UnsafeMutableAudioBufferListPointer(list)
        func widen(_ l: Float, _ r: Float) -> (Float, Float) {
            let mid = (Double(l) + Double(r)) * 0.5
            let side = (Double(l) - Double(r)) * 0.5
            let delayed = Double(spatialRing[spatialPos])
            spatialRing[spatialPos] = Float(side)
            spatialPos += 1
            if spatialPos >= spatialRing.count { spatialPos = 0 }
            let s = side * width, d = delayed * decor
            return (Float(mid + s + d), Float(mid - s - d))
        }
        if interleaved {
            guard let data = buffers.first?.mData?.assumingMemoryBound(to: Float.self) else { return }
            let step = max(1, Int(buffers.first!.mNumberChannels))
            for f in 0..<frames {
                let i = f * step
                let (l, r) = widen(data[i], data[i + 1])
                data[i] = l
                data[i + 1] = r
            }
        } else {
            guard buffers.count >= 2,
                  let left = buffers[0].mData?.assumingMemoryBound(to: Float.self),
                  let right = buffers[1].mData?.assumingMemoryBound(to: Float.self) else { return }
            for f in 0..<frames {
                let (l, r) = widen(left[f], right[f])
                left[f] = l
                right[f] = r
            }
        }
    }

    func process(_ list: UnsafeMutablePointer<AudioBufferList>, frames: Int) {
        guard frames > 0 else { return }
        defer { applyDJ(list, frames: frames) }   // lọc sau cùng, sau khi đã đo mức
        // Đo mức trước cả khi kiểm tra DSP: tap có thể chỉ tồn tại để nuôi cảm ứng nhạc.
        // EQ + karaoke chạy kể cả khi reverb/DSP lỗi — chỉ cần định dạng float.
        if EQManager.enabled, let eq = eq {
            eq.process(list, frames: frames, interleaved: interleaved)
        }
        let karaoke = KaraokeSettings.amount
        if karaoke > 0.01 {
            Self.vocalReduce(list, frames: frames, interleaved: interleaved, channels: channels, amount: karaoke)
        }
        let spatial = ReverbParams.shared.spatial
        if spatial > 0.01, channels == 2 {
            spatialWiden(list, frames: frames, interleaved: interleaved, amount: spatial)
        }
        if levelOK {
            measureLevel(list, frames: frames)
        }
        guard ready, let dsp = dsp else { return }
        let params = ReverbParams.shared
        params.frames += frames
        let wet = params.wet
        if wet < 0.005 { return }
        let buffers = UnsafeMutableAudioBufferListPointer(list)

        if interleaved {
            guard let first = buffers.first, let data = first.mData?.assumingMemoryBound(to: Float.self) else { return }
            let step = max(1, Int(first.mNumberChannels))
            milyan_reverb_process_interleaved(dsp, data, frames, Int32(step), wet, params.room, params.damping)
        } else {
            guard buffers.count >= 1, let left = buffers[0].mData?.assumingMemoryBound(to: Float.self) else { return }
            let right: UnsafeMutablePointer<Float>? = buffers.count >= 2 ? buffers[1].mData?.assumingMemoryBound(to: Float.self) : nil
            milyan_reverb_process_planar(dsp, left, right, frames, wet, params.room, params.damping)
        }
    }
}

// MARK: - Gắn vào luồng phát (MTAudioProcessingTap)

private let reverbTapInit: MTAudioProcessingTapInitCallback = { _, clientInfo, tapStorageOut in
    tapStorageOut.pointee = clientInfo
}

private let reverbTapFinalize: MTAudioProcessingTapFinalizeCallback = { tap in
    Unmanaged<ReverbDSP>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).release()
}

private let reverbTapPrepare: MTAudioProcessingTapPrepareCallback = { tap, _, format in
    let dsp = Unmanaged<ReverbDSP>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).takeUnretainedValue()
    dsp.prepare(format.pointee)
}

private let reverbTapUnprepare: MTAudioProcessingTapUnprepareCallback = { _ in }

private let reverbTapProcess: MTAudioProcessingTapProcessCallback = { tap, frames, _, bufferList, framesOut, flagsOut in
    let status = MTAudioProcessingTapGetSourceAudio(tap, frames, bufferList, flagsOut, nil, framesOut)
    guard status == noErr else { return }
    let dsp = Unmanaged<ReverbDSP>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).takeUnretainedValue()
    dsp.process(bufferList, frames: Int(framesOut.pointee))
}

enum ReverbTap {
    /// Tạo audioMix có gắn bộ reverb cho đoạn âm thanh của bài; nil nếu không gắn được (khi đó nghe như cũ).
    /// Trả kèm ReverbDSP để PlayerEngine điều khiển việc ghi năng lượng karaoke.
    static func makeMix(for track: AVAssetTrack) -> (AVAudioMix?, ReverbDSP?) {
        ReverbSettings.sync()
        SpatialSettings.sync()
        let dsp = ReverbDSP()
        var callbacks = MTAudioProcessingTapCallbacks(
            version: kMTAudioProcessingTapCallbacksVersion_0,
            clientInfo: Unmanaged.passRetained(dsp).toOpaque(),
            init: reverbTapInit,
            finalize: reverbTapFinalize,
            prepare: reverbTapPrepare,
            unprepare: reverbTapUnprepare,
            process: reverbTapProcess)
        var tap: Unmanaged<MTAudioProcessingTap>?
        let status = MTAudioProcessingTapCreate(kCFAllocatorDefault, &callbacks, kMTAudioProcessingTapCreationFlag_PostEffects, &tap)
        guard status == noErr, let tap = tap?.takeUnretainedValue() else {
            Unmanaged.passUnretained(dsp).release()
            ReverbParams.shared.status = Lf("Không tạo được bộ lọc (mã %@)", status)
            return (nil, nil)
        }
        ReverbParams.shared.status = L("Đã gắn, đang chờ âm thanh…")
        ReverbParams.shared.frames = 0
        let params = AVMutableAudioMixInputParameters(track: track)
        params.audioTapProcessor = tap
        let mix = AVMutableAudioMix()
        mix.inputParameters = [params]
        return (mix, dsp)
    }
}

// MARK: - Điều khiển reverb dùng chung

/// Cụm điều khiển reverb (công tắc, độ vang, kiểu phòng, trạng thái) — nhúng được vào mọi màn hình.
final class ReverbControlsView: UIView {
    private let statusLabel = UILabel()
    private var statusTimer: Timer?
    private let toggle = M3Switch()
    private let slider = UISlider()
    private let valueLabel = UILabel()
    private let presetControl = M3Segmented(items: ReverbPreset.allCases.map { $0.title }, selected: ReverbSettings.preset.rawValue)

    override init(frame: CGRect) {
        super.init(frame: frame)
        toggle.isOn = ReverbSettings.enabled
        toggle.addTarget(self, action: #selector(toggled), for: .valueChanged)

        let title = UILabel()
        title.text = "Reverb"
        title.font = Theme.heavy(20)
        title.textColor = Theme.primaryText
        let titleRow = UIStackView(arrangedSubviews: [title, UIView(), toggle])
        titleRow.alignment = .center

        let amountTitle = UILabel()
        amountTitle.text = L("Độ vang")
        amountTitle.font = Theme.bold(15)
        amountTitle.textColor = Theme.primaryText
        valueLabel.font = Theme.regular(15)
        valueLabel.textColor = Theme.secondaryText
        let amountRow = UIStackView(arrangedSubviews: [amountTitle, UIView(), valueLabel])

        slider.minimumValue = 0
        slider.maximumValue = 1
        slider.value = ReverbSettings.amount
        slider.minimumTrackTintColor = Theme.accent
        slider.addTarget(self, action: #selector(sliderMoved), for: .valueChanged)

        let roomTitle = UILabel()
        roomTitle.text = L("Kiểu phòng")
        roomTitle.font = Theme.bold(15)
        roomTitle.textColor = Theme.primaryText
        presetControl.addTarget(self, action: #selector(presetChanged), for: .valueChanged)
        let presetHolder = UIView()
        presetControl.translatesAutoresizingMaskIntoConstraints = false
        presetHolder.addSubview(presetControl)
        NSLayoutConstraint.activate([
            presetControl.leadingAnchor.constraint(equalTo: presetHolder.leadingAnchor),
            presetControl.topAnchor.constraint(equalTo: presetHolder.topAnchor),
            presetControl.bottomAnchor.constraint(equalTo: presetHolder.bottomAnchor),
            presetControl.widthAnchor.constraint(equalToConstant: max(260, presetControl.bounds.width)),
            presetControl.heightAnchor.constraint(equalToConstant: 32)
        ])

        let note = UILabel()
        note.text = L("Reverb áp dụng ngay cho bài đang phát; tắt đi thì phát nguyên bản.")
        note.font = Theme.regular(12)
        note.textColor = Theme.secondaryText
        note.numberOfLines = 0

        statusLabel.font = Theme.regular(12)
        statusLabel.textColor = Theme.secondaryText
        statusLabel.numberOfLines = 0
        let stack = UIStackView(arrangedSubviews: [titleRow, amountRow, slider, roomTitle, presetHolder, statusLabel, note])
        stack.axis = .vertical
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor, constant: 4),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -4)
        ])
        updateValueLabel()
        updateEnabledLook()
        updateStatus()
        statusTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in self?.updateStatus() }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) chưa được hỗ trợ") }

    deinit { statusTimer?.invalidate() }

    private func updateStatus() {
        if !ReverbSettings.enabled { statusLabel.text = L("Đang tắt"); return }
        let p = ReverbParams.shared
        statusLabel.text = p.status + (p.frames > 0 ? Lf(" · đã xử lý %@k mẫu", p.frames / 1000) : "")
    }

    private func updateValueLabel() { valueLabel.text = "\(Int(round(slider.value * 100)))%" }

    private func updateEnabledLook() {
        let on = ReverbSettings.enabled
        slider.alpha = on ? 1 : 0.4
        presetControl.alpha = on ? 1 : 0.4
        slider.isUserInteractionEnabled = on
        presetControl.isUserInteractionEnabled = on
    }

    @objc private func toggled() {
        ReverbSettings.enabled = toggle.isOn
        updateEnabledLook()
        updateStatus()
    }

    @objc private func sliderMoved() {
        ReverbSettings.amount = slider.value
        updateValueLabel()
    }

    @objc private func presetChanged() {
        ReverbSettings.preset = ReverbPreset(rawValue: presetControl.selectedSegmentIndex) ?? .hall
    }
}

// MARK: - Bảng chỉnh reverb

/// Thẻ nổi ở đáy màn hình chứa ReverbControlsView.
final class ReverbPanelViewController: UIViewController, UIGestureRecognizerDelegate {
    private let card = UIView()

    static func present(from presenter: UIViewController) {
        let vc = ReverbPanelViewController()
        vc.modalPresentationStyle = .overFullScreen
        vc.modalTransitionStyle = .crossDissolve
        presenter.present(vc, animated: true)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor.black.withAlphaComponent(0.4)
        let dismissTap = UITapGestureRecognizer(target: self, action: #selector(close))
        dismissTap.delegate = self
        view.addGestureRecognizer(dismissTap)

        card.backgroundColor = Theme.isDark ? UIColor(white: 0.14, alpha: 1) : UIColor(white: 0.97, alpha: 1)
        card.layer.cornerRadius = 28
        card.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(card)

        let controls = ReverbControlsView()
        controls.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(controls)
        NSLayoutConstraint.activate([
            card.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 12),
            card.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -12),
            card.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -16),
            controls.topAnchor.constraint(equalTo: card.topAnchor, constant: 14),
            controls.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 18),
            controls.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -18),
            controls.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -18)
        ])
    }

    /// Chỉ chạm ra ngoài thẻ mới đóng; chạm trong thẻ để các điều khiển tự xử lý.
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        return !card.frame.contains(touch.location(in: view))
    }

    @objc private func close() {
        dismiss(animated: true) { NotificationCenter.default.post(name: .reverbChanged, object: nil) }
    }
}
