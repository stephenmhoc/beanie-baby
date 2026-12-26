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

    init(_ note: String, now: Date = .now, calendar: Calendar = .current) {
        self.now = now
        self.calendar = calendar
        for line in note.split(whereSeparator: \.isNewline).map({ $0.trimmingCharacters(in: .whitespaces) }) where !line.isEmpty {
            if let date = date(line) {
                (day, previous) = (date, nil)
            } else {
                // Sometimes two times share a line, set apart by a wide gap.
                for part in line.replacing(/\s{2,}(?=\d{1,2}(:\d\d|\s*[ap]m))/.ignoresCase(), with: "\n").split(separator: "\n") { read(String(part)) }
            }
        }
    }

    // MARK: Dates and times

    /// A line with nothing but a date. Without a year, it's the latest such day that has been.
    private func date(_ line: String) -> Date? {
        guard let match = line.wholeMatch(of: /(?:[a-z]+,?\s+)?(\d{1,2})\/(\d{1,2})(?:\/(\d{2,4}))?:?/.ignoresCase()),
              let month = Int(match.1), let number = Int(match.2) else { return nil }
        let written = match.3.flatMap { Int($0) }.map { $0 < 100 ? $0 + 2000 : $0 }
        let year = written ?? calendar.component(.year, from: now)
        let parts = DateComponents(year: year, month: month, day: number)
        guard parts.isValidDate(in: calendar), let date = calendar.date(from: parts) else { return nil }
        return written == nil && date > now ? calendar.date(byAdding: .year, value: -1, to: date) : date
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
            isPM = half.map { $0.lowercased() == "p" }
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
                doubt = "The note says pm"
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
        // A night goes on under the date it started.
        if let earliest, minutes < earliest, earliest >= 18 * 60, minutes < 12 * 60 {
            day = calendar.date(byAdding: .day, value: 1, to: day)!
            self.day = day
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
        let time = /(?:^|\bat\s+)(\d{1,2})(?::(\d\d))?\s*(?:([ap])\.?m\b\.?)?(?:\s*(?:-|–|—|to)\s*(?:(\d{1,2}):(\d\d)\s*(?:([ap])\.?m\b\.?)?|(\d{1,2})\s*([ap])\.?m\b\.?))?/.ignoresCase()
        var text = line.lowercased().replacing("’", with: "'")
        var when: When?
        if let match = text.firstMatch(of: time) {
            let end = Clock(match.4 ?? match.7, match.5, match.6 ?? match.8)
            // A bare number is a time only in front of a range: "4-4:20 am".
            if match.2 != nil || match.3 != nil || end != nil, let start = Clock(match.1, match.2, match.3) {
                when = self.when(start, until: end)
                text.removeSubrange(match.range)
            }
        }
        let count = found.count
        if let when {
            readFeeds(text, when, line)
            readDiapers(text, when.start, when.doubt, line)
        } else if let day {
            // Diapers are worth counting without a time. Feeds without one say too little.
            let noon = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: day)!
            readDiapers(text, min(noon, now), "No time in the note", line)
        }
        if found.count == count { leftOut.append(line) }
    }

    private mutating func readFeeds(_ text: String, _ when: When, _ line: String) {
        var rest = text
        var hand: LogEntry?
        let measured = text.firstMatch(of: /(\d*\.?\d+)\s*(ml|cc|oz)\b/)
        let byHand = /\bby hand\b|\bhand[\s-]*(feed|feeding|fed)\b|\bbottles?\b|\bsyringe\b|\bformula\b|\bbreast\s*milk\b|\bpumped\b|\bexpressed\b|\bcolostrum\b/
        if measured != nil || text.contains(byHand) {
            let amount = measured.flatMap { match in Double(match.1).map { Kind.handFed.stored($0, in: match.2 == "oz" ? .oz : .ml) } }
            let milk: Kind = text.contains(/\bformula\b/) ? .formula : text.contains(/\bbreast\s*milk\b|\bpumped\b|\bexpressed\b|\bcolostrum\b/) ? .breastMilk : .handFed
            hand = LogEntry(kind: milk, amount: amount ?? 0, at: when.start, by: "")
            rest = rest.replacing(byHand, with: " ")
        }

        if rest.contains(/breast|latch|nurs|\bfeed|\bfed\b|\bsides?\b|\bleft\b|\bright\b|\bboth\b/) {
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

    /// "10 minutes each side x 2" is 40.
    private static func minutes(_ text: String) -> Double? {
        guard let match = text.firstMatch(of: /(\d+)\s*(min|mins|minutes?|hrs?|hours?)\b/), var minutes = Double(match.1) else { return nil }
        if match.2.hasPrefix("h") { minutes *= 60 }
        if text.contains(/each side|the other/) { minutes *= 2 }
        if text.contains(/\bx\s*2\b|\btwice\b|\bcouple\b/) { minutes *= 2 }
        return minutes
    }

    private mutating func readDiapers(_ text: String, _ at: Date, _ doubt: String?, _ line: String) {
        func count(_ words: Regex<(Substring, Substring?)>) -> Int {
            guard let match = text.firstMatch(of: words) else { return 0 }
            return min(match.1.flatMap { Int($0) } ?? 1, 20)
        }
        if text.contains(/\bno (?:pee|poop|wet|dirty)/) { return }
        let pees = count(/(?:(\d+)\s*)?\b(?:pees?|peed|wet|urine)\b/.ignoresCase())
        let poops = count(/(?:(\d+)\s*)?\b(?:poops?|pooped|dirty|bms?|meconium)\b/.ignoresCase())
        if pees == 1, poops == 1 { return add(LogEntry(kind: .both, at: at, by: ""), line, doubt) }
        for _ in 0..<pees { add(LogEntry(kind: .pee, at: at, by: ""), line, doubt) }
        for _ in 0..<poops { add(LogEntry(kind: .poop, at: at, by: ""), line, doubt) }
    }

    private mutating func add(_ entry: LogEntry, _ source: String, _ doubt: String?, isAttempt: Bool = false) {
        // The same line always gets the same ID, so importing a note again, here or on another phone, adds nothing twice.
        let twins = found.count { $0.entry.kind == entry.kind && $0.entry.at == entry.at }
        let digest = SHA256.hash(data: Data("\(entry.kind.rawValue) \(Int(entry.at.timeIntervalSince1970)) \(twins)".utf8))
        var entry = entry
        entry.id = digest.withUnsafeBytes { UUID(uuid: $0.loadUnaligned(as: uuid_t.self)) }
        found.append(Found(entry: entry, source: source, doubt: doubt, isAttempt: isAttempt))
    }
}
