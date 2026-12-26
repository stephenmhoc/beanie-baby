import AppIntents

/// What Siri, Spotlight and the Action button offer without any setup.
struct Shortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: LogDiaper(), phrases: ["Log a \(\.$kind) in \(.applicationName)", "Log a diaper in \(.applicationName)"],
                    shortTitle: "Log a diaper", systemImageName: "drop.fill")
        AppShortcut(intent: LogFeed(), phrases: ["Log a feed in \(.applicationName)", "Log the next feed in \(.applicationName)"],
                    shortTitle: "Log the next feed", systemImageName: "waterbottle.fill")
    }
}
