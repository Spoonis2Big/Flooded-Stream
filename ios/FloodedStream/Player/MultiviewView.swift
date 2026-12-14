import SwiftUI
import FloodedCore

/// Up to four channels at once, in a 2×2 grid. Tap a tile to hear it and show its buttons; double-tap fills the
/// screen with it (and back). Empty slots add a channel. Close returns to the single player on the channel heard.
/// Every tile stays in the view while one is full screen, so the others keep playing (muted) and come back at once.
struct MultiviewView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var showControls = true
    @State private var hideTask: Task<Void, Never>?

    var body: some View {
        if let mv = model.multiview {
            ZStack(alignment: .topLeading) {
                Color.black.ignoresSafeArea()
                GeometryReader { geo in
                    let gap: CGFloat = 2
                    let w = (geo.size.width - gap) / 2
                    let h = (geo.size.height - gap) / 2
                    ForEach(0..<Multiview.slots, id: \.self) { i in
                        let full = mv.expanded == i
                        let hidden = mv.expanded != nil && !full
                        slot(i, mv)
                            .frame(width: hidden ? 0 : full ? geo.size.width : w, height: hidden ? 0 : full ? geo.size.height : h)
                            .opacity(hidden ? 0 : 1)
                            .allowsHitTesting(!hidden)
                            .position(
                                x: full ? geo.size.width / 2 : (i % 2 == 0 ? w / 2 : w + gap + w / 2),
                                y: full ? geo.size.height / 2 : (i / 2 == 0 ? h / 2 : h + gap + h / 2)
                            )
                    }
                }
                .ignoresSafeArea()

                if showControls {
                    HStack(spacing: 10) {
                        GlassCircle(systemImage: "xmark", label: "Close multiview") { model.exitMultiview() }
                        Text("Multiview").font(.headline).foregroundStyle(.white)
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 12)
                    .transition(.opacity)
                }

                if let slot = mv.picking {
                    MultiviewPicker(slot: slot, current: mv.tiles[slot])
                        .transition(.move(edge: .bottom))
                        .zIndex(1)
                }
            }
            .animation(.easeInOut(duration: 0.2), value: mv.expanded)
            .animation(.easeInOut(duration: 0.25), value: mv.picking)
            .statusBarHidden(true)
            .persistentSystemOverlays(.hidden)
            .onAppear { scheduleHide() }
            .onDisappear { hideTask?.cancel() }
        }
    }

    @ViewBuilder
    private func slot(_ i: Int, _ mv: Multiview) -> some View {
        if let channel = mv.tiles[i] {
            let heard = i == mv.audio
            ZStack(alignment: .bottomLeading) {
                MultiviewTile(channel: channel, heard: heard)
                if showControls || mv.expanded == nil {
                    TileLabel(channel: channel, heard: heard && mv.count > 1, large: sizeClass == .regular || mv.expanded == i)
                }
                if heard && showControls {
                    HStack(spacing: 8) {
                        let full = mv.expanded == i
                        GlassCircle(systemImage: full ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
                                    label: full ? "Back to all four" : "Full screen", size: 36) {
                            model.multiview?.expanded = full ? nil : i
                            scheduleHide()
                        }
                        GlassCircle(systemImage: "arrow.left.arrow.right", label: "Change channel", size: 36) { model.multiview?.picking = i }
                        GlassCircle(systemImage: "xmark", label: "Remove", size: 36) {
                            model.multiview = model.multiview?.withTile(i, nil)
                            scheduleHide()
                        }
                    }
                    .padding(8)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                    .transition(.opacity)
                }
            }
            .overlay { if heard && mv.expanded == nil && mv.count > 1 { Rectangle().strokeBorder(.white, lineWidth: 2) } }
            .contentShape(Rectangle())
            .onTapGesture(count: 2) {
                model.multiview?.audio = i
                model.multiview?.expanded = mv.expanded == i ? nil : i
                scheduleHide()
            }
            .onTapGesture {
                model.multiview?.audio = i
                scheduleHide()
            }
        } else if mv.expanded == nil {
            Button { model.multiview?.picking = i } label: {
                VStack(spacing: 6) {
                    Image(systemName: "plus").font(.system(size: 30, weight: .semibold))
                    Text("Add channel").font(.subheadline.weight(.semibold))
                }
                .foregroundStyle(Brand.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Brand.cell)
            }
            .buttonStyle(.plain)
        } else {
            Color.clear
        }
    }

    /// Shows the controls, then hides them after a few seconds.
    private func scheduleHide() {
        withAnimation(.easeInOut(duration: 0.2)) { showControls = true }
        hideTask?.cancel()
        hideTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled, model.multiview?.picking == nil else { return }
            withAnimation(.easeInOut(duration: 0.3)) { showControls = false }
        }
    }
}

/// One tile's player, heard only when `heard`.
private struct MultiviewTile: View {
    var channel: Channel
    var heard: Bool
    @State private var controller: PlayerController?

    var body: some View {
        ZStack {
            Color.black
            if let controller {
                VideoSurface(player: controller.player, pictureInPicture: false)
                if let error = controller.error {
                    VStack(spacing: 8) {
                        Text(error).font(.footnote).multilineTextAlignment(.center).foregroundStyle(.white)
                        Button("Try again") { controller.retry() }.buttonStyle(.bordered).controlSize(.small)
                    }
                    .padding(12)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .padding(8)
                } else if controller.isBuffering {
                    ProgressView().tint(.white)
                }
            }
        }
        .clipped()
        .onAppear {
            let c = PlayerController(tile: true)
            c.setMuted(!heard)
            c.load(channel.streamUrls, live: true)
            controller = c
        }
        .onChange(of: channel.streamUrl) { _, _ in controller?.load(channel.streamUrls, live: true) }
        .onChange(of: heard) { _, h in controller?.setMuted(!h) }
        .onDisappear { controller?.tearDown() }
    }
}

/// Channel name, what's on, and a speaker on the tile being heard.
private struct TileLabel: View {
    @Environment(AppModel.self) private var model
    var channel: Channel
    var heard: Bool
    var large: Bool

    var body: some View {
        HStack(spacing: 6) {
            if heard { Image(systemName: "speaker.wave.2.fill").font(large ? .subheadline : .caption2).accessibilityLabel("Sound on") }
            VStack(alignment: .leading, spacing: 1) {
                Text(channel.name).font(large ? .headline : .caption.weight(.semibold)).lineLimit(1)
                if let p = model.epg.now(channel, at: model.now) {
                    Text(p.title).font(large ? .footnote : .caption2).opacity(0.7).lineLimit(1)
                }
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(.black.opacity(0.7), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .frame(maxWidth: large ? 420 : 240, alignment: .leading)
        .padding(large ? 12 : 6)
    }
}

/// Chooses the channel for a slot: search, or a category and its channels.
private struct MultiviewPicker: View {
    @Environment(AppModel.self) private var model
    var slot: Int
    var current: Channel?
    @State private var query = ""
    @State private var category = ChannelCategory.all

    var body: some View {
        let channels = query.isEmpty
            ? model.catalog.channels(in: category, favorites: model.favorites)
            : model.catalog.search(query, epg: model.epg, now: model.now)
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                GlassCircle(systemImage: "chevron.down", label: "Back") { model.multiview?.picking = nil }
                Text(current == nil ? "Add channel" : "Change channel").font(.title3.bold()).foregroundStyle(.white)
                SearchCapsule(text: $query, placeholder: "Channels and what's on")
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 10)
            if query.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(model.categories) { c in
                            Pill(title: "\(c.name)  \(c.count)", selected: c.id == category) { category = c.id }
                        }
                    }
                    .padding(.horizontal, 18)
                    .padding(.vertical, 6)
                }
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if let current {
                        Button { pick(nil) } label: {
                            Label("Remove \(current.name)", systemImage: "xmark")
                                .font(.body).foregroundStyle(.white).lineLimit(1)
                                .padding(.vertical, 12)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    if channels.isEmpty {
                        Text(query.isEmpty ? "No channels here." : "No channels match “\(query)”.")
                            .foregroundStyle(Brand.secondary).padding(.vertical, 24)
                    }
                    ForEach(Array(channels.enumerated()), id: \.offset) { _, c in
                        Button { pick(c) } label: {
                            ChannelRow(channel: c, programme: model.epg.now(c, at: model.now), now: model.now, favorite: model.isFavorite(c))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 24)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Brand.bg.ignoresSafeArea())
    }

    private func pick(_ c: Channel?) {
        model.multiview = model.multiview?.withTile(slot, c)
    }
}
