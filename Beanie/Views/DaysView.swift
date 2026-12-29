import SwiftUI

struct DaysView: View {
    @Environment(Store.self) private var store

    var body: some View {
        List {
            Section { NavigationLink(value: Page.questions) { QuestionsCard() }.listRowBackground(Color.card) }
            Section { NavigationLink(value: Page.weight) { WeightCard() }.listRowBackground(Color.card) }
            Section {
                if store.log.days.isEmpty { ContentUnavailableView("No days yet", systemImage: "calendar").listRowBackground(Color.clear) }
                ForEach(store.log.days) { day in
                    NavigationLink(value: Page.day(day.start)) { DayRow(day: day, today: store.today) }
                        .listRowBackground(Color.card)
                }
            } header: {
                if !store.log.days.isEmpty { ShadeKey().fontDesign(.rounded).textCase(nil) }
            }
        }
        .listSectionSpacing(12)
        .readable()
        .scrollContentBackground(.hidden)
        .background(.ground)
        .navigationTitle("Details")
        .toolbarTitleDisplayMode(.inlineLarge)
    }
}

private struct DayRow: View {
    let day: Day
    let today: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(day.title(today: today)).font(.headline.weight(.heavy))
                Spacer()
                Text(day.start, format: .dateTime.month(.abbreviated).day())
                    .font(.subheadline.weight(.medium)).foregroundStyle(.quiet)
            }
            line(day.feeds, day.feeds == 1 ? "feed" : "feeds", text: .feedText, dot: Circle(), marks: day.feedMarks, shades: .feeds, spoken: day.feedMarks.spoken("breast", "hand fed"))
            line(day.diapers, day.diapers == 1 ? "diaper" : "diapers", text: .diaperText, dot: RoundedRectangle(cornerRadius: 2), marks: day.diaperMarks, shades: .diapers, spoken: day.diaperMarks.spoken("pee", "poop"))
        }
        .fontDesign(.rounded)
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
    }

    private func line(_ count: Int, _ label: String, text: Color, dot: some Shape, marks: [Day.Mark], shades: Shades, spoken: String) -> some View {
        HStack(spacing: 10) {
            Text("\(count) \(label)").font(.body.bold()).foregroundStyle(text)
                .frame(minWidth: 96, alignment: .leading)
                .accessibilityLabel("\(count) \(label)\(spoken.isEmpty ? "" : ": \(spoken)")")
            // A busy day goes on to a second row.
            Flow(spacing: 3) {
                ForEach(Array(marks.enumerated()), id: \.offset) { dot.fill(shades.fill($1)).frame(width: 9, height: 9) }
            }
            .accessibilityHidden(true)
        }
    }
}

struct DayView: View {
    @Environment(Store.self) private var store
    @Environment(\.isBesideToday) private var isBesideToday
    let date: Date
    @State private var isScrolled = false

    var body: some View {
        let day = store.log.day(date)
        let topOffs = day.topOffs
        let feeds = Dictionary(day.sittings.enumerated().flatMap { index, feed in feed.map { ($0.id, index) } }, uniquingKeysWith: { first, _ in first })
        List {
            Section {
                if !day.entries.isEmpty { DaySummary(day: day).listRowBackground(Color.card) }
            } header: {
                header(day)
            }
            Section {
                ForEach(Array(day.entries.enumerated()), id: \.element.id) { index, entry in
                    let row = DayEntryRow(entry: entry, above: thread(day, feeds, index - 1), below: thread(day, feeds, index), isTopOff: topOffs.contains(entry.id))
                    Button { instantly { store.draft = Draft(editing: entry, unit: store.unit, log: store.log) } } label: { row }
                    .buttonStyle(.plain)
                    .listRowInsets(.init(top: 0, leading: 14, bottom: 0, trailing: 16))
                    .listRowSeparator(.hidden)
                    .listRowBackground(row.patch)
                    .swipeActions {
                        Button("Delete", systemImage: "trash", role: .destructive) { store.delete(entry.id) }
                    }
                }
            }
        }
        .listSectionSpacing(12)
        .readable()
        .overlay {
            if day.entries.isEmpty { ContentUnavailableView("Nothing logged", systemImage: "calendar") }
        }
        .scrollContentBackground(.hidden)
        .background(.ground)
        .navigationTitle(day.title(today: store.today))
        .toolbarTitleDisplayMode(.inline)
        // The page has its own header, which leaves together with it. The bar takes over once that has scrolled away.
        .toolbar {
            ToolbarItem(placement: .principal) {
                Text(day.title(today: store.today)).font(.headline).fontDesign(.rounded).opacity(isScrolled ? 1 : 0)
                    .accessibilityHidden(!isScrolled).accessibilityAddTraits(.isHeader)
            }
        }
        .safeAreaInset(edge: .bottom) {
            // Beside today, it's already there.
            if let toast = store.toast, !isBesideToday { ToastView(toast: toast).padding(.horizontal, 16) }
        }
        .animation(.snappy, value: store.toast)
    }

    private func header(_ day: Day) -> some View {
        HStack(spacing: 8) {
            Text(day.title(today: store.today)).font(.largeTitle.bold()).foregroundStyle(.ink).lineLimit(1).minimumScaleFactor(0.6).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            if let age = DaySummary.age(born: store.born, on: day.start) {
                Text(age).font(.subheadline.weight(.bold)).foregroundStyle(.quiet).lineLimit(1).fixedSize()
                    // The day needs the room more.
                    .dynamicTypeSize(...DynamicTypeSize.xLarge)
                if store.look == .cozy { Image(.mascot).resizable().frame(width: 38, height: 40).accessibilityHidden(true) }
            }
        }
        .fontDesign(.rounded)
        .textCase(nil)
        .onScrollVisibilityChange(threshold: 0.2) { isVisible in
            withAnimation(.easeOut(duration: 0.15)) { isScrolled = !isVisible }
        }
        .listRowInsets(.init(top: 0, leading: 0, bottom: 8, trailing: 0))
    }

    /// What ties an entry to the next one down.
    private func thread(_ day: Day, _ feeds: [UUID: Int], _ index: Int) -> DayEntryRow.Thread {
        guard day.entries.indices.contains(index), day.entries.indices.contains(index + 1) else { return .none }
        // Only this one says something. The stitches just look nice.
        if let feed = feeds[day.entries[index].id], feeds[day.entries[index + 1].id] == feed { return .sameFeed }
        return store.look == .cozy ? .stitches : .none
    }
}
