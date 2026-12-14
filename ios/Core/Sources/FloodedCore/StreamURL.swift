import Foundation

public enum StreamURL {
    /// Playlist URLs usually carry the password: never put one in an error message as-is.
    public static func redact(_ url: String) -> String {
        var s = replace(#"(?i)((?:password|api_key)=)[^&]*"#, in: url, with: "$1***")
        s = replace(#"(/(?:live|movie|series)/[^/]+/)[^/]+/"#, in: s, with: "$1***/")
        return s
    }

    /// Apple's player can't play the continuous MPEG-TS streams Xtream panels send by default
    /// (…/live/user/pass/123.ts), but the same panels serve every live channel as HLS at the same path ending in .m3u8.
    /// Same rule as the Roku app.
    public static func preferHLS(_ url: String) -> String {
        let q = url.firstIndex(of: "?")
        let base = q.map { String(url[..<$0]) } ?? url
        let query = q.map { String(url[$0...]) } ?? ""
        guard base.lowercased().contains("/live/"), base.lowercased().hasSuffix(".ts") else { return url }
        return String(base.dropLast(3)) + ".m3u8" + query
    }

    /// Containers AVPlayer can open. Others (mkv, avi, wmv…) need a different player.
    public static func isPlayableByAVPlayer(_ url: String) -> Bool {
        let path = (URLComponents(string: url)?.path ?? url).lowercased()
        guard let dot = path.lastIndex(of: "."), path[dot...].count <= 6 else { return true } // no extension: try it
        let ext = String(path[path.index(after: dot)...])
        return !["mkv", "avi", "wmv", "flv", "webm", "divx", "xvid", "mpg", "mpeg", "vob", "ogv"].contains(ext)
    }

    private static func replace(_ pattern: String, in s: String, with template: String) -> String {
        let regex = try! NSRegularExpression(pattern: pattern)
        return regex.stringByReplacingMatches(in: s, range: NSRange(location: 0, length: (s as NSString).length), withTemplate: template)
    }
}
