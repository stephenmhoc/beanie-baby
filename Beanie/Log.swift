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
    func usualAmount(_ unit: VolumeUnit, for stage: Stage? = nil) -> Double {
        isHandFed ? stored(stage?.usualAmount(unit) ?? unit.usualAmount, in: unit) : 15
    }

    /// Entries say when it began. Nursing is logged once it's over, so that was its minutes ago. Nobody knows how long a bottle took.
    func start(_ amount: Double, endingAt end: Date) -> Date { isNursing ? end - amount * 60 : end }

    // What the screens show: minutes, or this phone's choice of ounces or millilitres.

    /// From this amount to the next: small steps while it's a syringe, and larger ones once it's a bottle.
    func step(_ unit: VolumeUnit, from shown: Double, up: Bool) -> Double {
        guard isHandFed else { return 5 }
        return switch unit {
        case .ml: (up ? shown >= 30 : shown > 30) ? 5 : 1
        case .oz: (up ? shown >= 1 : shown > 1) ? 0.5 : 0.25
        }
    }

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

/// How much there is to look at on the entry sheets and a day's page.
enum Look: String, CaseIterable, Sendable {
    /// The baby under a knitted blanket, and soft buttons.
    case cozy
    /// The same, without the decoration.
    case simple

    var name: String { self == .cozy ? "Cozy" : "Simple" }
}

/// How this phone shows hand feeds. Entries always store ounces, so each parent can choose their own.
enum VolumeUnit: String, CaseIterable, Sendable {
    case oz, ml

    /// As bottles are marked: 2 oz is 60 ml.
    static let mlPerOunce = 30.0

    // Millilitres are for the first days' syringes, so they're small and exact.
    var usualAmount: Double { self == .oz ? 2 : 5 }
    var quickAmounts: [Double] { self == .oz ? [1, 1.5, 2, 2.5, 3] : [1, 3, 5, 10] }
}

/// How old the baby is, as far as feeding goes. The same seven ages as the feeding guide.
enum Stage: Int, CaseIterable, Sendable {
    case firstDay, secondDay, thirdDay, seventhDay, firstMonth, firstHalfYear, older

    /// Nil before the baby is born. The guide gives ages, not ranges: between two of its rows it's the nearer one, and "Weeks 2 and 3" starts at 8 days old.
    init?(born: Date, now: Date, calendar: Calendar = .current) {
        // Later the same day is a clock in another time zone, or no time filled in.
        guard born <= now || calendar.isDate(born, inSameDayAs: now) else { return nil }
        let months = calendar.dateComponents([.month], from: born, to: now).month ?? 0
        self = switch (months, now.timeIntervalSince(born) / 3600) {
        case (6..., _): .older
        case (1..., _): .firstHalfYear
        case (_, (8 * 24)...): .firstMonth
        case (_, (5 * 24)...): .seventhDay
        case (_, 48...): .thirdDay
        case (_, 24...): .secondDay
        default: .firstDay
        }
    }

    /// Around what the feeding guide says for this age, with room on both sides.
    func quickAmounts(_ unit: VolumeUnit) -> [Double] {
        switch (self, unit) {
        case (.firstDay, .ml): [1, 3, 5, 10]
        case (.firstDay, .oz): [0.1, 0.25, 0.5, 1]
        case (.secondDay, .ml): [5, 10, 15, 20, 30]
        case (.secondDay, .oz): [0.25, 0.5, 0.75, 1, 1.5]
        case (.thirdDay, .ml): [10, 20, 30, 45, 60]
        case (.thirdDay, .oz): [0.5, 1, 1.5, 2, 2.5]
        case (.seventhDay, .ml): [30, 45, 60, 75, 90]
        case (.seventhDay, .oz): [1, 1.5, 2, 2.5, 3]
        case (.firstMonth, .ml): [45, 60, 75, 90, 120]
        case (.firstMonth, .oz): [1.5, 2, 2.5, 3, 4]
        case (.firstHalfYear, .ml): [60, 90, 120, 150, 180]
        case (.firstHalfYear, .oz): [2, 3, 4, 5, 6]
        case (.older, .ml): [90, 120, 150, 180, 240]
        case (.older, .oz): [3, 4, 5, 6, 8]
        }
    }

    /// Before there's a last time to go by.
    func usualAmount(_ unit: VolumeUnit) -> Double { quickAmounts(unit)[1] }

    /// This age's amounts, or a younger or older one's if that's nearer to what this baby really takes.
    func quickAmounts(_ unit: VolumeUnit, near last: Double?) -> [Double] {
        guard let last else { return quickAmounts(unit) }
        var stage = self
        while last < stage.quickAmounts(unit).first!, let younger = Stage(rawValue: stage.rawValue - 1) { stage = younger }
        while last > stage.quickAmounts(unit).last!, let older = Stage(rawValue: stage.rawValue + 1) { stage = older }
        return stage.quickAmounts(unit)
    }
}

struct LogEntry: Identifiable, Equatable, Codable, Sendable {
    var id = UUID()
    var kind: Kind
    var amount: Double = 0
    var at: Date
    var by: String
    /// Nil rather than empty.
    var note: String?

    func amountText(in unit: VolumeUnit) -> String { kind.text(kind.shown(amount, in: unit), in: unit) }

    /// Newest first. Every phone has to agree, also on which of two copies to show: one that names the milk, then the larger.
    /// At the same minute, a hand feed was the top-off after nursing.
    fileprivate var order: (Date, Int, String, Int, Double, String) { (at, kind.isHandFed ? 1 : 0, id.uuidString, kind == .handFed ? 0 : 1, amount, "\(kind.rawValue) \(note ?? "")") }

    /// When nursing was over. Up to build 18 many were saved with the time they ended, so not too much is made of long ones.
    fileprivate var end: Date { kind.isNursing ? at + min(amount, 45) * 60 : at }

    /// This entry with only what differs between two others, so two people's edits to different parts both survive.
    func applying(changesFrom a: LogEntry, to b: LogEntry) -> LogEntry {
        var new = self
        // An amount means nothing without its kind.
        if a.kind != b.kind || a.amount != b.amount { (new.kind, new.amount) = (b.kind, b.amount) }
        if a.at != b.at { new.at = b.at }
        if a.by != b.by { new.by = b.by }
        if a.note != b.note { new.note = b.note }
        return new
    }
}

extension Date {
    /// When a baby was born is what the clock on the wall said. It's kept as if that was in Greenwich, and read back as
    /// that same date and time wherever this phone is. Before there was a time to fill in, it was noon.
    var asBirthday: Date { Self.clock(of: self, from: .current, to: .gmt) }
    var fromBirthday: Date { Self.clock(of: self, from: .gmt, to: .current) }

    static func clock(of date: Date, from: TimeZone, to: TimeZone) -> Date {
        var (reading, writing) = (Calendar(identifier: .gregorian), Calendar(identifier: .gregorian))
        (reading.timeZone, writing.timeZone) = (from, to)
        return writing.date(from: reading.dateComponents([.year, .month, .day, .hour, .minute], from: date)) ?? date
    }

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
    var feeds: Int { sittings.count }
    var diapers: Int { entries.count { !$0.kind.isFeed } }
    var wet: Int { entries.count { $0.kind == .pee || $0.kind == .both } }
    var dirty: Int { entries.count { $0.kind == .poop || $0.kind == .both } }

    /// The day's feeds, first to last, each with everything given in it.
    var sittings: [[LogEntry]] { Self.sittings(entries) }

    /// A top-off by hand soon after nursing, or the other side right after the first, is still the same feed.
    /// Takes entries newest first, like everything here.
    static func sittings(_ entries: [LogEntry]) -> [[LogEntry]] {
        var sittings: [[LogEntry]] = []
        var end = Date.distantPast
        var sides: Set<Kind> = []
        // At the same minute, nursing came first and the hand feed was the top-off.
        let feeds = entries.reversed().filter(\.kind.isFeed).enumerated()
            .sorted { ($0.element.at, $0.element.kind.isHandFed ? 1 : 0, $0.offset) < ($1.element.at, $1.element.kind.isHandFed ? 1 : 0, $1.offset) }
        for (_, entry) in feeds {
            let new: Set<Kind> = entry.kind == .bothSides ? [.left, .right] : entry.kind.isNursing ? [entry.kind] : []
            // Babies who feed often really do nurse again within the hour. So that gets less slack than a top-off,
            // and back on a side they've already had is a new feed.
            if !sittings.isEmpty, entry.at <= end + (entry.kind.isHandFed ? 30 : 15) * 60, sides.isDisjoint(with: new) {
                sittings[sittings.count - 1].append(entry)
                sides.formUnion(new)
                // One bottle after another doesn't go on forever.
                if entry.kind.isNursing { end = max(end, entry.end) }
            } else {
                sittings.append([entry])
                (end, sides) = (entry.end, new)
            }
        }
        return sittings
    }

    /// Entries that belong to a feed that had already begun.
    var topOffs: Set<UUID> { Set(sittings.flatMap { $0.dropFirst() }.map(\.id)) }

    /// What a feed or diaper was, for its shade: one thing, the other, or some of each.
    enum Mark: Int, Comparable, Sendable {
        case first, mixed, second
        static func < (a: Mark, b: Mark) -> Bool { a.rawValue < b.rawValue }
    }

    /// Alike ones together, so they can be counted at a glance.
    var feedMarks: [Mark] { feedsInOrder.sorted() }
    var diaperMarks: [Mark] { diapersInOrder.sorted() }

    /// At the breast, by hand, or both. First to last.
    var feedsInOrder: [Mark] {
        sittings.map { sitting in
            !sitting.contains(where: \.kind.isHandFed) ? .first : sitting.contains(where: \.kind.isNursing) ? .mixed : .second
        }
    }

    /// Pee, poop, or both. First to last.
    var diapersInOrder: [Mark] {
        entries.reversed().filter { !$0.kind.isFeed }.map { $0.kind == .pee ? .first : $0.kind == .poop ? .second : .mixed }
    }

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
    /// The baby's birth date, once someone has filled it in.
    private(set) var born: Date?

    init(_ entries: [LogEntry] = [], born: Date? = nil, calendar: Calendar = .current) {
        self.born = born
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

    /// Until morning, yesterday evening is still the same night.
    func lastNight(_ now: Date, calendar: Calendar = .current) -> [LogEntry] {
        let midnight = calendar.startOfDay(for: now)
        guard calendar.component(.hour, from: now) < 7, let yesterday = calendar.date(byAdding: .day, value: -1, to: midnight),
              let evening = calendar.date(bySettingHour: 18, minute: 0, second: 0, of: yesterday) else { return [] }
        return entries.filter { $0.at >= evening && $0.at < midnight }
    }

    func stage(_ now: Date = .now, calendar: Calendar = .current) -> Stage? { born.flatMap { Stage(born: $0, now: now, calendar: calendar) } }

    /// One tap for the likely amounts, as shown: minutes, or what suits the baby's age and last hand feed.
    func quickAmounts(_ kind: Kind, unit: VolumeUnit, now: Date = .now) -> [Double] {
        guard kind.isHandFed else { return [5, 10, 15, 20, 30] }
        guard let stage = stage(now) else { return unit.quickAmounts }
        // The middle of the last few, so the buttons don't move whenever one was a bit more or less.
        let recent = fullHandFeeds.prefix(5).map(\.amount).sorted()
        return stage.quickAmounts(unit, near: recent.isEmpty ? nil : kind.shown(recent[recent.count / 2], in: unit))
    }

    /// The last hand feeds that were a feed, newest first. A top-off says little about how much a bottle should be,
    /// unless there's never anything else.
    private var fullHandFeeds: [LogEntry] {
        let all = entries.lazy.filter { $0.kind.isHandFed && $0.amount > 0 }.prefix(20)
        guard let oldest = all.last else { return [] }
        let topOffs = Set(Day.sittings(entries.filter { $0.at > oldest.at - 3 * 3600 }).flatMap { $0.dropFirst() }.map(\.id))
        let full = all.filter { !topOffs.contains($0.id) }
        return full.isEmpty ? Array(all) : Array(full)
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
    var nextSide: Kind { lastNursing?.kind == .left ? .right : .left }

    /// What to offer for a new feed: another bottle after a bottle, both sides after both, or the other side.
    /// A top-off doesn't change that: after nursing with a little extra comes nursing.
    var nextFeed: Kind {
        guard let last = lastFeed else { return nextSide }
        // Also when midnight fell between the two.
        let sitting = Day.sittings(entries.filter { $0.at > last.at - 6 * 3600 }).last ?? [last]
        guard let nursed = sitting.last(where: \.kind.isNursing) else { return nextMilk }
        return nursed.kind == .bothSides ? .bothSides : nextSide
    }

    var lastNursed: Kind { lastNursing?.kind ?? .left }

    /// The one that ended last. With both sides logged one after the other, the longer one seems to have begun first.
    private var lastNursing: LogEntry? {
        guard let newest = entries.first(where: \.kind.isNursing) else { return nil }
        return entries.prefix { $0.at > newest.at - 2 * 3600 }.filter(\.kind.isNursing).max { $0.at + $0.amount * 60 < $1.at + $1.amount * 60 }
    }

    /// The same milk as last time.
    var nextMilk: Kind { entries.first { Kind.milks.contains($0.kind) }?.kind ?? .breastMilk }

    /// The amount to offer: the same as last time. Left and right share one duration, and both milks one amount.
    func lastAmount(_ kind: Kind, unit: VolumeUnit = .oz, now: Date = .now) -> Double {
        let sides: [Kind] = [.left, .right]
        let last = kind.isHandFed ? fullHandFeeds.first : entries.first { $0.amount > 0 && (sides.contains(kind) ? sides.contains($0.kind) : $0.kind == kind) }
        return last?.amount ?? kind.usualAmount(unit, for: stage(now))
    }
}
