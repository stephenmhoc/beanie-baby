import SwiftUI

/// Assistants can't look into this app, so the phone sends them the log. One example for now, as someone here really uses it.
struct AgentsView: View {
    @Environment(\.openURL) private var openURL

    var body: some View {
        List {
            Section {
                Text("Email your Muse the log every morning, then ask it anything about the last few days.")
                    .font(.body.weight(.medium))
                    .listRowSeparator(.hidden)
                ShortcutPicture()
                    .listRowSeparator(.hidden)
                step(1, "Ask your Muse to set up an email address for itself, if it has none yet.")
                step(2, "In a new shortcut, add “Get what’s new in the log”, from Beanie Baby. Choose how many days.")
                step(3, "Add “Send Email”, from Mail. Send Log update, with any subject, to your Muse’s address.")
                step(4, "Tap the arrow in Send Email and turn off Show Compose Sheet. Then it sends by itself.")
                step(5, "Tap Automation, then Time of Day. Choose 8:00 AM, every day, and let it run without asking. If it asks for a shortcut, pick this one.")
                Button { openURL(URL(string: "shortcuts://create-shortcut")!) } label: { Label("New shortcut", systemImage: "plus").bold() }
                    .accessibilityHint("Opens the Shortcuts app")
            } header: {
                Text("Muse").font(.title3.weight(.heavy)).foregroundStyle(.ink).textCase(nil)
            } footer: {
                Text("These steps are for iOS 27. The email goes from your Mail account to Meta, with feeds, diapers, their notes and the baby’s age. It leaves out the baby’s name and who logged what, unless a note says so. Deleting the shortcut and its automation stops it.")
                    .fontDesign(.rounded)
            }
            .fontDesign(.rounded)
            .listRowBackground(Color.card)
        }
        .scrollContentBackground(.hidden)
        .background(.ground)
        .foregroundStyle(.ink)
        .navigationTitle("AI Agent Integrations")
        .toolbarTitleDisplayMode(.inline)
    }

    private func step(_ number: Int, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(number, format: .number).font(.subheadline.weight(.heavy)).foregroundStyle(.feedText)
            Text(text).font(.subheadline.weight(.medium))
        }
        .accessibilityElement(children: .combine)
    }
}

/// What the finished shortcut looks like in Shortcuts.
private struct ShortcutPicture: View {
    var body: some View {
        VStack(spacing: 0) {
            block { icon("clock.fill", .orange); word("At"); value("8:00 AM") }
            Color.clear.frame(height: 10)
            block {
                Image(.mascot).resizable().scaledToFit().frame(width: 26, height: 26).padding(.vertical, 2)
                ForEach(["Get", "what’s", "new", "in", "the log", "from", "the last"], id: \.self) { word($0) }
                value("3")
                word("days")
            }
            Rectangle().fill(.quiet.opacity(0.4)).frame(width: 2, height: 10)
            block {
                icon("envelope.fill", .blue)
                word("Send")
                value("Log update")
                word("with")
                value("Beanie Baby Daily Log")
                word("to")
                value("your-muse@muse.ai")
            }
        }
        .padding(12)
        .background(.ground, in: .rect(cornerRadius: 24, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("The finished shortcut: at 8:00 AM, get what’s new in the log from the last 3 days, then send Log update with the subject Beanie Baby Daily Log to your Muse’s email address, such as your-muse@muse.ai.")
    }

    private func block(@ViewBuilder content: () -> some View) -> some View {
        Flow(spacing: 6) { content() }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(.card, in: .rect(cornerRadius: 20, style: .continuous))
    }

    private func icon(_ name: String, _ color: Color) -> some View {
        Image(systemName: name).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white).frame(width: 26, height: 26).background(color, in: .rect(cornerRadius: 7, style: .continuous)).padding(.vertical, 2)
    }

    private func word(_ text: String) -> some View { Text(text).font(.subheadline.weight(.semibold)).padding(.vertical, 5) }

    private func value(_ text: String) -> some View {
        Text(text).font(.subheadline.weight(.semibold)).foregroundStyle(.feedText)
            .padding(.horizontal, 8).padding(.vertical, 5).background(.feedTint, in: .rect(cornerRadius: 9, style: .continuous))
    }
}
