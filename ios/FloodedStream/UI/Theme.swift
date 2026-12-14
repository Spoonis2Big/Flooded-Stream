import SwiftUI

/// The same dark palette as the Android and Roku apps: true black, layered greys, the brand blue as the only accent.
enum Brand {
    static let bg = Color.black
    static let cell = Color(hex: 0x1C1C1E)          // cards, grouped rows
    static let raised = Color(hex: 0x2C2C2E)        // controls on cards
    static let raised2 = Color(hex: 0x3A3A3C)
    static let separator = Color(hex: 0x38383A)
    static let secondary = Color(hex: 0xEBEBF5, alpha: 0.6)
    static let tertiary = Color(hex: 0xEBEBF5, alpha: 0.3)
    static let accent = Color(hex: 0x4C8DFF)
    static let star = Color(hex: 0xFFD60A)
    static let live = Color(hex: 0xFF453A)
    static let sectionGrey = Color(hex: 0x8E8E93)    // section titles ("Continue watching")
    static let glassStroke = Color.white.opacity(0.16)
    static let logoTile = Color(hex: 0xB8B8BD)       // light tile behind channel logos (most are dark on transparent)
}

extension Color {
    init(hex: UInt32, alpha: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: alpha)
    }
}

/// A hash that is the same on every launch (Swift's `hashValue` is not), so a channel keeps its colour.
func stableHash(_ s: String) -> UInt32 {
    var h: UInt32 = 5381
    for b in s.utf8 { h = (h &<< 5) &+ h &+ UInt32(b) }
    return h
}

func stableHue(_ s: String) -> Double { Double(stableHash(s) % 360) / 360 }

/// Gradient colours for artwork stand-ins (posters without artwork, initials tiles).
func tileColors(_ title: String) -> (Color, Color) {
    let hue = stableHue(title)
    return (Color(hue: hue, saturation: 0.55, brightness: 0.55), Color(hue: hue, saturation: 0.6, brightness: 0.25))
}

/// Dark guide-block colours for a channel (guide rows are tinted per channel): on now, and later.
func guideColors(_ name: String) -> (Color, Color) {
    let hue = stableHue(name)
    return (Color(hue: hue, saturation: 0.42, brightness: 0.30), Color(hue: hue, saturation: 0.36, brightness: 0.22))
}

// MARK: formatting

enum Fmt {
    private static let clockFormatter: DateFormatter = {
        let f = DateFormatter()
        f.timeStyle = .short
        f.dateStyle = .none
        return f
    }()

    /// "8:30 PM" / "20:30", following the user's settings.
    static func clock(_ d: Date) -> String { clockFormatter.string(from: d) }

    static func range(_ a: Date, _ b: Date) -> String { "\(clock(a)) – \(clock(b))" }

    /// 1:02:03 / 4:05
    static func time(_ seconds: Double) -> String {
        let total = Int(max(0, seconds.isFinite ? seconds : 0))
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }

    /// Providers send "01:31:00"; shown as "1h 31m", the same as TMDB's. Anything else is left as it is.
    static func runtime(_ text: String?) -> String? {
        guard let text else { return nil }
        let parts = text.split(separator: ":").map { Int($0.trimmingCharacters(in: .whitespaces)) }
        guard parts.count == 3, let h = parts[0], let m = parts[1], let s = parts[2] else { return text }
        if h == 0 && m == 0 { return s > 0 ? "1m" : nil }
        return h > 0 ? String(format: "%dh %02dm", h, m) : "\(m)m"
    }

    static func remaining(_ p: WatchProgress) -> String? {
        guard p.duration > 0 else { return nil }
        let minutes = max(1, Int((p.duration - p.position) / 60))
        return minutes >= 60 ? "\(minutes / 60)h \(minutes % 60)m left" : "\(minutes)m left"
    }

    static func initials(_ name: String) -> String {
        name.split(separator: " ").prefix(2).compactMap { $0.first.map(String.init) }.joined().uppercased()
    }
}
