import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif

/// Everything read from an XMLTV guide.
public struct XMLTVGuide: Sendable {
    public var channels: [GuideChannel]
    public var programmes: [Programme]
}

/// Reads channels and programmes out of an XMLTV guide (these can be hundreds of MB, so prefer
/// `parseGuide(fileAt:)`, which streams).
public enum XMLTVParser {
    /// Only programmes overlapping `from`..`until` are kept, when given: phones have far less memory than a PC,
    /// and a full week of guide data for thousands of channels doesn't fit.
    public static func parse(data: Data, from: Date? = nil, until: Date? = nil) -> [Programme] {
        run(XMLParser(data: data), from: from, until: until).programmes
    }

    public static func parseGuide(fileAt url: URL, from: Date? = nil, until: Date? = nil) -> XMLTVGuide {
        guard let parser = XMLParser(contentsOf: url) else { return XMLTVGuide(channels: [], programmes: []) }
        return run(parser, from: from, until: until)
    }

    private static func run(_ parser: XMLParser, from: Date?, until: Date?) -> XMLTVGuide {
        let delegate = Delegate(from: from, until: until)
        parser.delegate = delegate
        parser.shouldResolveExternalEntities = false
        _ = parser.parse() // A truncated or broken file still yields what was read before the error.
        return XMLTVGuide(channels: delegate.channels, programmes: delegate.programmes)
    }

    /// xmltv_ns numbers count from zero, as "season.episode.part", each optionally "n/total":
    /// "1.4.0/1" is "S2 E5". Either half may be missing.
    public static func episodeLabel(_ xmltvNs: String?) -> String? {
        let parts = (xmltvNs ?? "").components(separatedBy: ".")
        func number(_ i: Int) -> Int? {
            guard i < parts.count else { return nil }
            let digits = parts[i].prefix { $0 != "/" }.trimmingCharacters(in: .whitespaces)
            guard let n = Int(digits), (0..<100_000).contains(n) else { return nil }
            return n + 1
        }
        let label = [number(0).map { "S\($0)" }, number(1).map { "E\($0)" }].compactMap { $0 }
        return label.isEmpty ? nil : label.joined(separator: " ")
    }

    /// XMLTV times look like "20261128203000 +0100" (offset optional, UTC if missing).
    public static func parseTime(_ value: String?) -> Date? {
        guard let value else { return nil }
        let chars = Array(value)
        guard chars.count >= 14 else { return nil }
        func num(_ a: Int, _ b: Int) -> Int? { Int(String(chars[a..<b])) }
        guard let y = num(0, 4), let mo = num(4, 6), let d = num(6, 8),
              let h = num(8, 10), let mi = num(10, 12), let s = num(12, 14),
              (1...12).contains(mo), (1...31).contains(d), h < 24, mi < 60, s < 61 else { return nil }

        var offset = 0
        let rest = String(chars[14...]).trimmed
        if rest.count == 5, let sign = rest.first, sign == "+" || sign == "-" {
            let r = Array(rest)
            if let oh = Int(String(r[1...2])), let om = Int(String(r[3...4])) {
                offset = (oh * 3600 + om * 60) * (sign == "-" ? -1 : 1)
            }
        }
        var c = DateComponents()
        (c.year, c.month, c.day, c.hour, c.minute, c.second) = (y, mo, d, h, mi, s)
        guard let local = utcCalendar.date(from: c) else { return nil }
        return local.addingTimeInterval(TimeInterval(-offset))
    }

    private static let utcCalendar: Calendar = {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        return cal
    }()

    private final class Delegate: NSObject, XMLParserDelegate {
        let from: Date?
        let until: Date?
        var channels: [GuideChannel] = []
        var programmes: [Programme] = []

        private var channel: GuideChannel?     // inside <channel>
        private var programme: [String: String]? // inside <programme>: its attributes, then its fields' text
        private var depth = 0                  // depth inside either
        private var field: String?             // the child element being read
        private var text = ""

        init(from: Date?, until: Date?) {
            self.from = from
            self.until = until
        }

        /// The fields read from a programme; the first of each counts.
        private static let fields: Set<String> = ["title", "desc", "sub-title", "category"]

        func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String] = [:]) {
            if channel == nil, programme == nil {
                depth = 0
                field = nil
                if name == "channel" {
                    channel = GuideChannel(id: attributes["id"] ?? "", names: [])
                } else if name == "programme" {
                    programme = ["@channel": attributes["channel"], "@start": attributes["start"], "@stop": attributes["stop"]].compactMapValues { $0 }
                }
                return
            }
            depth += 1
            guard depth == 1 else { return }
            text = ""
            if channel != nil {
                if name == "display-name" { field = name }
                if name == "icon", channel?.iconUrl == nil, let src = attributes["src"], src.hasPrefix("http://") || src.hasPrefix("https://") {
                    channel?.iconUrl = src
                }
            } else if name == "new" || name == "premiere" {
                programme?["new"] = ""
            } else {
                let key = name == "episode-num" ? "episode-num:" + (attributes["system"] ?? "") : name
                if Self.fields.contains(name) || name == "episode-num", programme?[key] == nil { field = key }
            }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            if field != nil { text += string }
        }

        func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
            if field != nil, let s = String(data: CDATABlock, encoding: .utf8) { text += s }
        }

        func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
            guard channel != nil || programme != nil else { return }
            if depth == 0 { // </channel> or </programme>
                if let channel { channels.append(channel) }
                if let p = programme { finish(p) }
                channel = nil
                programme = nil
                return
            }
            if depth == 1, let f = field {
                let value = text.trimmed
                if channel == nil { programme?[f] = value } else if !value.isEmpty { channel?.names.append(value) }
                field = nil
            }
            depth -= 1
        }

        private func finish(_ p: [String: String]) {
            guard let id = p["@channel"], let start = XMLTVParser.parseTime(p["@start"]), let stop = XMLTVParser.parseTime(p["@stop"]),
                  from.map({ stop > $0 }) ?? true, until.map({ start < $0 }) ?? true else { return }
            programmes.append(Programme(
                channelId: id, start: start, stop: stop, title: p["title"].nonBlank ?? "Untitled", description: p["desc"].nonBlank,
                subTitle: p["sub-title"].nonBlank, category: p["category"].nonBlank,
                episode: XMLTVParser.episodeLabel(p["episode-num:xmltv_ns"]) ?? p["episode-num:onscreen"].nonBlank,
                isNew: p["new"] != nil
            ))
        }
    }
}
