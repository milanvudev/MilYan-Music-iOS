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

    /// Pool player phát "hit" transient theo beat thật (BeatDetector).
    /// Mỗi player chạy 1 pattern ~0.3s rồi rảnh lại — tối đa 6 cái là đủ
    /// cho beat dày nhất (~200 BPM ≈ 3 hit/giây).
    private var hitPlayers: [(player: CHHapticAdvancedPatternPlayer, busyUntil: CFTimeInterval)] = []
    private var lastRealHit = Date.distantPast
    private var armedBeatT: Double = -1      // beat đang chờ bắn
    private var firedBeatT: Double = -1      // beat đã bắn (chống bắn lặp)
    private var hitPatternCache: CHHapticPattern?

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
        level = 0
        previousRaw = 0
        firedBeatT = -1
        armedBeatT = -1
        for slot in hitPlayers { try? slot.player.stop(atTime: CHHapticTimeImmediate) }
        hitPlayers.removeAll()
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
                self?.hitPlayers.removeAll()
                self?.firedBeatT = -1
                self?.armedBeatT = -1
            }
        }
        engine.resetHandler = { [weak self] in
            DispatchQueue.main.async {
                self?.engineRunning = false
                self?.player = nil
                self?.hitPlayers.removeAll()   // player cũ chết theo engine cũ
                self?.firedBeatT = -1
                self?.armedBeatT = -1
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

        // "Đập" theo nhịp: ưu tiên beat thật từ BeatDetector (đã học qua các lần
        // phát); bài chưa đủ dữ liệu beat thì fallback heuristic năng lượng.
        let hitRealBeat = fireBeatHitIfDue()
        if hitRealBeat { lastRealHit = Date() }
        // Hơn 1 giây không có beat thật (chưa học đủ, đoạn thiếu dữ liệu) → đập theo năng lượng.
        if !hitRealBeat, Date().timeIntervalSince(lastRealHit) > 1.0,
           raw > previousRaw * 1.7, raw > 0.06, Date().timeIntervalSince(lastBeat) > 0.2 {
            lastBeat = Date()
            impact.impactOccurred(intensity: CGFloat(min(1, raw * 1.8)))
        }
        previousRaw = raw

        // Gửi tham số ~30 lần/giây là đủ mượt mà vẫn nhẹ CPU.
        guard tickCount % 2 == 0 else { return }
        // level = 0 (tạm dừng/im lặng) thì tắt rung nền hẳn.
        let intensity = Float(0.6 * pow(Double(level), 1.4))
        let sharpness = Float(0.5 * level)   // cộng thêm vào sharpness gốc 0.3
        let params = [
            CHHapticDynamicParameter(parameterID: .hapticIntensityControl, value: intensity, relativeTime: 0),
            CHHapticDynamicParameter(parameterID: .hapticSharpnessControl, value: sharpness, relativeTime: 0)
        ]
        try? player.sendParameters(params, atTime: CHHapticTimeImmediate)
    }

    // MARK: - Hit transient theo beat thật

    /// Pattern "hit" tái dùng: transient ngắn, sắc — nghe như tiếng "cộp" của trống.
    private func beatHitPattern() -> CHHapticPattern? {
        if let p = hitPatternCache { return p }
        let event = CHHapticEvent(
            eventType: .hapticTransient,
            parameters: [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: 1.0),
                CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.85)
            ],
            relativeTime: 0,
            duration: 0.15
        )
        guard let p = try? CHHapticPattern(events: [event], parameterCurves: []) else { return nil }
        hitPatternCache = p
        return p
    }

    /// Bắn hit khi vị trí phát đi qua một beat đã detect. Trả true nếu vừa bắn.
    @discardableResult
    private func fireBeatHitIfDue() -> Bool {
        let pos = PlayerEngine.shared.livePosition   // currentTime chỉ cập nhật mỗi 0.5s
        guard PlayerEngine.shared.isPlaying else { return false }
        // Đã qua beat đang chờ, hoặc seek làm vị trí nhảy xa → tìm beat kế tiếp.
        if armedBeatT < 0 || pos > armedBeatT + 0.12 || pos < armedBeatT - 0.5 {
            armedBeatT = BeatDetector.shared.nextBeat(after: pos, window: 1.0) ?? -1
        }
        guard armedBeatT > 0, armedBeatT != firedBeatT, pos >= armedBeatT - 0.04 else { return false }
        firedBeatT = armedBeatT
        armedBeatT = -1   // tick sau sẽ arm beat kế tiếp
        let now = CACurrentMediaTime()
        // Tái dùng player rảnh; pool đầy thì bỏ hit này (beat dày bất thường).
        if let slot = hitPlayers.first(where: { $0.busyUntil <= now }) {
            hitPlayers.removeAll { $0.player === slot.player }
            hitPlayers.append((player: slot.player, busyUntil: now + 0.35))
            try? slot.player.seek(toOffset: 0)   // player đã chạy xong → tua về đầu
            try? slot.player.start(atTime: CHHapticTimeImmediate)
            return true
        }
        guard hitPlayers.count < 6, let pattern = beatHitPattern(), let engine = engine else { return false }
        guard let p = try? engine.makeAdvancedPlayer(with: pattern) else { return false }
        hitPlayers.append((player: p, busyUntil: now + 0.35))
        try? p.start(atTime: CHHapticTimeImmediate)
        return true
    }
}
#endif
