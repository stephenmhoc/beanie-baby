import Foundation

/// What was logged. Raw values are stored and synced: never rename them.
enum Kind: String, CaseIterable, Codable, Sendable {
    case left, right, bothSides, breastMilk, formula, pee, poop, both
    /// By bottle or syringe, from before the milk was asked for or a note that doesn't say.
    case handFed

    static let nursing: [Kind] = [.left, .right, .bothSides]
    static let milks: [Kind] = [.breastMilk, .formula]
    static let diapers: [Kind] = [.pee, .poop, .both]

    var isFeed: Bool { isNursing || isHandFed }
    var isNursing: Bool { Kind.nursing.contains(self) }
    var isHandFed: Bool { Kind.milks.contains(self) || self == .handFed }

    var name: String {
        switch self {
        case .left: "Left"
        case .right: "Right"
        case .bothSides: "Both sides"
        case .handFed: "Hand fed"
        case .breastMilk: "Breast milk"
        case .formula: "Formula"
        case .pee: "Pee"
        case .poop: "Poop"
        case .both: "Both"
        }
    }

    /// What entries store: minutes for nursing, ounces for hand feeding.
    func usualAmount(_ unit: VolumeUnit) -> Double { isHandFed ? stored(unit.usualAmount, in: unit) : 15 }

    // What the screens show: minutes, or this phone's choice of ounces or millilitres.

    func step(_ unit: VolumeUnit) -> Double { isHandFed ? unit.step : 1 }
    func quickAmounts(_ unit: VolumeUnit) -> [Double] { isHandFed ? unit.quickAmounts : [5, 10, 15, 20, 30] }

    func shown(_ stored: Double, in unit: VolumeUnit) -> Double {
        isHandFed && unit == .ml ? (stored * VolumeUnit.mlPerOunce * 10).rounded() / 10 : stored
    }

    func stored(_ shown: Double, in unit: VolumeUnit) -> Double {
        isHandFed && unit == .ml ? shown / VolumeUnit.mlPerOunce : shown
    }

    /// Takes an amount as shown, not as stored.
    func text(_ shown: Double, in unit: VolumeUnit) -> String {
        guard isFeed, shown > 0 else { return "" }
        // A few millilitres are hundredths of an ounce, and mustn't read as none.
        return shown.formatted(.number.precision(.fractionLength(0...(shown < 1 ? 2 : 1)))) + (isHandFed ? " \(unit.rawValue)" : " min")
    }
}

/// How this phone shows hand feeds. Entries always store ounces, so each parent can choose their own.
enum VolumeUnit: String, CaseIterable, Sendable {
    case oz, ml

    /// As bottles are marked: 2 oz is 60 ml.
    static let mlPerOunce = 30.0

    // Millilitres are for the first days' syringes, so they're small and exact.
    var step: Double { self == .oz ? 0.5 : 1 }
    var usualAmount: Double { self == .oz ? 2 : 5 }
    var quickAmounts: [Double] { self == .oz ? [1, 1.5, 2, 2.5, 3] : [1, 3, 5, 10] }
}

struct LogEntry: Identifiable, Equatable, Codable, Sendable {
    var id = UUID()
    var kind: Kind
    var amount: Double = 0
    var at: Date
    var by: String

    func amountText(in unit: VolumeUnit) -> String { kind.text(kind.shown(amount, in: unit), in: unit) }

    /// Newest first. Every phone has to agree, also on which of two copies to show: one that names the milk, then the larger.
    fileprivate var order: (Date, String, Int, Double, String) { (at, id.uuidString, kind == .handFed ? 0 : 1, amount, kind.rawValue) }

    /// This entry with only what differs between two others, so two people's edits to different parts both survive.
    func applying(changesFrom a: LogEntry, to b: LogEntry) -> LogEntry {
        var new = self
        // An amount means nothing without its kind.
        if a.kind != b.kind || a.amount != b.amount { (new.kind, new.amount) = (b.kind, b.amount) }
        if a.at != b.at { new.at = b.at }
        if a.by != b.by { new.by = b.by }
        return new
    }
}

extension Date {
    /// "2h 5m ago", so nobody has to work it out at 3 AM.
    func ago(from now: Date, width: Duration.UnitsFormatStyle.UnitWidth = .narrow) -> String {
        let minutes = Int(now.timeIntervalSince(self) / 60)
        guard minutes > 0 else { return "just now" }
        return Duration.seconds(minutes * 60).formatted(.units(allowed: [.days, .hours, .minutes], width: width, maximumUnitCount: 2)) + " ago"
    }
}

struct Day: Identifiable, Equatable, Sendable {
    let start: Date
    let entries: [LogEntry]

    var id: Date { start }
    /// Nursing and a syringe at the very same time are one feed.
    var feeds: Int { Set(entries.filter(\.kind.isFeed).map(\.at)).count }
    var diapers: Int { entries.count { !$0.kind.isFeed } }

    func title(today: Date, calendar: Calendar = .current) -> String {
        let days = calendar.dateComponents([.day], from: start, to: calendar.startOfDay(for: today)).day ?? 0
        return switch days {
        case 0: "Today"
        case 1: "Yesterday"
        case 2..<7: start.formatted(.dateTime.weekday(.wide))
        default: start.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
        }
    }
}

/// Everything the screens show, worked out from a newest-first list of entries.
struct Log: Equatable, Sendable {
    private(set) var entries: [LogEntry] = []
    private(set) var days: [Day] = []

    init(_ entries: [LogEntry] = [], calendar: Calendar = .current) {
        // Deleting on one phone while editing on another can leave two copies of an entry. It still happened once.
        var seen = Set<UUID>()
        self.entries = entries.sorted { $0.order > $1.order }.filter { seen.insert($0.id).inserted }
        days = Dictionary(grouping: self.entries) { calendar.startOfDay(for: $0.at) }
            .map { Day(start: $0.key, entries: $0.value) }
            .sorted { $0.start > $1.start }
    }

    func day(_ date: Date, calendar: Calendar = .current) -> Day {
        let start = calendar.startOfDay(for: date)
        return days.first { $0.start == start } ?? Day(start: start, entries: [])
    }

    /// Today, with anything from a phone whose clock is already past midnight.
    func since(_ date: Date, calendar: Calendar = .current) -> Day {
        let start = calendar.startOfDay(for: date)
        return Day(start: start, entries: entries.filter { $0.at >= start })
    }

    /// The last few days in order, today included, also those with nothing in them.
    func lastDays(_ count: Int, before date: Date, calendar: Calendar = .current) -> [Day] {
        let today = calendar.startOfDay(for: date)
        return (0..<count).reversed().compactMap { calendar.date(byAdding: .day, value: -$0, to: today) }
            // Like the app, today has whatever a phone with a fast clock already put on tomorrow.
            .map { $0 == today ? since($0, calendar: calendar) : day($0, calendar: calendar) }
    }

    /// Days from before the first entry aren't days without feeds.
    func hasStarted(by day: Day) -> Bool { days.last.map { $0.start <= day.start } ?? false }

    /// A day's usual count. Today isn't over and the first day started late, so neither pulls this down.
    func average(_ count: KeyPath<Day, Int>, of days: [Day], today: Date, calendar: Calendar = .current) -> Double? {
        let full = days.filter { $0.start > self.days.last?.start ?? .distantFuture && $0.start < calendar.startOfDay(for: today) }
        return full.isEmpty ? nil : Double(full.reduce(0) { $0 + $1[keyPath: count] }) / Double(full.count)
    }

    /// Whether this was probably logged already, here or by an earlier import.
    func hasLike(_ entry: LogEntry) -> Bool {
        entries.contains {
            $0.id == entry.id || (($0.kind == entry.kind || $0.kind.isNursing && entry.kind.isNursing || $0.kind.isHandFed && entry.kind.isHandFed) && abs($0.at.timeIntervalSince(entry.at)) < 10 * 60)
        }
    }

    var lastFeed: LogEntry? { entries.first { $0.kind.isFeed } }
    var lastDiaper: LogEntry? { entries.first { !$0.kind.isFeed } }

    /// The side to offer next: the other one from last time.
    var nextSide: Kind { entries.first { $0.kind.isNursing }?.kind == .left ? .right : .left }

    /// What to offer for a new feed: another bottle after a bottle, both sides after both, or the other side.
    var nextFeed: Kind {
        guard let last = lastFeed?.kind else { return nextSide }
        return last.isHandFed ? nextMilk : last == .bothSides ? .bothSides : nextSide
    }

    /// The same milk as last time.
    var nextMilk: Kind { entries.first { Kind.milks.contains($0.kind) }?.kind ?? .breastMilk }

    /// The amount to offer: the same as last time. Left and right share one duration, and both milks one amount.
    func lastAmount(_ kind: Kind, unit: VolumeUnit = .oz) -> Double {
        let sides: [Kind] = [.left, .right]
        let last = entries.first { sides.contains(kind) ? sides.contains($0.kind) : kind.isHandFed ? $0.kind.isHandFed : $0.kind == kind }
        return last.flatMap { $0.amount > 0 ? $0.amount : nil } ?? kind.usualAmount(unit)
    }
}
