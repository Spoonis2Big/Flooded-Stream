import Foundation

/// An Xtream Codes login and the URLs derived from it.
public struct XtreamAccount: Hashable, Sendable, CustomStringConvertible {
    public var server: String
    public var username: String
    public var password: String

    public init(server: String, username: String, password: String) {
        self.server = server
        self.username = username
        self.password = password
    }

    private var base: String {
        var s = server.trimmed
        while s.hasSuffix("/") { s.removeLast() }
        return s
    }
    private var auth: String { "username=\(Self.escape(username))&password=\(Self.escape(password))" }
    private var pathAuth: String { "\(Self.escape(username))/\(Self.escape(password))" }

    public var playlistUrl: String { "\(base)/get.php?\(auth)&type=m3u_plus&output=ts" }
    public var guideUrl: String { "\(base)/xmltv.php?\(auth)" }

    public func apiUrl(_ action: String, extra: String = "") -> String { "\(base)/player_api.php?\(auth)&action=\(action)\(extra)" }
    /// A live channel as the account's M3U lists it (…/live/user/pass/123.ts). The player asks for the HLS version.
    public func liveUrl(_ streamId: String) -> String { "\(base)/live/\(pathAuth)/\(streamId).ts" }

    /// Other addresses a live channel may be served at, tried in turn when the first won't play. Panels differ: the
    /// account's M3U may list a channel as …/user/pass/123 instead of …/live/user/pass/123.ts, with the login left
    /// as typed instead of %-encoded, and on the host the panel streams from (`streamBase`, from the login answer's
    /// server_info) instead of the one signed in to.
    public func liveAlternates(_ streamId: String, streamBase: String? = nil) -> [String] {
        let plainAuth = "\(Self.escapePath(username))/\(Self.escapePath(password))"
        var bases = [base]
        if let streamBase, streamBase != base { bases.insert(streamBase, at: 0) }
        var urls: [String] = []
        for b in bases {
            for auth in [pathAuth, plainAuth] {
                urls.append("\(b)/live/\(auth)/\(streamId).ts")
                urls.append("\(b)/\(auth)/\(streamId)")
            }
        }
        var seen: Set<String> = [liveUrl(streamId)]
        return urls.filter { seen.insert($0).inserted }
    }
    public func movieUrl(_ streamId: String, ext: String?) -> String { "\(base)/movie/\(pathAuth)/\(streamId).\(ext ?? "mp4")" }
    public func episodeUrl(_ episodeId: String, ext: String?) -> String { "\(base)/series/\(pathAuth)/\(episodeId).\(ext ?? "mp4")" }

    /// Keeps the password out of logs.
    public var description: String { "XtreamAccount(server: \(server), username: \(username))" }

    private static let unreserved = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")

    /// Only what can't stand in a URL path is %-encoded ("/" too, as it would split the login).
    static func escapePath(_ s: String) -> String {
        s.addingPercentEncoding(withAllowedCharacters: CharacterSet.urlPathAllowed.subtracting(CharacterSet(charactersIn: "/?#"))) ?? s
    }

    /// Like .NET's Uri.EscapeDataString: everything but unreserved characters is %-encoded.
    public static func escape(_ s: String) -> String {
        s.addingPercentEncoding(withAllowedCharacters: unreserved) ?? s
    }

    /// Recognises an Xtream playlist / guide / API URL (…/get.php?username=…&password=…) so that
    /// movies and series can be loaded from the same account.
    public static func tryParse(_ url: String?) -> XtreamAccount? {
        guard let text = url?.trimmed, !text.isEmpty,
              let comps = URLComponents(string: text),
              let scheme = comps.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = comps.percentEncodedHost, !host.isEmpty else { return nil }

        let path = comps.percentEncodedPath
        let slash = path.lastIndex(of: "/")
        let file = (slash.map { String(path[path.index(after: $0)...]) } ?? path).lowercased()
        guard ["get.php", "xmltv.php", "player_api.php"].contains(file) else { return nil }

        var user: String?
        var pass: String?
        for item in comps.queryItems ?? [] {
            switch item.name.lowercased() {
            case "username": user = item.value
            case "password": pass = item.value
            default: break
            }
        }
        guard let user, !user.isEmpty, let pass, !pass.isEmpty else { return nil }

        var authority = host
        if let port = comps.port { authority += ":\(port)" }
        let dir = slash.map { String(path[..<$0]) } ?? ""
        return XtreamAccount(server: "\(scheme)://\(authority)\(dir)", username: user, password: pass)
    }
}
