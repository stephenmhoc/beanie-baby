import AppIntents
import Foundation

// Logging from outside the app: widgets, controls, the Action button and Siri.
// Built into both the app and its widgets, but the actions always run in the app, which alone keeps the log.

/// What the app does when asked. Only the app fills these in.
@MainActor enum Quick {
    /// Logs right away and says what it logged. No kind means the likely next feed.
    static var log: ((Kind?) -> String?)?
    static var openFeed: (() -> Void)?

    enum Failure: Error, CustomLocalizedStringResourceConvertible {
        case notReady
        var localizedStringResource: LocalizedStringResource { "That wasn’t logged. Open Beanie Baby and try there." }
    }

    fileprivate static func save(_ kind: Kind?) throws -> IntentDialog {
        guard let message = log?(kind) else { throw Failure.notReady }
        return "\(message)"
    }
}

enum DiaperKind: String, AppEnum {
    case pee, poop, both

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Diaper"
    static let caseDisplayRepresentations: [DiaperKind: DisplayRepresentation] = [.pee: "Pee", .poop: "Poop", .both: "Pee and poop"]

    var kind: Kind {
        switch self {
        case .pee: .pee
        case .poop: .poop
        case .both: .both
        }
    }
}

/// A `LiveActivityIntent` because iOS 26 runs those in the app even when a widget asks. iOS 27 lets it be said directly.
struct LogDiaper: LiveActivityIntent {
    static let title: LocalizedStringResource = "Log a diaper"
    static let supportedModes: IntentModes = .background
    @available(iOS 27.0, *) static var allowedExecutionTargets: IntentExecutionTargets { .main }

    @Parameter(title: "Diaper") var kind: DiaperKind

    init() {}
    init(_ kind: DiaperKind) { self.kind = kind }

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: try Quick.save(kind.kind))
    }
}

/// The likely next feed: the other side, or another bottle, as long or as much as last time.
struct LogFeed: LiveActivityIntent {
    static let title: LocalizedStringResource = "Log the next feed"
    static let supportedModes: IntentModes = .background
    @available(iOS 27.0, *) static var allowedExecutionTargets: IntentExecutionTargets { .main }

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: try Quick.save(nil))
    }
}

struct OpenFeed: AppIntent {
    static let title: LocalizedStringResource = "Add a feed"
    static let supportedModes: IntentModes = .foreground(.immediate)

    @MainActor func perform() async throws -> some IntentResult {
        Quick.openFeed?()
        return .result()
    }
}

/// The latest entries, left by the app where the widgets can read them.
struct Snapshot: Codable, Equatable {
    static let group = "group.com.merimerimeri.BeanieBaby"
    private static let key = "snapshot"

    var babyName = ""
    var entries: [LogEntry] = []

    static func load() -> Snapshot? {
        UserDefaults(suiteName: group)?.data(forKey: key).flatMap { try? JSONDecoder().decode(Snapshot.self, from: $0) }
    }

    func save() {
        UserDefaults(suiteName: Self.group)?.set(try? JSONEncoder().encode(self), forKey: Self.key)
    }
}
