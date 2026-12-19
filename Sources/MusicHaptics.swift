import UIKit
#if canImport(CoreHaptics)
import CoreHaptics
#endif

extension Notification.Name {
    static let musicHapticsChanged = Notification.Name("MochyiOSMusicHapticsChanged")
}

/// Cài đặt "cảm ứng nhạc": rung theo năng lượng/nhịp bài hát qua Core Haptics.
/// Có công tắc chung (Cài đặt) và ghi đè theo từng bài (menu ⋯ ở màn hình đang phát).
enum MusicHapticsSettings {
    private static let defaults = UserDefaults.standard

    /// Công tắc chung. Mặc định tắt để không tốn pin cho người không dùng.
    static var enabled: Bool {
        get { return defaults.bool(forKey: "haptics.enabled") }
        set {
            defaults.set(newValue, forKey: "haptics.enabled")
            NotificationCenter.default.post(name: .musicHapticsChanged, object: nil)
        }
    }

    /// Ghi đè theo bài: videoId → bật/tắt. nil = theo công tắc chung.
    private static var overrides: [String: Bool] {
        get { return defaults.dictionary(forKey: "haptics.song") as? [String: Bool] ?? [:] }
        set { defaults.set(newValue, forKey: "haptics.song") }
    }

    static func override(for videoId: String) -> Bool? {
        return overrides[videoId]
    }

    static func setOverride(_ value: Bool?, for videoId: String) {
        var map = overrides
        if let value = value { map[videoId] = value } else { map.removeValue(forKey: videoId) }
        overrides = map
        NotificationCenter.default.post(name: .musicHapticsChanged, object: nil)
    }

    /// Thiết bị có hỗ trợ rung theo nhạc không: Core Haptics (iPhone 8+, iOS 13+) cho rung liên tục,
    /// máy khác vẫn có UIFeedbackGenerator (iOS 10+) rung theo nhịp — nên gần như luôn bật được.
    static var supported: Bool {
        return UIDevice.current.userInterfaceIdiom == .phone
    }

    /// Cảm ứng có đang bật cho bài đang phát không (công tắc chung + ghi đè theo bài).
    /// Cố tình không đòi `supported` mức Core Haptics: tap đo mức vẫn cần gắn để fallback rung được.
    static var activeForCurrentSong: Bool {
        guard enabled, PlayerEngine.shared.currentSong != nil else { return false }
        if let id = PlayerEngine.shared.currentSong?.videoId, let o = override(for: id) { return o }
        return true
    }

    /// Tap đo mức âm có cần gắn vào bài đang phát không.
    static var tapNeeded: Bool { return activeForCurrentSong }

    /// Bảo engine đồng bộ lại theo cài đặt hiện tại (gọi khi đổi cài đặt / đổi bài).
    static func refresh() {
        #if canImport(CoreHaptics)
        if #available(iOS 13.0, *) {
            if CHHapticEngine.capabilitiesForHardware().supportsHaptics {
                MusicHapticsEngine.shared.refresh()
                return
            }
        }
        #endif
        // Không có Core Haptics: rung theo nhịp bằng UIFeedbackGenerator (vẫn cần iOS 10+).
        MusicHapticsBasic.shared.refresh()
    }
}

/// Bản rung đơn giản cho máy không có Core Haptics: chỉ "đập" theo nhịp/điệp nhạc
/// bằng UIFeedbackGenerator — không rung liên tục nhưng vẫn bám nhạc, không trễ.
final class MusicHapticsBasic {
    static let shared = MusicHapticsBasic()

    private var link: CADisplayLink?
    private var level: Float = 0
    private var previousRaw: Float = 0
    private var lastBeat = Date.distantPast
    private let impact = UIImpactFeedbackGenerator(style: .light)
    private let levelGain: Float = 3.2

    private init() {}

    func refresh() {
        if MusicHapticsSettings.activeForCurrentSong {
            if link == nil {
                impact.prepare()   // rung đầu tiên không bị trễ/bỏ qua
                let l = CADisplayLink(target: self, selector: #selector(tick))
                l.add(to: .main, forMode: .common)
                link = l
            }
        } else {
            link?.invalidate()
            link = nil
            level = 0
            previousRaw = 0
        }
    }

    @objc private func tick() {
        guard MusicHapticsSettings.activeForCurrentSong else {
            refresh()
            return
        }
        let raw = PlayerEngine.shared.isPlaying ? ReverbParams.shared.level : 0
        let target = min(1, raw * levelGain)
        let k: Float = target > level ? 0.5 : 0.09
        level += (target - level) * k
        // Đập theo nhịp: năng lượng tăng vọt; đoạn cao trào thì đập dày hơn.
        let threshold: Float = level > 0.55 ? 1.45 : 1.9
        if raw > previousRaw * threshold, raw > 0.08,
           Date().timeIntervalSince(lastBeat) > (level > 0.55 ? 0.18 : 0.24) {
            lastBeat = Date()
            if #available(iOS 13.0, *) {
                impact.impactOccurred(intensity: CGFloat(min(1, raw * 2.0)))
            } else {
                impact.impactOccurred()
            }
        }
        previousRaw = raw
    }
}

/// Động cơ rung theo nhạc, lấy cảm hứng từ MunimHaptics (React Native → Core Haptics):
/// một "continuous" event kéo dài suốt bài, cường độ được điều khiển trực tiếp
/// (sendParameters) theo mức năng lượng đo từ luồng âm thanh qua MTAudioProcessingTap.
/// Độ trễ: tap → tham số rung ~1-2 khung hình, dưới 50 ms nên khớp nhịp bài hát.
#if canImport(CoreHaptics)
@available(iOS 13.0, *)
final class MusicHapticsEngine {
    static let shared = MusicHapticsEngine()

    private var engine: CHHapticEngine?
    private var player: CHHapticAdvancedPatternPlayer?
    private var engineRunning = false
    private var link: CADisplayLink?
    private var tickCount = 0

    // Làm mượt mức năng lượng: lên nhanh, xuống chậm (giống cách tai nghe phản ứng với nhạc).
    private var level: Float = 0
    private var previousRaw: Float = 0
    private var lastBeat = Date.distantPast
    private let impact = UIImpactFeedbackGenerator(style: .light)

    /// Hệ số đưa RMS (thường 0.02–0.4 với nhạc) về thang 0…1.
    private let levelGain: Float = 3.2

    private init() {}

    // MARK: - Vòng đời

    func refresh() {
        if MusicHapticsSettings.activeForCurrentSong {
            start()
        } else {
            stop()
        }
    }

    private func start() {
        guard CHHapticEngine.capabilitiesForHardware().supportsHaptics else { return }
        impact.prepare()   // rung "đập" theo nhịp không bị trễ ở nhịp đầu
        if link == nil {
            let l = CADisplayLink(target: self, selector: #selector(tick))
            l.add(to: .main, forMode: .common)
            link = l
        }
        // Engine có thể đã bị hệ thống dừng (app xuống nền, reset). Tạo lại nếu cần.
        do {
            let engine = try ensureEngine()
            if player == nil {
                try buildPlayer(on: engine)
            }
            if !engineRunning {
                try engine.start()
                engineRunning = true
            }
        } catch {
            // Máy không hỗ trợ / lỗi hệ thống: tắt êm, thử lại ở tick sau.
        }
    }

    private func stop() {
        link?.invalidate()
        link = nil
        level = 0
        previousRaw = 0
        try? player?.stop(atTime: CHHapticTimeImmediate)
        player = nil
    }

    private func ensureEngine() throws -> CHHapticEngine {
        if let engine = engine { return engine }
        let engine = try CHHapticEngine()
        engine.playsHapticsOnly = true
        engine.isAutoShutdownEnabled = false   // giữ engine sống để rung không trễ; hệ thống vẫn tự dừng khi xuống nền
        engine.stoppedHandler = { [weak self] _ in
            DispatchQueue.main.async {
                self?.engineRunning = false
                self?.player = nil
            }
        }
        engine.resetHandler = { [weak self] in
            DispatchQueue.main.async {
                self?.engineRunning = false
                self?.player = nil
            }
        }
        self.engine = engine
        return engine
    }

    private func buildPlayer(on engine: CHHapticEngine) throws {
        // Một nốt rung liên tục rất nhẹ; cường độ + độ sắc được điều khiển real-time.
        let event = CHHapticEvent(
            eventType: .hapticContinuous,
            parameters: [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: 0.15),
                CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.3),
                CHHapticEventParameter(parameterID: .sustained, value: 1)
            ],
            relativeTime: 0,
            duration: 6 * 3600
        )
        let pattern = try CHHapticPattern(events: [event], parameterCurves: [])
        let player = try engine.makeAdvancedPlayer(with: pattern)
        try player.start(atTime: CHHapticTimeImmediate)
        self.player = player
    }

    // MARK: - Điều khiển theo nhạc

    @objc private func tick() {
        guard MusicHapticsSettings.activeForCurrentSong else {
            if link != nil { stop() }
            return
        }
        // Engine có thể bị hệ thống dừng giữa chừng (cuộc gọi, app khác rung…): thử dựng lại mỗi ~1s.
        if player == nil {
            tickCount += 1
            if tickCount % 60 == 0 { start() }
            return
        }
        guard let player = player else { return }
        tickCount += 1

        // Mức năng lượng đo trên luồng âm thanh (0 khi tạm dừng / hết bài).
        let raw = PlayerEngine.shared.isPlaying ? ReverbParams.shared.level : 0
        let target = min(1, raw * levelGain)
        let k: Float = target > level ? 0.5 : 0.09
        level += (target - level) * k

        // "Đập" nhẹ theo nhịp: năng lượng tăng vọt so với khung trước.
        // Ngưỡng thấp để cả bài nhẹ cũng đều rung, không chỉ đoạn cao trào.
        if raw > previousRaw * 1.7, raw > 0.06, Date().timeIntervalSince(lastBeat) > 0.2 {
            lastBeat = Date()
            impact.impactOccurred(intensity: CGFloat(min(1, raw * 1.8)))
        }
        previousRaw = raw

        // Gửi tham số ~30 lần/giây là đủ mượt mà vẫn nhẹ CPU.
        guard tickCount % 2 == 0 else { return }
        let intensity = Float(0.1 + 0.9 * pow(Double(level), 0.8))
        let sharpness = Float(0.22 + 0.5 * level)
        let params = [
            CHHapticDynamicParameter(parameterID: .hapticIntensityControl, value: intensity, relativeTime: 0),
            CHHapticDynamicParameter(parameterID: .hapticSharpnessControl, value: sharpness, relativeTime: 0)
        ]
        try? player.sendParameters(params, atTime: CHHapticTimeImmediate)
    }
}
#endif
