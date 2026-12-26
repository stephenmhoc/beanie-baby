import SwiftUI
import UIKit

/// Names, and who shares the log.
struct SettingsView: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var babyName = ""
    @State private var myName = ""
    @State private var people: [Store.Person] = []
    @State private var invite: Store.Invite?
    /// The invite on offer in the share sheet, until it has been sent.
    @State private var unsentID: String?
    @State private var isWorking = false
    @State private var problem: String?

    var body: some View {
        @Bindable var store = store
        NavigationStack {
            List {
                Section {
                    field("Baby’s name", text: $babyName, prompt: "Add a name")
                    field("You", text: $myName, prompt: "Your name")
                    LabeledContent("Hand fed in") {
                        Picker("Hand fed in", selection: $store.unit) {
                            ForEach(VolumeUnit.allCases, id: \.self) { Text($0.rawValue) }
                        }
                        .pickerStyle(.segmented)
                        .fixedSize()
                    }
                    .font(.body.bold())
                    .fontDesign(.rounded)
                }
                .listRowBackground(Color.card)
                Section {
                    if people.isEmpty {
                        LabeledContent(store.myName, value: "You")
                    }
                    ForEach(people) { person in
                        LabeledContent(person.name, value: person.status)
                            .swipeActions {
                                if person.canRemove, !isWorking { Button("Remove", role: .destructive) { remove(person) } }
                            }
                    }
                } header: {
                    Text("Who’s helping").font(.title3.weight(.heavy)).foregroundStyle(.ink).textCase(nil)
                }
                .font(.body.bold())
                .fontDesign(.rounded)
                .listRowBackground(Color.card)
            }
            .scrollContentBackground(.hidden)
            .background(.ground)
            .navigationTitle("Settings")
            .toolbarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
            .scrollDismissesKeyboard(.interactively)
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 14) {
                    Text(footnote)
                        .font(.callout.weight(.medium))
                        .foregroundStyle(problem == nil ? .quiet : .ink)
                        .multilineTextAlignment(.center)
                    if !store.isGuest {
                        Button(action: send) {
                            if isWorking { ProgressView().tint(.white) } else { Text("Send an invite link") }
                        }
                        .buttonStyle(BigButton())
                        .disabled(isWorking)
                    }
                }
                .padding(16)
            }
        }
        .fontDesign(.rounded)
        .foregroundStyle(.ink)
        .onAppear {
            babyName = store.babyName
            myName = store.myName
        }
        .onDisappear(perform: saveNames)
        .onChange(of: store.changes, initial: true) { people = store.people() }
        .sheet(item: $invite, onDismiss: withdrawUnsent) { invite in
            ShareSheet(invite: invite) { wasSent in
                if wasSent { unsentID = nil }
                self.invite = nil
            }
            .presentationDetents([.medium, .large])
        }
    }

    private func field(_ title: String, text: Binding<String>, prompt: String) -> some View {
        LabeledContent(title) {
            TextField(title, text: text, prompt: Text(prompt))
                .multilineTextAlignment(.trailing)
                .textInputAutocapitalization(.words)
                .autocorrectionDisabled()
                .submitLabel(.done)
                .onSubmit(saveNames)
        }
        .font(.body.bold())
        .fontDesign(.rounded)
        .frame(minHeight: 36)
    }

    private func saveNames() {
        store.rename(baby: babyName.trimmed)
        if !myName.trimmed.isEmpty { store.myName = myName.trimmed }
    }

    private var footnote: String {
        if let problem { return problem }
        return store.isGuest
            ? "Only the person who started this log can invite others."
            : "They tap your link and they’re in. It works with the Apple Account already on their iPhone. Each link is for one person."
    }

    private func send() {
        saveNames()
        isWorking = true
        problem = nil
        Task {
            do {
                let new = try await store.makeInvite()
                unsentID = new.id
                invite = new
            } catch {
                problem = Self.explain(error)
            }
            isWorking = false
        }
    }

    /// A link nobody was sent shouldn't stay open, however the share sheet was closed.
    private func withdrawUnsent() {
        guard let id = unsentID else { return people = store.people() }
        unsentID = nil
        Task {
            try? await store.remove(id)
            people = store.people()
        }
    }

    private static func explain(_ error: Error) -> String {
        (error as? Store.InviteError)?.errorDescription ?? "iCloud didn’t answer. Check your connection and try again."
    }

    private func remove(_ person: Store.Person) {
        isWorking = true
        Task {
            do { try await store.remove(person.id) } catch { problem = Self.explain(error) }
            isWorking = false
            people = store.people()
        }
    }
}

private struct ShareSheet: UIViewControllerRepresentable {
    let invite: Store.Invite
    let onFinish: @MainActor @Sendable (_ wasSent: Bool) -> Void

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let sheet = UIActivityViewController(activityItems: [invite.url], applicationActivities: nil)
        // Whichever app was picked may answer on any thread.
        sheet.completionWithItemsHandler = { @Sendable [onFinish] _, completed, _, _ in
            Task { @MainActor in onFinish(completed) }
        }
        return sheet
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
