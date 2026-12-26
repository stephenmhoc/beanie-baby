import SwiftUI

/// Paste a note, see what was found in it, then import. Nothing is saved before the last button.
struct ImportView: View {
    @Environment(Store.self) private var store
    let onDone: () -> Void
    @State private var note = ""
    @State private var reading: NoteReader?
    @State private var picked: Set<UUID> = []
    /// What a plain "hand fed" in the note was. Stays "hand fed" until someone says.
    @State private var milk = Kind.handFed
    @State private var problem: String?

    var body: some View {
        Group {
            if let reading { review(reading) } else { paste }
        }
        .fontDesign(.rounded)
        .foregroundStyle(.ink)
        .background(.ground)
        .navigationTitle(reading == nil ? "Import from Notes" : "Check these")
        .toolbarTitleDisplayMode(.inline)
        .toolbar {
            if reading != nil {
                ToolbarItem(placement: .primaryAction) { Button("Edit note") { reading = nil } }
            }
        }
    }

    private var paste: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("In Notes, select everything and copy it. Then paste it here.").font(.body.weight(.medium))
            PasteButton(payloadType: String.self) { strings in
                let text = strings.joined(separator: "\n")
                Task { @MainActor in
                    note = text
                    if !text.trimmed.isEmpty { read() }
                }
            }
            .buttonBorderShape(.capsule)
            TextEditor(text: $note)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .scrollContentBackground(.hidden)
                .padding(12)
                .background(.card, in: .rect(cornerRadius: 22))
                .accessibilityLabel("Note")
        }
        .padding(16)
        .safeAreaInset(edge: .bottom) {
            Button("Read it", action: read)
                .buttonStyle(BigButton())
                .disabled(note.trimmed.isEmpty)
                .padding(16)
        }
    }

    private func review(_ reading: NoteReader) -> some View {
        List {
            if reading.found.contains(where: { $0.entry.kind == .handFed }) {
                Section {
                    Picker("Hand fed was", selection: $milk) {
                        ForEach(Kind.milks, id: \.self) { Text($0.name) }
                        Text("Not sure").tag(Kind.handFed)
                    }
                    .pickerStyle(.segmented)
                } header: { Text("What was hand fed?") }
            }
            ForEach(Dictionary(grouping: reading.found) { Calendar.current.startOfDay(for: $0.entry.at) }.sorted { $0.key < $1.key }, id: \.key) { day, found in
                Section(day.formatted(.dateTime.weekday(.wide).month().day())) {
                    ForEach(found) { row($0) }
                }
            }
            if !reading.leftOut.isEmpty {
                Section {
                    ForEach(Array(reading.leftOut.enumerated()), id: \.offset) { Text($1).foregroundStyle(.quiet) }
                } header: { Text("Left out") } footer: { Text("If one of these should be an entry, tap Edit note and reword it, like “2:15pm: pee”.") }
            }
        }
        .listRowBackground(Color.card)
        .scrollContentBackground(.hidden)
        .safeAreaInset(edge: .bottom) {
            if let problem { Text(problem).font(.callout.bold()).foregroundStyle(.red).padding(.horizontal, 16) }
        }
        .safeAreaInset(edge: .bottom) {
            Button(picked.count == 1 ? "Import 1 entry" : "Import \(picked.count) entries") {
                if store.add(imported: reading.found.filter { picked.contains($0.id) }.map { named($0.entry) }) { return onDone() }
                // An alert couldn't appear over this sheet.
                problem = store.problem
                store.problem = nil
            }
            .buttonStyle(BigButton())
            .disabled(picked.isEmpty)
            .padding(16)
        }
    }

    private func row(_ found: NoteReader.Found) -> some View {
        let isOn = picked.contains(found.id)
        let entry = named(found.entry)
        return Button { picked.formSymmetricDifference([found.id]) } label: {
            HStack(spacing: 12) {
                Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                    .font(.title2).foregroundStyle(isOn ? .feed : .quiet)
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text("\(Text(entry.kind.name).bold())  \(entry.amountText(in: store.unit))")
                        Spacer()
                        Text(entry.at, format: .dateTime.hour().minute()).font(.callout.bold())
                    }
                    Text(found.source).font(.footnote).foregroundStyle(.quiet).lineLimit(2)
                    if let remark = remark(on: found) { Text(remark).font(.footnote.bold()).foregroundStyle(.diaperText) }
                }
            }
            .opacity(isOn ? 1 : 0.6)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private func named(_ entry: LogEntry) -> LogEntry {
        var entry = entry
        if entry.kind == .handFed { entry.kind = milk }
        return entry
    }

    private func remark(on found: NoteReader.Found) -> String? {
        if store.log.hasLike(found.entry) { return "Already in the log" }
        return found.isAttempt ? "An attempt, so not counted" : found.doubt
    }

    private func read() {
        let new = NoteReader(note)
        reading = new
        picked = Set(new.found.filter { !$0.isAttempt && $0.entry.at <= .now && !store.log.hasLike($0.entry) }.map(\.id))
    }
}
