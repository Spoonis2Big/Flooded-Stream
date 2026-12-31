import SwiftUI
import FloodedCore

/// The full TV guide for one category: channels down the side, a timeline from the half hour before now to 12 hours
/// ahead. Drag sideways (or use the arrows) to move through time; all rows move together.
struct GuideView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.horizontalSizeClass) private var sizeClass

    /// The category last picked. It may be gone since: hidden, or a section whose groups were moved away.
    @State private var chosen: String
    @State private var query = ""
    /// Minutes the timeline has been moved forward from its start.
    @State private var shift: Double = 0
    @GestureState private var drag: CGFloat = 0

    private let rowHeight: CGFloat = 62
    private let logoWidth: CGFloat = 96
    private let windowHours: Double = 12

    init(initialCategory: String) {
        _chosen = State(initialValue: initialCategory)
    }

    private var category: String { model.categoriesWithGroups.contains { $0.id == chosen } ? chosen : ChannelCategory.all }

    private var perMinute: CGFloat { sizeClass == .regular ? 4 : 3.2 }

    var body: some View {
        let now = model.now
        let base = Self.halfHourBefore(now)
        let channels = filteredChannels(now: now)
        let start = base.addingTimeInterval((shift - Double(drag / perMinute)) * 60)

        VStack(spacing: 0) {
            groupChips
            timeHeader(start: start, base: base, now: now)
            if channels.isEmpty {
                EmptyMessage(text: query.isBlank ? "No channels in \(model.categoryName(category))." : "Nothing matches “\(query)”.")
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(channels.enumerated()), id: \.element.streamUrl) { i, c in
                            row(c, start: start, now: now) { model.play(channels, i) }
                        }
                    }
                    .padding(.bottom, 24)
                }
                .simultaneousGesture(timeDrag(base: base))
            }
        }
        .background(Color.black)
        .navigationTitle(model.categoryName(category))
        .navigationBarTitleDisplayMode(.inline)
        .darkNavigationBar()
        .toolbar(.visible, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Menu {
                    Picker("Category", selection: Binding(get: { category }, set: { chosen = $0 })) {
                        ForEach(model.categoriesWithGroups) { c in
                            Text("\(c.parent == nil ? "" : "›  ")\(c.name)  ·  \(c.count)").tag(c.id)
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(model.categoryName(category)).font(.headline).lineLimit(1)
                        Image(systemName: "chevron.down").font(.caption.weight(.bold))
                    }
                    .foregroundStyle(.white)
                }
            }
        }
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .automatic), prompt: "Search by program name")
    }

    /// In a section, or one of its groups: the section and each of its groups, to narrow the list down.
    @ViewBuilder private var groupChips: some View {
        let section = model.catalog.subcategories(of: category).isEmpty ? model.catalog.parent(of: category) : model.categories.first { $0.id == category }
        if let section {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    Pill(title: "All \(section.name)", selected: category == section.id) { chosen = section.id }
                        .categoryMenu(section)
                    ForEach(model.catalog.subcategories(of: section.id)) { g in
                        Pill(title: "\(g.name)  \(g.count)", selected: category == g.id) { chosen = g.id }
                            .categoryMenu(g)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
            }
        }
    }

    private func filteredChannels(now: Date) -> [Channel] {
        let all = model.catalog.channels(in: category, favorites: model.favorites)
        let q = query.trimmed
        guard !q.isEmpty else { return all }
        return all.filter { c in
            c.name.localizedCaseInsensitiveContains(q)
                || model.epg.programmes(for: c).contains { $0.stop > now && $0.title.localizedCaseInsensitiveContains(q) }
        }
    }

    private func timeDrag(base: Date) -> some Gesture {
        DragGesture(minimumDistance: 16)
            .updating($drag) { value, state, _ in
                if abs(value.translation.width) > abs(value.translation.height) { state = value.translation.width }
            }
            .onEnded { value in
                guard abs(value.translation.width) > abs(value.translation.height) else { return }
                // A flick carries on a little, like a scroll view.
                let moved = Double((value.translation.width + (value.predictedEndTranslation.width - value.translation.width) * 0.4) / perMinute)
                withAnimation(.easeOut(duration: 0.25)) { shift = clamp(shift - moved) }
            }
    }

    private func clamp(_ minutes: Double) -> Double { min(max(minutes, 0), windowHours * 60 - 90) }

    private func timeHeader(start: Date, base: Date, now: Date) -> some View {
        HStack(spacing: 0) {
            HStack(spacing: 2) {
                Button { withAnimation { shift = clamp(shift - 60) } } label: { Image(systemName: "chevron.left").frame(width: 30, height: 30) }
                    .accessibilityLabel("Earlier")
                Button("Now") { withAnimation { shift = 0 } }
                    .font(.subheadline.weight(.semibold))
                Button { withAnimation { shift = clamp(shift + 60) } } label: { Image(systemName: "chevron.right").frame(width: 30, height: 30) }
                    .accessibilityLabel("Later")
            }
            .foregroundStyle(.white)
            .frame(width: logoWidth + 8, alignment: .leading) // with the padding, the same width as a row's logo
            .padding(.leading, 14)

            GeometryReader { geo in
                let span = Double(geo.size.width / perMinute)
                ZStack(alignment: .leading) {
                    ForEach(0..<Int(windowHours * 2) + 1, id: \.self) { slot in
                        let t = base.addingTimeInterval(Double(slot) * 1800)
                        let x = CGFloat(t.timeIntervalSince(start) / 60) * perMinute
                        if x > -80, x < geo.size.width {
                            Text(Fmt.clock(t))
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(Brand.sectionGrey)
                                .fixedSize()
                                .offset(x: x + 6)
                        }
                    }
                    let nowX = CGFloat(now.timeIntervalSince(start) / 60) * perMinute
                    if nowX >= 0, Double(nowX / perMinute) <= span {
                        Circle().fill(Brand.accent).frame(width: 8, height: 8)
                            .offset(x: nowX - 4, y: 14)
                    }
                }
                .frame(width: geo.size.width, height: geo.size.height, alignment: .leading)
                .clipped()
            }
        }
        .frame(height: 40)
        .padding(.vertical, 4)
    }

    private func row(_ channel: Channel, start: Date, now: Date, play: @escaping () -> Void) -> some View {
        let (nowColor, otherColor) = guideColors(channel.name)
        let programmes = model.epg.programmes(for: channel)
        let favorite = model.isFavorite(channel)
        return HStack(spacing: 4) {
            Button(action: play) {
                LogoArea(channel: channel, initialsSize: 18, padding: 9)
                    .frame(width: logoWidth)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(alignment: .topTrailing) {
                        if favorite { Image(systemName: "star.fill").font(.system(size: 10)).foregroundStyle(Brand.star).padding(5) }
                    }
            }
            .buttonStyle(.plain)

            GeometryReader { geo in
                let width = geo.size.width
                let end = start.addingTimeInterval(Double(width / perMinute) * 60)
                let shown = programmes.filter { $0.stop > start && $0.start < end }
                ZStack(alignment: .leading) {
                    if shown.isEmpty {
                        block(width: width, color: otherColor, elapsed: nil, label: channel.name.uppercased(), time: nil, title: "No information")
                    }
                    ForEach(shown, id: \.start) { p in
                        let from = max(p.start, start)
                        let to = min(p.stop, end)
                        let x = CGFloat(from.timeIntervalSince(start) / 60) * perMinute
                        let w = max(6, CGFloat(to.timeIntervalSince(from) / 60) * perMinute - 4)
                        let airing = p.isAiring(at: now)
                        block(width: w, color: airing ? nowColor : otherColor,
                              elapsed: airing ? (now.timeIntervalSince(from) / max(1, to.timeIntervalSince(from))) : nil,
                              label: airing && w >= 220 ? channel.name.uppercased() : nil,
                              time: w >= 90 ? Fmt.clock(p.start) : nil, title: p.title)
                            .offset(x: x)
                            .contextMenu {
                                Button { play() } label: { Label("Watch \(channel.name)", systemImage: "play.fill") }
                                Button { model.toggleFavorite(channel) } label: {
                                    Label(favorite ? "Remove from favorites" : "Add to favorites", systemImage: favorite ? "star.slash" : "star")
                                }
                            } preview: {
                                ProgrammePreview(channel: channel, programme: p)
                            }
                    }
                }
                .frame(width: width, height: geo.size.height, alignment: .leading)
                .clipped()
                .contentShape(Rectangle())
                .onTapGesture(perform: play)
            }
        }
        .frame(height: rowHeight - 6)
        .padding(.vertical, 3)
        .padding(.leading, 18)
    }

    private func block(width: CGFloat, color: Color, elapsed: Double?, label: String?, time: String?, title: String) -> some View {
        ZStack(alignment: .leading) {
            color
            if let elapsed {
                Rectangle().fill(.white.opacity(0.07)).frame(width: width * min(max(elapsed, 0), 1))
            }
            GuideBlockText(label: label, time: time, title: title).padding(.horizontal, 12)
        }
        .frame(width: width)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    static func halfHourBefore(_ d: Date) -> Date {
        let t = floor(d.timeIntervalSince1970 / 1800) * 1800
        return Date(timeIntervalSince1970: t)
    }
}

/// Long-press preview of a programme: times and description.
struct ProgrammePreview: View {
    var channel: Channel
    var programme: Programme

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(channel.name.uppercased()).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            Text(programme.title).font(.title3.bold())
            Text("\(Fmt.range(programme.start, programme.stop))").font(.subheadline).foregroundStyle(.secondary)
            if let extra = programme.extra {
                Text(extra).font(.subheadline.weight(.medium))
            }
            if let d = programme.description, !d.isBlank {
                Text(d).font(.body)
            }
        }
        .padding(20)
        .frame(width: 320, alignment: .leading)
    }
}
