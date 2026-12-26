import Foundation

/// What was logged. Raw values are stored and synced: never rename them.
enum Kind: String, CaseIterable, Sendable {
    case left, right, handFed, pee, poop, both

    static let feeds: [Kind] = [.left, .right, .handFed]
    static let diapers: [Kind] = [.pee, .poop, .both]

    var isFeed: Bool { Kind.feeds.contains(self) }
    var isNursing: Bool { self == .left || self == .right }

    var name: String {
        switch self {
        case .left: "Left"
        case .right: "Right"
        case .handFed: "Hand fed"
        case .pee: "Pee"
        case .poop: "Poop"
        case .both: "Both"
        }
    }

    /// Minutes for nursing, ounces for hand feeding.
    var step: Double { self == .handFed ? 0.5 : 1 }
    var usualAmount: Double { self == .handFed ? 2 : 15 }
    var quickAmounts: [Double] { self == .handFed ? [1, 1.5, 2, 2.5, 3] : [5, 10, 15, 20, 30] }

    func amountText(_ amount: Double) -> String {
        guard isFeed, amount > 0 else { return "" }
        return amount.formatted(.number.precision(.fractionLength(0...1))) + (self == .handFed ? " oz" : " min")
    }
}

struct LogEntry: Identifiable, Equatable, Sendable {
    var id = UUID()
    var kind: Kind
    var amount: Double = 0
    var at: Date
    var by: String

    var amountText: String { kind.amountText(amount) }
}

struct Day: Identifiable, Equatable, Sendable {
    let start: Date
    let entries: [LogEntry]

    var id: Date { start }
    var feeds: Int { entries.count { $0.kind.isFeed } }
    var diapers: Int { entries.count - feeds }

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
        self.entries = entries.sorted { $0.at > $1.at }
        days = Dictionary(grouping: self.entries) { calendar.startOfDay(for: $0.at) }
            .map { Day(start: $0.key, entries: $0.value) }
            .sorted { $0.start > $1.start }
    }

    func day(_ date: Date, calendar: Calendar = .current) -> Day {
        let start = calendar.startOfDay(for: date)
        return days.first { $0.start == start } ?? Day(start: start, entries: [])
    }

    var lastFeed: LogEntry? { entries.first { $0.kind.isFeed } }
    var lastDiaper: LogEntry? { entries.first { !$0.kind.isFeed } }

    /// The side to offer next: the other one from last time.
    var nextSide: Kind { entries.first { $0.kind.isNursing }?.kind == .left ? .right : .left }

    /// The amount to offer: the same as last time. Both sides share one duration.
    func lastAmount(_ kind: Kind) -> Double {
        let last = entries.first { kind.isNursing ? $0.kind.isNursing : $0.kind == kind }
        return last.flatMap { $0.amount > 0 ? $0.amount : nil } ?? kind.usualAmount
    }
}
