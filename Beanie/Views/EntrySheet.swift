import SwiftUI

/// The entry being added or changed.
struct Draft: Identifiable, Equatable {
    let id: UUID
    let isFeed: Bool
    let original: LogEntry?
    var kind: Kind?
    var amount: Double
    /// Minutes before the moment of saving, while one of the "ago" choices is picked.
    var minutesAgo: Int?
    /// The exact time, once it has been set by hand.
    var time: Date

    static func newFeed(after log: Log) -> Draft {
        let side = log.nextSide
        return Draft(id: UUID(), isFeed: true, original: nil, kind: side, amount: log.lastAmount(side), minutesAgo: 0, time: .now)
    }

    static func newDiaper() -> Draft {
        Draft(id: UUID(), isFeed: false, original: nil, kind: nil, amount: 0, minutesAgo: 0, time: .now)
    }

    func at(_ now: Date = .now) -> Date {
        minutesAgo.map { now - Double($0) * 60 } ?? min(time, now)
    }

    mutating func shift(minutes: Double, now: Date = .now) {
        time = min(at(now) + minutes * 60, now)
        minutesAgo = nil
    }

    mutating func pick(_ new: Kind, log: Log) {
        // Minutes and ounces don't convert, so changing between them starts from last time.
        if let kind, kind.isNursing != new.isNursing { amount = log.lastAmount(new) }
        kind = new
    }

    func entry(by name: String, now: Date = .now) -> LogEntry? {
        guard let kind else { return nil }
        return LogEntry(id: id, kind: kind, amount: kind.isFeed ? amount : 0, at: at(now), by: original?.by ?? name)
    }
}

extension Draft {
    init(editing entry: LogEntry) {
        self.init(id: entry.id, isFeed: entry.kind.isFeed, original: entry, kind: entry.kind, amount: entry.amount, minutesAgo: nil, time: entry.at)
    }
}

struct EntrySheet: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State var draft: Draft
    /// Close to the final height, so the sheet doesn't jump once it has been measured.
    @State private var height: CGFloat

    init(draft: Draft) {
        _draft = State(initialValue: draft)
        _height = State(initialValue: draft.isFeed ? 500 : 340)
    }

    private var isEditing: Bool { draft.original != nil }

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                header
                if draft.isFeed {
                    kinds(Kind.feeds, height: 88)
                    amount
                    time
                    saveButton
                } else if isEditing {
                    kinds(Kind.diapers, height: 88)
                    time
                    saveButton
                } else {
                    time
                    diaperButtons
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 18)
            .padding(.bottom, 8)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .fontDesign(.rounded)
        .foregroundStyle(.ink)
        .presentationDetents([.height(height)])
        .presentationBackground(.card)
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text(isEditing ? (draft.isFeed ? "Edit feed" : "Edit diaper") : (draft.isFeed ? "Feed" : "Diaper"))
                .font(.title.weight(.heavy))
                .accessibilityAddTraits(.isHeader)
            Spacer()
            if isEditing {
                Button("Delete", role: .destructive) {
                    store.delete(draft.id)
                    dismiss()
                }
                .font(.callout.bold())
                .foregroundStyle(.red)
                .padding(.horizontal, 16)
                .frame(minHeight: 44)
                .background(.well, in: .capsule)
            }
            Button("Close", systemImage: "xmark") { dismiss() }
                .labelStyle(.iconOnly)
                .font(.callout.bold())
                .frame(width: 44, height: 44)
                .background(.well, in: .circle)
        }
    }

    private func kinds(_ kinds: [Kind], height: CGFloat) -> some View {
        HStack(spacing: 8) {
            ForEach(kinds, id: \.self) { kind in
                let isOn = draft.kind == kind
                Button { draft.pick(kind, log: store.log) } label: {
                    VStack(spacing: 4) {
                        KindIcon(kind: kind, size: 30)
                        Text(kind.name).font(.body.weight(.heavy))
                    }
                }
                .buttonStyle(Chip(isOn: isOn, onFill: draft.isFeed ? .feed : .diaper, onInk: draft.isFeed ? .white : .onDiaper, height: height, radius: 24))
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
        .sensoryFeedback(.selection, trigger: draft.kind)
    }

    @ViewBuilder private var amount: some View {
        if let kind = draft.kind {
            VStack(spacing: 8) {
                HStack {
                    Button { draft.amount = max(kind.step, draft.amount - kind.step) } label: { Image(systemName: "minus") }
                        .buttonStyle(Chip(height: 52, radius: 20)).frame(width: 64)
                        .disabled(draft.amount <= kind.step)
                        .accessibilityLabel("Less")
                    Text(kind.amountText(draft.amount))
                        .font(.title.weight(.heavy))
                        .contentTransition(.numericText())
                        .frame(maxWidth: .infinity)
                    Button { draft.amount += kind.step } label: { Image(systemName: "plus") }
                        .buttonStyle(Chip(height: 52, radius: 20)).frame(width: 64)
                        .accessibilityLabel("More")
                }
                .font(.title3.bold())
                .buttonRepeatBehavior(.enabled)
                HStack(spacing: 6) {
                    ForEach(kind.quickAmounts, id: \.self) { value in
                        Button(value.formatted()) { draft.amount = value }
                            .buttonStyle(Chip(isOn: draft.amount == value))
                            .accessibilityLabel(kind.amountText(value))
                    }
                }
                .font(.body.weight(.heavy))
            }
        }
    }

    private var time: some View {
        VStack(spacing: 8) {
            HStack {
                Button("−5") { draft.shift(minutes: -5) }
                    .buttonStyle(Chip(height: 52, radius: 20)).frame(width: 60)
                    .accessibilityLabel("5 minutes earlier")
                DatePicker("When", selection: Binding { draft.at() } set: { draft.time = $0; draft.minutesAgo = nil }, in: ...Date.now)
                    .labelsHidden()
                    .frame(maxWidth: .infinity)
                Button("+5") { draft.shift(minutes: 5) }
                    .buttonStyle(Chip(height: 52, radius: 20)).frame(width: 60)
                    .disabled(draft.at() >= .now - 1)
                    .accessibilityLabel("5 minutes later")
            }
            .font(.body.weight(.heavy))
            .buttonRepeatBehavior(.enabled)
            if !isEditing {
                HStack(spacing: 6) {
                    ForEach([(0, "Now"), (15, "15m ago"), (30, "30m ago"), (60, "1h ago")], id: \.0) { minutes, label in
                        Button(label) { draft.minutesAgo = minutes }
                            .buttonStyle(Chip(isOn: draft.minutesAgo == minutes, onFill: .ink, onInk: .card))
                            .accessibilityAddTraits(draft.minutesAgo == minutes ? .isSelected : [])
                    }
                }
                .font(.subheadline.weight(.heavy))
            }
        }
    }

    private var saveButton: some View {
        Button("Save", action: save)
            .buttonStyle(BigButton(fill: draft.isFeed ? .feed : .diaper, ink: draft.isFeed ? .white : .onDiaper))
    }

    /// A new diaper needs only one more tap: what it was.
    private var diaperButtons: some View {
        HStack(spacing: 8) {
            ForEach(Kind.diapers, id: \.self) { kind in
                Button {
                    draft.kind = kind
                    save()
                } label: {
                    VStack(spacing: 6) {
                        KindIcon(kind: kind, size: 40)
                        Text(kind.name).font(.title3.weight(.heavy))
                    }
                }
                .buttonStyle(Chip(isOn: true, onFill: .diaper, onInk: .onDiaper, height: 112, radius: 26))
                .accessibilityHint("Saves")
            }
        }
    }

    private func save() {
        guard let entry = draft.entry(by: store.myName) else { return }
        if isEditing { store.update(entry) } else { store.add(entry) }
        dismiss()
    }
}
