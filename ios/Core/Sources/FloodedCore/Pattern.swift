import Foundation

/// A compiled regular expression with the few operations the parsers need.
struct Pattern: @unchecked Sendable { // NSRegularExpression is documented as thread-safe
    struct Match {
        /// Group 0 is the whole match; a group that took no part is nil.
        let groups: [String?]
        let range: NSRange
        subscript(_ i: Int) -> String { groups[i] ?? "" }
    }

    private let regex: NSRegularExpression

    init(_ pattern: String, ignoreCase: Bool = false) {
        regex = try! NSRegularExpression(pattern: pattern, options: ignoreCase ? [.caseInsensitive] : [])
    }

    private func match(_ r: NSTextCheckingResult, _ ns: NSString) -> Match {
        Match(groups: (0..<r.numberOfRanges).map { i in
            let range = r.range(at: i)
            return range.location == NSNotFound ? nil : ns.substring(with: range)
        }, range: r.range)
    }

    func first(in s: String) -> Match? {
        let ns = s as NSString
        return regex.firstMatch(in: s, range: NSRange(location: 0, length: ns.length)).map { match($0, ns) }
    }

    func all(in s: String) -> [Match] {
        let ns = s as NSString
        return regex.matches(in: s, range: NSRange(location: 0, length: ns.length)).map { match($0, ns) }
    }

    func matches(_ s: String) -> Bool {
        regex.firstMatch(in: s, range: NSRange(location: 0, length: (s as NSString).length)) != nil
    }

    func replace(in s: String, with replacement: (Match) -> String) -> String {
        let found = all(in: s)
        if found.isEmpty { return s }
        let ns = s as NSString
        var out = ""
        var at = 0
        for m in found {
            out += ns.substring(with: NSRange(location: at, length: m.range.location - at))
            out += replacement(m)
            at = m.range.location + m.range.length
        }
        return out + ns.substring(from: at)
    }
}

/// A dictionary several threads can fill in.
final class LockedCache<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [String: Value] = [:]

    func value(_ key: String, _ make: () -> Value) -> Value {
        lock.lock()
        if let v = values[key] {
            lock.unlock()
            return v
        }
        lock.unlock()
        let made = make() // outside the lock: making one can be slow, and making it twice does no harm
        lock.lock()
        defer { lock.unlock() }
        values[key] = made
        return made
    }
}

/// Built the first time it's needed, by whichever thread asks first.
final class LockedLazy<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var made: Value?
    private let make: () -> Value

    init(_ make: @escaping () -> Value) { self.make = make }

    var value: Value {
        lock.lock()
        defer { lock.unlock() }
        if let made { return made }
        let v = make()
        made = v
        return v
    }
}
