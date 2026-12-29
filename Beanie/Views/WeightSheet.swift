import SwiftUI

/// The weighing being added or changed.
struct WeightDraft: Identifiable, Equatable {
    var id = UUID()
    var original: Weight?
    /// For the birth weight: when that was.
    var born: Date?
    /// Where the wheels start: at the last weight. Decided here, so one that arrives meanwhile doesn't move them.
    /// Nil if there's nothing to go by, and then they have to be turned before it can be saved.
    var start: Double?
}

extension View {
    func weightSheet(_ draft: Binding<WeightDraft?>) -> some View {
        fullScreenCover(item: draft) { WeightSheet(draft: $0).presentationBackground(.clear) }
    }
}

/// Two wheels that start at the last weight, then Save.
struct WeightSheet: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    let draft: WeightDraft
    @State private var ounces: Int?
    /// Nil is now, however long the sheet is left open.
    @State private var time: Date?
    @State private var isOpen = true
    @State private var isSaved = false
    @State private var problem: String?

    init(draft: WeightDraft) {
        self.draft = draft
        _time = State(initialValue: draft.original?.at ?? draft.born)
    }

    private var isEditing: Bool { draft.original != nil }

    /// Around what most babies weigh at birth, if there's nothing to go by.
    private var shown: Int { ounces ?? Int((draft.original?.ounces ?? draft.start ?? 120).rounded()) }
    private var isSet: Bool { ounces != nil || isEditing || draft.start != nil }
    private var given: Date? { draft.original?.at ?? draft.born }
    private var isChanged: Bool { ounces != nil || time != given }
    /// Never later than now, unless that's what it was: the clock of the other phone may be ahead.
    private var at: Date { time.map { $0 == given ? $0 : min($0, .now) } ?? .now }

    private var weight: Weight { Weight(id: draft.id, ounces: Double(shown), at: at, by: draft.original?.by ?? store.myName, isBirth: isBirth) }

    /// Only when its date changes is that looked at again.
    private var isBirth: Bool {
        if let original = draft.original, original.at == at { return original.isBirth }
        guard let born = store.born, Calendar.current.isDate(at, inSameDayAs: born) else { return false }
        return store.weights.filter { $0.id != draft.id }.atBirth(born) == nil
    }

    var body: some View {
        Blanket(hem: .hemWeight, rib: .weight, isOpen: $isOpen, isHeld: isChanged) { dismiss() } header: {
            HStack {
                Text(isEditing ? "Edit weight" : draft.born == nil ? "Weight" : "Birth weight")
                    .font(.title.weight(.heavy))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button("Close", systemImage: "xmark") { isOpen = false }
                    .labelStyle(.iconOnly)
                    .font(.callout.weight(.heavy))
                    .frame(width: 44, height: 44)
                    .contentShape(.circle)
                    .glassEffect(.regular.interactive(), in: .circle)
            }
        } content: {
            when
            wheels
            Text(change)
                .accessibilityHidden(change == " ")
                .font(.callout.weight(.bold))
                .foregroundStyle(.quiet)
                .contentTransition(.numericText())
                .animation(.snappy(duration: 0.2), value: change)
            if let problem { Text(problem).font(.callout.bold()).foregroundStyle(.red) }
        } footer: {
            HStack(spacing: 10) {
                if isEditing {
                    Button("Delete", systemImage: "trash", role: .destructive, action: delete)
                        .labelStyle(.iconOnly)
                        .buttonStyle(.plain)
                        .font(.title3.weight(.bold))
                        .foregroundStyle(.red)
                        .frame(width: 64, height: 64)
                        .contentShape(.circle)
                        .glassEffect(.regular.interactive(), in: .circle)
                }
                Button("Save", action: save)
                    .font(.title2.weight(.heavy))
                    .buttonStyle(Pillow(tone: .weight, isOn: true, height: 68))
                    .disabled(!isSet)
                    // Faded over glass, it would take on whatever is behind.
                    .background(isSet ? .clear : .ground, in: .rect(cornerRadius: 26, style: .continuous))
            }
        }
        .fontDesign(.rounded)
        .foregroundStyle(.ink)
        .tint(.weightText)
        // A feed asked for by a widget or Siri waits for this one.
        .onAppear { store.isEntering = true }
        .onDisappear { store.isEntering = false }
    }

    /// With its date: what the hospital or the pediatrician measured is often written down later.
    private var when: some View {
        TimelineView(.everyMinute) { timeline in
            let now = max(timeline.date, .now)
            DatePicker(selection: Binding { time ?? now } set: { time = $0 }, in: ...max(now, time ?? now)) {
                Text(time == nil ? "Now" : "Weighed").foregroundStyle(time == nil ? .ink : .quiet)
            }
        }
        .font(.body.weight(.heavy))
        .lineLimit(1)
        .padding(.leading, 16)
        .padding(.trailing, 10)
        .frame(maxWidth: .infinity, minHeight: 52)
        .background(.fieldWeight, in: .capsule)
    }

    private var wheels: some View {
        HStack(spacing: 0) {
            wheel("Pounds", "lb", 1...60, Binding { shown / 16 } set: { ounces = $0 * 16 + shown % 16 })
            wheel("Ounces", "oz", 0...15, Binding { shown % 16 } set: { ounces = shown / 16 * 16 + $0 })
        }
        .padding(.horizontal, 10)
        .background(.fieldWeight, in: .rect(cornerRadius: 30, style: .continuous))
        // The rows of a wheel don't grow.
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    private func wheel(_ name: String, _ unit: String, _ range: ClosedRange<Int>, _ value: Binding<Int>) -> some View {
        Picker(name, selection: value) {
            ForEach(range, id: \.self) { Text("\($0) \(unit)").font(.title2.weight(.heavy)).fontDesign(.rounded).foregroundStyle(.ink) }
        }
        .pickerStyle(.wheel)
        .frame(maxWidth: .infinity)
        .frame(height: 184)
        .clipped()
    }

    private var change: String {
        guard isSet else { return "Turn the wheels to set it" }
        guard let earlier = store.weights.before(at, except: draft.id) else { return " " }
        return weight.changed(since: earlier, today: store.today)
    }

    private func delete() {
        guard !isSaved, isOpen, let original = draft.original else { return }
        isSaved = true
        store.delete(original)
        isOpen = false
    }

    private func save() {
        // While the sheet goes away, a second tap would save it twice.
        guard !isSaved, isOpen, isSet else { return }
        // Only looked at.
        guard isChanged || !isEditing else { return isOpen = false }
        if draft.original.map({ store.update(weight, from: $0) }) ?? store.add(weight) {
            isSaved = true
            isOpen = false
            return
        }
        // Still open, so nothing is lost. An alert couldn't appear over this sheet.
        problem = store.problem
        store.problem = nil
    }
}
