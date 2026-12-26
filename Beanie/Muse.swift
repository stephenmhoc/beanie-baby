import AppIntents
import CryptoKit
import Foundation

// For Meta's Muse, or any other assistant that Shortcuts can send text to. Nothing goes anywhere until someone
// builds a shortcut that does it. Settings → Muse says how.

extension Log {
    /// The log in words, for an assistant to answer from. Clock times only: it may be read hours later.
    /// Without names, neither the baby's nor who logged what.
    func text(unit: VolumeUnit, now: Date = .now, calendar: Calendar = .current) -> String {
        func clock(_ date: Date) -> String {
            date.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: Locale(identifier: "en_US"), calendar: calendar, timeZone: calendar.timeZone)
                .weekday(.abbreviated).month(.abbreviated).day()).replacing("\u{202F}", with: " ")
        }
        func what(_ entry: LogEntry) -> String {
            let name = switch entry.kind {
            case .left: "Nursed left"
            case .right: "Nursed right"
            case .bothSides: "Nursed both sides"
            case .both: "Pee and poop"
            default: entry.kind.name
            }
            return [name, entry.amountText(in: unit)].filter { !$0.isEmpty }.joined(separator: " ")
        }
        let zone = calendar.timeZone.abbreviation(for: now) ?? ""
        var lines = ["Baby log as of \(clock(now)) \(zone), \(calendar.component(.year, from: now))."]
        if let age = DaySummary.age(born: born, on: now, calendar: calendar) { lines.append(age == "Born this day" ? "Born today." : "The baby is \(age).") }
        guard !entries.isEmpty else { return (lines + ["Nothing logged yet."]).joined(separator: "\n") }
        let recent = entries.filter { $0.at > now - 48 * 3600 }
        // Whole sittings, also the one that began just before.
        let sittings = Day.sittings(entries.filter { $0.at > now - 52 * 3600 })
        let later = Set(sittings.flatMap { $0.dropFirst() }.map(\.id))
        if let last = lastFeed {
            // A top-off isn't the whole feed, and neither is the second side.
            let sitting = sittings.first { $0.contains(last) } ?? [last]
            lines.append("Last feed: \(sitting.enumerated().map { "\($0 == 0 ? "" : $1.kind.isHandFed ? "; topped off with " : "; then ")\(what($1)), \(clock($1.at))" }.joined()).")
        }
        if let last = lastDiaper { lines.append("Last diaper: \(what(last)), \(clock(last.at)).") }

        let days = lastDays(7, before: now, calendar: calendar).filter(hasStarted).reversed()
        if !days.isEmpty { lines += ["", "Each day. A feed with a top-off is one feed, though it’s listed under both breast and hand fed:"] }
        let style = Date.FormatStyle(locale: Locale(identifier: "en_US"), calendar: calendar, timeZone: calendar.timeZone).weekday(.abbreviated).month(.abbreviated).day()
        for (index, day) in days.enumerated() {
            let details = (day.feedDetails(in: unit) + day.diaperDetails).map(\.text)
            lines.append("\(day.start.formatted(style))\(index == 0 ? " so far" : day.start == self.days.last?.start ? " (the log starts this day)" : ""): "
                + "\(day.feeds) \(day.feeds == 1 ? "feed" : "feeds"), \(day.diapers) \(day.diapers == 1 ? "diaper" : "diapers")"
                + (details.isEmpty ? "" : " (\(details.joined(separator: "; ")))"))
        }

        lines += ["", recent.isEmpty ? "Nothing in the last 48 hours." : "Last 48 hours, newest first:"]
        lines += recent.map { "\(clock($0.at)): \(what($0))\(!later.contains($0.id) ? "" : $0.kind.isHandFed ? " (top-off)" : " (same feed as the one before)")\($0.note.map { ". Note: \($0.replacing("\n", with: " "))" } ?? "")" }
        return lines.joined(separator: "\n")
    }

    /// Different as soon as anything was added, changed or deleted.
    var fingerprint: String {
        var hash = SHA256()
        hash.update(data: Data("\(born?.timeIntervalSince1970 ?? 0)\n".utf8))
        for entry in entries { hash.update(data: Data("\(entry.id) \(entry.kind.rawValue) \(entry.amount) \(entry.at.timeIntervalSince1970) \(entry.note ?? "")\n".utf8)) }
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }
}

/// "Beanie log: 2026-12-26 14:10 formula 3 oz - spit up a little", as Settings → Muse teaches it.
/// Nobody checks these before they're saved, so anything that isn't exactly right is refused.
struct MuseLine: Equatable {
    let kind: Kind
    /// As stored: minutes or ounces.
    let amount: Double
    let at: Date
    let note: String?

    /// The same on every phone that hears of it, so that together they still log it once.
    var id: UUID {
        let hash = Array(SHA256.hash(data: Data("\(kind.rawValue) \(Int(at.timeIntervalSince1970 / 60))".utf8)))
        return UUID(uuid: hash.withUnsafeBytes { $0.loadUnaligned(as: uuid_t.self) })
    }

    enum Problem: Error, Equatable, CustomLocalizedStringResourceConvertible {
        case noLog, noLine, tooMany, unclear(String), time(String), amount(String), notSaved

        var localizedStringResource: LocalizedStringResource {
            switch self {
            case .noLog: "There’s no log yet. Open Beanie Baby to start one."
            case .noLine: "Not logged, because no line starts with “Beanie log:”."
            case .tooMany: "Not logged, because that’s more than four at once."
            case .unclear(let line): "Not logged, because this isn’t clear: \(line)"
            case .time(let line): "Not logged, because the time isn’t within the last 11 hours: \(line)"
            case .amount(let line): "Not logged, because the amount is missing or unusual. Log it in Beanie Baby if it’s right: \(line)"
            case .notSaved: "That wasn’t logged. Open Beanie Baby and try there."
            }
        }
    }
}

extension MuseLine {
    /// Whether that's probably this one, logged by hand while waiting for Muse. One side after the other is two.
    func isLike(_ entry: LogEntry) -> Bool {
        guard abs(entry.at.timeIntervalSince(at)) <= 10 * 60 else { return false }
        return entry.kind == kind || entry.kind.isNursing && kind.isNursing && (entry.kind == .bothSides || kind == .bothSides)
            || entry.kind.isHandFed && kind.isHandFed && abs(entry.amount - amount) < 0.05
    }

    private static let kinds: [String: Kind] = ["left": .left, "right": .right, "both sides": .bothSides, "breast milk": .breastMilk, "formula": .formula,
                                                "pee": .pee, "poop": .poop, "pee and poop": .both]

    static func read(_ text: String, now: Date = .now, calendar: Calendar = Calendar(identifier: .gregorian)) throws -> [MuseLine] {
        // Bold type and special spaces say nothing.
        let plain = text.replacing(/[*`]/, with: "").replacing(/[\u{A0}\u{202F}]/, with: " ")
        let all = plain.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let lines = all.compactMap { $0.wholeMatch(of: /(?i)beanie log:\s*(.+)/).map { String($0.1) } }
        guard !lines.isEmpty else { throw Problem.noLine }
        // Whatever else it says may be "Should I log this?" or "I didn't log this".
        if let other = all.first(where: { $0.wholeMatch(of: /(?i)beanie log:\s*(.+)/) == nil }) { throw Problem.unclear(other) }
        // More sounds like Muse going over the whole day.
        guard lines.count <= 4 else { throw Problem.tooMany }
        return try lines.map { try MuseLine($0, now: now, calendar: calendar) }
    }

    private init(_ written: String, now: Date, calendar: Calendar) throws {
        // Assistants aren't good with clocks, and this phone is.
        let clock = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: now)
        let stamp = String(format: "%04d-%02d-%02d %02d:%02d", clock.year!, clock.month!, clock.day!, clock.hour!, clock.minute!)
        let line = written.replacing(/^(?i)now\b/, with: stamp)
        let pattern = /(?i)(\d{4})-(\d{2})-(\d{2}) (\d{1,2}):(\d{2}) (pee and poop|both sides|breast milk|formula|left|right|pee|poop)(?: (\d+(?:\.\d+)?) ?(min|mins|minutes?|oz|ounces?|ml))?\.?(?:\s+[-–—]\s*(.+))?/
        guard let match = line.wholeMatch(of: pattern), let kind = Self.kinds[match.6.lowercased()],
              let year = Int(match.1), let month = Int(match.2), let day = Int(match.3), let hour = Int(match.4), let minute = Int(match.5) else { throw Problem.unclear(line) }
        let parts = DateComponents(year: year, month: month, day: day, hour: hour, minute: minute)
        func matches(_ date: Date) -> Bool { calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date) == parts }
        // The calendar would make March 2 of February 30.
        guard var at = calendar.date(from: parts), matches(at) else { throw Problem.time(line) }
        // The night the clocks go back has one hour twice. The later one, once it's been.
        if matches(at + 3600), at + 3600 <= now + 5 * 60 { at += 3600 }
        // Under 12 hours, so that 2:10 at night can't be what was meant as 2:10 in the afternoon.
        guard at <= now + 5 * 60, at > now - 11 * 3600 else { throw Problem.time(line) }
        if kind.isFeed {
            guard let amount = match.7.flatMap({ Double($0) }), let unit = match.8?.lowercased(), unit.hasPrefix("min") == kind.isNursing, amount > 0 else { throw Problem.amount(line) }
            self.amount = unit == "ml" ? kind.stored(amount, in: .ml) : amount
        } else {
            guard match.7 == nil else { throw Problem.unclear(line) }
            amount = 0
        }
        let note = match.9.map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
        // A second amount in the note is a feed that would get lost, or Muse asking which it was.
        guard note.count <= 200, !note.contains(/(?i)\d ?(min|oz|ounce|ml)|beanie log|\?$/) else { throw Problem.unclear(line) }
        self.kind = kind
        self.at = at
        self.note = note.isEmpty ? nil : note
    }
}

extension Store {
    private static let sentKey = "museSent", sentAtKey = "museSentAt"

    /// The log to send along, or nil when nothing is different from the last time. After an hour it goes out all the same:
    /// Muse can't tell a quiet hour from one it wasn't told about, and nobody knows whether the last one arrived.
    func museUpdate(isFresh: Bool = true, now: Date = .now) -> String? {
        let mark = "\(baby?.objectID.uriRepresentation().absoluteString ?? "") \(log.fingerprint)", sent = defaults.string(forKey: Self.sentKey)
        let isRecent = (defaults.object(forKey: Self.sentAtKey) as? Date).map { abs(now.timeIntervalSince($0)) < 3600 } ?? false
        guard baby != nil, sent != mark || !isRecent && !log.entries.isEmpty, sent != nil || !log.entries.isEmpty else { return nil }
        // With something possibly missing, the next one goes out in any case.
        if isFresh {
            defaults.set(mark, forKey: Self.sentKey)
            defaults.set(now, forKey: Self.sentAtKey)
        }
        return "Baby log update. It replaces earlier ones. No reply needed.\(isFresh ? "" : " It may be missing the newest entries.")\n\n\(log.text(unit: unit, now: now))"
    }

    func museQuestion(_ question: String, isFresh: Bool = true, now: Date = .now) -> String {
        "\(question)\n\nAnswer from this log\(isFresh ? "" : ", which may be missing the newest entries").\n\n\(log.text(unit: unit, now: now))"
    }

    /// All of it or nothing, and says what it did.
    func logMuse(_ text: String, now: Date = .now) throws -> String {
        let lines = try MuseLine.read(text, now: now)
        // Siri asks about these, but here there's nobody to ask. Twice a very short feed or a sip is still an ordinary feed.
        if let odd = lines.first(where: { $0.kind.isFeed && $0.amount > ($0.kind.isNursing ? 25 : 3) && isUnusual($0.kind.shown($0.amount, in: unit), for: $0.kind) }) {
            throw MuseLine.Problem.amount("\(odd.kind.name), \(odd.kind.text(odd.kind.shown(odd.amount, in: unit), in: unit))")
        }
        var new: [LogEntry] = [], known: [LogEntry] = []
        for line in lines {
            // The same notification can come twice, assistants repeat themselves, and someone may have got tired of waiting.
            if let old = (log.entries + new).first(where: { $0.id == line.id || line.isLike($0) }) {
                known.append(old)
            } else {
                new.append(LogEntry(id: line.id, kind: line.kind, amount: line.amount, at: min(line.at, now), by: myName, note: line.note))
            }
        }
        var said: [String] = []
        if !new.isEmpty {
            guard quickAdd(new) != nil else { throw MuseLine.Problem.notSaved }
            said += new.map { "Saved \(saying($0))" }
        }
        said += known.map { "Already logged: \(saying($0))" }
        return said.joined(separator: ". ")
    }
}

private extension Store {
    /// With the time, as this is the only place where a wrong one shows.
    func saying(_ entry: LogEntry) -> String {
        "\(describe(entry)), \(entry.at.formatted(date: .omitted, time: .shortened))\(Calendar.current.isDateInToday(entry.at) ? "" : " yesterday")"
    }
}

struct GetWhatsNew: AppIntent {
    static let title: LocalizedStringResource = "Get what’s new in the log"
    static let description = IntentDescription("The last days of feeds and diapers as text, or nothing if that’s the same as in the last hour.", resultValueName: "Log update")
    static let supportedModes: IntentModes = .background

    @MainActor func perform() async throws -> some IntentResult & ReturnsValue<String?> {
        let (store, isFresh) = await Store.fresh()
        return .result(value: store.museUpdate(isFresh: isFresh))
    }
}

struct AskAboutTheLog: AppIntent {
    static let title: LocalizedStringResource = "Ask about the log"
    static let description = IntentDescription("Your question together with the last days of feeds and diapers, ready to send to an assistant.", resultValueName: "Question and log")
    static let supportedModes: IntentModes = .background
    static var parameterSummary: some ParameterSummary { Summary("Ask \(\.$question) about the log") }

    @Parameter(title: "Question", requestValueDialog: "What do you want to know?") var question: String

    @MainActor func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let (store, isFresh) = await Store.fresh()
        guard store.baby != nil else { throw MuseLine.Problem.noLog }
        return .result(value: store.museQuestion(question, isFresh: isFresh))
    }
}

/// Says what went wrong instead of failing, because the shortcut shows that in a notification.
struct LogFromMuse: AppIntent {
    static let title: LocalizedStringResource = "Log from Muse"
    static let description = IntentDescription("Logs what a “Beanie log:” line says. Settings → Muse in Beanie Baby shows how to set it up.", resultValueName: "What was logged")
    static let supportedModes: IntentModes = .background
    static var parameterSummary: some ParameterSummary { Summary("Log from \(\.$text)") }

    @Parameter(title: "Text") var text: String

    @MainActor func perform() async throws -> some IntentResult & ReturnsValue<String> {
        // Someone else may have logged it already.
        let (store, isFresh) = await Store.fresh(within: 10)
        do {
            var message = try store.logMuse(text)
            if !isFresh { message += ". I couldn’t check iCloud first, so look whether someone else logged it too." }
            // And they should hear of it now, not when this phone next opens the app.
            _ = await store.syncNow(within: 10)
            return .result(value: message)
        } catch let problem as MuseLine.Problem {
            return .result(value: String(localized: problem.localizedStringResource))
        }
    }
}
