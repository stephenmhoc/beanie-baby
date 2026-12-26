import SwiftUI

struct DaysView: View {
    @Environment(Store.self) private var store

    var body: some View {
        List(store.log.days) { day in
            NavigationLink { DayView(date: day.start) } label: { DayRow(day: day, today: store.today) }
                .listRowBackground(Color.card)
        }
        .overlay {
            if store.log.days.isEmpty { ContentUnavailableView("No days yet", systemImage: "calendar") }
        }
        .scrollContentBackground(.hidden)
        .background(.ground)
        .navigationTitle("Days")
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
            line(day.feeds, day.feeds == 1 ? "feed" : "feeds", text: .feedText, dot: Circle(), fill: .feedText)
            line(day.diapers, day.diapers == 1 ? "diaper" : "diapers", text: .diaperText, dot: RoundedRectangle(cornerRadius: 2), fill: .diaper)
        }
        .fontDesign(.rounded)
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
    }

    private func line(_ count: Int, _ label: String, text: Color, dot: some Shape, fill: Color) -> some View {
        HStack(spacing: 10) {
            Text("\(count) \(label)").font(.body.bold()).foregroundStyle(text)
                .frame(minWidth: 96, alignment: .leading)
            HStack(spacing: 3) {
                ForEach(0..<min(count, 14), id: \.self) { _ in dot.fill(fill).frame(width: 9, height: 9) }
            }
            .accessibilityHidden(true)
        }
    }
}

struct DayView: View {
    @Environment(Store.self) private var store
    let date: Date
    @State private var draft: Draft?

    var body: some View {
        let day = store.log.day(date)
        List(day.entries) { entry in
            Button { draft = Draft(editing: entry, unit: store.unit) } label: { EntryRow(entry: entry) }
                .buttonStyle(.plain)
                .listRowInsets(.init(top: 0, leading: 14, bottom: 0, trailing: 16))
                .listRowSeparator(.hidden)
                .listRowBackground(Color.card)
                .swipeActions {
                    Button("Delete", systemImage: "trash", role: .destructive) { store.delete(entry.id) }
                }
        }
        .overlay {
            if day.entries.isEmpty { ContentUnavailableView("Nothing logged", systemImage: "calendar") }
        }
        .scrollContentBackground(.hidden)
        .background(.ground)
        .navigationTitle(day.title(today: store.today))
        .toolbarTitleDisplayMode(.inlineLarge)
        .safeAreaInset(edge: .bottom) {
            if let toast = store.toast { ToastView(toast: toast).padding(.horizontal, 16) }
        }
        .animation(.snappy, value: store.toast)
        .sheet(item: $draft) { EntrySheet(draft: $0) }
    }
}
