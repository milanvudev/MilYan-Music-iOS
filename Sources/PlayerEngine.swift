import Foundation
import AVFoundation
import MediaPlayer
import UIKit

extension Notification.Name {
    static let playerStateChanged = Notification.Name("MochyiOSPlayerStateChanged")
    static let playerTimeChanged = Notification.Name("MochyiOSPlayerTimeChanged")
    static let playerFailed = Notification.Name("MochyiOSPlayerFailed")
}

enum RepeatMode: Int {
    case off = 0
    case all = 1
    case one = 2
}

/// Bộ phát nhạc: hàng đợi, ngẫu nhiên, lặp, hẹn giờ tắt, AVPlayer, phát nền, điều khiển ở màn hình khoá.
final class PlayerEngine: NSObject {
    static let shared = PlayerEngine()

    private(set) var queue: [Song] = []
    private(set) var index: Int = -1
    private(set) var isPlaying = false
    private(set) var isLoading = false
    private(set) var duration: Double = 0
    private(set) var currentTime: Double = 0
    private(set) var artwork: UIImage?
    private(set) var lastError: String?
    private(set) var repeatMode: RepeatMode = .off
    private(set) var shuffleOn = false
    private(set) var streamInfo: StreamInfo?
    /// Mã ISRC của bài đang phát — cần cho Music Haptics của Apple (Tra cuu qua Deezer, có cache).
    private var currentISRC: String?
    private var isrcRequested = Set<String>()
    private(set) var isLocal = false
    private(set) var sleepEnd: Date?

    var currentSong: Song? {
        if index >= 0 && index < queue.count { return queue[index] }
        return nil
    }

    private var player: AVPlayer?
    private var timeObserver: Any?
    private var statusObservation: NSKeyValueObservation?
    private var endObserver: NSObjectProtocol?
    private var requestToken = 0
    private var resumeAfterInterruption = false
    private var sleepTimer: Timer?
    private var watchdog: Timer?
    private var failObserver: NSObjectProtocol?
    private var stallSeconds = 0
    private var lastWatchTime: Double = -1
    private var recoveries = 0
    private var pendingSeek: Double = 0
    /// true = app đang mở → không publish Now Playing (Dynamic Island trống);
    /// chỉ khi ra nền mới set nowPlayingInfo để island tự bay lên.
    private var inForeground = true

    private override init() {
        super.init()
        configureAudioSession()
        configureRemoteCommands()
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(handleInterruption(_:)),
                           name: AVAudioSession.interruptionNotification, object: nil)
        center.addObserver(self, selector: #selector(handleRouteChange(_:)),
                           name: AVAudioSession.routeChangeNotification, object: nil)
        center.addObserver(self, selector: #selector(appDidEnterBackground),
                           name: UIApplication.didEnterBackgroundNotification, object: nil)
        center.addObserver(self, selector: #selector(appWillEnterForeground),
                           name: UIApplication.willEnterForegroundNotification, object: nil)
        // App có thể được hệ thống mở thẳng ở background (audio continuation)
        // → đọc state thật 1 lần trên main thay vì mặc định foreground.
        DispatchQueue.main.async { [weak self] in
            self?.inForeground = UIApplication.shared.applicationState != .background
        }
        restoreQueueIfNeeded()
    }

    // MARK: - Lưu hàng đợi (tắt app rồi mở lại vẫn thấy bài đang nghe)

    private struct SavedQueue: Codable {
        var songs: [Song]
        var index: Int
        var position: Double
    }
    private static let savedQueueKey = "player.savedQueue"
    /// Đang khôi phục hàng đợi: bài tải xong thì dừng ở vị trí cũ thay vì tự phát.
    private var restoreOnReady = false
    private var persistCounter = 0

    /// Ghi hàng đợi + vị trí phát ra UserDefaults (gọi trong postState và định kỳ ~10 giây).
    func persistQueue() {
        guard index >= 0, index < queue.count else {
            UserDefaults.standard.removeObject(forKey: PlayerEngine.savedQueueKey)
            return
        }
        let saved = SavedQueue(songs: queue, index: index, position: livePosition)
        if let data = try? JSONEncoder().encode(saved) {
            UserDefaults.standard.set(data, forKey: PlayerEngine.savedQueueKey)
        }
    }

    /// Mở lại app: nạp lại hàng đợi cũ, tải bài đang nghe nhưng dừng ở đúng chỗ đã tắt.
    private func restoreQueueIfNeeded() {
        guard queue.isEmpty,
              let data = UserDefaults.standard.data(forKey: PlayerEngine.savedQueueKey),
              let saved = try? JSONDecoder().decode(SavedQueue.self, from: data),
              saved.index >= 0, saved.index < saved.songs.count else { return }
        queue = saved.songs
        index = saved.index
        // Không tự phát lại: chỉ khôi phục hàng đợi ở trạng thái tạm dừng.
        // Tránh crash-loop khi mở app nếu bài đang nghe gây lỗi khi tải/phát.
        pendingSeek = max(0, saved.position)
        // Tải ảnh bìa ngay khi mở app để mini player/tab bar hiện bìa trước, không chờ bấm play.
        loadArtwork(for: saved.songs[saved.index], token: requestToken)
        postState()
    }

    // MARK: - Điều khiển

    private(set) var contextTitle: String?

    func play(queue: [Song], index: Int, context: String? = nil) {
        guard index >= 0 && index < queue.count else { return }
        // Chạm lại đúng bài đang phát/đang tải: không huỷ player rồi resolve + tải lại
        // stream — trước đây mỗi lần chạm là một lần reload nên nhạc cứ cắt "nhảy"
        // liên tục dù bìa/tên bài trên màn hình không đổi. Chỉ tua về đầu.
        if queue[index].videoId == currentSong?.videoId, player != nil {
            contextTitle = context
            if isLoading { return }
            seek(to: 0)
            if !isPlaying { resume() }
            return
        }
        contextTitle = context
        var list = queue
        var start = index
        if shuffleOn {
            let first = list.remove(at: index)
            list.shuffle()
            list.insert(first, at: 0)
            start = 0
        }
        self.queue = list
        self.index = start
        startCurrent()
    }

    /// Phát ngẫu nhiên cả danh sách.
    func playShuffled(_ songs: [Song]) {
        guard !songs.isEmpty else { return }
        shuffleOn = true
        play(queue: songs, index: Int(arc4random_uniform(UInt32(songs.count))))
    }

    func setShuffle(_ on: Bool) {
        shuffleOn = on
        if on && index >= 0 && index < queue.count {
            var rest = Array(queue[(index + 1)...])
            rest.shuffle()
            queue = Array(queue[0...index]) + rest
        }
        postState()
    }

    func cycleRepeat() {
        switch repeatMode {
        case .off: repeatMode = .all
        case .all: repeatMode = .one
        case .one: repeatMode = .off
        }
        postState()
    }

    func playNext(_ song: Song) {
        if queue.isEmpty || index < 0 {
            play(queue: [song], index: 0)
            return
        }
        queue.insert(song, at: index + 1)
        postState()
    }

    func addToQueue(_ song: Song) {
        if queue.isEmpty || index < 0 {
            play(queue: [song], index: 0)
            return
        }
        queue.append(song)
        postState()
    }

    func jump(to newIndex: Int) {
        guard newIndex >= 0 && newIndex < queue.count else { return }
        index = newIndex
        startCurrent()
    }

    func removeFromQueue(at position: Int) {
        guard position >= 0 && position < queue.count else { return }
        queue.remove(at: position)
        if queue.isEmpty {
            clear()
        } else if position < index {
            index -= 1
            postState()
        } else if position == index {
            if index >= queue.count { index = queue.count - 1 }
            startCurrent()
        } else {
            postState()
        }
    }

    func moveInQueue(from: Int, to: Int) {
        guard from >= 0, to >= 0, from < queue.count, to < queue.count, from != to else { return }
        let song = queue.remove(at: from)
        queue.insert(song, at: to)
        if index == from {
            index = to
        } else if from < index && to >= index {
            index -= 1
        } else if from > index && to <= index {
            index += 1
        }
        postState()
    }

    func clear() {
        requestToken += 1
        teardownPlayer()
        queue = []
        index = -1
        isPlaying = false
        isLoading = false
        duration = 0
        currentTime = 0
        artwork = nil
        streamInfo = nil
        currentISRC = nil
        MusicHapticsSettings.refresh()
        postState()
        updateNowPlayingInfo()
    }

    /// Hẹn giờ tắt nhạc; nil hoặc 0 để huỷ.
    func setSleepTimer(minutes: Int?) {
        sleepTimer?.invalidate()
        sleepTimer = nil
        sleepEnd = nil
        if let m = minutes, m > 0 {
            let seconds = Double(m) * 60.0
            sleepEnd = Date().addingTimeInterval(seconds)
            sleepTimer = Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { [weak self] _ in
                self?.sleepEnd = nil
                self?.sleepTimer = nil
                self?.pause()
            }
        }
        postState()
    }

    func togglePlayPause() {
        if isPlaying { pause() } else { resume() }
    }

    func resume() {
        // Hàng đợi khôi phục chưa từng start: bấm play lần đầu thì tải bài hiện tại.
        if player == nil {
            if currentSong != nil { startCurrent() }
            return
        }
        guard !isLoading else { return }
        try? AVAudioSession.sharedInstance().setActive(true)
        player?.play()
        isPlaying = true
        postState()
        updateNowPlayingInfo()
    }

    func pause() {
        guard let player = player else { return }
        finishFade()
        player.pause()
        isPlaying = false
        postState()
        updateNowPlayingInfo()
    }

    func next() {
        advance()
    }

    /// Phát lại bài hiện tại từ đầu — dùng khi người dùng vừa xác minh xong với YouTube.
    func retryCurrent() {
        guard currentSong != nil else { return }
        index = max(0, min(index, queue.count - 1))
        startCurrent()
    }

    private func advance() {
        guard let ni = nextIndexForAdvance() else {
            pause()
            seek(to: 0)
            return
        }
        // Đã tải sẵn bài kế thì chuyển ngay, không phải chờ lấy link.
        if switchToPrepared(fade: 0) { return }
        index = ni
        startCurrent()
    }

    func previous() {
        if currentTime > 3 || index <= 0 {
            seek(to: 0)
        } else {
            index -= 1
            startCurrent()
        }
    }

    func seek(to seconds: Double) {
        guard let player = player else { return }
        let target = CMTime(seconds: max(0, seconds), preferredTimescale: 600)
        player.seek(to: target) { [weak self] _ in
            DispatchQueue.main.async {
                self?.currentTime = max(0, seconds)
                // Mốc thời gian của bộ đo năng lượng phải nhảy theo seek, nếu không onset sẽ lệch.
                AudioEnergy.shared.anchor(position: max(0, seconds))
                BeatDetector.shared.anchor(position: max(0, seconds))
                self?.pendingFadeAt = nil
                self?.updateNowPlayingInfo()
                NotificationCenter.default.post(name: .playerTimeChanged, object: nil)
            }
        }
    }

    // MARK: - Nội bộ

    private func startCurrent() {
        guard let song = currentSong else { return }
        requestToken += 1
        let token = requestToken
        teardownPlayer()
        recoveries = 0
        pendingSeek = 0
        isLoading = true
        isPlaying = false
        duration = 0
        currentTime = 0
        artwork = nil
        lastError = nil
        postState()
        updateNowPlayingInfo()
        loadArtwork(for: song, token: token)
        streamInfo = nil
        currentISRC = nil

        if let local = Library.shared.localURL(for: song.videoId) {
            isLocal = true
            localRealDuration = DownloadStore.realDuration(for: song)
            begin(url: local, headers: nil)
            return
        }
        isLocal = false
        // Id không phải video YouTube chuẩn (mix/playlist RD…, VL…, OLAK… — có thể lọt vào
        // từ hàng đợi đã lưu trước khi siết lúc parse): player API sẽ phát một bài BẤT KỲ
        // trong mix, mỗi lần một khác → từ chối thay vì phát nhầm bài.
        if song.musicSource == .youtube, !InnerTube.isPlayableVideoId(song.videoId) {
            fail(MochyError.noStream(L("Mục này là danh sách phát tự động, không phải một bài hát.")))
            return
        }
        StreamResolver.resolve(song) { [weak self] result in
            guard let self = self, token == self.requestToken else { return }
            switch result {
            case .success(let info):
                self.streamInfo = info
                self.begin(url: info.url, headers: ["User-Agent": info.userAgent])
            case .failure(let error):
                self.fail(error)
            }
        }
    }

    private var chunkLoader: ChunkedLoader?

    /// Vị trí phát chính xác (cập nhật từng khung hình), dùng cho lời chạy từng từ.
    var livePosition: Double {
        guard let p = player else { return currentTime }
        let t = p.currentTime().seconds
        return t.isFinite ? t : currentTime
    }
    private var durationCapped = false
    private var localRealDuration: Double = 0   // độ dài thật của bài đã tải

    private func begin(url: URL, headers: [String: String]?, stream: StreamInfo? = nil) {
        try? AVAudioSession.sharedInstance().setActive(true)
        var options: [String: Any]? = nil
        if let headers = headers {
            options = ["AVURLAssetHTTPHeaderFieldsKey": headers]
        }
        let asset: AVURLAsset
        if let stream = stream, let loader = ChunkedLoader(stream: stream) {
            chunkLoader = loader
            asset = AVURLAsset(url: loader.assetURL, options: nil)
            asset.resourceLoader.setDelegate(loader, queue: loader.delegateQueue)
        } else {
            chunkLoader = nil
            asset = AVURLAsset(url: url, options: options)
        }
        let item = AVPlayerItem(asset: asset)
        let newPlayer = AVPlayer(playerItem: item)
        // Phát ngay khi có dữ liệu đầu tiên thay vì chờ hệ thống "tối ưu" — vào nhạc nhanh hơn.
        newPlayer.automaticallyWaitsToMinimizeStalling = false
        player = newPlayer
        attach(newPlayer, item: item)
        if restoreOnReady {
            newPlayer.pause()
        } else {
            newPlayer.play()
        }
    }

    /// Gắn các bộ quan sát (trạng thái, thời gian, hết bài, lỗi, canh chừng kẹt) vào player đang là player chính.
    private func attach(_ newPlayer: AVPlayer, item: AVPlayerItem) {
        statusObservation = item.observe(\.status, options: [.new]) { [weak self] observedItem, _ in
            DispatchQueue.main.async {
                self?.itemStatusChanged(observedItem)
            }
        }
        timeObserver = newPlayer.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.5, preferredTimescale: 600),
            queue: DispatchQueue.main
        ) { [weak self] time in
            self?.tick(time)
        }
        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: OperationQueue.main
        ) { [weak self] _ in
            guard let self = self else { return }
            if self.repeatMode == .one {
                self.seek(to: 0)
                self.player?.play()
            } else {
                self.advance()
            }
        }
        failObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemFailedToPlayToEndTime, object: item, queue: OperationQueue.main
        ) { [weak self] note in
            guard let self = self else { return }
            let error = (note.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? Error)
                ?? MochyError.playback(L("Luồng nhạc bị ngắt giữa chừng"))
            if !self.recover() { self.fail(error) }
        }
        startWatchdog()
    }

    /// Phát lại từ vị trí hiện tại bằng link mới khi luồng bị đứt / hết hạn / kẹt. Trả về false nếu đã thử quá 3 lần.
    @discardableResult
    private func recover() -> Bool {
        guard let song = currentSong, recoveries < 4 else { return false }
        recoveries += 1
        let resumeAt = currentTime
        requestToken += 1
        let token = requestToken
        teardownPlayer()
        isLoading = true
        isPlaying = false
        postState()
        if let local = Library.shared.localURL(for: song.videoId) {
            pendingSeek = resumeAt
            begin(url: local, headers: nil)
            return true
        }
        if song.musicSource == .youtube, !InnerTube.isPlayableVideoId(song.videoId) { return false }
        StreamResolver.resolve(song, rotate: recoveries) { [weak self] result in
            guard let self = self, token == self.requestToken else { return }
            switch result {
            case .success(let info):
                self.streamInfo = info
                self.pendingSeek = resumeAt
                self.begin(url: info.url, headers: ["User-Agent": info.userAgent])
            case .failure(let error):
                self.fail(error)
            }
        }
        return true
    }

    private func startWatchdog() {
        watchdog?.invalidate()
        stallSeconds = 0
        lastWatchTime = -1
        watchdog = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            self?.watchTick()
        }
    }

    /// Mỗi giây kiểm tra: nếu đang "phát" mà thời gian không chạy thì đẩy nhẹ, kẹt lâu thì lấy link mới.
    private func watchTick() {
        guard let p = player, !isLoading, isPlaying else {
            stallSeconds = 0
            return
        }
        let now = p.currentTime().seconds
        let advanced = lastWatchTime < 0 || now > lastWatchTime + 0.2
        lastWatchTime = now
        if p.timeControlStatus == .playing && advanced {
            stallSeconds = 0
            return
        }
        if p.timeControlStatus == .paused {
            // Hệ thống tạm dừng ngoài ý muốn: đồng bộ lại giao diện, không tự phát lại.
            isPlaying = false
            postState()
            updateNowPlayingInfo()
            return
        }
        stallSeconds += 1
        if stallSeconds == 4 {
            p.play()
        } else if stallSeconds >= 12 {
            stallSeconds = 0
            if !recover() {
                fail(MochyError.playback(L("Mạng bị đứt, nhạc dừng giữa chừng. Hãy thử phát lại.")))
            }
        }
    }

    // MARK: - Reverb

    private var reverbItem: AVPlayerItem?
    private var reverbObserver: NSObjectProtocol?
    /// DSP của tap bài hiện tại — feedEnergy=false trong lúc crossfade để bài cũ không ghi đè onset.
    private var energyDsp: ReverbDSP?

    /// Gắn/gỡ bộ xử lý âm thanh cho bài đang phát: reverb (nếu bật) và/hoặc tap đo mức cho cảm ứng nhạc.
    /// Cảm ứng nhạc cũng đi qua tap này nên khi chỉ bật cảm ứng thì reverb vẫn tắt (wet = 0).
    func refreshReverb() {
        if reverbObserver == nil {
            reverbObserver = NotificationCenter.default.addObserver(forName: .reverbChanged, object: nil, queue: .main) { [weak self] _ in
                self?.refreshReverb()
            }
            _ = NotificationCenter.default.addObserver(forName: .musicHapticsChanged, object: nil, queue: .main) { [weak self] _ in
                self?.refreshReverb()
                MusicHapticsSettings.refresh()
            }
            _ = NotificationCenter.default.addObserver(forName: EQManager.changed, object: nil, queue: .main) { [weak self] _ in
                self?.refreshReverb()
            }
            _ = NotificationCenter.default.addObserver(forName: .karaokeChanged, object: nil, queue: .main) { [weak self] _ in
                self?.refreshReverb()
            }
        }
        guard let item = player?.currentItem else { return }
        let wantReverb = ReverbSettings.enabled
        // Tap đo mức luôn gắn: ngoài reverb/EQ/cảm ứng nhạc còn cần cho tự nhận biết
        // điểm chuyển bài (bài đang tắt dần / khoảng lặng cuối bài).
        ReverbParams.shared.wet = wantReverb ? ReverbSettings.amount : 0
        ReverbParams.shared.status = wantReverb ? L("Đang gắn vào bài…") : L("Đang đo mức âm thanh")
        if reverbItem === item { return }
        let asset = item.asset
        asset.loadValuesAsynchronously(forKeys: ["tracks"]) { [weak self] in
            DispatchQueue.main.async {
                guard let self = self, item === self.player?.currentItem, self.reverbItem !== item else { return }
                // Stream (HLS/DASH/custom scheme) thường không khai báo track trên asset —
                // phải hỏi player item, fallback sang asset cho file local.
                let track = item.tracks.first(where: { $0.assetTrack?.mediaType == .audio })?.assetTrack
                    ?? (asset.statusOfValue(forKey: "tracks", error: nil) == .loaded
                        ? asset.tracks(withMediaType: .audio).first : nil)
                guard let track = track else {
                    ReverbParams.shared.status = L("Không áp dụng được: không đọc được rãnh âm thanh của bài")
                    return
                }
                let (mix, dsp) = ReverbTap.makeMix(for: track)
                guard let mix = mix else { return }
                item.audioMix = mix
                self.reverbItem = item
                self.energyDsp = dsp
            }
        }
    }

    private func itemStatusChanged(_ item: AVPlayerItem) {
        guard item === player?.currentItem else { return }
        switch item.status {
        case .readyToPlay:
            handleReady(item)
        case .failed:
            let error: Error = item.error ?? MochyError.playback(L("AVPlayer báo lỗi không rõ"))
            if !recover() { fail(error) }
        default:
            break
        }
    }

    /// Bài đã sẵn sàng phát: lấy độ dài, ghi lịch sử, gắn reverb, cập nhật giao diện.
    private func handleReady(_ item: AVPlayerItem) {
        do {
            let seconds = item.duration.seconds
            duration = seconds.isFinite ? seconds : 0
            // Tệp DASH của YouTube đôi khi khai độ dài sai (bài 3:54 hiện 6:50): tin độ dài YouTube trả về.
            let real = isLocal ? localRealDuration : (streamInfo?.durationSeconds ?? 0)
            if real > 0 && (duration <= 0 || abs(duration - real) > 2) {
                duration = real
                durationCapped = true
            } else {
                durationCapped = false
            }
            isLoading = false
            isPlaying = !restoreOnReady
            levelWindow.removeAll()
            lowLevelStreak = 0
            levelFramesAtReady = ReverbParams.shared.levelFrames
            // Mốc thời gian của bộ đo năng lượng phải khớp vị trí phát, nếu không onset sẽ lệch.
            AudioEnergy.shared.anchor(position: pendingSeek > 1 ? pendingSeek : 0)
            // Beat của bài cũ ghi nốt xuống đĩa, rồi nạp beat đã lưu của bài mới.
            BeatDetector.shared.flush()
            BeatDetector.shared.loadSong(currentSong?.videoId)
            BeatDetector.shared.anchor(position: pendingSeek > 1 ? pendingSeek : 0)
            // AutoMix (port SimpMusic): đo cấu trúc bài trong nền để đặt điểm hoà âm.
            if let song = currentSong {
                if isLocal {
                    AutoMixEngine.shared.measure(videoId: song.videoId,
                                                 url: Library.shared.localURL(for: song.videoId),
                                                 headers: nil, stream: nil, loader: nil,
                                                 expectedSeconds: duration)
                } else if let info = streamInfo {
                    AutoMixEngine.shared.measure(videoId: song.videoId, url: info.url,
                                                 headers: ["User-Agent": info.userAgent],
                                                 stream: info, loader: nil,
                                                 expectedSeconds: duration)
                }
            }
            pendingFadeAt = nil
            refreshReverb()
            MusicHapticsSettings.refresh()
            if pendingSeek > 1 {
                let target = pendingSeek
                pendingSeek = 0
                player?.seek(to: CMTime(seconds: target, preferredTimescale: 600))
                currentTime = target
            }
            if restoreOnReady {
                restoreOnReady = false
                player?.pause()
            }
            if recoveries == 0, let song = currentSong { Library.shared.addHistory(song); PlayLog.shared.record(song, duration: duration) }
            postState()
            updateNowPlayingInfo()
        }
    }

    private func tick(_ time: CMTime) {
        let seconds = time.seconds
        if seconds.isFinite { currentTime = seconds }
        // Cứ ~10 giây lưu lại vị trí phát để mở lại app tiếp tục đúng chỗ.
        persistCounter += 1
        if persistCounter >= 20 { persistCounter = 0; persistQueue() }
        if durationCapped, duration > 0, seconds.isFinite, seconds >= duration - 0.3, isPlaying {
            durationCapped = false
            player?.pause()
            if repeatMode == .one {
                seek(to: 0)
                player?.play()
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in self?.durationCapped = true }
            } else {
                advance()
            }
            return
        }
        if isPlaying, !isLoading, duration > 0, seconds.isFinite, CrossfadeSettings.effectiveSeconds >= 0 {
            let remaining = duration - seconds
            // Automix fade dài tới 45s + structure bài kế cần thời gian đo:
            // prepare sớm 75s để plan kịp sẵn đúng điểm bắt đầu.
            if remaining <= 75 { prepareNextIfNeeded() }
            automixWaiting = false
            if tryAutoMixTransition(seconds: seconds) { return }
            let fade = Double(CrossfadeSettings.effectiveSeconds)
            // Đã hẹn hoà âm vào một beat (xem armFade): tới giờ beat thì vào,
            // quá hạn thì vào luôn — độ dài co theo thời gian còn lại.
            if !automixWaiting, let at = pendingFadeAt, outgoing == nil {
                if seconds >= at || remaining <= 0.8 {
                    pendingFadeAt = nil
                    let len = min(fade, 12, max(0.8, remaining - 0.3))
                    if switchToPrepared(fade: len) { return }
                }
            }
            // Tự nhận biết điểm sang bài theo mức âm thật của bài đang phát (tap đo ~50 lần/giây).
            // Chỉ chạy khi tap đã đo được ~1s audio của bài này — nếu tap gắn lỗi thì levelFrames
            // không nhúc nhích và ta bỏ qua, dùng mốc thời gian cố định bên dưới.
            if !automixWaiting, repeatMode != .one, outgoing == nil, remaining <= 20, seconds > 3,
               ReverbParams.shared.levelFrames - levelFramesAtReady > 48000 {
                let lvl = ReverbParams.shared.level
                levelWindow.append(lvl)
                if levelWindow.count > 16 { levelWindow.removeFirst() }
                let peak = levelWindow.max() ?? lvl
                lowLevelStreak = lvl < max(0.004, peak * 0.18) ? lowLevelStreak + 1 : 0
                // Đuôi bài câm hẳn ~2s: phần còn lại chỉ là khoảng lặng → sang bài luôn,
                // bài mới vào lấp khoảng lặng thay vì chờ hết giờ.
                if lvl < 0.003, lowLevelStreak >= 4 {
                    advance()
                    return
                }
                // Nhạc đang tắt dần (level tụt mạnh so với đoạn gần đây) trong cửa sổ hoà âm:
                // bắt đầu blend ngay tại điểm đó, co độ dài để phần hoà kết thúc sát cuối bài.
                if fade > 0, outgoing == nil, lowLevelStreak >= 2, remaining <= fade + 0.5,
                   let pr = prepared, pr.ready {
                    let len = min(fade, 12, max(0.8, remaining - 0.3))
                    if armFade(len: len, seconds: seconds) { return }
                }
            }
            if !automixWaiting, fade > 0, outgoing == nil, repeatMode != .one, let pr = prepared, pr.ready {
                // Fallback cố định khi không đo được mức âm.
                let len = min(fade, 12, max(0.8, remaining - 0.3))
                if remaining <= len + 0.1, armFade(len: len, seconds: seconds) { return }
            }
        }
        NotificationCenter.default.post(name: .playerTimeChanged, object: nil)
    }

    private func fail(_ error: Error) {
        teardownPlayer()
        isLoading = false
        isPlaying = false
        let message = describe(error)
        lastError = message
        MusicHapticsSettings.refresh()
        postState()
        updateNowPlayingInfo()
        NotificationCenter.default.post(name: .playerFailed, object: nil, userInfo: ["message": message])
    }

    private func describe(_ error: Error) -> String {
        if let mochy = error as? MochyError {
            return mochy.errorDescription ?? L("Lỗi không rõ")
        }
        let ns = error as NSError
        var text = "\(ns.localizedDescription) [\(ns.domain) \(ns.code)]"
        if let underlying = ns.userInfo[NSUnderlyingErrorKey] as? NSError {
            text += "\n↳ \(underlying.localizedDescription) [\(underlying.domain) \(underlying.code)]"
        }
        return text
    }

    private func detachObservers() {
        chunkLoader = nil
        if let observer = timeObserver {
            player?.removeTimeObserver(observer)
            timeObserver = nil
        }
        if let end = endObserver {
            NotificationCenter.default.removeObserver(end)
            endObserver = nil
        }
        if let failed = failObserver {
            NotificationCenter.default.removeObserver(failed)
            failObserver = nil
        }
        watchdog?.invalidate()
        watchdog = nil
        statusObservation?.invalidate()
        statusObservation = nil
    }

    private func teardownPlayer() {
        finishFade()
        discardPrepared()
        detachObservers()
        player?.pause()
        player = nil
    }

    // MARK: - Chuyển bài mượt (tải sẵn bài kế + hoà vào nhau)

    private struct PreparedTrack {
        let song: Song
        let player: AVPlayer
        let item: AVPlayerItem
        let stream: StreamInfo?
        let loader: ChunkedLoader?   // giữ loader sống cho asset mochunk:// (như chunkLoader của bài chính)
        let local: Bool
        let realDuration: Double
        var ready: Bool
    }

    private var prepared: PreparedTrack?
    private var preparedObservation: NSKeyValueObservation?
    private var preparing: String?
    private var prepareFailedKey: String?
    private var outgoing: AVPlayer?
    /// AutoMix kiểu SimpMusic: khi đã đo được cấu trúc cả hai bài, hoà âm bắt đầu đúng
    /// cuối phần nhạc của bài cũ và bài mới vào từ hết intro — thay mốc thời gian cố định.
    /// Trả true khi đã chuyển bài; bật `automixWaiting` để chặn trigger cũ kích hoạt sớm.
    @discardableResult
    private func tryAutoMixTransition(seconds: Double) -> Bool {
        // Automix độc lập với crossfade thường: chỉ cần toggle Automix bật.
        guard AutomixSettings.enabled,
              repeatMode != .one, outgoing == nil, duration >= 20,
              let ni = nextIndexForAdvance(), ni != index,
              let pr = prepared, pr.ready, queue[ni].videoId == pr.song.videoId,
              let cur = currentSong,
              let raw = AutoMixEngine.shared.transitionPlan(current: cur.videoId, next: pr.song.videoId)
        else { return false }
        let posMs = Int64(seconds * 1000)
        // Plan đã sẵn nhưng chưa tới điểm bắt đầu: chặn mọi trigger cũ, chờ đúng chỗ.
        if posMs < raw.outgoingStartMs { automixWaiting = true; return false }
        // Bắt đầu quá muộn so với cửa sổ (seek, nhảy cóc): startingAt trả nil → cách cũ.
        guard let plan = raw.startingAt(outgoingPositionMs: posMs) else { return false }
        return switchToPrepared(fade: Double(plan.durationMs) / 1000,
                                incomingSeekMs: plan.incomingStartMs)
    }

    /// Beat đã hẹn để bắt đầu hoà âm (giây phát) — lượng tử hoá điểm chuyển theo nhịp.
    private var pendingFadeAt: Double?
    /// AutoMix plan đang chờ tới điểm bắt đầu — các trigger hoà âm cũ phải nhường.
    private var automixWaiting = false
    private var fadeTimer: Timer?
    private var fadeStart = Date()
    private var fadeLength: Double = 1
    /// Tự nhận biết điểm chuyển bài: cửa sổ mức âm gần đây + chuỗi tick liên tiếp mức thấp.
    private var levelWindow: [Float] = []
    private var lowLevelStreak = 0
    private var levelFramesAtReady: Int64 = 0

    /// Chỉ số bài kế tiếp theo đúng logic của `advance` (nil nếu hết danh sách).
    /// Bắt đầu hoà âm, lượng tử theo nhịp: nếu beat kế tiếp nằm trong ≤0.8s
    /// thì hẹn chờ tới đó (bài mới vào đúng phách); không đo được nhịp thì vào luôn.
    /// Trả true nếu đã chuyển bài ngay; false nếu đang chờ beat (pendingFadeAt).
    @discardableResult
    private func armFade(len: Double, seconds: Double) -> Bool {
        // Liên mạch (fade=0) chuyển tức thì — không có gì để lượng tử.
        if len <= 0.15 { return switchToPrepared(fade: len) }
        guard pendingFadeAt == nil else { return false }
        if let bt = BeatDetector.shared.nextBeat(after: seconds, window: 0.8), bt > seconds + 0.04 {
            pendingFadeAt = bt
            return false
        }
        return switchToPrepared(fade: len)
    }

    private func nextIndexForAdvance() -> Int? {
        if index + 1 < queue.count { return index + 1 }
        if repeatMode == .all && !queue.isEmpty { return 0 }
        return nil
    }

    private func discardPrepared() {
        preparedObservation?.invalidate()
        preparedObservation = nil
        prepared?.player.pause()
        prepared = nil
        preparing = nil
    }

    /// Kết thúc hiệu ứng hoà âm ngay: dừng bài cũ, bài mới về âm lượng đầy.
    private func finishFade() {
        fadeTimer?.invalidate()
        fadeTimer = nil
        outgoing?.pause()
        outgoing = nil
        player?.volume = 1
    }

    /// Gần hết bài thì tải sẵn bài kế (lấy link, dựng player, nạp đệm) để chuyển không bị khựng.
    private func prepareNextIfNeeded() {
        let upcoming: Int? = {
            guard repeatMode != .one, let n = nextIndexForAdvance(), n != index else { return nil }
            return n
        }()
        if let pr = prepared, upcoming == nil || queue[upcoming!].videoId != pr.song.videoId { discardPrepared() }
        guard prepared == nil, preparing == nil, let ni = upcoming else { return }
        let song = queue[ni]
        // Không tải sẵn mục không phải video YouTube chuẩn (xem chú thích ở startCurrent).
        if song.musicSource == .youtube, !InnerTube.isPlayableVideoId(song.videoId) { return }
        let token = requestToken
        let key = "\(token)-\(song.videoId)"
        if prepareFailedKey == key { return }
        preparing = song.videoId

        func build(url: URL, headers: [String: String]?, stream: StreamInfo?, local: Bool, real: Double) {
            guard token == self.requestToken, self.preparing == song.videoId else { return }
            // Stream YouTube phải đi qua ChunkedLoader (mochunk://) như bài chính —
            // link googlevideo trực tiếp bị cắt sau ~1MB nên player thường không bao giờ ready.
            let asset: AVURLAsset
            var loader: ChunkedLoader?
            if let stream = stream, let l = ChunkedLoader(stream: stream) {
                loader = l
                asset = AVURLAsset(url: l.assetURL, options: nil)
                asset.resourceLoader.setDelegate(l, queue: l.delegateQueue)
            } else {
                var options: [String: Any]? = nil
                if let headers = headers { options = ["AVURLAssetHTTPHeaderFieldsKey": headers] }
                asset = AVURLAsset(url: url, options: options)
            }
            let item = AVPlayerItem(asset: asset)
            let p = AVPlayer(playerItem: item)
            p.automaticallyWaitsToMinimizeStalling = false
            p.volume = 0
            self.prepared = PreparedTrack(song: song, player: p, item: item, stream: stream, loader: loader, local: local, realDuration: real, ready: false)
            self.preparing = nil
            // AutoMix: đo cấu trúc bài kế sớm để plan chuyển bài đã sẵn khi tới điểm fade.
            AutoMixEngine.shared.measure(videoId: song.videoId, url: url, headers: headers, stream: stream, loader: loader, expectedSeconds: real)
            self.preparedObservation = item.observe(\.status, options: [.new]) { [weak self] observed, _ in
                DispatchQueue.main.async {
                    guard let self = self, var pr = self.prepared, pr.item === observed else { return }
                    if observed.status == .readyToPlay {
                        pr.ready = true
                        self.prepared = pr
                        pr.player.preroll(atRate: 1.0, completionHandler: nil)
                    } else if observed.status == .failed {
                        self.discardPrepared()
                        self.prepareFailedKey = key
                    }
                }
            }
        }

        if let local = Library.shared.localURL(for: song.videoId) {
            build(url: local, headers: nil, stream: nil, local: true, real: DownloadStore.realDuration(for: song))
        } else {
            // Automix cần biết câu hát đầu của bài kế để tua bỏ intro — hâm nóng
            // cache lời sớm (~45s trước khi hết bài) để lúc chuyển đã có sẵn.
            if AutomixSettings.enabled, CrossfadeSettings.effectiveSeconds > 0,
               LyricsService.shared.cached(song.videoId) == nil {
                LyricsService.shared.lyrics(for: song, durationHint: 0) { _ in }
            }
            StreamResolver.resolve(song) { [weak self] result in
                guard let self = self, token == self.requestToken, self.preparing == song.videoId else { return }
                switch result {
                case .success(let info):
                    build(url: info.url, headers: ["User-Agent": info.userAgent], stream: info, local: false, real: info.durationSeconds)
                case .failure:
                    self.preparing = nil
                    self.prepareFailedKey = key
                }
            }
        }
    }

    /// Chuyển sang bài đã tải sẵn. fade > 0: bài cũ nhỏ dần, bài mới to dần trong `fade` giây.
    /// incomingSeekMs: AutoMix plan chỉ định bài mới phát từ giây nào (đã trừ intro).
    /// Trả về false nếu chưa có bài sẵn sàng.
    @discardableResult
    private func switchToPrepared(fade: Double, incomingSeekMs: Int64? = nil) -> Bool {
        guard let ni = nextIndexForAdvance(), let pr = prepared, pr.ready, queue[ni].videoId == pr.song.videoId else { return false }
        finishFade()
        let old = player
        let newLoader = pr.loader   // giữ lại trước khi huỷ prepared, rồi gán cho chunkLoader bên dưới
        detachObservers()
        preparedObservation?.invalidate()
        preparedObservation = nil
        prepared = nil
        preparing = nil
        index = ni
        requestToken += 1
        recoveries = 0
        pendingSeek = 0
        lastError = nil
        isLocal = pr.local
        localRealDuration = pr.realDuration
        streamInfo = pr.stream
        artwork = nil
        // Automix: snap độ dài fade về bội số của beat đang phát (fade kết thúc
        // tròn phách), và tua bài mới tới ngay trước câu hát đầu — intro được bỏ qua
        // để giọng hát vào đúng lúc fade khép lại (khác hẳn simpmusic: mình đo theo
        // lời đồng bộ thay vì phân tích phổ âm thanh).
        // Plan AutoMix đã lượng tử sẵn theo bar của bài cũ — không snap beat,
        // không tua theo lời nữa; bài mới vào đúng giây plan chỉ định.
        let fadeLen = incomingSeekMs == nil ? automixFade(fade) : fade
        if let seekMs = incomingSeekMs {
            pendingSeek = Double(seekMs) / 1000
        } else if fadeLen > 0.05, AutomixSettings.enabled,
           let first = LyricsService.shared.cached(pr.song.videoId)?.synced.first?.time, first > 5 {
            // handleReady sẽ seek tới pendingSeek và neo mốc đo nhịp/năng lượng đúng chỗ.
            let real = pr.realDuration > 0 ? pr.realDuration : duration
            pendingSeek = min(max(0, first - fadeLen), min(45, real * 0.6))
        }
        loadArtwork(for: pr.song, token: requestToken)
        player = pr.player
        chunkLoader = newLoader
        attach(pr.player, item: pr.item)
        try? AVAudioSession.sharedInstance().setActive(true)
        if fadeLen > 0.05 {
            // Crossfade thật: bài mới fade-in 0→1, bài cũ fade-out 1→0 trong `fade` giây
            // (đường cong cos/sin bằng công suất → độ lớn cảm nhận đều, không bị hụt tiếng giữa chừng).
            pr.player.volume = 0
            outgoing = old
            // Tap của bài cũ ngừng ghi năng lượng — hai tap cùng ghi sẽ làm onset chạy nhanh gấp đôi.
            energyDsp?.feedEnergy = false
            fadeStart = Date()
            fadeLength = fadeLen
            fadeTimer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in self?.fadeTick() }
        } else {
            pr.player.volume = 1
            old?.pause()
        }
        pr.player.play()
        handleReady(pr.item)
        return true
    }

    /// Automix: lượng tử độ dài fade về bội số của beat trung vị — fade luôn
    /// khép đúng phách thay vì cắt giữa nhịp. Không đo được beat thì giữ nguyên.
    private func automixFade(_ len: Double) -> Double {
        guard AutomixSettings.enabled, len > 0.15 else { return len }
        guard let iv = BeatDetector.shared.beatInterval(at: currentTime) else { return len }
        let snapped = (len / iv).rounded() * iv
        return min(12, max(iv * 2, snapped))
    }

    private func fadeTick() {
        let x = min(1, Date().timeIntervalSince(fadeStart) / fadeLength)
        // Equal-power: cũ = cos (1→0), mới = sin (0→1).
        outgoing?.volume = Float(cos(x * Double.pi / 2))
        player?.volume = Float(sin(x * Double.pi / 2))
        if x >= 1 { finishFade() }
    }

    private func loadArtwork(for song: Song, token: Int) {
        guard let url = song.largeThumbnailURL else { return }
        ImageLoader.shared.load(url) { [weak self] image in
            guard let self = self, token == self.requestToken, let image = image else { return }
            self.artwork = image
            self.postState()
            self.updateNowPlayingInfo()
        }
    }

    private func postState() {
        // Đang phát thì giữ màn hình sáng; dừng thì trả quyền điều khiển cho hệ thống.
        UIApplication.shared.isIdleTimerDisabled = isPlaying
        persistQueue()
        NotificationCenter.default.post(name: .playerStateChanged, object: nil)
    }

    // MARK: - Hệ thống

    private func configureAudioSession() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default, options: [])
        try? session.setActive(true)
    }

    private func configureRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.addTarget { [weak self] _ in
            self?.resume()
            return .success
        }
        center.pauseCommand.addTarget { [weak self] _ in
            self?.pause()
            return .success
        }
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            self?.togglePlayPause()
            return .success
        }
        center.nextTrackCommand.addTarget { [weak self] _ in
            self?.next()
            return .success
        }
        center.previousTrackCommand.addTarget { [weak self] _ in
            self?.previous()
            return .success
        }
        center.changePlaybackPositionCommand.addTarget { [weak self] event in
            if let positionEvent = event as? MPChangePlaybackPositionCommandEvent {
                self?.seek(to: positionEvent.positionTime)
            }
            return .success
        }
    }

    private func updateNowPlayingInfo() {
        // Live Activity (Dynamic Island) — no-op trên iOS <16.1 hoặc khi user tắt.
        LiveActivity.sync(song: currentSong, isPlaying: isPlaying,
                          elapsed: currentTime, duration: duration)
        guard let song = currentSong else {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            return
        }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: song.title,
            MPMediaItemPropertyArtist: song.artist,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: currentTime,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0
        ]
        if duration > 0 {
            info[MPMediaItemPropertyPlaybackDuration] = duration
        }
        if let image = artwork {
            info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
        }
        // ISRC giúp iOS phát "Music Haptics" (bản nhạc xúc giác) cho bài đã biết.
        if #available(iOS 18.0, *), let isrc = currentISRC {
            info[MPNowPlayingInfoPropertyInternationalStandardRecordingCode] = isrc
        }
        // Đang mở app → giấu Now Playing khỏi Dynamic Island; ra nền mới
        // publish để island tự bay lên. Remote command vẫn hoạt động.
        MPNowPlayingInfoCenter.default().nowPlayingInfo = inForeground ? nil : info
        refreshISRC()
        AppleHaptics.checkAvailability(isrc: currentISRC)
        NotificationCenter.default.post(name: .appleHapticsStatusChanged, object: nil)
    }

    /// Tra ISRC một lần mỗi bài (sau khi đã rõ độ dài để khớp đúng bản ghi), chạy ngoài main thread.
    private func refreshISRC() {
        guard let song = currentSong, duration > 0, !isrcRequested.contains(song.videoId) else { return }
        isrcRequested.insert(song.videoId)
        let dur = duration
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let code = LyricsService.isrc(for: song, duration: dur)
            guard let code = code, !code.isEmpty else { return }
            DispatchQueue.main.async {
                guard let self = self, self.currentSong?.videoId == song.videoId else { return }
                self.currentISRC = code
                self.updateNowPlayingInfo()
            }
        }
    }

    @objc private func appDidEnterBackground() {
        inForeground = false
        // Publish lại Now Playing ngay khi ra nền → island hiện luôn,
        // không cần chờ bài hát/tiến trình thay đổi.
        updateNowPlayingInfo()
    }

    @objc private func appWillEnterForeground() {
        inForeground = true
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    @objc private func handleInterruption(_ notification: Notification) {
        guard let raw = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
        if type == .began {
            resumeAfterInterruption = isPlaying
            if isPlaying { pause() }
        } else {
            let optionsRaw = notification.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
            let options = AVAudioSession.InterruptionOptions(rawValue: optionsRaw)
            if resumeAfterInterruption && options.contains(.shouldResume) {
                resume()
            }
            resumeAfterInterruption = false
        }
    }

    @objc private func handleRouteChange(_ notification: Notification) {
        guard let raw = notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
              let reason = AVAudioSession.RouteChangeReason(rawValue: raw) else { return }
        if reason == .oldDeviceUnavailable && isPlaying {
            DispatchQueue.main.async { [weak self] in
                self?.pause()
            }
        }
    }
}

/// Chuyển bài mượt: chỉ còn BẬT/TẮT. Bật = liền mạch (tải sẵn bài kế, nối ngay không chồng tiếng, không khoảng lặng);
/// Tắt = như cũ, hết bài mới tải bài tiếp.
enum CrossfadeSettings {
    static var enabled: Bool {
        get {
            if UserDefaults.standard.object(forKey: "player.crossfadeOn") != nil {
                return UserDefaults.standard.bool(forKey: "player.crossfadeOn")
            }
            // Di trú: bản cũ lưu số giây — >= 0 nghĩa là đang bật.
            return seconds >= 0
        }
        set { UserDefaults.standard.set(newValue, forKey: "player.crossfadeOn") }
    }
    /// Giây hoà tiếng: bật = 0 (liền mạch), tắt = -1.
    static var seconds: Int {
        get {
            if UserDefaults.standard.object(forKey: "player.crossfade") == nil { return 0 }
            return UserDefaults.standard.integer(forKey: "player.crossfade")
        }
        set { UserDefaults.standard.set(newValue, forKey: "player.crossfade") }
    }
    /// tắt = -1; bật = số giây đã chọn (0 = liền mạch, >0 = hoà âm chồng tiếng).
    static var effectiveSeconds: Int { return enabled ? max(0, seconds) : -1 }
}

/// Automix: lượng tử fade theo beat đang phát + tua bài mới tới trước câu hát đầu
/// (bỏ intro) để giọng vào đúng lúc hoà âm khép. Chỉ tác dụng khi crossfade > 0.
enum AutomixSettings {
    static var enabled: Bool {
        get { UserDefaults.standard.object(forKey: "player.automix") == nil ? true : UserDefaults.standard.bool(forKey: "player.automix") }
        set { UserDefaults.standard.set(newValue, forKey: "player.automix") }
    }
}
