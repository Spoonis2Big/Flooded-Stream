import AVKit
import SwiftUI
import FloodedCore

/// The video itself: an AVPlayerLayer, with picture in picture starting by itself when the user leaves the app.
struct VideoSurface: UIViewRepresentable {
    let player: AVPlayer
    /// Off for multiview tiles: only one video can go picture in picture.
    var pictureInPicture = true

    final class LayerView: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
        var pip: AVPictureInPictureController?
    }

    func makeUIView(context: Context) -> LayerView {
        let view = LayerView()
        view.backgroundColor = .black
        view.playerLayer.player = player
        view.playerLayer.videoGravity = .resizeAspect
        if pictureInPicture, AVPictureInPictureController.isPictureInPictureSupported() {
            view.pip = AVPictureInPictureController(playerLayer: view.playerLayer)
            view.pip?.canStartPictureInPictureAutomaticallyFromInline = true
        }
        return view
    }

    func updateUIView(_ view: LayerView, context: Context) {}
}

/// AirPlay button.
struct AirPlayButton: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let v = AVRoutePickerView()
        v.tintColor = .white
        v.activeTintColor = UIColor(Brand.accent)
        v.prioritizesVideoDevices = true
        return v
    }

    func updateUIView(_ view: AVRoutePickerView, context: Context) {}
}

/// Full-screen player frame shared by live TV and movies: the video, a spinner while buffering, errors with a retry,
/// and controls that show on a tap and hide by themselves while playing.
struct PlayerScaffold<Top: View, Center: View, Bottom: View>: View {
    var controller: PlayerController
    /// Channel up / down, so a broken channel can be skipped from the error message.
    var onStep: ((Int) -> Void)?
    /// Keeps the controls up while the seek bar is being dragged.
    var scrubbing = false
    @ViewBuilder var top: Top
    @ViewBuilder var center: Center
    @ViewBuilder var bottom: Bottom

    @State private var showControls = true
    @State private var hideTask: Task<Void, Never>?

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VideoSurface(player: controller.player).ignoresSafeArea()

            if controller.isBuffering && controller.error == nil && !showControls {
                ProgressView().controlSize(.large).tint(.white)
            }

            if showControls || controller.error != nil {
                ZStack {
                    LinearGradient(stops: [.init(color: .black.opacity(0.7), location: 0), .init(color: .clear, location: 0.3),
                                           .init(color: .clear, location: 0.6), .init(color: .black.opacity(0.8), location: 1)],
                                   startPoint: .top, endPoint: .bottom)
                        .ignoresSafeArea()
                        .allowsHitTesting(false)
                    VStack(spacing: 0) {
                        top
                        Spacer(minLength: 0)
                        bottom
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 12)
                    if let error = controller.error {
                        VStack(spacing: 12) {
                            Image(systemName: "exclamationmark.triangle.fill").font(.largeTitle).foregroundStyle(Brand.star)
                            Text(error).multilineTextAlignment(.center).foregroundStyle(.white)
                            HStack(spacing: 20) {
                                if let onStep { PlayerButton(systemImage: "backward.end.fill", label: "Previous channel", size: 44) { onStep(-1) } }
                                Button("Try again") { controller.retry() }
                                    .buttonStyle(.borderedProminent)
                                if let onStep { PlayerButton(systemImage: "forward.end.fill", label: "Next channel", size: 44) { onStep(1) } }
                            }
                        }
                        .padding(24)
                        .frame(maxWidth: 420)
                        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                    } else {
                        center
                    }
                }
                .transition(.opacity)
                .simultaneousGesture(TapGesture().onEnded { scheduleHide() })
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            withAnimation(.easeInOut(duration: 0.2)) { showControls.toggle() }
            if showControls { scheduleHide() }
        }
        .statusBarHidden(true)
        .persistentSystemOverlays(.hidden)
        .onAppear { scheduleHide() }
        .onDisappear { hideTask?.cancel() }
        .onChange(of: scrubbing) { _, dragging in
            if dragging { hideTask?.cancel() } else { scheduleHide() }
        }
        .onChange(of: controller.isPlaying) { _, playing in
            if playing { scheduleHide() } else { withAnimation { showControls = true } }
        }
    }

    private func scheduleHide() {
        hideTask?.cancel()
        hideTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled, controller.isPlaying, !scrubbing else { return }
            withAnimation(.easeInOut(duration: 0.3)) { showControls = false }
        }
    }
}

/// Big round control button.
struct PlayerButton: View {
    var systemImage: String
    var label: String
    var size: CGFloat = 54
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: size * 0.45, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: size, height: size)
                .background(.ultraThinMaterial, in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// Play / pause, or a spinner while the stream buffers.
struct PlayPauseButton: View {
    var controller: PlayerController

    var body: some View {
        if controller.isBuffering {
            ProgressView().controlSize(.large).tint(.white).frame(width: 72, height: 72)
        } else {
            PlayerButton(systemImage: controller.isPlaying ? "pause.fill" : "play.fill", label: controller.isPlaying ? "Pause" : "Play", size: 72) {
                controller.togglePlay()
            }
        }
    }
}

// MARK: live TV

/// Live channel: previous / next channel, what's on now with its progress, what's next.
struct LivePlayerView: View {
    @Environment(AppModel.self) private var model
    var playing: Playing
    @State private var controller: PlayerController?

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let controller { scaffold(controller) }
        }
        .onAppear {
            let c = PlayerController()
            c.load(playing.channel.streamUrls, live: true)
            controller = c
        }
        .onChange(of: playing.id) { _, _ in controller?.load(playing.channel.streamUrls, live: true) }
        .onDisappear { controller?.tearDown() }
    }

    private func scaffold(_ controller: PlayerController) -> some View {
        let channel = playing.channel
        let now = model.now
        let current = model.epg.now(channel, at: now)
        let next = model.epg.next(channel, at: now)
        let favorite = model.isFavorite(channel)
        return PlayerScaffold(controller: controller, onStep: playing.channels.count > 1 ? { model.step($0) } : nil) {
            HStack(spacing: 12) {
                GlassCircle(systemImage: "xmark", label: "Close") { model.stopPlaying() }
                LogoArea(channel: channel, initialsSize: 14, padding: 4)
                    .frame(width: 56, height: 36)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 8) {
                        Text(channel.name).font(.headline).foregroundStyle(.white).lineLimit(1)
                        LiveBadge()
                    }
                    if playing.channels.count > 1 {
                        Text("\(playing.index + 1) of \(playing.channels.count)").font(.caption).foregroundStyle(Brand.secondary)
                    }
                }
                Spacer()
                GlassCircle(systemImage: "rectangle.grid.2x2", label: "Multiview: up to four channels at once") { model.startMultiview() }
                GlassCircle(systemImage: favorite ? "star.fill" : "star", label: favorite ? "Remove from favorites" : "Add to favorites") {
                    model.toggleFavorite(channel)
                }
                AirPlayButton().frame(width: 40, height: 40)
            }
        } center: {
            HStack(spacing: 44) {
                if playing.channels.count > 1 {
                    PlayerButton(systemImage: "backward.end.fill", label: "Previous channel") { model.step(-1) }
                }
                PlayPauseButton(controller: controller)
                if playing.channels.count > 1 {
                    PlayerButton(systemImage: "forward.end.fill", label: "Next channel") { model.step(1) }
                }
            }
        } bottom: {
            VStack(alignment: .leading, spacing: 6) {
                if let current {
                    Text(current.title).font(.title3.bold()).foregroundStyle(.white).lineLimit(1)
                    HStack(spacing: 10) {
                        Text(Fmt.clock(current.start)).font(.caption.monospacedDigit())
                        ProgressLine(value: current.progress(at: now), color: Brand.accent, track: .white.opacity(0.25), height: 4)
                        Text(Fmt.clock(current.stop)).font(.caption.monospacedDigit())
                    }
                    .foregroundStyle(Brand.secondary)
                    if let extra = current.extra {
                        Text(extra).font(.subheadline).foregroundStyle(.white.opacity(0.8)).lineLimit(1)
                    }
                    if let next {
                        Text("Next  \(Fmt.clock(next.start))  \(next.title)").font(.subheadline).foregroundStyle(Brand.secondary).lineLimit(1)
                    }
                } else {
                    Text(model.epg.isEmpty ? "No guide information" : "No information for this channel")
                        .font(.subheadline).foregroundStyle(Brand.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

// MARK: movies and episodes

/// Movie or episode: seek bar, 10-second skips, the position saved every 10 s and on exit,
/// and the next episode starting by itself.
struct VodPlayerView: View {
    @Environment(AppModel.self) private var model
    var playback: VodPlayback
    @State private var controller: PlayerController?
    @State private var scrub: Double?

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let controller { scaffold(controller) }
        }
        .onAppear {
            let c = PlayerController()
            c.onEnded = { finish(c, playNext: true) }
            c.load(playback.streamUrls, live: false, start: playback.start)
            controller = c
        }
        .onDisappear { controller?.tearDown() }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(10))
                if let c = controller, c.duration > 0, c.position > 0 { model.saveProgress(position: c.position, duration: c.duration) }
            }
        }
    }

    private func save(_ c: PlayerController) {
        if c.duration > 0, c.position > 0 { model.saveProgress(position: c.position, duration: c.duration) }
    }

    private func finish(_ c: PlayerController, playNext: Bool) {
        save(c)
        if playNext, let next = playback.next { next() } else { model.stopVod() }
    }

    private func scaffold(_ controller: PlayerController) -> some View {
        let r = playback.record
        let shown = scrub ?? controller.position
        let total = max(controller.duration > 0 ? controller.duration : r.duration, 1) // the saved length until the video has loaded
        return PlayerScaffold(controller: controller, scrubbing: scrub != nil) {
            HStack(spacing: 12) {
                GlassCircle(systemImage: "xmark", label: "Close") { finish(controller, playNext: false) }
                VStack(alignment: .leading, spacing: 2) {
                    Text(r.title).font(.headline).foregroundStyle(.white).lineLimit(1)
                    if let s = r.subtitle { Text(s).font(.subheadline).foregroundStyle(Brand.secondary).lineLimit(1) }
                }
                Spacer()
                AirPlayButton().frame(width: 40, height: 40)
            }
        } center: {
            HStack(spacing: 44) {
                PlayerButton(systemImage: "gobackward.10", label: "Back 10 seconds") { controller.skip(-10) }
                PlayPauseButton(controller: controller)
                PlayerButton(systemImage: "goforward.10", label: "Forward 10 seconds") { controller.skip(10) }
            }
        } bottom: {
            VStack(spacing: 4) {
                if playback.next != nil {
                    HStack {
                        Spacer()
                        Button { finish(controller, playNext: true) } label: {
                            Label("Next episode", systemImage: "forward.end.fill")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.black)
                                .padding(.horizontal, 14)
                                .frame(height: 34)
                                .background(.white, in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
                Slider(value: Binding(get: { min(shown, total) }, set: { scrub = $0 }), in: 0...total, onEditingChanged: { editing in
                    if !editing, let s = scrub {
                        controller.seek(to: s)
                        scrub = nil
                    }
                })
                .tint(.white)
                .disabled(controller.duration <= 0)
                HStack {
                    Text(Fmt.time(shown))
                    Spacer()
                    Text(controller.duration > 0 ? "-" + Fmt.time(controller.duration - shown) : "")
                }
                .font(.caption.monospacedDigit())
                .foregroundStyle(Brand.secondary)
            }
        }
    }
}
