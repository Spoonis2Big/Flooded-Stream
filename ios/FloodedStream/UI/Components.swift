import SwiftUI

/// Round frosted button (back, close, settings…).
struct GlassCircle: View {
    var systemImage: String
    var label: String
    var size: CGFloat = 40
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: size * 0.42, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: size, height: size)
                .background(.ultraThinMaterial, in: Circle())
                .overlay(Circle().strokeBorder(Brand.glassStroke, lineWidth: 0.5))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// Frosted title capsule at the top left of each main screen ("Home", "Live TV").
struct TitlePill: View {
    var title: String
    var body: some View {
        Text(title)
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 16)
            .frame(height: 40)
            .background(.ultraThinMaterial, in: Capsule())
            .overlay(Capsule().strokeBorder(Brand.glassStroke, lineWidth: 0.5))
    }
}

/// Settings and search, sharing one capsule: the top right of every main screen.
struct HeaderButtons: View {
    var body: some View {
        HStack(spacing: 0) {
            NavigationLink(value: Route.settings) {
                Image(systemName: "gearshape").frame(width: 44, height: 40)
            }
            .accessibilityLabel("Settings")
            NavigationLink(value: Route.search) {
                Image(systemName: "magnifyingglass").frame(width: 44, height: 40)
            }
            .accessibilityLabel("Search")
        }
        .font(.system(size: 17, weight: .semibold))
        .foregroundStyle(.white)
        .buttonStyle(.plain)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(Brand.glassStroke, lineWidth: 0.5))
    }
}

/// Title pill left, settings and search right.
struct HeaderBar: View {
    var title: String
    var body: some View {
        HStack {
            TitlePill(title: title)
            Spacer()
            HeaderButtons()
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 6)
    }
}

/// Grey section title with an optional "View all" link.
struct SectionHeader: View {
    var title: String
    var viewAll: Route?

    init(_ title: String, viewAll: Route? = nil) {
        self.title = title
        self.viewAll = viewAll
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(.system(size: 22, weight: .bold))
                .foregroundStyle(Brand.sectionGrey)
            Spacer()
            if let viewAll {
                NavigationLink(value: viewAll) {
                    Text("View all").font(.system(size: 15, weight: .medium)).foregroundStyle(Brand.sectionGrey)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 26)
        .padding(.bottom, 10)
    }
}

/// A horizontally scrolling row of cards, inset like the section titles.
struct CardRow<Content: View>: View {
    var spacing: CGFloat = 12
    @ViewBuilder var content: Content

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(alignment: .top, spacing: spacing) { content }
                .padding(.horizontal, 18)
        }
    }
}

/// Thin rounded progress bar.
struct ProgressLine: View {
    var value: Double
    var color: Color = .white
    var track: Color = .white.opacity(0.3)
    var height: CGFloat = 4

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(track)
                Capsule().fill(color).frame(width: geo.size.width * min(max(value, 0), 1))
            }
        }
        .frame(height: height)
    }
}

/// Capsule search field.
struct SearchCapsule: View {
    @Binding var text: String
    var placeholder: String
    var autofocus = false
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(Brand.secondary)
            TextField(placeholder, text: $text)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .focused($focused)
                .foregroundStyle(.white)
            if !text.isEmpty {
                Button { text = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Brand.secondary) }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Clear")
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 42)
        .background(Brand.cell, in: Capsule())
        .onAppear { if autofocus { focused = true } }
    }
}

struct LoadingBox: View {
    var body: some View {
        ProgressView().tint(Brand.secondary).frame(maxWidth: .infinity, minHeight: 220)
    }
}

/// A problem with optional fixes ("Try again", "Settings").
struct MessageCard: View {
    var title: String
    var message: String?
    var retry: (() -> Void)?
    var showSettings = false

    var body: some View {
        VStack(spacing: 8) {
            Text(title).font(.headline).foregroundStyle(.white).multilineTextAlignment(.center)
            if let message {
                Text(message).font(.subheadline).foregroundStyle(Brand.secondary).multilineTextAlignment(.center)
            }
            if retry != nil || showSettings {
                HStack(spacing: 22) {
                    if let retry { Button("Try again", action: retry) }
                    if showSettings { NavigationLink("Settings", value: Route.settings) }
                }
                .font(.system(size: 16, weight: .semibold))
                .tint(Brand.accent)
                .padding(.top, 6)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity)
        .background(Brand.cell, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
    }
}

struct EmptyMessage: View {
    var text: String
    var body: some View {
        Text(text)
            .foregroundStyle(Brand.secondary)
            .multilineTextAlignment(.center)
            .padding(32)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Small "LIVE" badge.
struct LiveBadge: View {
    var body: some View {
        Text("LIVE")
            .font(.system(size: 11, weight: .bold))
            .foregroundStyle(.white)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Brand.live, in: RoundedRectangle(cornerRadius: 5))
    }
}

/// Rounded pill used for season pickers and filters.
struct Pill: View {
    var title: String
    var selected: Bool
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(selected ? .black : .white)
                .padding(.horizontal, 16)
                .frame(height: 36)
                .background(selected ? Color.white : Brand.raised, in: Capsule())
        }
        .buttonStyle(.plain)
    }
}

extension View {
    /// Dark navigation bar for pushed screens.
    func darkNavigationBar() -> some View {
        toolbarBackground(Color.black, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
    }
}
