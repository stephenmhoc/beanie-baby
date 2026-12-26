import AppIntents
import SwiftUI

/// What to say. Nobody finds voice commands by themselves.
struct SiriView: View {
    private let logging = ["Log pee in Beanie", "Log formula in Beanie", "Log left side in Beanie", "Log the next feed in Beanie"]
    private let asking = ["When was the last feed in Beanie?", "When was the last diaper in Beanie?", "How is today going in Beanie?"]

    var body: some View {
        List {
            Section("Log") { phrases(logging) }
            Section("Ask") { phrases(asking) }
            Section {
                ShortcutsLink().frame(maxWidth: .infinity)
            } footer: {
                Text("Nothing to set up. In Shortcuts you can also put any of these on the Action button.")
            }
            .listRowBackground(Color.clear)
        }
        .fontDesign(.rounded)
        .scrollContentBackground(.hidden)
        .background(.ground)
        .navigationTitle("Hey Siri…")
        .toolbarTitleDisplayMode(.inline)
    }

    private func phrases(_ phrases: [String]) -> some View {
        ForEach(phrases, id: \.self) { Text("“\($0)”").bold().fontDesign(.rounded) }.listRowBackground(Color.card)
    }
}
