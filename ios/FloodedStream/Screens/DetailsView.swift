import SwiftUI
import FloodedCore

/// What the big Play button does, and what it says.
private struct PlayTarget {
    var label: String
    var progress: WatchProgress?
    var episode: Episode?
}

/// A movie or series page: full-bleed artwork, Play / Resume, plot, cast and, for series, seasons and episodes.
struct DetailsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.horizontalSizeClass) private var sizeClass
    var state: DetailsState
    @State private var seasonIndex: Int?

    var body: some View {
        let wide = sizeClass == .regular
        let item = state.item
        let details = state.details
        let target = playTarget()
        let seasons = details.seasons
        let selected = min(seasonIndex ?? defaultSeason(), max(0, seasons.count - 1))

        GeometryReader { geo in
            ScrollView {
                VStack(spacing: 0) {
                    let artHeight = wide ? min(geo.size.height * 0.6, 560) : min(geo.size.width * 1.3, geo.size.height * 0.68)
                    ZStack(alignment: .bottom) {
                        PosterImage(url: wide ? (details.backdropUrl ?? item.posterUrl) : (item.posterUrl ?? details.backdropUrl),
                                    title: item.name, showTitle: false, alignment: .top, maxPixels: 2000)
                        LinearGradient(stops: [.init(color: .black.opacity(0.4), location: 0), .init(color: .clear, location: 0.2),
                                               .init(color: .clear, location: 0.6), .init(color: .black, location: 1)],
                                       startPoint: .top, endPoint: .bottom)
                        VStack(spacing: 10) {
                            Text(item.name)
                                .font(.system(size: 34, weight: .bold))
                                .foregroundStyle(.white)
                                .multilineTextAlignment(.center)
                                .lineLimit(3)
                                .minimumScaleFactor(0.7)
                            metaLine(item, duration: details.duration, genre: details.genre)
                        }
                        .padding(.horizontal, 24)
                    }
                    .frame(width: geo.size.width, height: artHeight + geo.safeAreaInsets.top)
                    .clipped()

                    actions(item, target)

                    VStack(alignment: .leading, spacing: 0) {
                        if let plot = details.plot, !plot.isBlank {
                            Text(plot.trimmed)
                                .foregroundStyle(.white.opacity(0.85))
                                .padding(.horizontal, 20)
                                .padding(.vertical, 4)
                        }
                        facts(details)
                        if !seasons.isEmpty {
                            episodes(item, seasons, selected)
                        }
                        cast(details)
                        if let notice = state.notice {
                            Text(notice).font(.footnote).foregroundStyle(Brand.tertiary).padding(.horizontal, 20).padding(.top, 20)
                        }
                    }
                    .frame(maxWidth: 900, alignment: .leading)
                    .frame(maxWidth: .infinity, alignment: .leading)

                    Color.clear.frame(height: 60)
                }
            }
            .ignoresSafeArea(edges: .top)
        }
        .background(Color.black)
        .overlay(alignment: .topLeading) {
            GlassCircle(systemImage: "xmark", label: "Close", size: 42) { model.closeDetails() }
                .padding(16)
        }
    }

    private func defaultSeason() -> Int {
        let last = model.progress.first { $0.kind == .series && $0.itemId == state.item.id }
        return state.details.seasons.firstIndex { s in s.episodes.contains { $0.streamUrl == last?.streamUrl } } ?? 0
    }

    private func playTarget() -> PlayTarget? {
        let item = state.item
        if item.kind == .movie {
            guard let url = item.streamUrl else { return nil }
            if let p = model.progressFor(url), p.resumable { return PlayTarget(label: "Resume from \(Fmt.time(p.position))", progress: p) }
            return PlayTarget(label: "Play movie")
        }
        let episodes = state.details.seasons.flatMap(\.episodes)
        guard let first = episodes.first else { return nil }
        let last = model.progress.first { $0.kind == .series && $0.itemId == item.id }
        let lastIndex = last.flatMap { l in episodes.firstIndex { $0.streamUrl == l.streamUrl } }
        if let last, let i = lastIndex, last.resumable {
            let e = episodes[i]
            return PlayTarget(label: "Resume S\(e.season): E\(e.number)", progress: last, episode: e)
        }
        if let i = lastIndex, i + 1 < episodes.count {
            let e = episodes[i + 1]
            return PlayTarget(label: "Play Season \(e.season): Episode \(e.number)", episode: e)
        }
        return PlayTarget(label: "Play Season \(first.season): Episode \(first.number)", episode: first)
    }

    private func play(_ t: PlayTarget, fromStart: Bool) {
        if let e = t.episode { model.playEpisode(state.item, e, fromStart: fromStart) } else { model.playMovie(state.item, fromStart: fromStart) }
    }

    private func metaLine(_ item: VodItem, duration: String?, genre: String?) -> some View {
        HStack(spacing: 10) {
            if let r = item.rating, r > 0 {
                HStack(spacing: 3) {
                    Image(systemName: "star.fill").font(.system(size: 12)).foregroundStyle(Brand.star)
                    Text(String(format: "%.1f", r)).font(.footnote.weight(.semibold)).foregroundStyle(.white)
                }
                .padding(.horizontal, 8).padding(.vertical, 3)
                .background(.white.opacity(0.16), in: RoundedRectangle(cornerRadius: 8))
            }
            let rest = [item.year.map(String.init), Fmt.runtime(duration), genre].compactMap { $0 }.filter { !$0.isBlank }.joined(separator: "  ·  ")
            if !rest.isEmpty {
                Text(rest).font(.subheadline).foregroundStyle(.white.opacity(0.75)).lineLimit(1)
            }
        }
    }

    private func actions(_ item: VodItem, _ target: PlayTarget?) -> some View {
        VStack(spacing: 16) {
            if let target {
                Button { play(target, fromStart: false) } label: {
                    VStack(spacing: 6) {
                        Label(target.label, systemImage: "play.fill").font(.headline).lineLimit(1)
                        if let p = target.progress {
                            ProgressLine(value: p.fraction, color: .black, track: .black.opacity(0.15), height: 3).frame(width: 120)
                        }
                    }
                    .foregroundStyle(.black)
                    .padding(.horizontal, 24)
                    .padding(.vertical, 13)
                    .frame(maxWidth: 420)
                    .background(.white, in: Capsule())
                }
                .buttonStyle(.plain)
                if target.progress != nil {
                    Button { play(target, fromStart: true) } label: {
                        Label("Play from the beginning", systemImage: "arrow.counterclockwise").font(.subheadline)
                    }
                    .foregroundStyle(Brand.secondary)
                }
            } else if state.loading {
                ProgressView().tint(Brand.secondary)
            } else if let error = state.error {
                Text("Couldn't load details: \(error)").font(.subheadline).foregroundStyle(Brand.secondary).multilineTextAlignment(.center)
            }

            let urls = target?.episode?.streamUrls ?? item.streamUrls
            if let url = urls.first, !urls.contains(where: StreamURL.isPlayableByAVPlayer) {
                Text("This video's format (\(URL(string: url)?.pathExtension.uppercased() ?? "?")) may not play on iPhone and iPad.")
                    .font(.footnote).foregroundStyle(Brand.tertiary).multilineTextAlignment(.center)
            }

            let favorite = model.isVodFavorite(item)
            Button { model.toggleVodFavorite(item) } label: {
                VStack(spacing: 6) {
                    Image(systemName: favorite ? "heart.fill" : "heart")
                        .font(.system(size: 22))
                        .foregroundStyle(favorite ? Brand.live : .white)
                        .frame(width: 50, height: 50)
                        .background(Brand.raised, in: Circle())
                        .overlay(Circle().strokeBorder(Brand.glassStroke, lineWidth: 0.75))
                    Text(favorite ? "In my list" : "My list").font(.footnote).foregroundStyle(Brand.secondary)
                }
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 18)
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private func facts(_ d: VodDetails) -> some View {
        let facts = factList(d)
        if !facts.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(facts.indices, id: \.self) { i in
                    HStack(alignment: .top, spacing: 0) {
                        Text(facts[i].label).foregroundStyle(Brand.sectionGrey).frame(width: 90, alignment: .leading)
                        Text(facts[i].value).foregroundStyle(.white).lineLimit(2)
                    }
                    .font(.subheadline)
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
        }
    }

    private func factList(_ d: VodDetails) -> [(label: String, value: String)] {
        var list: [(label: String, value: String)] = []
        if let v = d.director, !v.isBlank { list.append((label: "Director", value: v)) }
        if let v = d.releaseDate, !v.isBlank { list.append((label: "Released", value: v)) }
        return list
    }

    private func episodes(_ item: VodItem, _ seasons: [Season], _ selected: Int) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("EPISODES")
                .font(.footnote.weight(.semibold)).kerning(1)
                .foregroundStyle(Brand.sectionGrey)
                .padding(.leading, 20).padding(.top, 22).padding(.bottom, 10)
            if seasons.count > 1 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(Array(seasons.enumerated()), id: \.element.id) { i, s in
                            Pill(title: s.name, selected: i == selected) { seasonIndex = i }
                        }
                    }
                    .padding(.horizontal, 18)
                }
                .padding(.bottom, 8)
            }
            ForEach(seasons[selected].episodes) { ep in
                Button { model.playEpisode(item, ep) } label: {
                    EpisodeRow(episode: ep, series: item, progress: model.progressFor(ep.streamUrl))
                }
                .buttonStyle(.plain)
            }
        }
    }

    @ViewBuilder
    private func cast(_ d: VodDetails) -> some View {
        let names = Array((d.cast ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.prefix(15))
        if !names.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                Text("CAST")
                    .font(.footnote.weight(.semibold)).kerning(1)
                    .foregroundStyle(Brand.sectionGrey)
                    .padding(.leading, 20).padding(.top, 24).padding(.bottom, 12)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 14) {
                        ForEach(names, id: \.self) { name in
                            VStack(spacing: 6) {
                                InitialsAvatar(name: name, size: 72)
                                Text(name).font(.footnote).foregroundStyle(.white).multilineTextAlignment(.center).lineLimit(2)
                            }
                            .frame(width: 84)
                        }
                    }
                    .padding(.horizontal, 18)
                }
            }
        }
    }
}

private struct EpisodeRow: View {
    var episode: Episode
    var series: VodItem
    var progress: WatchProgress?

    var body: some View {
        HStack(spacing: 14) {
            PosterImage(url: episode.imageUrl ?? series.posterUrl, title: "E\(episode.number)")
                .frame(width: 140, height: 140 * 9 / 16)
                .overlay {
                    Image(systemName: "play.fill")
                        .font(.system(size: 16))
                        .foregroundStyle(.white)
                        .frame(width: 34, height: 34)
                        .background(.black.opacity(0.55), in: Circle())
                }
                .overlay(alignment: .bottom) {
                    if let progress, progress.fraction > 0.01 {
                        ProgressLine(value: progress.fraction, height: 3).padding(6)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text("\(episode.number). \(episode.title)").fontWeight(.medium).foregroundStyle(.white).lineLimit(2)
                let meta = [episode.label, Fmt.runtime(episode.duration), progress.flatMap(Fmt.remaining)].compactMap { $0 }.filter { !$0.isBlank }
                Text(meta.joined(separator: "  ·  ")).font(.footnote).foregroundStyle(Brand.sectionGrey).lineLimit(1)
                if let plot = episode.plot, !plot.isBlank {
                    Text(plot).font(.footnote).foregroundStyle(Brand.secondary).lineLimit(2)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 8)
        .contentShape(Rectangle())
    }
}
