import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif

/// Reads programmes out of an XMLTV guide (these can be hundreds of MB, so prefer `parse(fileAt:)`, which streams).
public enum XMLTVParser {
    /// Only programmes overlapping `from`..`until` are kept, when given: phones have far less memory than a PC,
    /// and a full week of guide data for thousands of channels doesn't fit.
    public static func parse(data: Data, from: Date? = nil, until: Date? = nil) -> [Programme] {
        run(XMLParser(data: data), from: from, until: until)
    }

    public static func parse(fileAt url: URL, from: Date? = nil, until: Date? = nil) -> [Programme] {
        guard let parser = XMLParser(contentsOf: url) else { return [] }
        return run(parser, from: from, until: until)
    }

    private static func run(_ parser: XMLParser, from: Date?, until: Date?) -> [Programme] {
        let delegate = Delegate(from: from, until: until)
        parser.delegate = delegate
        parser.shouldResolveExternalEntities = false
        _ = parser.parse() // A truncated or broken file still yields what was read before the error.
        return delegate.programmes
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
        var programmes: [Programme] = []

        private var channel: String?
        private var start: Date?
        private var stop: Date?
        private var title: String?
        private var desc: String?
        private var inProgramme = false
        private var depth = 0          // depth inside <programme>
        private var field: String?     // "title" or "desc" while reading one
        private var text = ""

        init(from: Date?, until: Date?) {
            self.from = from
            self.until = until
        }

        func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String] = [:]) {
            if !inProgramme {
                guard name == "programme" else { return }
                inProgramme = true
                depth = 0
                channel = attributes["channel"]
                start = XMLTVParser.parseTime(attributes["start"])
                stop = XMLTVParser.parseTime(attributes["stop"])
                title = nil
                desc = nil
                return
            }
            depth += 1
            if depth == 1, (name == "title" && title == nil) || (name == "desc" && desc == nil) {
                field = name
                text = ""
            }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            if field != nil { text += string }
        }

        func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
            if field != nil, let s = String(data: CDATABlock, encoding: .utf8) { text += s }
        }

        func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
            guard inProgramme else { return }
            if depth == 0 { // </programme>
                inProgramme = false
                if let channel, let start, let stop,
                   from.map({ stop > $0 }) ?? true, until.map({ start < $0 }) ?? true {
                    programmes.append(Programme(channelId: channel, start: start, stop: stop,
                                                title: title.nonBlank ?? "Untitled", description: desc))
                }
                return
            }
            if depth == 1, let f = field {
                if f == "title" { title = text.trimmed } else { desc = text.trimmed }
                field = nil
            }
            depth -= 1
        }
    }
}
