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
    @State private var exported: ExportedFile?
    @State private var asksToRemove = false
    /// The baby's name when this opened, so an unedited field can't undo someone else's change.
    @State private var loadedName = ""
    @State private var loadedMyName = ""
    @State private var born: Date?
    @State private var loadedBorn: Date?
    @State private var isWorking = false
    @State private var problem: String?
    @State private var syncProblem: String?

    var body: some View {
        @Bindable var store = store
        NavigationStack {
            List {
                Section {
                    field("Baby’s name", text: $babyName, prompt: "Add a name")
                    birthday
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
                } footer: {
                    Text(footnote).fontWeight(.medium)
                }
                .font(.body.bold())
                .fontDesign(.rounded)
                .listRowBackground(Color.card)
                Section {
                    // It shows the baby's age, which may only just have been filled in.
                    NavigationLink("Feeding guide") { FeedingGuide().onAppear(perform: saveNames) }
                        .font(.body.bold())
                        .fontDesign(.rounded)
                } footer: {
                    if store.born == nil, born == nil { Text("Add when your baby was born, and the guide and the amounts you’re offered follow your baby’s age.").fontWeight(.medium) }
                }
                .listRowBackground(Color.card)
                Section {
                    LabeledContent("Appearance") {
                        Picker("Appearance", selection: $store.look) {
                            ForEach(Look.allCases, id: \.self) { Text($0.name) }
                        }
                        .pickerStyle(.segmented)
                        .fixedSize()
                    }
                    .font(.body.bold())
                    .fontDesign(.rounded)
                } footer: {
                    Text("Simple leaves the baby, the knitting and the puffy buttons out of Feed and Diaper. It only changes things for you.").fontWeight(.medium)
                }
                .listRowBackground(Color.card)
                Section {
                    NavigationLink("Import from Notes") { ImportView { dismiss() } }
                        .font(.body.bold())
                        .fontDesign(.rounded)
                    if !store.isGuest {
                        Button(action: export) {
                            HStack {
                                Text("Export all data").foregroundStyle(store.hasSomethingToExport ? .ink : .quiet)
                                Spacer()
                                Image(systemName: "square.and.arrow.up").foregroundStyle(.quiet).accessibilityHidden(true)
                            }
                        }
                        .font(.body.bold())
                        .fontDesign(.rounded)
                        // An invite on its way couldn't open over this one's share sheet, and would be lost.
                        .disabled(!store.hasSomethingToExport || isWorking)
                    }
                } footer: {
                    if !store.isGuest { Text("Export makes a CSV file of everything in the log, for Numbers, Excel or Google Sheets.").fontWeight(.medium) }
                }
                .listRowBackground(Color.card)
                Section {
                    Button(action: sync) {
                        HStack {
                            Text("Sync now").bold().foregroundStyle(.ink)
                            Spacer()
                            if store.isSyncing {
                                ProgressView()
                            } else {
                                TimelineView(.everyMinute) { timeline in
                                    Text(store.lastSynced.map { "Synced \($0.ago(from: max(timeline.date, .now)))" } ?? "Not synced yet").foregroundStyle(.quiet)
                                }
                            }
                        }
                    }
                    .disabled(store.isSyncing || isWorking)
                    NavigationLink("Siri") { SiriView() }.bold()
                    NavigationLink("AI Agent Integrations") { AgentsView() }.bold()
                } footer: {
                    if let syncProblem { Text(syncProblem) }
                }
                .fontDesign(.rounded)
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
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button("Done") { dismiss() } }
            }
            .scrollDismissesKeyboard(.interactively)
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 14) {
                    if let problem {
                        Text(problem).font(.callout.weight(.medium)).multilineTextAlignment(.center)
                    }
                    if !store.isGuest {
                        Button(action: send) {
                            if isWorking { ProgressView().tint(.white) } else { Text("Send an invite link") }
                        }
                        .buttonStyle(BigButton())
                        .disabled(isWorking || store.isSyncing)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(.ground)
            }
        }
        .fontDesign(.rounded)
        .foregroundStyle(.ink)
        .onAppear {
            babyName = store.babyName
            loadedName = store.babyName
            born = store.born
            loadedBorn = store.born
            myName = store.myName
            loadedMyName = store.myName
        }
        .onDisappear(perform: saveNames)
        .onChange(of: store.lastSynced) { if store.syncWarning == nil, !store.isSending { syncProblem = nil } }
        .onChange(of: store.changes, initial: true) { people = store.people() }
        // Closing this never withdraws the link: apps don't reliably say whether it was sent, and
        // withdrawing one that was would lock that person out. Unused ones are listed, to swipe away.
        .sheet(item: $invite, onDismiss: { people = store.people() }) { invite in
            ShareSheet(item: InviteCard(invite: invite)) { self.invite = nil }
            .presentationDetents([.medium, .large])
        }
        .sheet(item: $exported) { file in
            ShareSheet(item: file.url) { exported = nil }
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

    @ViewBuilder private var birthday: some View {
        LabeledContent("Born") {
            if born != nil {
                HStack(spacing: 8) {
                    // Not in the future, except for one from another time zone or without a time.
                    DatePicker("Born", selection: Binding { born ?? .now } set: { born = $0 }, in: ...max(.now, born ?? .now)).labelsHidden()
                    Button("Clear", systemImage: "xmark.circle.fill") { born = nil }
                        .labelStyle(.iconOnly).foregroundStyle(.quiet).frame(width: 36, height: 44)
                }
                .buttonStyle(.borderless)
            } else {
                Button("Add a date") { born = .now }
            }
        }
        .font(.body.bold())
        .fontDesign(.rounded)
        .frame(minHeight: 36)
    }

    private func saveNames() {
        if born != loadedBorn {
            store.setBorn(born)
            (born, loadedBorn) = (store.born, store.born)
        }
        if babyName.trimmed != loadedName {
            store.rename(baby: babyName.trimmed)
            loadedName = babyName.trimmed
        }
        if !myName.trimmed.isEmpty, myName.trimmed != loadedMyName {
            store.myName = myName.trimmed
            loadedMyName = myName.trimmed
        }
    }

    private var footnote: String {
        store.isGuest
            ? "Only the person who started this log can invite others."
            : "They tap your link and they’re in. Each link is for one person."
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

    private func export() {
        // A name or birth date that was only just filled in belongs in it too.
        saveNames()
        problem = nil
        do { exported = ExportedFile(url: try store.export()) } catch { problem = "The file couldn’t be made. Please try again." }
    }

    private func sync() {
        saveNames()
        syncProblem = nil
        Task {
            if await !store.syncNow() {
                syncProblem = store.syncWarning ?? (store.isSending
                    ? "Saved on this \(Store.device), but not everything has reached iCloud yet. It keeps trying by itself."
                    : "iCloud hasn’t answered yet. Everything is saved on this \(Store.device) and keeps trying by itself.")
            }
        }
    }

    private static func explain(_ error: Error) -> String {
        (error as? Store.InviteError)?.errorDescription ?? "iCloud didn’t answer. Check your connection and try again."
    }

    private func removeLog() {
        // Whatever is in the field belongs to the log that's going.
        babyName = loadedName
        born = loadedBorn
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

private struct ExportedFile: Identifiable {
    let url: URL
    var id: URL { url }
}

private struct ShareSheet: UIViewControllerRepresentable {
    let item: Any
    let onFinish: @MainActor @Sendable () -> Void

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let sheet = UIActivityViewController(activityItems: [item], applicationActivities: nil)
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
