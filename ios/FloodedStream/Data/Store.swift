import Foundation
import Security
import FloodedCore

/// Where channels come from: an Xtream Codes login, or an M3U playlist URL (plus an optional XMLTV guide URL).
struct SourceSettings: Codable, Equatable {
    enum Mode: String, Codable, CaseIterable { case xtream, playlist }

    var mode: Mode = .xtream
    var server = ""
    var username = ""
    var password = ""
    var playlistUrl = ""
    var guideUrl = ""
    /// The user's own TMDB API key or read access token, for movie and series details. Empty: not used.
    var tmdbKey = ""
    /// Fill missing channel logos from the iptv-org channel database (downloaded weekly, about 14 MB).
    var iptvOrgLogos = false

    init() {}

    /// Settings saved by an earlier version lack the newer fields: keep the login rather than fail.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        mode = try c.decodeIfPresent(Mode.self, forKey: .mode) ?? .xtream
        server = try c.decodeIfPresent(String.self, forKey: .server) ?? ""
        username = try c.decodeIfPresent(String.self, forKey: .username) ?? ""
        password = try c.decodeIfPresent(String.self, forKey: .password) ?? ""
        playlistUrl = try c.decodeIfPresent(String.self, forKey: .playlistUrl) ?? ""
        guideUrl = try c.decodeIfPresent(String.self, forKey: .guideUrl) ?? ""
        tmdbKey = try c.decodeIfPresent(String.self, forKey: .tmdbKey) ?? ""
        iptvOrgLogos = try c.decodeIfPresent(Bool.self, forKey: .iptvOrgLogos) ?? false
    }

    var isConfigured: Bool {
        switch mode {
        case .xtream: return !server.isBlank && !username.isBlank && !password.isEmpty
        case .playlist: return !playlistUrl.isBlank
        }
    }

    /// The Xtream account, also when a get.php playlist URL was entered (that unlocks guide data and Movies / Series).
    var account: XtreamAccount? {
        switch mode {
        case .xtream:
            return isConfigured ? XtreamAccount(server: server.trimmed, username: username.trimmed, password: password) : nil
        case .playlist:
            return XtreamAccount.tryParse(playlistUrl)
        }
    }

    var playlistSource: String { mode == .xtream ? (account?.playlistUrl ?? "") : playlistUrl.trimmed }

    var guideSource: String? { guideUrl.isBlank ? account?.guideUrl : guideUrl.trimmed }
}

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
    var isBlank: Bool { trimmed.isEmpty }
}

/// The login is kept in the Keychain (it is the password, and playlist URLs usually contain it);
/// favorites, recent channels and resume points in UserDefaults.
enum Store {
    private static let defaults = UserDefaults.standard

    static var source: SourceSettings {
        get { Keychain.read("source").flatMap { try? JSONDecoder().decode(SourceSettings.self, from: $0) } ?? SourceSettings() }
        set { if let data = try? JSONEncoder().encode(newValue) { Keychain.write("source", data) } }
    }

    /// Live channels are keyed by stream URL, like the other apps.
    static var favorites: Set<String> {
        get { Set(defaults.stringArray(forKey: "favorites") ?? []) }
        set { defaults.set(Array(newValue).sorted(), forKey: "favorites") }
    }

    /// Newest first.
    static var recentChannels: [String] {
        get { defaults.stringArray(forKey: "recentChannels") ?? [] }
        set { defaults.set(Array(newValue.prefix(12)), forKey: "recentChannels") }
    }

    /// Newest first; the 60 most recent are kept.
    static var progress: [WatchProgress] {
        get { defaults.data(forKey: "vodProgress").flatMap { try? JSONDecoder().decode([WatchProgress].self, from: $0) } ?? [] }
        set { defaults.set(try? JSONEncoder().encode(Array(newValue.prefix(60))), forKey: "vodProgress") }
    }

    /// Live TV categories the user hid: group names and section ids (see ChannelCatalog).
    static var hiddenCategories: Set<String> {
        get { Set(defaults.stringArray(forKey: "hiddenCategories") ?? []) }
        set { defaults.set(Array(newValue).sorted(), forKey: "hiddenCategories") }
    }

    /// Live TV groups the user moved to another section: group name → section name (see ChannelCatalog.moved).
    static var movedCategories: [String: String] {
        get { defaults.dictionary(forKey: "movedCategories") as? [String: String] ?? [:] }
        set { defaults.set(newValue, forKey: "movedCategories") }
    }

    /// Movie and series categories the user hid: "Movie:<category id>" / "Series:<category id>".
    static var hiddenVodCategories: Set<String> {
        get { Set(defaults.stringArray(forKey: "hiddenVodCategories") ?? []) }
        set { defaults.set(Array(newValue).sorted(), forKey: "hiddenVodCategories") }
    }

    /// "Movie:<id>" / "Series:<id>"
    static var vodFavorites: Set<String> {
        get { Set(defaults.stringArray(forKey: "vodFavorites") ?? []) }
        set { defaults.set(Array(newValue).sorted(), forKey: "vodFavorites") }
    }
}

enum Keychain {
    private static let service = "app.floodedstream"

    private static func query(_ key: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: key]
    }

    static func read(_ key: String) -> Data? {
        var q = query(key)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &result) == errSecSuccess else { return nil }
        return result as? Data
    }

    static func write(_ key: String, _ data: Data) {
        let attrs: [String: Any] = [kSecValueData as String: data,
                                    kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock]
        if SecItemUpdate(query(key) as CFDictionary, attrs as CFDictionary) == errSecItemNotFound {
            SecItemAdd(query(key).merging(attrs) { $1 } as CFDictionary, nil)
        }
    }
}
