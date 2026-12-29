import SwiftUI
import FloodedCore

/// Remote artwork. Without artwork, or until it loads, a gradient with the title stands in,
/// so rows never show blank boxes.
struct PosterImage: View {
    var url: String?
    var title: String
    var showTitle = true
    var alignment: Alignment = .center
    /// The longest side worth keeping in memory: more for artwork that fills the screen.
    var maxPixels: CGFloat = 1000

    var body: some View {
        let (top, bottom) = tileColors(title)
        ZStack {
            LinearGradient(colors: [top, bottom], startPoint: .topLeading, endPoint: .bottomTrailing)
            if showTitle {
                Text(title)
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(.white.opacity(0.9))
                    .multilineTextAlignment(.center)
                    .lineLimit(4)
                    .padding(14)
            }
            if let url, let u = URL(string: url) {
                RemoteImage(url: u, maxPixels: maxPixels) { image in
                    Color.clear.overlay(alignment: alignment) {
                        image.resizable().aspectRatio(contentMode: .fill)
                    }
                    .clipped()
                } placeholder: {
                    Color.clear
                }
            }
        }
        .clipped()
    }
}

/// A channel logo on a light tile (most logos are dark on transparent), or its initials in a colour from its name.
struct LogoArea: View {
    var channel: Channel
    var initialsSize: CGFloat = 20
    var padding: CGFloat = 10

    var body: some View {
        let (top, bottom) = tileColors(channel.name)
        ZStack {
            if let logo = channel.logoUrl, let u = URL(string: logo) {
                Brand.logoTile
                RemoteImage(url: u, maxPixels: initialsSize > 40 ? 1000 : 480) { image in
                    image.resizable().aspectRatio(contentMode: .fit).padding(padding)
                } placeholder: {
                    initials(top, bottom)
                }
            } else {
                initials(top, bottom)
            }
        }
        .clipped()
    }

    private func initials(_ top: Color, _ bottom: Color) -> some View {
        ZStack {
            LinearGradient(colors: [top, bottom], startPoint: .topLeading, endPoint: .bottomTrailing)
            Text(Fmt.initials(channel.name))
                .font(.system(size: initialsSize, weight: .bold))
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .padding(4)
        }
    }
}

/// Poster, title (two lines) and a grey upper-case caption: the movie / series row item.
struct PosterCard: View {
    var item: VodItem
    var caption: String?
    var width: CGFloat?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            PosterImage(url: item.posterUrl, title: item.name)
                .aspectRatio(2 / 3, contentMode: .fit)
                .overlay(alignment: .topTrailing) { RatingBadge(rating: item.rating) }
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Brand.glassStroke, lineWidth: 0.5))
                .padding(.bottom, 6)
            // Room for two lines is always kept, so a long title never shrinks its poster or makes the row jump.
            ZStack(alignment: .topLeading) {
                texts("A\nA").hidden()
                texts(item.name)
            }
            .padding(.horizontal, 4)
            .fixedSize(horizontal: false, vertical: true)
        }
        .frame(width: width)
        .contentShape(Rectangle())
    }

    private func texts(_ title: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).foregroundStyle(.white).lineLimit(2)
            if let caption {
                Text(caption.uppercased()).font(.subheadline).foregroundStyle(Brand.sectionGrey).lineLimit(1)
            }
        }
    }
}

struct RatingBadge: View {
    var rating: Double?
    var body: some View {
        if let rating, rating > 0 {
            Text(String(format: "%.1f", rating))
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(.white)
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(Color.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 9))
                .padding(8)
        }
    }
}

/// Wide 16:9 Continue Watching card: artwork with a progress bar inside, title and caption under it.
struct ContinueCard<Artwork: View>: View {
    var title: String
    var caption: String?
    var progress: Double
    var width: CGFloat
    @ViewBuilder var artwork: Artwork

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            artwork
                .frame(width: width, height: width * 9 / 16)
                .overlay(alignment: .bottom) {
                    ProgressLine(value: progress, height: 5).padding(12)
                }
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Brand.glassStroke, lineWidth: 0.5))
                .padding(.bottom, 6)
            Text(title).foregroundStyle(.white).lineLimit(1).padding(.horizontal, 12)
            if let caption {
                Text(caption).font(.subheadline).foregroundStyle(Brand.sectionGrey).lineLimit(1).padding(.horizontal, 12)
            }
        }
        .frame(width: width)
        .contentShape(Rectangle())
    }
}

/// Continue-watching card for a live channel: logo artwork, the programme on now.
struct LiveContinueCard: View {
    var channel: Channel
    var programme: Programme?
    var now: Date
    var width: CGFloat

    var body: some View {
        ContinueCard(title: programme?.title ?? channel.name, caption: channel.name.uppercased(),
                     progress: programme?.progress(at: now) ?? 0, width: width) {
            LogoArea(channel: channel, initialsSize: 30, padding: 26)
                .overlay(alignment: .topLeading) { LiveBadge().padding(10) }
        }
    }
}

/// Continue-watching card for a movie or episode.
struct VodContinueCard: View {
    var progress: WatchProgress
    var width: CGFloat

    var body: some View {
        let caption = [progress.subtitle, Fmt.remaining(progress)].compactMap { $0 }.joined(separator: "  ·  ").uppercased()
        ContinueCard(title: progress.title, caption: caption.isEmpty ? nil : caption, progress: progress.fraction, width: width) {
            PosterImage(url: progress.posterUrl, title: progress.title, alignment: .top)
                .overlay(LinearGradient(stops: [.init(color: .clear, location: 0.55), .init(color: .black.opacity(0.65), location: 1)],
                                        startPoint: .top, endPoint: .bottom))
        }
    }
}

/// Favorite channel: logo on top with the programme's progress, programme and channel in a dark footer.
struct FavoriteChannelCard: View {
    var channel: Channel
    var programme: Programme?
    var now: Date
    var width: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            LogoArea(channel: channel, initialsSize: 26, padding: 14)
                .frame(width: width, height: width * 0.4)
                .overlay(alignment: .bottom) {
                    if let programme {
                        ProgressLine(value: programme.progress(at: now), track: .black.opacity(0.2), height: 4)
                    }
                }
            VStack(alignment: .leading, spacing: 1) {
                Text(programme?.title ?? channel.name).fontWeight(.medium).foregroundStyle(.white).lineLimit(1)
                Text(channel.name.uppercased()).font(.subheadline).foregroundStyle(Brand.sectionGrey).lineLimit(1)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
        }
        .frame(width: width, alignment: .leading)
        .background(Brand.cell)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Brand.glassStroke, lineWidth: 0.5))
        .contentShape(Rectangle())
    }
}

/// Time (grey) above a title: the text of a guide block.
struct GuideBlockText: View {
    var label: String?
    var time: String?
    var title: String

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            if label != nil || time != nil {
                HStack(spacing: 10) {
                    if let label { Text(label).fontWeight(.medium).lineLimit(1) }
                    if let time { Text(time).lineLimit(1) }
                }
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.55))
            }
            Text(title).font(.system(size: 17)).foregroundStyle(.white).lineLimit(1)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

/// Compact guide row for previews: logo tile, the programme on now (the part already aired is lighter),
/// then what's next. The full, scrollable guide is GuideView.
struct GuidePreviewRow: View {
    var channel: Channel
    var current: Programme?
    var next: Programme?
    var now: Date

    var body: some View {
        let (nowColor, nextColor) = guideColors(channel.name)
        GeometryReader { geo in
            let first = (geo.size.width - 5) * 1.35 / 2.35
            HStack(spacing: 5) {
                HStack(spacing: 0) {
                    LogoArea(channel: channel, initialsSize: 18, padding: 9)
                        .frame(width: 96)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    ZStack(alignment: .leading) {
                        if let current {
                            Rectangle().fill(.white.opacity(0.07))
                                .frame(width: max(0, first - 96) * current.progress(at: now))
                        }
                        GuideBlockText(time: current.map { Fmt.clock($0.start) }, title: current?.title ?? "No information")
                            .padding(.leading, 14).padding(.trailing, 8)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                }
                .frame(width: first)
                .background(nowColor)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

                GuideBlockText(time: next.map { Fmt.clock($0.start) }, title: next?.title ?? "No information")
                    .padding(.horizontal, 14)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(nextColor)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
        }
        .frame(height: 58)
        .contentShape(Rectangle())
    }
}

/// Colourful category card (Home rows).
struct GradientCategoryCard: View {
    var name: String
    var count: Int
    var width: CGFloat

    var body: some View {
        let hue = stableHue(name)
        VStack(alignment: .leading, spacing: 2) {
            Spacer(minLength: 0)
            Text(name.uppercased()).font(.headline).foregroundStyle(.white).lineLimit(2)
            if count > 0 {
                Text(count == 1 ? "1 channel" : "\(count) channels").font(.footnote).foregroundStyle(.white.opacity(0.75))
            }
        }
        .padding(14)
        .frame(width: width, height: width * 0.55, alignment: .leading)
        .background(LinearGradient(colors: [Color(hue: hue, saturation: 0.6, brightness: 0.75),
                                            Color(hue: (hue + 40.0 / 360).truncatingRemainder(dividingBy: 1), saturation: 0.7, brightness: 0.35)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Brand.glassStroke, lineWidth: 0.5))
        .contentShape(Rectangle())
    }
}

/// Category tile for grids.
struct CategoryTile: View {
    var name: String
    var count: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(name.uppercased()).fontWeight(.medium).foregroundStyle(.white).lineLimit(2).multilineTextAlignment(.leading)
            Spacer(minLength: 0)
            Text("\(count)").font(.footnote).foregroundStyle(Brand.sectionGrey)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, minHeight: 72, alignment: .topLeading)
        .background(Brand.cell, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .contentShape(Rectangle())
    }
}

/// Initials avatar for cast names (Xtream gives names, not photos).
struct InitialsAvatar: View {
    var name: String
    var size: CGFloat

    var body: some View {
        let (top, bottom) = tileColors(name)
        Text(Fmt.initials(name))
            .font(.system(size: size * 0.3, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(LinearGradient(colors: [top, bottom], startPoint: .topLeading, endPoint: .bottomTrailing), in: Circle())
    }
}

/// Channel row for lists (search, category lists): logo, name, what's on now with progress, favorite star.
struct ChannelRow: View {
    var channel: Channel
    var programme: Programme?
    var now: Date
    var favorite: Bool

    var body: some View {
        HStack(spacing: 14) {
            LogoArea(channel: channel, initialsSize: 16, padding: 7)
                .frame(width: 80, height: 50)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(channel.name).font(.headline).foregroundStyle(.white).lineLimit(1)
                    if favorite { Image(systemName: "star.fill").font(.caption).foregroundStyle(Brand.star) }
                }
                if let programme {
                    Text(programme.title).font(.subheadline).foregroundStyle(Brand.secondary).lineLimit(1)
                    ProgressLine(value: programme.progress(at: now), color: Brand.accent, track: Brand.raised, height: 3)
                        .frame(maxWidth: 160)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 6)
        .contentShape(Rectangle())
    }
}
