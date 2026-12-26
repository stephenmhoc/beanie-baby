import SwiftUI

struct TodayView: View {
    @Environment(Store.self) private var store
    @Environment(\.scenePhase) private var scenePhase
    @State private var draft: Draft?
    @State private var showsSettings = false

    var body: some View {
        NavigationStack {
            let log = store.log
            let day = log.day(store.today)
            List {
                Section {
                    HStack(alignment: .top, spacing: 16) {
                        total(day.feeds, day.feeds == 1 ? "feed" : "feeds", last: log.lastFeed, color: .feedText)
                        total(day.diapers, day.diapers == 1 ? "diaper" : "diapers", last: log.lastDiaper, color: .diaperText)
                    }
                    .listRowBackground(Color.clear)
                    .listRowInsets(.init(top: 0, leading: 8, bottom: 4, trailing: 8))
                }
                if let warning = store.syncWarning {
                    Label(warning, systemImage: "icloud.slash")
                        .font(.subheadline.weight(.semibold))
                        .fontDesign(.rounded)
                        .foregroundStyle(.quiet)
                        .listRowBackground(Color.clear)
                        .listRowInsets(.init(top: 0, leading: 8, bottom: 0, trailing: 8))
                }
                if day.entries.isEmpty {
                    Text("Nothing yet today")
                        .fontDesign(.rounded)
                        .foregroundStyle(.quiet)
                        .frame(maxWidth: .infinity, minHeight: 58)
                        .listRowBackground(Color.card)
                } else {
                    entries(of: day)
                }
                // Just after midnight, last night still matters.
                if let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: store.today),
                   case let before = log.day(yesterday), !before.entries.isEmpty {
                    Section { entries(of: before) } header: { Text("Yesterday").fontDesign(.rounded) }
                }
            }
            .listSectionSpacing(12)
            .contentMargins(.horizontal, 14, for: .scrollContent)
            .contentMargins(.top, 4, for: .scrollContent)
            .scrollContentBackground(.hidden)
            .background(.ground)
            .navigationTitle(store.babies.count > 1 ? "" : title)
            .toolbarTitleDisplayMode(.inlineLarge)
            .toolbar {
                if store.babies.count > 1 {
                    ToolbarItem(placement: .topBarLeading) { babyMenu }
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    NavigationLink("Days") { DaysView() }
                    Button("Settings", systemImage: "gearshape") { showsSettings = true }
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) { bottomBar }
        }
        .sheet(item: $draft) { EntrySheet(draft: $0) }
        .sheet(isPresented: $showsSettings) { SettingsView() }
        .sensoryFeedback(.success, trigger: store.toast) { $1 != nil }
        .onChange(of: scenePhase) { if scenePhase == .active { store.refreshToday() } }
        .task(id: store.toast) {
            guard let toast = store.toast else { return }
            AccessibilityNotification.Announcement(toast.message).post()
            try? await Task.sleep(for: .seconds(6))
            if !Task.isCancelled { store.dismissToast() }
        }
    }

    /// With the weekday, unless it was today.
    private func time(of entry: LogEntry) -> String {
        let time = entry.at.formatted(date: .omitted, time: .shortened)
        return Calendar.current.isDate(entry.at, inSameDayAs: store.today) ? time : "\(entry.at.formatted(.dateTime.weekday())) \(time)"
    }

    private var title: String { store.babyName.isEmpty ? "Today" : "\(store.babyName) today" }

    private func total(_ count: Int, _ label: String, last: LogEntry?, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(count, format: .number)
                    .font(.system(size: 58, weight: .heavy, design: .rounded))
                    .foregroundStyle(color)
                    .contentTransition(.numericText())
                Text(label).font(.title3.bold())
            }
            if let last {
                Text("Last \(time(of: last)), \(last.kind.name)")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.quiet)
            }
        }
        // Lists reset the font design, so their content sets it again.
        .fontDesign(.rounded)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .animation(.snappy, value: count)
    }

    private func entries(of day: Day) -> some View {
        ForEach(day.entries) { entry in
            Button { edit(entry) } label: { EntryRow(entry: entry) }
                .buttonStyle(.plain)
                .listRowInsets(.init(top: 0, leading: 14, bottom: 0, trailing: 16))
                .listRowSeparator(.hidden)
                .listRowBackground(Color.card)
                .swipeActions {
                    Button("Delete", systemImage: "trash", role: .destructive) { store.delete(entry.id) }
                }
        }
    }

    private var bottomBar: some View {
        VStack(spacing: 12) {
            if let toast = store.toast { ToastView(toast: toast) }
            HStack(spacing: 12) {
                Button("Feed") { open(.newFeed(after: store.log)) }
                    .buttonStyle(BigButton())
                Button("Diaper") { open(.newDiaper()) }
                    .buttonStyle(BigButton(fill: .diaper, ink: .onDiaper))
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .padding(.bottom, 4)
        .background(.ground)
        .animation(.snappy, value: store.toast)
    }

    private var babyMenu: some View {
        Menu(title) {
            ForEach(store.babies) { baby in
                Button { store.choose(baby) } label: {
                    if baby == store.baby { Image(systemName: "checkmark") }
                    Text(baby.name.flatMap { $0.isEmpty ? nil : $0 } ?? "Baby")
                    if store.isShared(baby) { Text("Shared with you") }
                }
            }
        }
        .font(.title2.bold())
    }

    private func edit(_ entry: LogEntry) { open(Draft(editing: entry)) }

    private func open(_ new: Draft) {
        store.dismissToast()
        draft = new
    }
}

struct ToastView: View {
    @Environment(Store.self) private var store
    let toast: Store.Toast

    var body: some View {
        HStack {
            Text(toast.message).font(.callout.bold()).lineLimit(1).minimumScaleFactor(0.8)
            Spacer()
            Button("Undo") { store.undo() }
                .font(.callout.bold())
                .padding(.horizontal, 18)
                .frame(minHeight: 44)
                .background(.white.opacity(0.18), in: .capsule)
        }
        .foregroundStyle(.white)
        .padding(.leading, 20)
        .padding(6)
        .background(Color(red: 0.08, green: 0.13, blue: 0.18), in: .capsule)
        .overlay { Capsule().stroke(.white.opacity(0.12)) }
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }
}
