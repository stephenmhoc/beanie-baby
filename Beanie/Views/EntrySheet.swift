import SwiftUI

/// The entry being added or changed.
struct Draft: Identifiable, Equatable {
    let id: UUID
    let isFeed: Bool
    let original: LogEntry?
    let unit: VolumeUnit
    var kind: Kind?
    /// Nursing and hand feeds each keep their own amount, as shown: minutes, and `unit`.
    var minutes = 0.0
    var volume = 0.0
    /// When it began, if someone said so. Otherwise it just ended, whenever it's saved.
    var time: Date?
    /// When it ended, if that was a while before it's saved.
    var end: Date?
    var note = NoteDraft()
    /// What it probably was, if it turns out to have been the other way to feed.
    var side = Kind.left
    var milk = Kind.breastMilk
    /// What a new feed is taken for until something is picked.
    var likely = Kind.left

    static func newFeed(after log: Log, unit: VolumeUnit) -> Draft {
        let kind = log.nextFeed
        return Draft(id: UUID(), isFeed: true, original: nil, unit: unit,
                     minutes: log.lastAmount(kind.isNursing ? kind : log.lastNursed), volume: lastVolume(log, unit), likely: kind)
    }

    static func newDiaper() -> Draft {
        Draft(id: UUID(), isFeed: false, original: nil, unit: .oz)
    }

    private static func lastVolume(_ log: Log, _ unit: VolumeUnit) -> Double {
        log.nextMilk.shown(log.lastAmount(log.nextMilk, unit: unit), in: unit)
    }

    /// The one that goes with its kind.
    var amount: Double { kind?.isHandFed == true ? volume : minutes }

    func at(_ now: Date = .now) -> Date {
        // An untouched time stays exactly as it was, even from a phone whose clock runs ahead.
        if let time, time == original?.at { return time }
        if let time { return min(time, now) }
        let end = min(end ?? now, now)
        return isFeed ? (kind ?? likely).start(minutes, endingAt: end) : end
    }

    /// Nursing takes its minutes.
    var startsBefore: Bool { isFeed && (kind ?? likely).isNursing }

    /// Takes only the hour and minute, and means the last time the clock said that: at 12:10 AM, 11:50 PM was yesterday.
    mutating func setClock(_ picked: Date, now: Date = .now, calendar: Calendar = .current) {
        let clock = calendar.dateComponents([.hour, .minute], from: picked)
        // A little ahead is a slip of the wheel or another clock, and means now, not yesterday.
        let last = calendar.nextDate(after: now + 15 * 60 + 1, matching: clock, matchingPolicy: .nextTime, direction: .backward)
        // For nursing that has to be said, or its minutes would come off.
        time = last.flatMap { $0 <= now ? $0 : startsBefore ? now : nil }
        end = nil
    }

    /// To the next round amount, even from one logged in the other unit.
    mutating func step(_ group: Group, up: Bool) {
        let shown = self[keyPath: group.amount], step = group.kind.step(unit, from: shown, up: up)
        let steps = shown / step
        set(group, to: max(step, (up ? (steps + 0.01).rounded(.down) + 1 : (steps - 0.01).rounded(.up) - 1) * step))
    }

    /// Someone who changes the other kind's amount means it was that kind. Otherwise saving would drop it.
    /// A new feed has yet to say which milk or side, so that isn't guessed.
    mutating func set(_ group: Group, to amount: Double) {
        self[keyPath: group.amount] = amount
        if let kind, kind.isHandFed != (group == .handFed) { self.kind = original == nil ? nil : group == .handFed ? milk : side }
        likely = group.kind
    }

    func canGoDown(_ group: Group) -> Bool {
        let shown = self[keyPath: group.amount]
        return shown > group.kind.step(unit, from: shown, up: false)
    }

    /// The two ways to feed, each with its own amount.
    enum Group {
        case nursed, handFed

        var amount: WritableKeyPath<Draft, Double> { self == .nursed ? \.minutes : \.volume }
        /// Any one of them, for its units and steps.
        var kind: Kind { self == .nursed ? .left : .breastMilk }
    }

    func entry(by name: String, now: Date = .now) -> LogEntry? {
        guard let kind else { return nil }
        return LogEntry(id: id, kind: kind, amount: kind.isFeed ? kind.stored(amount, in: unit) : 0, at: at(now), by: original?.by ?? name, note: note.text)
    }
}

extension Draft {
    /// The log says what to offer in case it turns out to have been the other kind of feed.
    init(editing entry: LogEntry, unit: VolumeUnit, log: Log = Log()) {
        let shown = entry.kind.shown(entry.amount, in: unit)
        self.init(id: entry.id, isFeed: entry.kind.isFeed, original: entry, unit: unit, kind: entry.kind,
                  minutes: entry.kind.isNursing ? shown : log.lastAmount(log.lastNursed), volume: entry.kind.isHandFed ? shown : Self.lastVolume(log, unit),
                  time: entry.at, note: NoteDraft(entry.note),
                  side: entry.kind.isNursing ? entry.kind : log.lastNursed, milk: entry.kind.isHandFed ? entry.kind : log.nextMilk)
    }
}

/// Tap what it was, then Save.
struct EntrySheet: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @State var draft: Draft
    @State private var isOpen = true
    @State private var problem: String?
    @State private var showsGuide = false
    @State private var showsNote: Bool
    @State private var isSaved = false
    @State private var pickedAt: Date?
    @Environment(\.scenePhase) private var scenePhase

    init(draft: Draft) {
        _draft = State(initialValue: draft)
        _showsNote = State(initialValue: !draft.isFeed || draft.note.text != nil)
    }

    private var isEditing: Bool { draft.original != nil }

    var body: some View {
        Blanket(hem: draft.isFeed ? .hemFeed : .hemDiaper, rib: draft.isFeed ? .hemFeedRib : .hemDiaperRib, isOpen: $isOpen, isHeld: !isEditing && draft.kind != nil) { dismiss() } header: {
            header
        } content: {
            if draft.isFeed {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) {
                        time
                        noteButton().fixedSize(horizontal: true, vertical: false)
                    }
                    HStack(spacing: 8) {
                        time
                        noteButton(isShort: true).fixedSize(horizontal: true, vertical: false)
                    }
                    VStack(spacing: 8) {
                        time
                        noteButton()
                    }
                }
            } else {
                time
            }
            if showsNote { note }
            if draft.isFeed {
                if !isShort || draft.kind?.isNursing == true {
                    block("Nursed", .nursed) {
                        ForEach([Kind.left, .right, .bothSides], id: \.self) { button($0, art: 46, spacing: 9, height: 92) }
                    }
                }
                if !isShort || draft.kind?.isHandFed == true {
                    block("Hand fed", .handFed) {
                        ForEach(Kind.milks, id: \.self) { button($0, art: 44, spacing: 6, height: 104) }
                    }
                }
            } else {
                HStack(spacing: 8) {
                    ForEach(Kind.diapers, id: \.self) { button($0, art: 46, spacing: 10, height: 128) }
                }
                .padding(.top, 4)
            }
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
                Button("Save") { save() }
                    .font(.title2.weight(.heavy))
                    .buttonStyle(Pillow(tone: draft.isFeed ? .feed : .diaper, isOn: true, height: 68))
                    .disabled(draft.kind == nil)
                    // Faded over glass, it would take on whatever is behind.
                    .background(draft.kind == nil ? .ground : .clear, in: .rect(cornerRadius: 26, style: .continuous))
            }
        }
        .fontDesign(.rounded)
        .foregroundStyle(.ink)
        .sensoryFeedback(.selection, trigger: draft.kind)
        .onChange(of: draft.kind) { pickedAt = draft.kind == nil ? nil : .now }
        // Picked, put aside and saved much later, it still ended when it was picked.
        .onChange(of: scenePhase) {
            if scenePhase == .active, !isEditing, draft.time == nil, draft.end == nil, let pickedAt, pickedAt < .now - 300 { draft.end = pickedAt }
        }
        .sheet(isPresented: $showsGuide) { FeedingGuide.Sheet() }
        // A feed asked for by a widget or Siri waits for this one, unless this is it.
        .onAppear { store.isEntering = true }
        .onDisappear { store.isEntering = false }
        .onChange(of: store.wantsFeed, initial: true) { if draft.isFeed, !isEditing { store.wantsFeed = false } }
    }

    /// Changing a feed with its notes open leaves out the other way to feed, or Save would be out of sight.
    private var isShort: Bool { isEditing && showsNote }

    private var field: Color { draft.isFeed ? .fieldFeed : .fieldDiaper }

    private var header: some View {
        HStack(spacing: 4) {
            Text(isEditing ? (draft.isFeed ? "Edit feed" : "Edit diaper") : (draft.isFeed ? "Feed" : "Diaper"))
                .font(.title.weight(.heavy))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .accessibilityAddTraits(.isHeader)
            if draft.isFeed {
                Button("Feeding guide", systemImage: "info.circle") { showsGuide = true }
                    .labelStyle(.iconOnly)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.feedText)
                    .frame(width: 44, height: 44)
                    .contentShape(.circle)
            }
            Spacer()
            Button("Close", systemImage: "xmark") { isOpen = false }
                .labelStyle(.iconOnly)
                .font(.callout.weight(.heavy))
                .frame(width: 44, height: 44)
                .contentShape(.circle)
                .glassEffect(.regular.interactive(), in: .circle)
        }
    }

    /// One control: it says now, or for nursing when it started, until the time is tapped and changed.
    private var time: some View {
        Group {
            if isEditing {
                DatePicker(selection: Binding { draft.at() } set: { draft.time = $0 }, in: ...max(.now, draft.at())) {
                    // Beside the note there's only room for the date and time themselves.
                    Text(draft.isFeed ? "" : "Time").foregroundStyle(.quiet).accessibilityLabel(draft.startsBefore ? "Started" : "Time")
                }
            } else {
                // Now stays now, however long the sheet is left open.
                TimelineView(.everyMinute) { timeline in
                    let now = max(timeline.date, .now)
                    DatePicker(selection: Binding { draft.at(now) } set: { draft.setClock($0) }, displayedComponents: .hourAndMinute) {
                        Text(when(now)).foregroundStyle(isTold && !isYesterday(now) ? .quiet : .ink)
                    }
                }
            }
        }
        .font(.body.weight(.heavy))
        .lineLimit(1)
        .padding(.leading, isEditing && draft.isFeed ? 0 : 16)
        .padding(.trailing, 10)
        .frame(maxWidth: .infinity, minHeight: 52)
        .background(field, in: .capsule)
    }

    private func isYesterday(_ now: Date) -> Bool { Calendar.current.isDateInYesterday(draft.at(now)) }

    /// Whether the time is something other than now.
    private var isTold: Bool { draft.time != nil || draft.end != nil }

    private func when(_ now: Date) -> String {
        if isYesterday(now) { return draft.startsBefore ? "Started yesterday" : "Yesterday" }
        // Longer ago than a feed takes, it's a slip of the wheel or a sheet left open since the last one.
        if draft.startsBefore, !isTold || draft.at(now) > now - 2 * 3600 { return "Started" }
        return isTold ? draft.at(now).ago(from: now) : "Now"
    }

    /// A feed's notes stay out of the way until they're wanted.
    private func noteButton(isShort: Bool = false) -> some View {
        Button { withAnimation(.spring(duration: 0.45, bounce: 0.25)) { showsNote.toggle() } } label: {
            HStack(spacing: 8) {
                if !isShort { Text("Note").font(.body.weight(.heavy)) }
                Image(systemName: draft.note.text == nil ? "pencil" : "checkmark").font(.body.weight(.bold))
            }
            .lineLimit(1)
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, minHeight: 52)
            .contentShape(.capsule)
            .glassEffect(.regular.interactive(), in: .capsule)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(showsNote ? "Hide note" : draft.note.text == nil ? "Add a note" : "Change the note")
    }

    private var note: some View {
        NoteField(note: $draft.note, choices: NoteDraft.choices(for: isEditing ? draft.kind : nil, isFeed: draft.isFeed, stage: store.log.stage()),
                  more: !isEditing && !draft.isFeed ? NoteDraft.pee + NoteDraft.poop : [],
                  fill: field, picked: draft.isFeed ? .feedText : .diaperText, startsWriting: draft.isFeed || !draft.note.words.isEmpty)
    }

    private func block(_ name: String, _ group: Draft.Group, @ViewBuilder buttons: () -> some View) -> some View {
        VStack(spacing: 8) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 0) {
                    title(name).opacity(strength(group))
                    Spacer(minLength: 8)
                    stepper(name, group)
                }
                VStack(alignment: .leading, spacing: 4) {
                    title(name).opacity(strength(group))
                    stepper(name, group)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.leading, 10)
            HStack(spacing: 8) { buttons() }.opacity(strength(group))
        }
        .padding(.horizontal, 10)
        .padding(.top, 10)
        .padding(.bottom, 12)
        .background(isOther(group) ? .blockOther : .blockFeed, in: .rect(cornerRadius: 30, style: .continuous))
    }

    /// The amount it offers isn't this feed's. It's only there in case it was the other kind after all.
    private func isOther(_ group: Draft.Group) -> Bool { draft.kind.map { $0.isHandFed != (group == .handFed) } ?? false }

    /// For each part by itself: fading a whole block with glass in it leaves nothing there that can be tapped.
    private func strength(_ group: Draft.Group) -> Double { isOther(group) ? 0.55 : 1 }

    private func title(_ name: String) -> some View { Text(name).font(.title3.weight(.heavy)).fixedSize().accessibilityAddTraits(.isHeader) }

    private func stepper(_ name: String, _ group: Draft.Group) -> some View {
        let shown = draft[keyPath: group.amount]
        let text = shown > 0 ? group.kind.text(shown, in: draft.unit) : "–"
        let parts = text.split(separator: " ")
        return HStack(spacing: 0) {
            round("minus", "Less, \(name.lowercased())", group) { draft.step(group, up: false) }
                .disabled(!draft.canGoDown(group))
            // Farther than a few taps: the amounts that suit the baby's age.
            Menu {
                ForEach(store.log.quickAmounts(group.kind, unit: draft.unit), id: \.self) { value in
                    Button(group.kind.text(value, in: draft.unit)) { draft.set(group, to: value) }
                }
            } label: {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(parts[0]).font(.title.weight(.heavy)).contentTransition(.numericText())
                    if parts.count > 1 { Text(parts[1]).font(.body.weight(.bold)).foregroundStyle(.quiet) }
                }
                .foregroundStyle(.ink)
                .opacity(strength(group))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(width: typeSize > .xxLarge ? 130 : 96)
                .frame(minHeight: 48)
                .contentShape(.rect)
            }
            .accessibilityLabel(name)
            .accessibilityValue(shown > 0 ? text : "No amount")
            round("plus", "More, \(name.lowercased())", group) { draft.step(group, up: true) }
        }
        .animation(.snappy(duration: 0.2), value: shown)
    }

    private func round(_ image: String, _ label: String, _ group: Draft.Group, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: image).font(.title3.weight(.heavy)).foregroundStyle(isOther(group) ? .quiet : .feedText).opacity(strength(group)).frame(width: 48, height: 48).contentShape(.circle)
        }
        .buttonStyle(.plain)
        .buttonRepeatBehavior(.enabled)
        .glassEffect(.regular.interactive(), in: .circle)
        .accessibilityLabel(label)
    }

    private func button(_ kind: Kind, art: CGFloat, spacing: CGFloat, height: CGFloat) -> some View {
        // A new entry isn't anything until one is tapped.
        let isOn = kind == draft.kind
        return Button { draft.kind = kind } label: {
            VStack(spacing: spacing) {
                KindArt(kind: kind, size: art)
                Text(kind == .bothSides ? "Both" : kind.name).font(.title3.weight(.heavy))
            }
        }
        .buttonStyle(Pillow(tone: kind.isFeed ? .feed : .diaper, isOn: isOn, height: height))
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private func delete() {
        guard !isSaved, isOpen else { return }
        isSaved = true
        store.delete(draft.id)
        isOpen = false
    }

    private func save() {
        // While the sheet goes away, a second tap would log it twice.
        guard !isSaved, isOpen, let entry = draft.entry(by: store.myName) else { return }
        if isEditing ? store.update(entry, from: draft.original) : store.add(entry) {
            isSaved = true
            isOpen = false
            return
        }
        // Still open, so nothing typed is lost. An alert couldn't appear over this sheet.
        problem = store.problem
        store.problem = nil
    }
}
