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
    @Parameter(title: "Time", description: "Now, if left empty.") var time: Date?

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        let store = Store.live
        let kind = feed.kind
        let unit = kind.isHandFed ? (store.unit == .oz ? "ounces" : "milliliters") : "minutes"
        // Siri can mishear "15" as "50", but nobody nurses for five hours.
        let most: Double = !kind.isHandFed ? 180 : store.unit == .oz ? 12 : 360
        var amount = if let amount { amount } else { try await $amount.requestValue("How many \(unit)?") }
        if !(amount > 0 && amount <= most) { amount = try await $amount.requestValue("That doesn’t sound right. How many \(unit)?") }
        guard amount > 0, amount <= most, time.map({ $0 <= .now + 60 }) ?? true,
              let message = store.quickLog(kind, amount: amount, at: time ?? .now) else { throw Quick.Failure.notReady }
        return .result(dialog: "\(message)")
    }
}

struct LastFeed: AppIntent {
    static let title: LocalizedStringResource = "When was the last feed?"
    static let supportedModes: IntentModes = .background

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        let store = await Store.fresh()
        return .result(dialog: "\(store.answer(for: store.log.lastFeed, none: "No feeds yet."))")
    }
}

struct LastDiaper: AppIntent {
    static let title: LocalizedStringResource = "When was the last diaper?"
    static let supportedModes: IntentModes = .background

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        let store = await Store.fresh()
        return .result(dialog: "\(store.answer(for: store.log.lastDiaper, none: "No diapers yet."))")
    }
}

struct TodaySoFar: AppIntent {
    static let title: LocalizedStringResource = "How is today going?"
    static let supportedModes: IntentModes = .background

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        let store = await Store.fresh()
        return .result(dialog: "\(store.todaySoFar())")
    }
}

extension Store {
    /// What the others logged a moment ago belongs in the answer, but nobody waits long for one.
    fileprivate static func fresh() async -> Store {
        _ = await live.syncNow(within: 3)
        return live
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
