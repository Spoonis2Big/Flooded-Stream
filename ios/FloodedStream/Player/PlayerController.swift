import AVFoundation
import AVKit
import Observation
import FloodedCore

/// Wraps AVPlayer for the live and on-demand players: position, buffering and errors as observable state,
/// reconnects when a live stream drops, and reports the end of a movie or episode.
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
    @ObservationIgnored private var url: URL?
    @ObservationIgnored private var isLive = false
    @ObservationIgnored private var retries = 0
    @ObservationIgnored private var timeObserver: Any?
    @ObservationIgnored private var playerObservation: NSKeyValueObservation?
    @ObservationIgnored private var itemObservation: NSKeyValueObservation?
    @ObservationIgnored private var endObserver: NSObjectProtocol?
    @ObservationIgnored private var stallObserver: NSObjectProtocol?

    init() {
        player.allowsExternalPlayback = true
        timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.5, preferredTimescale: 600), queue: .main) { [weak self] time in
            MainActor.assumeIsolated { self?.tick(time) }
        }
        playerObservation = player.observe(\.timeControlStatus, options: [.initial, .new]) { [weak self] p, _ in
            let status = p.timeControlStatus
            Task { @MainActor in
                self?.isPlaying = status == .playing
                self?.isBuffering = status == .waitingToPlayAtSpecifiedRate
            }
        }
    }

    /// Call when the player goes away: AVPlayer keeps playing until it's told to stop.
    func tearDown() {
        onEnded = nil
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
    func load(_ streamUrl: String, live: Bool, start: Double = 0) {
        let source = live ? StreamURL.preferHLS(streamUrl) : streamUrl
        guard let u = URL(string: source.trimmingCharacters(in: .whitespaces)) else {
            error = "This stream's address isn't valid."
            return
        }
        url = u
        isLive = live
        retries = 0
        position = start
        duration = 0
        open(u, start: start)
    }

    private func open(_ u: URL, start: Double) {
        error = nil
        isBuffering = true
        let asset = AVURLAsset(url: u, options: ["AVURLAssetHTTPHeaderFieldsKey": ["User-Agent": HTTP.userAgent]])
        let item = AVPlayerItem(asset: asset)
        item.preferredForwardBufferDuration = isLive ? 4 : 0

        itemObservation?.invalidate()
        itemObservation = item.observe(\.status, options: [.new]) { [weak self] item, _ in
            let status = item.status
            let message = item.error?.localizedDescription
            Task { @MainActor in self?.statusChanged(status, message) }
        }
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        endObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.ended() }
        }
        if let stallObserver { NotificationCenter.default.removeObserver(stallObserver) }
        stallObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemFailedToPlayToEndTime, object: item, queue: .main) { [weak self] note in
            let message = (note.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? Error)?.localizedDescription
            MainActor.assumeIsolated { self?.failed(message) }
        }

        player.replaceCurrentItem(with: item)
        if start > 1 {
            player.seek(to: CMTime(seconds: start, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .positiveInfinity)
        }
        player.play()
    }

    private func tick(_ time: CMTime) {
        let t = time.seconds
        if t.isFinite { position = t }
        let d = player.currentItem?.duration.seconds ?? 0
        duration = d.isFinite ? d : 0
    }

    private func statusChanged(_ status: AVPlayerItem.Status, _ message: String?) {
        if status == .readyToPlay { retries = 0 }
        if status == .failed { failed(message) }
    }

    /// Live streams drop now and then: reconnect up to 3 times before showing the error.
    private func failed(_ message: String?) {
        if isLive, retries < 3, let url {
            retries += 1
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(Double(self?.retries ?? 1)))
                guard let self, self.url == url else { return }
                self.open(url, start: 0)
            }
            return
        }
        isBuffering = false
        error = message ?? "This stream can't be played."
    }

    private func ended() {
        if isLive, let url { open(url, start: 0) } else { onEnded?() }
    }

    func retry() {
        guard let url else { return }
        retries = 0
        open(url, start: isLive ? 0 : position)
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
}
