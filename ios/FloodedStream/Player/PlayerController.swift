import AVFoundation
import AVKit
import Observation
import FloodedCore

/// Wraps AVPlayer for the live and on-demand players: position, buffering and errors as observable state,
/// tries the next version when one never plays, reconnects when a live stream drops, and reports the end of a movie
/// or episode.
@MainActor
@Observable
final class PlayerController {
    let player = AVPlayer()

    var isPlaying = false
    var isBuffering = true
    var position: Double = 0
    var duration: Double = 0
    var error: String?

    @ObservationIgnored var onEnded: (() -> Void)?
    /// Versions of the same channel, movie or episode, the preferred one first.
    @ObservationIgnored private var urls: [URL] = []
    @ObservationIgnored private var version = 0
    /// Whether the current version has ever played.
    @ObservationIgnored private var played = false
    @ObservationIgnored private var startAt: Double = 0
    @ObservationIgnored private var failedItem: ObjectIdentifier?
    @ObservationIgnored private var isLive = false
    /// Reconnects used up since the stream last played steadily.
    @ObservationIgnored private var retries = 0
    /// Half-seconds played since the stream was opened.
    @ObservationIgnored private var steadyTicks = 0
    @ObservationIgnored private var stallTask: Task<Void, Never>?
    @ObservationIgnored private var timeObserver: Any?
    @ObservationIgnored private var playerObservation: NSKeyValueObservation?
    @ObservationIgnored private var itemObservation: NSKeyValueObservation?
    @ObservationIgnored private var endObserver: NSObjectProtocol?
    @ObservationIgnored private var stallObserver: NSObjectProtocol?

    /// `tile`: a multiview tile, which never takes over AirPlay (four players would fight over it).
    init(tile: Bool = false) {
        player.allowsExternalPlayback = !tile
        timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.5, preferredTimescale: 600), queue: .main) { [weak self] time in
            MainActor.assumeIsolated { self?.tick(time) }
        }
        playerObservation = player.observe(\.timeControlStatus, options: [.initial, .new]) { [weak self] p, _ in
            let status = p.timeControlStatus
            Task { @MainActor in
                self?.isPlaying = status == .playing
                self?.isBuffering = status == .waitingToPlayAtSpecifiedRate
                self?.watchForStall()
            }
        }
    }

    /// Call when the player goes away: AVPlayer keeps playing until it's told to stop.
    func tearDown() {
        onEnded = nil
        stallTask?.cancel()
        player.pause()
        if let timeObserver { player.removeTimeObserver(timeObserver) }
        timeObserver = nil
        playerObservation?.invalidate()
        itemObservation?.invalidate()
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        if let stallObserver { NotificationCenter.default.removeObserver(stallObserver) }
        player.replaceCurrentItem(with: nil)
    }

    /// Live channels from Xtream panels are asked for as HLS, which AVPlayer plays; plain MPEG-TS it does not.
    /// Versions in a container AVPlayer can't open (MKV, AVI) are left for last.
    func load(_ streamUrls: [String], live: Bool, start: Double = 0) {
        let sources = live ? streamUrls.map(StreamURL.preferHLS)
            : streamUrls.filter(StreamURL.isPlayableByAVPlayer) + streamUrls.filter { !StreamURL.isPlayableByAVPlayer($0) }
        urls = sources.compactMap { URL(string: $0.trimmingCharacters(in: .whitespaces)) }
        isLive = live
        startAt = start
        position = start
        duration = 0
        openVersion(0)
    }

    private var url: URL? { urls.indices.contains(version) ? urls[version] : nil }

    private func openVersion(_ v: Int) {
        version = v
        played = false
        retries = 0
        guard let url else {
            player.replaceCurrentItem(with: nil)
            isBuffering = false
            error = "This stream's address isn't valid."
            return
        }
        open(url, start: startAt)
    }

    private func open(_ u: URL, start: Double) {
        error = nil
        failedItem = nil
        isBuffering = true
        steadyTicks = 0
        let asset = AVURLAsset(url: u, options: ["AVURLAssetHTTPHeaderFieldsKey": ["User-Agent": HTTP.userAgent]])
        let item = AVPlayerItem(asset: asset)
        item.preferredForwardBufferDuration = isLive ? 4 : 0

        itemObservation?.invalidate()
        itemObservation = item.observe(\.status, options: [.new]) { [weak self] item, _ in
            let status = item.status
            let message = item.error.map(Self.message)
            let id = ObjectIdentifier(item)
            Task { @MainActor in self?.statusChanged(status, message, of: id) }
        }
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        endObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.ended() }
        }
        if let stallObserver { NotificationCenter.default.removeObserver(stallObserver) }
        stallObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemFailedToPlayToEndTime, object: item, queue: .main) { [weak self] note in
            let message = (note.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? Error).map(Self.message)
            let id = (note.object as? AVPlayerItem).map(ObjectIdentifier.init)
            MainActor.assumeIsolated { self?.failed(message, of: id) }
        }

        player.replaceCurrentItem(with: item)
        if start > 1 {
            player.seek(to: CMTime(seconds: start, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .positiveInfinity)
        }
        player.play()
        watchForStall()
    }

    /// A live stream can stop sending without AVPlayer ever calling it an error: it just buffers on. After 12 seconds
    /// of that, open it again. Only for a stream that has played: opening a slow one may take longer.
    private func watchForStall() {
        stallTask?.cancel()
        stallTask = nil
        guard isLive, played, isBuffering, let item = player.currentItem.map(ObjectIdentifier.init) else { return }
        stallTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(12))
            guard !Task.isCancelled, let self, self.isBuffering else { return }
            self.failed("The stream stopped responding.", of: item)
        }
    }

    private func tick(_ time: CMTime) {
        if isPlaying {
            steadyTicks += 1
            if steadyTicks >= 20 { retries = 0 } // 10 seconds: the reconnect worked
        }
        let t = time.seconds
        if t.isFinite { position = t }
        let d = player.currentItem?.duration.seconds ?? 0
        duration = d.isFinite ? d : 0
    }

    private func statusChanged(_ status: AVPlayerItem.Status, _ message: String?, of item: ObjectIdentifier) {
        guard item == player.currentItem.map(ObjectIdentifier.init) else { return } // from a stream already replaced
        if status == .readyToPlay {
            played = true
            watchForStall()
        }
        if status == .failed { failed(message, of: item) }
    }

    /// A version that never played gives way to the next one. Live streams drop now and then: reconnect up to 3 times
    /// before showing the error.
    private func failed(_ message: String?, of item: ObjectIdentifier?) {
        // One failure can be reported twice: the second must not skip a version or use up a retry.
        guard let item, item == player.currentItem.map(ObjectIdentifier.init), item != failedItem else { return }
        failedItem = item
        if !played, version + 1 < urls.count {
            openVersion(version + 1)
            return
        }
        if isLive, retries < 3, let url {
            retries += 1
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(Double(self?.retries ?? 1)))
                guard let self, self.url == url else { return }
                self.open(url, start: 0)
            }
            return
        }
        player.pause() // a stalled stream could otherwise start again behind the message
        isBuffering = false
        error = message ?? "This stream can't be played."
    }

    /// What went wrong in plain words: AVPlayer's own text is often just an error number.
    nonisolated private static func message(_ error: Error) -> String {
        let e = error as NSError
        let codes = [e, e.userInfo[NSUnderlyingErrorKey] as? NSError].compactMap { $0 }
            .filter { $0.domain == NSURLErrorDomain }.map { URLError.Code(rawValue: $0.code) }
        for code in codes {
            switch code {
            case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed:
                return "You seem to be offline. Check your connection and try again."
            case .timedOut, .cannotConnectToHost, .cannotFindHost, .dnsLookupFailed:
                return "The provider's server isn't answering. Try again in a moment."
            case .userAuthenticationRequired, .noPermissionsToReadFile:
                return "The provider refused this stream. It may be offline, or already in use on another device."
            case .fileDoesNotExist, .resourceUnavailable, .badServerResponse:
                return "This stream isn't available right now."
            default: break
            }
        }
        if e.domain == AVFoundationErrorDomain, [AVError.Code.fileFormatNotRecognized, .decoderNotFound, .undecodableMediaData].map(\.rawValue).contains(e.code) {
            return "This video's format can't be played on iPhone and iPad."
        }
        return "This stream can't be played right now."
    }

    private func ended() {
        if isLive, let url { open(url, start: 0) } else { onEnded?() }
    }

    func retry() {
        if !isLive { startAt = position }
        openVersion(0)
    }

    func togglePlay() {
        if player.timeControlStatus == .paused { player.play() } else { player.pause() }
    }

    func seek(to seconds: Double) {
        let target = max(0, duration > 0 ? min(seconds, duration - 1) : seconds)
        position = target
        player.seek(to: CMTime(seconds: target, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
    }

    func skip(_ seconds: Double) { seek(to: position + seconds) }

    /// Multiview: only the tile being listened to has sound.
    func setMuted(_ muted: Bool) {
        if player.isMuted != muted { player.isMuted = muted }
    }
}
