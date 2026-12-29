import Foundation

/// One time on the scale.
struct Weight: Identifiable, Equatable, Sendable {
    var id = UUID()
    var ounces: Double
    var at: Date
    var by: String
    /// What the baby weighed at birth. Written down, as in another time zone it may be a different day.
    var isBirth = false

    /// Two copies of one weighing sort the same way on every phone.
    private var order: (Date, String, Double, String) { (at, id.uuidString, ounces, by) }

    /// Newest first.
    static func inOrder(_ weights: [Weight]) -> [Weight] {
        var seen = Set<UUID>()
        return weights.sorted { $0.order > $1.order }.filter { seen.insert($0.id).inserted }
    }

    /// This one with only what differs between two others, so two people's changes to different parts both survive.
    func applying(changesFrom a: Weight, to b: Weight) -> Weight {
        var new = self
        if a.ounces != b.ounces { new.ounces = b.ounces }
        if a.at != b.at { new.at = b.at }
        if a.isBirth != b.isBirth { new.isBirth = b.isBirth }
        return new
    }

    var text: String { Self.text(ounces) }

    /// "7 lb 13 oz"
    static func text(_ ounces: Double) -> String {
        let whole = Int(ounces.rounded())
        return whole < 16 ? "\(whole) oz" : whole % 16 == 0 ? "\(whole / 16) lb" : "\(whole / 16) lb \(whole % 16) oz"
    }

    /// "+5 oz"
    func change(from earlier: Weight) -> String {
        let change = ounces.rounded() - earlier.ounces.rounded()
        return change == 0 ? "No change" : (change > 0 ? "+" : "−") + Self.text(abs(change))
    }

    /// "−7%", or "+0.9%": how far it is from the birth weight. Nil if it's the same.
    func percent(from birth: Weight) -> String? {
        let change = ounces.rounded() - birth.ounces.rounded()
        guard change != 0, birth.ounces > 0 else { return nil }
        let percent = (abs(change) / birth.ounces.rounded() * 100).formatted(.number.precision(.fractionLength(0...1)))
        return "\(change > 0 ? "+" : "−")\(percent)%"
    }

    /// "+5 oz since Thursday"
    func changed(since earlier: Weight, today: Date, calendar: Calendar = .current) -> String {
        // Twice on one day, it's the time that tells them apart.
        let day = calendar.isDate(at, inSameDayAs: earlier.at) ? earlier.time : earlier.day(today: today, calendar: calendar)
        let when = ["Today", "Yesterday"].contains(day) ? day.lowercased() : day
        return ounces.rounded() == earlier.ounces.rounded() ? "Same as \(when)" : "\(change(from: earlier)) since \(when)"
    }

    var time: String { at.formatted(date: .omitted, time: .shortened) }

    /// "Thursday"
    func day(today: Date, calendar: Calendar = .current) -> String {
        Day(start: calendar.startOfDay(for: at), entries: []).title(today: today, calendar: calendar)
    }
}

/// All of these take weighings newest first.
extension [Weight] {
    /// The one that says so, or else the first one on the day the baby was born.
    func atBirth(_ born: Date?, calendar: Calendar = .current) -> Weight? {
        last { $0.isBirth } ?? born.flatMap { born in last { calendar.isDate($0.at, inSameDayAs: born) } }
    }

    /// The last one before then, other than the one that's being changed.
    func before(_ date: Date, except id: UUID? = nil) -> Weight? { first { $0.at < date && $0.id != id } }

    /// "+11 oz (+9.6%) from birth weight. About 1 oz a day since Mar 14." Only what the scale said: what it means is up to the pediatrician.
    func summary(born: Date?, calendar: Calendar = .current) -> String? {
        guard let latest = first else { return nil }
        var parts: [String] = []
        if let birth = atBirth(born, calendar: calendar) {
            if latest.id == birth.id {
                parts.append("At birth")
            } else {
                parts.append(latest.percent(from: birth).map { "\(latest.change(from: birth)) (\($0)) from birth weight" } ?? "Same as birth weight")
            }
        }
        // Over less than a week, one feed or diaper more or less on the scale would say more than the baby's growth.
        // And babies lose weight in their first days, so counting from there would make every gain look small.
        // In days, not hours: next week's visit may be earlier in the day.
        func days(_ from: Date, _ to: Date) -> Int {
            calendar.dateComponents([.day], from: calendar.startOfDay(for: from), to: calendar.startOfDay(for: to)).day ?? 0
        }
        if let born, let earlier = first(where: { days($0.at, latest.at) >= 7 }), days(born, earlier.at) >= 5 {
            let perDay = (latest.ounces - earlier.ounces) / (latest.at.timeIntervalSince(earlier.at) / 86400)
            if perDay >= 0.1 {
                let amount = perDay.formatted(.number.precision(.fractionLength(0...1)))
                parts.append("About \(amount) oz a day since \(earlier.at.formatted(.dateTime.month(.abbreviated).day()))")
            }
        }
        return parts.isEmpty ? nil : parts.count == 1 ? parts[0] : parts.map { $0 + "." }.joined(separator: " ")
    }
}

/// Weighings are kept among the entries, as questions are, so they reach everyone and iCloud needs no new kind of record.
/// It isn't a `Kind`: whatever isn't a feed there counts as a diaper. Older versions skip it.
extension Weight {
    static let kind = "weight"
    /// Its note, if it's the birth weight.
    static let birthNote = "birth"

    static func all(in rows: [Entry]) -> [Weight] {
        rows.compactMap { row in
            guard row.kind == kind, let id = row.id, let at = row.at, row.amount > 0 else { return nil }
            return Weight(id: id, ounces: row.amount, at: at, by: row.by ?? "", isBirth: row.note == birthNote)
        }
    }
}
