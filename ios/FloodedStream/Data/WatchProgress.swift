import Foundation
import FloodedCore

/// How far a movie or episode was watched, for Continue Watching and "Resume from 12:34".
/// Carries what the row needs to draw itself, so it works before the library has loaded.
struct WatchProgress: Codable, Hashable, Identifiable {
    var streamUrl: String
    var kind: VodKind
    /// Movie id, or the series id for an episode.
    var itemId: String
    var title: String
    var subtitle: String?
    var posterUrl: String?
    /// Seconds.
    var position: Double
    var duration: Double
    var updatedAt: Date
    var episodeId: String?

    var id: String { streamUrl }
    var fraction: Double { duration > 0 ? min(max(position / duration, 0), 1) : 0 }
    var finished: Bool { duration > 0 && position >= duration * 0.95 }
    /// Worth offering to resume: past the first minute and not finished.
    var resumable: Bool { position > 60 && !finished }
}
