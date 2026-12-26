import CryptoKit
import Foundation

/// Reads a log kept by hand in a note:
///
///     12/25
///     1:05am - 20 min on each side and 2ml hand feed
///     4:50pm: big poop
///
/// It only suggests. Someone looks at every entry, and at every line it couldn't use, before anything is saved.
struct NoteReader {
    struct Found: Identifiable, Equatable {
        var entry: LogEntry
        /// The words it came from.
        let source: String
        /// What the note left open and this had to assume.
        var doubt: String?
        /// Tried, but nothing says it worked.
        var isAttempt = false
        var id: UUID { entry.id }
    }

    private(set) var found: [Found] = []
    private(set) var leftOut: [String] = []

    private let now: Date
    private let calendar: Calendar
    private var day: Date?
    private var previous: Date?
    private struct Twin: Hashable { let kind: Kind, at: Date }
    private var twins: [Twin: Int] = [:]

    init(_ note: String, now: Date = .now, calendar: Calendar = .current) {
        self.now = now
        self.calendar = calendar
        for raw in note.split(whereSeparator: \.isNewline) {
            // Notes copies its list dashes and checkboxes along.
            var line = raw.replacing(/^[-–—•*·▪◦☐☑✓✔\s]+/, with: "").trimmingCharacters(in: .whitespaces)
            if let (date, rest) = Self.heading(line, now: now, calendar: calendar) {
                (day, previous) = (date, nil)
                line = rest
            }
            guard !line.isEmpty else { continue }
            // Sometimes two times share a line, set apart by a wide gap.
            for part in line.replacing(/\s{2,}(?=\d{1,2}(:\d\d|\s*[ap]m))/.ignoresCase(), with: "\n").split(separator: "\n") { read(String(part)) }
        }
    }

    // MARK: Dates and times

    /// The date a line starts with, "12/24" or "Dec 24", and whatever follows it. Without a year, it's the latest such day that has been.
    private static func heading(_ line: String, now: Date, calendar: Calendar) -> (Date, String)? {
        let weekday = /^(?:(?:mon|tues?|wed(?:nes)?|thu(?:rs)?|fri|sat(?:ur)?|sun)(?:day)?\.?,?\s+)/.ignoresCase()
        let text = line.replacing(weekday, with: "", maxReplacements: 1)
        let month: Int?, number: Int?, year: Int?, rest: Substring
        if let match = text.prefixMatch(of: /(\d{1,2})\/(\d{1,2})(?:\/(\d{2,4}))?(?![\d\/]|\s*(?:oz|ml|cc)\b)/.ignoresCase()) {
            (month, number, year, rest) = (Int(match.1), Int(match.2), match.3.flatMap { Int($0) }, text[match.range.upperBound...])
        } else if let match = text.wholeMatch(of: /(\d{1,2})-(\d{1,2})(?:-(\d{2,4}))?:?/) {
            (month, number, year, rest) = (Int(match.1), Int(match.2), match.3.flatMap { Int($0) }, "")
        } else if let match = text.prefixMatch(of: /(jan|feb|mar|apr|may|june?|july?|aug|sept?|oct|nov|dec)[a-z]*\.?\s+(\d{1,2})(?:st|nd|rd|th)?\b(?:,?\s+(\d{4}))?(?!:\d)/.ignoresCase()) {
            let names = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]
            month = names.firstIndex(of: String(match.1.lowercased().prefix(3))).map { $0 + 1 }
            (number, year, rest) = (Int(match.2), match.3.flatMap { Int($0) }, text[match.range.upperBound...])
        } else {
            return nil
        }
        let written = year.map { $0 < 100 ? $0 + 2000 : $0 }
        let thisYear = calendar.component(.year, from: now)
        let dates = (written.map { [$0] } ?? [thisYear, thisYear - 1]).compactMap { year -> Date? in
            let parts = DateComponents(year: year, month: month, day: number)
            return parts.isValidDate(in: calendar) ? calendar.date(from: parts) : nil
        }
        guard let date = dates.first(where: { $0 <= now }) ?? dates.first else { return nil }
        return (date, String(rest.trimmingPrefix(/[\s:,.\-–—]+/)))
    }

    private struct Clock {
        var hour: Int
        var minute: Int
        /// Nil when the note doesn't say am or pm.
        var isPM: Bool?

        init?(_ hour: Substring?, _ minute: Substring?, _ half: Substring?) {
            guard let hour = hour.flatMap({ Int($0) }), (0...23).contains(hour) else { return nil }
            self.hour = hour
            self.minute = minute.flatMap { Int($0) } ?? 0
            // 00:30 and 15:00 can only be one thing.
            isPM = half.map { $0.lowercased() == "p" } ?? (hour == 0 || hour > 12 ? hour >= 12 : nil)
            guard (0...59).contains(self.minute) else { return nil }
        }

        func minutes(pm: Bool) -> Int { (hour > 12 ? hour : hour % 12 + (pm ? 12 : 0)) * 60 + minute }
    }

    private struct When {
        var start: Date
        var minutes: Double?
        var doubt: String?
    }

    private mutating func when(_ start: Clock, until end: Clock?) -> When? {
        guard var day else { return nil }
        var doubt: String?
        let earliest = previous.map { calendar.dateComponents([.hour, .minute], from: $0) }.map { $0.hour! * 60 + $0.minute! }

        var minutes: Int
        if let pm = start.isPM {
            minutes = start.minutes(pm: pm)
            // Late in the evening, "12:24 pm" is a slip for just after midnight.
            if let earliest, earliest >= 18 * 60, pm, start.hour == 12 {
                minutes = start.minutes(pm: false)
                doubt = "The note says pm, but this looks like just after midnight"
            }
        } else if let end, let pm = end.isPM {
            minutes = start.minutes(pm: pm)
            if minutes > end.minutes(pm: pm) { minutes = start.minutes(pm: !pm) }
        } else {
            // The next time the clock said that.
            let choices = [start.minutes(pm: false), start.minutes(pm: true)]
            minutes = choices.first { $0 >= earliest ?? 0 } ?? choices[0]
            doubt = "am or pm isn’t in the note"
        }
        if let earliest, minutes < earliest {
            // A night goes on under the date it started.
            if earliest >= 18 * 60, minutes < 8 * 60 {
                day = calendar.date(byAdding: .day, value: 1, to: day)!
                self.day = day
                doubt = doubt ?? "After midnight, so this is the next day"
            } else {
                doubt = doubt ?? "Earlier than the line before it"
            }
        }
        guard let date = calendar.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: day) else { return nil }
        previous = date

        var length: Double?
        if let end {
            let ends = end.isPM.map { [end.minutes(pm: $0)] } ?? [end.minutes(pm: false), end.minutes(pm: true)]
            // Nobody nurses for five hours, so a longer one was misread.
            length = ends.map { Double(($0 - minutes + 1440) % 1440) }.min().flatMap { $0 > 0 && $0 <= 300 ? $0 : nil }
        }
        return When(start: date, minutes: length, doubt: date > now ? "This is in the future" : doubt)
    }

    // MARK: Lines

    private mutating func read(_ line: String) {
        let time = /(?:^|\b(?:at|around|about)\s+|~\s*)(\d{1,2})(?::(\d\d))?\s*(?:([ap])\.?m\b\.?)?(?:\s*(?:-|–|—|to)\s*(?:(\d{1,2}):(\d\d)\s*(?:([ap])\.?m\b\.?)?|(\d{1,2})\s*([ap])\.?m\b\.?))?/.ignoresCase()
        var text = line.lowercased().replacing("’", with: "'").replacing(/(\d)\.(\d\d)(?=\s*[ap]\.?m\b)/) { "\($0.1):\($0.2)" }
            .replacing(/(\d)([ap])\b/) { "\($0.1)\($0.2)m" }
            .replacing(/\bl\b/, with: "left").replacing(/\br\b/, with: "right")
            .replacing(/(?:(\d+)\s+)?([1-3])\/([248])(?=\s*(?:oz|ml|cc)\b)/) { "\((Double($0.1 ?? "0") ?? 0) + Double($0.2)! / Double($0.3)!)" }
            // Whatever there wasn't any of.
            .replacing(/\b(?:no|not|hasn't|haven't|didn't|without)\s+(?:\w+\s+){0,2}(?:pee|poop|wet|dirty|bm)\w*(?:\s*(?:or|nor|and|\/)\s*(?:pee|poop|wet|dirty|bm)\w*)?/, with: " ")
        var when: When?
        for match in text.matches(of: time) {
            let end = Clock(match.4 ?? match.7, match.5, match.6 ?? match.8)
            // A bare number is a time only in front of a range: "4-4:20 am".
            if match.2 != nil || match.3 != nil || end != nil, let start = Clock(match.1, match.2, match.3) {
                when = self.when(start, until: end)
                text.removeSubrange(match.range)
                break
            }
        }
        let count = found.count
        if let when {
            readFeeds(text, when, line)
            readDiapers(text, when.start, when.doubt, line)
        } else if let day {
            // Diapers are worth counting without a time. Feeds without one say too little.
            let noon = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: day)!
            readDiapers(text, noon, "No time in the note", line)
        }
        if found.count == count { leftOut.append(line) }
    }

    private mutating func readFeeds(_ text: String, _ when: When, _ line: String) {
        var rest = text
        var hand: LogEntry?
        let measured = text.firstMatch(of: /(\d*\.?\d+)\s*(ml|cc|oz)\b/)
        let byHand = /\bby hand\b|\bhand[\s-]*(feed|feeding|fed)\b|\b(?:bottles?|syringe|formula)(?:[\s-]*(?:feed|feeding|fed))?\b|\bbreast\s*milk\b|\bpumped\b|\bexpressed\b|\bcolostrum\b/
        let isBM = measured != nil && text.contains(/\bbm\b/)
        if measured != nil || text.contains(byHand) {
            let amount = measured.flatMap { match in Double(match.1).map { Kind.handFed.stored($0, in: match.2 == "oz" ? .oz : .ml) } }
            let milk: Kind = text.contains(/\bformula\b/) ? .formula : text.contains(/\bbreast\s*milk\b|\bpumped\b|\bexpressed\b|\bcolostrum\b/) || isBM ? .breastMilk : .handFed
            hand = LogEntry(kind: milk, amount: amount ?? 0, at: when.start, by: "")
            rest = rest.replacing(byHand, with: " ")
        }

        // "Right after a feed" and "1 oz left" aren't about sides.
        rest = rest.replacing(/\b(?:right )?(?:after|before) (?:the |a |his |her )?(?:feed|feeding|nursing)\b|\bright (?:after|before|away|now)\b|\bleft (?:in|over|home|the|for)\b|\d\s*(?:oz|ml|cc)\s+left\b/, with: " ")
        let nursed: Bool
        if rest.contains(/breast|latch|nurs|\bsides?\b/) {
            nursed = true
        } else if hand != nil {
            // Next to a hand feed, "feed" is usually the same one, unless something joins the two.
            nursed = rest.contains(/\bfeed(?:ing)?\s*(?:plus|and|then|\+)/) || (rest.contains(/\bleft\b|\bright\b|\bboth\b/) && Self.minutes(rest) != nil)
        } else {
            nursed = rest.contains(/\bfeed|\bfed\b|\bleft\b|\bright\b/) || (rest.contains(/\bboth\b/) && !rest.contains(Self.diaper))
        }
        if nursed {
            var doubt = when.doubt
            let kind: Kind
            if let held = rest.firstMatch(of: /\bheld (?:on )?(?:the )?(left|right)/) {
                kind = held.1 == "left" ? .left : .right
            } else if rest.contains(/\bboth\b|each side|either side|other side|the other|back and forth|(?:left.*right|right.*left)/) {
                kind = .bothSides
            } else if rest.contains(/\bleft\b/) {
                kind = .left
            } else if rest.contains(/\bright\b/) {
                kind = .right
            } else {
                kind = .bothSides
                doubt = doubt ?? "The side isn’t in the note"
            }
            let minutes = Self.minutes(rest) ?? when.minutes
            let failed = rest.contains(/(?:wouldn't|didn't|won't|not|no) latch/)
            add(LogEntry(kind: kind, amount: minutes ?? 0, at: when.start, by: ""), line, doubt,
                isAttempt: failed || (minutes == nil && rest.contains(/attempt|\btried\b|\btry/)))
        }
        if let hand { add(hand, line, when.doubt) }
    }

    private static var diaper: Regex<Substring> { /\b(?:pee|poop|wet|dirty|bm)/ }

    /// "10 minutes each side x 2" is 40.
    private static func minutes(_ text: String) -> Double? {
        let parts = text.matches(of: /(\d+(?:\.\d+)?)\s*(min|mins|minutes?|hrs?|hours?)\b/).compactMap { match in
            Double(match.1).map { match.2.hasPrefix("h") ? $0 * 60 : $0 }
        }
        guard var minutes = parts.first else { return nil }
        // "10 min left, 15 min right" already says it all.
        if parts.count > 1 { return parts.reduce(0, +) }
        if text.contains(/each side|the other/) { minutes *= 2 }
        if text.contains(/\bx\s*2\b|(?:min\w*|sides?),?\s+twice\b|\bcouple (?:of )?(?:\w+ )?\d/) { minutes *= 2 }
        return minutes
    }

    private mutating func readDiapers(_ text: String, _ at: Date, _ doubt: String?, _ line: String) {
        func count(_ words: Regex<(Substring, Substring?)>) -> Int {
            guard let match = text.firstMatch(of: words) else { return 0 }
            return min(match.1.flatMap { Int($0) } ?? 1, 20)
        }
        let pees = count(/(?:(\d+)\s*)?\b(?:pees?|peed|wet|urine)\b/.ignoresCase())
        // With an amount, "BM" is breast milk.
        let isMilk = text.contains(/\d\s*(?:ml|cc|oz)\b/)
        let poops = count(isMilk ? /(?:(\d+)\s*)?\b(?:poops?|pooped|dirty|meconium)\b/ : /(?:(\d+)\s*)?\b(?:poops?|pooped|dirty|bms?|meconium)\b/)
        if pees == 1, poops == 1 { return add(LogEntry(kind: .both, at: at, by: ""), line, doubt) }
        for _ in 0..<pees { add(LogEntry(kind: .pee, at: at, by: ""), line, doubt) }
        for _ in 0..<poops { add(LogEntry(kind: .poop, at: at, by: ""), line, doubt) }
    }

    private mutating func add(_ entry: LogEntry, _ source: String, _ doubt: String?, isAttempt: Bool = false) {
        // The same line always gets the same ID, so importing a note again, here or on another phone, adds nothing twice.
        let twins = twins[Twin(kind: entry.kind, at: entry.at), default: 0]
        self.twins[Twin(kind: entry.kind, at: entry.at)] = twins + 1
        // An untimed one is put at noon, or now if that hasn't come yet, but its ID always says noon.
        let digest = SHA256.hash(data: Data("\(entry.kind.rawValue) \(Int(entry.at.timeIntervalSince1970)) \(twins)".utf8))
        var entry = entry
        entry.at = min(entry.at, doubt == "No time in the note" ? now : entry.at)
        entry.id = digest.withUnsafeBytes { UUID(uuid: $0.loadUnaligned(as: uuid_t.self)) }
        found.append(Found(entry: entry, source: source, doubt: doubt, isAttempt: isAttempt))
    }
}
