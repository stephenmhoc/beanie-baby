import SwiftUI

/// The entry being added or changed.
struct Draft: Identifiable, Equatable {
    let id: UUID
    let isFeed: Bool
    let original: LogEntry?
    let unit: VolumeUnit
    var kind: Kind?
    /// As shown: minutes, or hand feeds in `unit`.
    var amount: Double
    /// Nil means now, whenever it's saved.
    var time: Date?

    static func newFeed(after log: Log, unit: VolumeUnit) -> Draft {
        let kind = log.nextFeed
        return Draft(id: UUID(), isFeed: true, original: nil, unit: unit, kind: kind, amount: kind.shown(log.lastAmount(kind, unit: unit), in: unit))
    }

    static func newDiaper() -> Draft {
        Draft(id: UUID(), isFeed: false, original: nil, unit: .oz, amount: 0)
    }

    func at(_ now: Date = .now) -> Date {
        // An untouched time stays exactly as it was, even from a phone whose clock runs ahead.
        if let time, time == original?.at { return time }
        return min(time ?? now, now)
    }

    /// Takes only the hour and minute, and means the last time the clock said that: at 12:10 AM, 11:50 PM was yesterday.
    mutating func setClock(_ picked: Date, now: Date = .now, calendar: Calendar = .current) {
        let clock = calendar.dateComponents([.hour, .minute], from: picked)
        // A little ahead is a slip of the wheel or another clock, and means now, not yesterday.
        let last = calendar.nextDate(after: now + 15 * 60 + 1, matching: clock, matchingPolicy: .nextTime, direction: .backward)
        time = last.flatMap { $0 > now ? nil : $0 }
    }

    /// To the next round amount, even from one logged in the other unit.
    mutating func step(up: Bool) {
        guard let step = kind?.step(unit) else { return }
        let steps = amount / step
        amount = max(step, (up ? (steps + 0.01).rounded(.down) + 1 : (steps - 0.01).rounded(.up) - 1) * step)
    }

    mutating func pick(_ picked: Kind, log: Log) {
        // "Hand fed" stands for whichever milk it was last time, until the other is picked.
        if picked == .handFed, kind?.isHandFed == true { return }
        let new: Kind = switch (kind, picked) {
        case (_, .handFed): log.nextMilk
        // Left and right each go on and off, as long as one stays on.
        case (.left, .right), (.right, .left): .bothSides
        case (.bothSides, .left): .right
        case (.bothSides, .right): .left
        default: picked
        }
        // Minutes and ounces don't convert, so changing between them starts from last time.
        if let kind, kind.isNursing != new.isNursing { amount = new.shown(log.lastAmount(new, unit: unit), in: unit) }
        kind = new
    }

    func entry(by name: String, now: Date = .now) -> LogEntry? {
        guard let kind else { return nil }
        return LogEntry(id: id, kind: kind, amount: kind.isFeed ? kind.stored(amount, in: unit) : 0, at: at(now), by: original?.by ?? name)
    }
}

extension Draft {
    init(editing entry: LogEntry, unit: VolumeUnit) {
        self.init(id: entry.id, isFeed: entry.kind.isFeed, original: entry, unit: unit, kind: entry.kind,
                  amount: entry.kind.shown(entry.amount, in: unit), time: entry.at)
    }
}

struct EntrySheet: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State var draft: Draft
    /// Close to the final height, so the sheet doesn't jump once it has been measured.
    @State private var height: CGFloat
    @State private var problem: String?

    init(draft: Draft) {
        _draft = State(initialValue: draft)
        _height = State(initialValue: draft.isFeed ? 460 : 290)
    }

    private var isEditing: Bool { draft.original != nil }

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                header
                if draft.isFeed {
                    kinds([.left, .right, .handFed], height: 88)
                    if draft.kind?.isHandFed == true { milks }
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
                if let problem { Text(problem).font(.callout.bold()).foregroundStyle(.red) }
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
                let isOn = draft.kind == kind || (kind == .handFed && draft.kind?.isHandFed == true) || (kind.isNursing && draft.kind == .bothSides)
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

    private var milks: some View {
        HStack(spacing: 8) {
            ForEach(Kind.milks, id: \.self) { milk in
                Button(milk.name) { draft.pick(milk, log: store.log) }
                    .buttonStyle(Chip(isOn: draft.kind == milk))
                    .accessibilityAddTraits(draft.kind == milk ? .isSelected : [])
            }
        }
        .font(.body.weight(.heavy))
    }

    @ViewBuilder private var amount: some View {
        if let kind = draft.kind {
            let step = kind.step(draft.unit)
            VStack(spacing: 8) {
                HStack {
                    Button { draft.step(up: false) } label: { Image(systemName: "minus") }
                        .buttonStyle(Chip(height: 52, radius: 20)).frame(width: 64)
                        .disabled(draft.amount <= step)
                        .accessibilityLabel("Less")
                    Text(draft.amount > 0 ? kind.text(draft.amount, in: draft.unit) : "–")
                        .accessibilityLabel(draft.amount > 0 ? kind.text(draft.amount, in: draft.unit) : "No amount")
                        .font(.title.weight(.heavy))
                        .contentTransition(.numericText())
                        .frame(maxWidth: .infinity)
                    Button { draft.step(up: true) } label: { Image(systemName: "plus") }
                        .buttonStyle(Chip(height: 52, radius: 20)).frame(width: 64)
                        .accessibilityLabel("More")
                }
                .font(.title3.bold())
                .buttonRepeatBehavior(.enabled)
                HStack(spacing: 6) {
                    ForEach(kind.quickAmounts(draft.unit), id: \.self) { value in
                        Button(value.formatted()) { draft.amount = value }
                            .buttonStyle(Chip(isOn: draft.amount == value))
                            .accessibilityLabel(kind.text(value, in: draft.unit))
                    }
                }
                .font(.body.weight(.heavy))
            }
        }
    }

    /// One control: it says now until the time is tapped and changed.
    private var time: some View {
        Group {
            if isEditing {
                DatePicker(selection: Binding { draft.at() } set: { draft.time = $0 }, in: ...max(.now, draft.at())) {
                    Text("Time").foregroundStyle(.quiet)
                }
            } else {
                DatePicker(selection: Binding { draft.at() } set: { draft.setClock($0) }, displayedComponents: .hourAndMinute) {
                    Text(when).foregroundStyle(draft.time == nil || isYesterday ? .ink : .quiet)
                }
            }
        }
        .font(.body.weight(.heavy))
        .padding(.horizontal, 16)
        .frame(minHeight: 56)
        .background(.well, in: .rect(cornerRadius: 20))
    }

    private var isYesterday: Bool { !isEditing && Calendar.current.isDateInYesterday(draft.at()) }

    private var when: String {
        if draft.time == nil { return "Now" }
        return isYesterday ? "Yesterday" : draft.at().ago(from: .now)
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
        if isEditing ? store.update(entry, from: draft.original) : store.add(entry) { return dismiss() }
        // Still open, so nothing typed is lost. An alert couldn't appear over this sheet.
        problem = store.problem
        store.problem = nil
    }
}
