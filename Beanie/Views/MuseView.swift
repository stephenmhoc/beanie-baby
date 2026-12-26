import SwiftUI

/// Muse can't look into this app, so the phone sends it the log. Reading comes first, as that's what it's for.
struct MuseView: View {
    @Environment(\.openURL) private var openURL
    @State private var isCopied = false

    /// The example is from long ago, so that nothing is logged if Muse repeats it.
    nonisolated static let lesson = """
    Please remember this for good. I’ll send you updates of our baby’s log of feeds and diapers. They start with “Baby log”. \
    The newest one replaces all earlier ones. Don’t reply to an update. When I ask how the baby is doing, answer from the newest one and say what time it’s from, above all if that’s more than an hour ago.

    When I ask you to log a feed or a diaper, answer with one line for each, exactly like this, and nothing before or after it:
    Beanie log: 2020-01-01 14:10 formula 3 oz
    If it just happened, write now instead of the date and time. Otherwise use the date and the 24-hour time it happened, in my local time. After that comes one of: left <minutes> min, right <minutes> min, both sides <minutes> min, breast milk <amount> oz, formula <amount> oz, pee, poop, pee and poop. ml is fine too. \
    A short note can follow after “ - ”. If you don’t know how much or how long, ask me first. Never write a line like that for anything else.
    """

    var body: some View {
        List {
            section("1. Teach it once", footer: "Paste it into your chat with Muse. The steps below are for iOS 27.") {
                Button {
                    UIPasteboard.general.string = Self.lesson
                    isCopied = true
                } label: {
                    Label(isCopied ? "Copied" : "Copy the message for Muse", systemImage: isCopied ? "checkmark" : "doc.on.doc").bold()
                }
                .sensoryFeedback(.success, trigger: isCopied) { $1 }
            }
            section("2. Keep it up to date", footer: "A few seconds after you open Muse, it has the log, with what others logged. Each device needs its own. If nothing changed, that’s at most once an hour.") {
                newShortcut
                step(1, "Add “Get what’s new in the log”, from Beanie Baby.")
                step(2, "Add “If”, and make it: Log update, has any value.")
                step(3, "Add Muse’s “Send a message to…” and drag it inside the If. Its message is Log update.")
                step(4, "Tap Automation, then App. Choose Muse and Is Opened, and let it run without asking.")
                step(5, "If you also talk to Muse outside its app, add another one: Beanie Baby and Is Closed. That sends it when you’re done logging.")
            }
            section("3. Ask with the newest log", footer: "It asks for your question and sends it with the log. It’s good on the Action button.") {
                newShortcut
                step(1, "Add “Ask about the log”, from Beanie Baby. Leave the question empty.")
                step(2, "Add Muse’s “Send a message to…”. Its message is Question and log.")
            }
            section("4. Log by telling Muse", footer: "It can take a minute, and doesn’t work while Muse is open on the screen or its notifications hide their text. The app and Siri are quicker.") {
                newShortcut
                step(1, "Add “Log from Muse”, from Beanie Baby.")
                step(2, "Tap Automation, then Notification. Choose Muse, and only when the text contains “Beanie log:”. Let it run without asking.")
                step(3, "For the text in “Log from Muse”, choose the notification’s Body, which is its text.")
                step(4, "Add “Show Notification”, with What was logged. Then you see what it saved, or why it didn’t.")
            }
            section("What Meta gets") {
                Text("Feeds, diapers and their notes, and the baby’s age. Not the baby’s name, or who logged what. Nothing is sent until you set this up, and deleting the shortcuts and their automations stops it.")
                    .font(.subheadline).foregroundStyle(.quiet)
            }
        }
        .scrollContentBackground(.hidden)
        .background(.ground)
        .foregroundStyle(.ink)
        .navigationTitle("Muse")
        .toolbarTitleDisplayMode(.inline)
    }

    private var newShortcut: some View {
        Button { openURL(URL(string: "shortcuts://create-shortcut")!) } label: { Label("New shortcut", systemImage: "plus").bold() }
    }

    private func step(_ number: Int, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(number, format: .number).font(.subheadline.weight(.heavy)).foregroundStyle(.feedText)
            Text(text).font(.subheadline.weight(.medium))
        }
        .accessibilityElement(children: .combine)
    }

    private func section(_ title: String, footer: String? = nil, @ViewBuilder content: () -> some View) -> some View {
        Section {
            content().fontDesign(.rounded)
        } header: {
            Text(title).font(.title3.weight(.heavy)).fontDesign(.rounded).foregroundStyle(.ink).textCase(nil)
        } footer: {
            if let footer { Text(footer).fontDesign(.rounded) }
        }
        .listRowBackground(Color.card)
    }
}
