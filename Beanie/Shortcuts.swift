import AppIntents
import Foundation

// Siri, Shortcuts and Spotlight. What the widgets use too is in Quick.swift.

enum FeedKind: String, AppEnum {
    case left, right, bothSides, breastMilk, formula

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Feed"
    static let caseDisplayRepresentations: [FeedKind: DisplayRepresentation] = [
        .left: .init(title: "Left side", synonyms: ["Left", "Left breast"]),
        .right: .init(title: "Right side", synonyms: ["Right", "Right breast"]),
        .bothSides: .init(title: "Both sides", synonyms: ["Both breasts"]),
        .breastMilk: .init(title: "Breast milk", synonyms: ["Pumped milk", "A bottle of breast milk"]),
        .formula: .init(title: "Formula", synonyms: ["A bottle of formula"]),
    ]

    var kind: Kind { Kind(rawValue: rawValue)! }
}

/// Asks how much, because a wrong amount is worse than one more question.
struct LogAnyFeed: AppIntent {
    static let title: LocalizedStringResource = "Log a feed"
    static let description = IntentDescription("Minutes for nursing. For breast milk or formula, the unit chosen in Settings.")
    static let supportedModes: IntentModes = .background
    static var parameterSummary: some ParameterSummary { Summary("Log \(\.$feed), \(\.$amount)") { \.$time } }

    @Parameter(title: "Feed") var feed: FeedKind
    @Parameter(title: "Amount") var amount: Double?
    @Parameter(title: "Time", description: "When it started. If left empty, it just finished.") var time: Date?

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        let store = Store.live
        guard store.baby != nil else { throw Quick.Failure.notReady }
        let kind = feed.kind
        let unit = kind.isHandFed ? (store.unit == .oz ? "ounces" : "milliliters") : "minutes"
        // "At nine" can become tonight, or yesterday morning.
        if let time, !Self.isLikely(time) { self.time = try await $time.requestValue("When was that?") }
        var amount = if let amount { amount } else { try await $amount.requestValue("How many \(unit)?") }
        if amount <= 0 { amount = try await $amount.requestValue("How many \(unit)?") }
        guard amount > 0, time.map({ Self.isLikely($0) }) ?? true else { throw Quick.Failure.notReady }
        // Fifteen and fifty sound alike.
        if store.isUnusual(amount, for: kind) {
            try await requestConfirmation(dialog: "\(kind.name), \(kind.text(amount, in: store.unit)). Is that right?")
        }
        guard let message = store.quickLog(kind, amount: amount, at: time) else { throw Quick.Failure.notReady }
        guard let time else { return .result(dialog: "\(message)") }
        let day = Calendar.current.isDateInToday(time) ? "" : " yesterday"
        return .result(dialog: "\(message), at \(time.formatted(date: .omitted, time: .shortened))\(day)")
    }

    private static func isLikely(_ time: Date) -> Bool { time <= .now + 60 && time > .now - 86400 }
}

/// The likely next feed: the other side, or another bottle, as long or as much as last time.
struct LogFeed: AppIntent {
    static let title: LocalizedStringResource = "Log the next feed"
    static let supportedModes: IntentModes = .background

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        // What's next depends on what the others just logged.
        let (store, isFresh) = await Store.fresh()
        guard store.baby != nil else { throw Quick.Failure.notReady }
        let kind = store.log.nextFeed
        if !isFresh {
            let amount = kind.text(kind.shown(store.log.lastAmount(kind, unit: store.unit), in: store.unit), in: store.unit)
            try await requestConfirmation(dialog: "I couldn’t check iCloud for newer feeds. Log \(kind.name), \(amount)?")
        }
        guard let message = store.quickLog(kind) else { throw Quick.Failure.notReady }
        return .result(dialog: "\(message)")
    }
}

struct LastFeed: AppIntent {
    static let title: LocalizedStringResource = "When was the last feed?"
    static let supportedModes: IntentModes = .background

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: "\(await Store.freshly { $0.answer(for: $0.log.lastFeed, none: "No feeds yet.") })")
    }
}

struct LastDiaper: AppIntent {
    static let title: LocalizedStringResource = "When was the last diaper?"
    static let supportedModes: IntentModes = .background

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: "\(await Store.freshly { $0.answer(for: $0.log.lastDiaper, none: "No diapers yet.") })")
    }
}

struct TodaySoFar: AppIntent {
    static let title: LocalizedStringResource = "How is today going?"
    static let supportedModes: IntentModes = .background

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: "\(await Store.freshly { $0.todaySoFar() })")
    }
}

extension Store {
    /// What the others logged a moment ago belongs in the answer, but nobody waits long for one.
    static func fresh(within seconds: Double = 4) async -> (Store, Bool) {
        let isFresh = await live.syncNow(within: seconds, sending: false)
        // What just arrived takes a moment to get from the database to the log.
        try? await Task.sleep(for: .milliseconds(300))
        live.reread()
        return (live, isFresh)
    }

    /// An old answer could mean feeding twice, so it says when it might be one.
    fileprivate static func freshly(_ answer: (Store) -> String) async -> String {
        let (store, isFresh) = await fresh()
        return isFresh ? answer(store) : "I couldn’t check iCloud, so this is only what’s on this \(Store.device). \(answer(store))"
    }

    /// An amount worth asking about twice, in this phone's unit.
    func isUnusual(_ amount: Double, for kind: Kind) -> Bool {
        let most: Double = !kind.isHandFed ? 45 : unit == .oz ? 6 : 180
        return amount > most || amount > 2 * kind.shown(log.lastAmount(kind, unit: unit), in: unit)
    }

    func answer(for entry: LogEntry?, none: String, now: Date = .now) -> String {
        guard let entry else { return none }
        let kind = entry.kind == .both ? "Pee and poop" : entry.kind.name
        let what = [kind, entry.amountText(in: unit)].filter { !$0.isEmpty }.joined(separator: ", ")
        return "\(what), \(entry.at.ago(from: now, width: .wide)), at \(entry.at.formatted(date: .omitted, time: .shortened))."
    }

    func todaySoFar(now: Date = .now) -> String {
        let day = log.since(now)
        return "\(day.feeds) \(day.feeds == 1 ? "feed" : "feeds") and \(day.diapers) \(day.diapers == 1 ? "diaper" : "diapers") so far today."
    }
}

/// What Siri, Spotlight and the Action button offer without any setup.
struct Shortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: LogDiaper(), phrases: ["Log \(\.$kind) in \(.applicationName)", "Log a \(\.$kind) in \(.applicationName)", "Log a \(\.$kind) diaper in \(.applicationName)", "Log a diaper in \(.applicationName)"],
                    shortTitle: "Log a diaper", systemImageName: "drop.fill")
        AppShortcut(intent: LogAnyFeed(), phrases: ["Log \(\.$feed) in \(.applicationName)", "Log a \(\.$feed) feed in \(.applicationName)", "Log a feed in \(.applicationName)"],
                    shortTitle: "Log a feed", systemImageName: "waterbottle.fill")
        AppShortcut(intent: LogFeed(), phrases: ["Log the next feed in \(.applicationName)", "Log the usual feed in \(.applicationName)"],
                    shortTitle: "Log the next feed", systemImageName: "arrow.left.arrow.right")
        AppShortcut(intent: LastFeed(), phrases: ["When was the last feed in \(.applicationName)", "Last feed in \(.applicationName)"],
                    shortTitle: "Last feed", systemImageName: "clock")
        AppShortcut(intent: LastDiaper(), phrases: ["When was the last diaper in \(.applicationName)", "Last diaper in \(.applicationName)"],
                    shortTitle: "Last diaper", systemImageName: "clock.badge")
        AppShortcut(intent: TodaySoFar(), phrases: ["How is today going in \(.applicationName)", "How many feeds today in \(.applicationName)", "How many diapers today in \(.applicationName)"],
                    shortTitle: "Today so far", systemImageName: "sum")
    }
}
