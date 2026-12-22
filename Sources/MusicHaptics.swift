import UIKit
import QuartzCore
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
        // Music Haptics của hệ thống đang bật (Cài đặt › Trợ năng) → chỉ để iOS rung bằng bản
        // nhạc xúc giác chính hãng của Apple cho bài được hỗ trợ; bộ rung tự làm của app im hẳn.
        guard !AppleHaptics.isActive else { return false }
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

    /// Độ mạnh tổng. Thấy mạnh thì giảm (0.5), thấy yếu thì tăng (0.9).
    private let strength: Float = 0.7

    private var lastIndex = -1       // ô bass đã xử lý gần nhất
    private var peak: Float = 0.05   // đỉnh bass gần đây, để tự cân bài to / bài nhỏ
    private var average: Float = 0   // mức nền bass
    private var previous: Float = 0
    private var envelope: Float = 0  // đường bao rung nền
    private var sinceHit = 100       // số ô 10ms từ cú đập trước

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
        if link == nil {
            let l = CADisplayLink(target: self, selector: #selector(tick))
            l.add(to: .main, forMode: .common)
            link = l
        }
        // Engine có thể đã bị hệ thống dừng (app xuống nền, reset). Tạo lại nếu cần.
        do {
            let engine = try ensureEngine()
            // Phải chạy engine TRƯỚC khi start player.
            if !engineRunning {
                try engine.start()
                engineRunning = true
            }
            if player == nil {
                try buildPlayer(on: engine)
            }
        } catch {
            // Máy không hỗ trợ / lỗi hệ thống: tắt êm, thử lại ở tick sau.
        }
    }

    private func stop() {
        link?.invalidate()
        link = nil
        lastIndex = -1
        envelope = 0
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
                CHHapticEventParameter(parameterID: .hapticIntensity, value: 1.0),   // nền; tick() nhân xuống theo nhạc
                CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.3),
                CHHapticEventParameter(parameterID: .sustained, value: 1)
            ],
            relativeTime: 0,
            duration: 30   // Core Haptics giới hạn nốt liên tục 30 giây → phát lặp
        )
        let pattern = try CHHapticPattern(events: [event], parameterCurves: [])
        let player = try engine.makeAdvancedPlayer(with: pattern)
        player.loopEnabled = true
        try player.start(atTime: CHHapticTimeImmediate)
        // Bắt đầu im lặng, tick() mới mở theo nhạc.
        try player.sendParameters([CHHapticDynamicParameter(parameterID: .hapticIntensityControl, value: 0, relativeTime: 0)],
                                  atTime: CHHapticTimeImmediate)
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

        // Apple đang rung bài này rồi thì bộ rung của app im, tránh chồng hai lớp.
        let appleIsPlaying = AppleHaptics.isActive && AppleHaptics.trackAvailable == true
        var hit: Float = 0

        if PlayerEngine.shared.isPlaying, !appleIsPlaying {
            var target = Int(PlayerEngine.shared.livePosition * 100) + 2   // bù trễ Taptic ~20ms
            target = min(target, BeatDetector.shared.latestBassIndex)
            if lastIndex < 0 || target < lastIndex - 20 || target > lastIndex + 30 { lastIndex = target - 1 }
            while lastIndex < target {
                lastIndex += 1
                guard let value = BeatDetector.shared.bass(at: lastIndex) else { continue }
                peak = max(value, max(0.05, peak * 0.998))
                let x = value / peak                       // 0…1 so với đỉnh gần đây
                let rise = x - previous
                sinceHit += 1
                // Cú đập = bass vọt lên rõ so với mức nền; cách nhau tối thiểu 110ms.
                if rise > 0.15, x > average + 0.2, sinceHit >= 11 {
                    hit = max(hit, min(1, 0.3 + rise + (x - average) * 0.4))
                    sinceHit = 0
                }
                average += (x - average) * 0.03
                previous = x
                envelope += (x - envelope) * (x > envelope ? 0.4 : 0.12)
            }
        } else {
            envelope = 0
        }

        if hit > 0 { fire(hit) }

        guard tickCount % 2 == 0 else { return }
        // Rung nền rất nhẹ và trầm, chỉ nổi lên khi có bass.
        let rumble = 0.3 * strength * envelope * envelope
        let params = [
            CHHapticDynamicParameter(parameterID: .hapticIntensityControl, value: rumble, relativeTime: 0),
            CHHapticDynamicParameter(parameterID: .hapticSharpnessControl, value: -0.25, relativeTime: 0)
        ]
        try? player.sendParameters(params, atTime: CHHapticTimeImmediate)
    }

    /// Một cú "cộp": mạnh nhẹ và độ sắc đi theo lực của nhịp.
    private func fire(_ power: Float) {
        guard let engine = engine else { return }
        let event = CHHapticEvent(
            eventType: .hapticTransient,
            parameters: [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: strength * power),
                CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.2 + 0.3 * power)
            ],
            relativeTime: 0
        )
        guard let pattern = try? CHHapticPattern(events: [event], parameters: []),
              let hitPlayer = try? engine.makePlayer(with: pattern) else { return }
        try? hitPlayer.start(atTime: CHHapticTimeImmediate)
    }
}
#endif
