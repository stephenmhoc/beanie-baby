import SwiftUI
import LinkPresentation
import UIKit

/// Names, and who shares the log.
struct SettingsView: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var babyName = ""
    @State private var myName = ""
    @State private var people: [Store.Person] = []
    @State private var invite: Store.Invite?
    @State private var asksToRemove = false
    /// The baby's name when this opened, so an unedited field can't undo someone else's change.
    @State private var loadedName = ""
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
                Section {
                    NavigationLink("Import from Notes") { ImportView { dismiss() } }
                        .font(.body.bold())
                        .fontDesign(.rounded)
                }
                .listRowBackground(Color.card)
                // Only for a stray second log. The one log people rely on has no such button.
                if store.babies.count > 1 {
                    Button("Remove \(store.logTitle)", role: .destructive) { asksToRemove = true }
                        .disabled(isWorking)
                        .fontDesign(.rounded)
                        .listRowBackground(Color.card)
                        .confirmationDialog("Remove \(store.logTitle)?", isPresented: $asksToRemove, titleVisibility: .visible) {
                            Button("Remove", role: .destructive, action: removeLog)
                        } message: {
                            Text(store.isGuest
                                ? "It stays with everyone else. You’d need a new invite to see it again."
                                : "This deletes all \(store.log.entries.count) of its entries, for everyone it’s shared with. It can’t be undone.")
                        }
                }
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
            loadedName = store.babyName
            myName = store.myName
        }
        .onDisappear(perform: saveNames)
        .onChange(of: store.changes, initial: true) { people = store.people() }
        // Closing this never withdraws the link: apps don't reliably say whether it was sent, and
        // withdrawing one that was would lock that person out. Unused ones are listed, to swipe away.
        .sheet(item: $invite, onDismiss: { people = store.people() }) { invite in
            ShareSheet(invite: invite) { self.invite = nil }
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
        if babyName.trimmed != loadedName {
            store.rename(baby: babyName.trimmed)
            loadedName = babyName.trimmed
        }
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
                invite = try await store.makeInvite()
            } catch {
                problem = Self.explain(error)
            }
            isWorking = false
        }
    }

    private static func explain(_ error: Error) -> String {
        (error as? Store.InviteError)?.errorDescription ?? "iCloud didn’t answer. Check your connection and try again."
    }

    private func removeLog() {
        // Whatever is in the field belongs to the log that's going.
        babyName = loadedName
        isWorking = true
        Task {
            defer { isWorking = false }
            do {
                try await store.removeLog()
                dismiss()
            } catch { problem = Self.explain(error) }
        }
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
    let onFinish: @MainActor @Sendable () -> Void

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let sheet = UIActivityViewController(activityItems: [InviteCard(invite: invite)], applicationActivities: nil)
        // Whichever app was picked may answer on any thread.
        sheet.completionWithItemsHandler = { @Sendable [onFinish] _, _, _, _ in
            Task { @MainActor in onFinish() }
        }
        return sheet
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

/// The link with a face: what the share sheet and Messages show instead of a bare address.
private final class InviteCard: NSObject, UIActivityItemSource {
    let invite: Store.Invite

    init(invite: Store.Invite) { self.invite = invite }

    func activityViewControllerPlaceholderItem(_ controller: UIActivityViewController) -> Any { invite.url }

    func activityViewController(_ controller: UIActivityViewController, itemForActivityType type: UIActivity.ActivityType?) -> Any? { invite.url }

    func activityViewController(_ controller: UIActivityViewController, subjectForActivityType type: UIActivity.ActivityType?) -> String { "Join \(invite.title)" }

    func activityViewControllerLinkMetadata(_ controller: UIActivityViewController) -> LPLinkMetadata? {
        let card = LPLinkMetadata()
        card.originalURL = invite.url
        card.url = invite.url
        card.title = "Join \(invite.title)"
        let picture = UIImage(resource: .invite)
        card.iconProvider = NSItemProvider(object: picture)
        card.imageProvider = NSItemProvider(object: picture)
        return card
    }
}
