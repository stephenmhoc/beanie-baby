import Foundation

/// Everything in a log as one table, for Numbers, Excel or Google Sheets: a row for each thing, first to last.
struct Export {
    var log: Log
    var questions: [Question]
    /// Newest first, as everywhere.
    var weights: [Weight]
    var babyName: String
    var unit: VolumeUnit
    var timeZone = TimeZone.current

    var csv: String {
        let header = ["Date", "Time", "Category", "Details", "Minutes", "Hand fed (\(unit.rawValue))", "Weight (oz)", "Note", "Logged by", "Answer", "Resolved"]
        // Excel takes a file for an old encoding unless it begins with this mark, and garbles accents and emoji.
        return "\u{FEFF}" + ([header] + rows).map { $0.map(Self.quoted).joined(separator: ",") + "\r\n" }.joined()
    }

    private var rows: [[String]] {
        var rows: [(at: Date, cells: [String])] = []
        func add(_ at: Date, _ category: String, _ details: String, minutes: String = "", handFed: String = "", weight: String = "",
                 note: String = "", by: String = "", answer: String = "", resolved: String = "") {
            rows.append((at, [day(at), time(at), category, details, minutes, handFed, weight, note, by, answer, resolved]))
        }
        if let born = log.born { add(born, "Born", Self.plain(babyName)) }
        // Oldest first, so that a top-off at the same minute still follows its feed.
        for entry in log.entries.reversed() {
            // One without an amount is one nobody wrote down, not zero.
            let amount = entry.amount > 0 ? Self.number(entry.kind.shown(entry.amount, in: unit)) : ""
            add(entry.at, entry.kind.isFeed ? "Feed" : "Diaper", entry.kind == .both ? "Pee and poop" : entry.kind.name,
                minutes: entry.kind.isNursing ? amount : "", handFed: entry.kind.isHandFed ? amount : "",
                note: Self.plain(entry.note ?? ""), by: Self.plain(entry.by))
        }
        let birth = weights.atBirth(log.born, calendar: calendar)
        for weight in weights.reversed() {
            add(weight.at, "Weight", weight.id == birth?.id ? "\(weight.text), birth weight" : weight.text,
                weight: Self.number(weight.ounces), by: Self.plain(weight.by))
        }
        for question in questions {
            add(question.at, "Question", Self.plain(question.text), by: Self.plain(question.by),
                answer: Self.plain(question.answer ?? ""), resolved: question.resolved.map { "\(day($0)) \(time($0))" } ?? "")
        }
        return rows.sorted { $0.at < $1.at }.map(\.cells)
    }

    /// Spreadsheets want the years everyone else counts, whichever calendar this phone shows.
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar
    }

    /// "2026-12-26", which reads as the same day in every country's spreadsheet.
    func day(_ date: Date) -> String {
        date.formatted(Date.VerbatimFormatStyle(format: "\(year: .padded(4))-\(month: .twoDigits)-\(day: .twoDigits)", timeZone: timeZone, calendar: calendar))
    }

    /// "15:10"
    private func time(_ date: Date) -> String {
        date.formatted(Date.VerbatimFormatStyle(format: "\(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)):\(minute: .twoDigits)", timeZone: timeZone, calendar: calendar))
    }

    /// Without separators for thousands: a comma would be the next column.
    private static func number(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...3)).grouping(.never).locale(Locale(identifier: "en_US_POSIX")))
    }

    /// Spreadsheets take words that begin like this for a formula, so "- a bit sleepy" would show as an error.
    private static func plain(_ text: String) -> String {
        text.first.map("=+-@\t\r".contains) == true ? "'" + text : text
    }

    private static func quoted(_ cell: String) -> String {
        // By scalar: "\r\n" is one character, and neither "\r" nor "\n".
        cell.unicodeScalars.contains { "\",\r\n".unicodeScalars.contains($0) } ? "\"\(cell.replacing("\"", with: "\"\""))\"" : cell
    }
}

extension Store {
    var hasSomethingToExport: Bool { !(log.entries.isEmpty && weights.isEmpty && questions.isEmpty) }

    /// Writes the log on screen to a file that can be shared, in place of the one from last time.
    func export(now: Date = .now) throws -> URL {
        let folder = URL.temporaryDirectory.appending(path: "Export")
        try? FileManager.default.removeItem(at: folder)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // A name can be anything, but a file's can't, least of all on Windows.
        let title = logTitle.components(separatedBy: CharacterSet(charactersIn: "/:\\?*\"<>|").union(.controlCharacters)).joined(separator: "-").prefix(60)
        let export = Export(log: log, questions: questions, weights: weights, babyName: babyName, unit: unit)
        let file = folder.appending(path: "\(title) \(export.day(now)).csv")
        try Data(export.csv.utf8).write(to: file, options: .atomic)
        return file
    }
}
