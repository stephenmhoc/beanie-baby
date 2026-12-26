import SwiftUI

struct TodayView: View {
    @Environment(Store.self) private var store
    @Environment(\.scenePhase) private var scenePhase
    @State private var draft: Draft?
    @State private var showsSettings = false

    var body: some View {
        NavigationStack {
            let log = store.log
            let day = log.since(store.today)
            ScrollViewReader { scroll in
                List {
                    if let date = Calendar.current.date(byAdding: .day, value: -1, to: store.today),
                       case let yesterday = log.day(date), !yesterday.entries.isEmpty {
                        Section { row(for: yesterday) }
                    }
                    Section {
                        if day.entries.isEmpty {
                            Text("Nothing yet today")
                                .fontDesign(.rounded)
                                .foregroundStyle(.quiet)
                                .frame(maxWidth: .infinity, minHeight: 58)
                                .listRowBackground(Color.card)
                        } else {
                            entries(of: day)
                        }
                    }
                }
                .defaultScrollAnchor(.bottom, for: .initialOffset)
                // The latest is at the bottom, next to the buttons: start there, and go to whatever was logged here.
                // What others log arrives without moving the list under anybody's finger.
                .onAppear { if let latest = day.entries.first { scroll.scrollTo(latest.id, anchor: .bottom) } }
                .onChange(of: store.lastAdded) { if let id = store.lastAdded { withAnimation { scroll.scrollTo(id) } } }
            }
            // Another baby's log starts at its own latest.
            .id(store.baby?.id)
            .listSectionSpacing(12)
            .contentMargins(.horizontal, 14, for: .scrollContent)
            .contentMargins(.top, 4, for: .scrollContent)
            .scrollContentBackground(.hidden)
            .background(.ground)
            .toolbarTitleDisplayMode(.inline)
            .toolbar {
                // Not a navigation title: that shrinks as soon as the list scrolls.
                ToolbarItem(placement: .topBarLeading) {
                    if store.babies.count > 1 {
                        babyMenu
                    } else {
                        Text(title)
                            .font(.system(.title, design: .rounded, weight: .heavy))
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                            // What the buttons beside it leave on the narrowest iPhone.
                            .frame(width: 215, alignment: .leading)
                            .accessibilityAddTraits(.isHeader)
                    }
                }
                .sharedBackgroundVisibility(store.babies.count > 1 ? .automatic : .hidden)
                ToolbarItemGroup(placement: .topBarTrailing) {
                    NavigationLink("Days") { DaysView() }
                    Button("Settings", systemImage: "gearshape") { showsSettings = true }
                }
            }
            .safeAreaBar(edge: .top, spacing: 0) { totals(day, log) }
            .safeAreaInset(edge: .bottom, spacing: 0) { bottomBar }
        }
        .sheet(item: $draft) { EntrySheet(draft: $0) }
        .sheet(isPresented: $showsSettings) { SettingsView() }
        .onChange(of: store.wantsFeed, initial: true) {
            guard store.wantsFeed else { return }
            store.wantsFeed = false
            showsSettings = false
            open(.newFeed(after: store.log, unit: store.unit))
        }
        .sensoryFeedback(.success, trigger: store.toast) { $1 != nil }
        .onChange(of: scenePhase) { if scenePhase == .active { store.refreshToday() } }
        .task(id: store.toast) {
            guard let toast = store.toast else { return }
            AccessibilityNotification.Announcement(toast.message).post()
            try? await Task.sleep(for: .seconds(6))
            if !Task.isCancelled { store.dismissToast() }
        }
    }

    private func row(for day: Day) -> some View {
        NavigationLink { DayView(date: day.start) } label: {
            HStack {
                Text("Yesterday").bold()
                Spacer()
                Text("\(day.feeds) \(day.feeds == 1 ? "feed" : "feeds"), \(day.diapers) \(day.diapers == 1 ? "diaper" : "diapers")")
                    .foregroundStyle(.quiet)
            }
            .fontDesign(.rounded)
        }
        .listRowBackground(Color.card)
    }

    /// Stays put while the entries scroll.
    private func totals(_ day: Day, _ log: Log) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 16) {
                total(day.feeds, day.feeds == 1 ? "feed" : "feeds", last: log.lastFeed, color: .feedText)
                total(day.diapers, day.diapers == 1 ? "diaper" : "diapers", last: log.lastDiaper, color: .diaperText)
            }
            if let warning = store.syncWarning {
                Label(warning, systemImage: "icloud.slash")
                    .font(.subheadline.weight(.semibold))
                    .fontDesign(.rounded)
                    .foregroundStyle(.quiet)
            }
        }
        .padding(.horizontal, 22)
        .padding(.bottom, 8)
    }

    /// With the weekday, unless it was today.
    private func clock(_ date: Date) -> String {
        let time = date.formatted(date: .omitted, time: .shortened)
        return date >= Calendar.current.startOfDay(for: store.today) ? time : "\(date.formatted(.dateTime.weekday())) \(time)"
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
                HStack(spacing: 8) {
                    KindIcon(kind: last.kind, size: 18)
                        .foregroundStyle(color)
                        .frame(width: 32, height: 32)
                        .background(last.kind.isFeed ? .feedTint : .diaperTint, in: .circle)
                    VStack(alignment: .leading, spacing: 0) {
                        TimelineView(.everyMinute) { timeline in
                            let now = max(timeline.date, .now)
                            Text(last.at.ago(from: now))
                                .font(.callout.weight(.heavy))
                                .accessibilityLabel("Last \(last.at.ago(from: now, width: .wide))")
                        }
                        Text("\(last.kind.name), \(clock(last.at))")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.quiet)
                    }
                }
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
        ForEach(day.oldestFirst) { entry in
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
                Button("Feed") { open(.newFeed(after: store.log, unit: store.unit)) }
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

    private func edit(_ entry: LogEntry) { open(Draft(editing: entry, unit: store.unit)) }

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
            if toast.canUndo {
                Button("Undo") { store.undo() }
                    .font(.callout.bold())
                    .padding(.horizontal, 18)
                    .frame(minHeight: 44)
                    .background(.white.opacity(0.18), in: .capsule)
            }
        }
        .frame(minHeight: 44)
        .foregroundStyle(.white)
        .padding(.leading, 20)
        .padding(6)
        .background(Color(red: 0.08, green: 0.13, blue: 0.18), in: .capsule)
        .overlay { Capsule().stroke(.white.opacity(0.12)) }
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }
}
