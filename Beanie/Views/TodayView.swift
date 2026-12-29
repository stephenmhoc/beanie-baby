import SwiftUI

struct TodayView: View {
    @Environment(Store.self) private var store
    @Environment(\.scenePhase) private var scenePhase
    @Binding var path: [Page]
    /// With all the days beside it, a day opens there.
    var showDay: ((Date) -> Void)?
    @State private var showsSettings = false

    var body: some View {
        NavigationStack(path: $path) {
            let log = store.log
            let day = log.since(store.today)
            let lastNight = log.lastNight(store.today)
            ScrollViewReader { scroll in
                List {
                    if !day.entries.isEmpty {
                        Section { rows(day.entries) }
                    } else if lastNight.isEmpty {
                        Section {
                            Text("Nothing yet today")
                                .fontDesign(.rounded)
                                .foregroundStyle(.quiet)
                                .frame(maxWidth: .infinity, minHeight: 58)
                                .listRowBackground(Color.card)
                        }
                    }
                    if !lastNight.isEmpty {
                        Section { rows(lastNight) } header: {
                            Text("Last night").font(.subheadline.bold()).fontDesign(.rounded).foregroundStyle(.quiet).textCase(nil)
                        }
                    }
                    if let date = Calendar.current.date(byAdding: .day, value: -1, to: store.today),
                       case let yesterday = log.day(date), !yesterday.entries.isEmpty {
                        Section { row(for: yesterday) }
                    }
                }
                // Back up to whatever was logged here. What others log doesn't pull the list away from anybody.
                .onChange(of: store.lastAdded) { if let id = store.lastAdded { withAnimation { scroll.scrollTo(id) } } }
            }
            // Another baby's log starts at its own latest.
            .id(store.baby?.id)
            .listSectionSpacing(12)
            .readable(margin: 14)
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
                            .frame(width: UIDevice.current.userInterfaceIdiom == .pad ? 280 : 215, alignment: .leading)
                            .accessibilityAddTraits(.isHeader)
                    }
                }
                .sharedBackgroundVisibility(store.babies.count > 1 ? .automatic : .hidden)
                ToolbarItemGroup(placement: .topBarTrailing) {
                    // More than the days by now: the questions are in there too.
                    if showDay == nil { NavigationLink(value: Page.days) { Label("Details", systemImage: "chart.line.text.clipboard") } }
                    Button("Settings", systemImage: "gearshape") { showsSettings = true }
                }
            }
            .safeAreaBar(edge: .top, spacing: 0) { totals(day, log) }
            // Like the header: the list blurs away under it.
            .safeAreaBar(edge: .bottom, spacing: 0) { bottomBar }
            .navigationDestination(for: Page.self, destination: \.view)
        }
        // Two sheets can't change places at once: a feed asked for meanwhile waits until Settings has gone.
        .sheet(isPresented: $showsSettings, onDismiss: openWantedFeed) { SettingsView() }
        .onChange(of: store.wantsFeed, initial: true) {
            if showsSettings, store.wantsFeed { showsSettings = false } else { openWantedFeed() }
        }
        .onChange(of: store.isEntering) { openWantedFeed() }
        .sensoryFeedback(.success, trigger: store.toast) { $1 != nil }
        .onChange(of: scenePhase) { if scenePhase == .active { store.refreshToday() } }
        .task(id: store.today) {
            // Last night goes at seven, also when the app has stayed open.
            guard let seven = Calendar.current.date(bySettingHour: 7, minute: 0, second: 0, of: store.today), store.today < seven else { return }
            try? await Task.sleep(for: .seconds(max(1, seven.timeIntervalSinceNow + 1)))
            if !Task.isCancelled { store.refreshToday() }
        }
        .task(id: store.toast) {
            guard let toast = store.toast else { return }
            AccessibilityNotification.Announcement(toast.message).post()
            try? await Task.sleep(for: .seconds(6))
            if !Task.isCancelled { store.dismissToast() }
        }
    }

    private func row(for day: Day) -> some View {
        let label = HStack {
            Text("Yesterday").bold()
            Spacer()
            Text("\(day.feeds) \(day.feeds == 1 ? "feed" : "feeds"), \(day.diapers) \(day.diapers == 1 ? "diaper" : "diapers")")
                .foregroundStyle(.quiet)
        }
        .fontDesign(.rounded)
        return Group {
            if let showDay {
                Button { showDay(day.start) } label: { 
                    HStack(spacing: 10) {
                        label
                        Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary).accessibilityHidden(true)
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
            } else {
                NavigationLink(value: Page.day(day.start)) { label }
            }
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
        .frame(maxWidth: 792)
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
                TimelineView(.everyMinute) { timeline in
                    let now = max(timeline.date, .now)
                    Text("\(last.kind.name), \(last.at.ago(from: now))")
                        .accessibilityLabel("Last \(last.kind.name), \(last.at.ago(from: now, width: .wide))")
                }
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

    private func rows(_ entries: [LogEntry]) -> some View {
        ForEach(entries) { entry in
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
        .frame(maxWidth: 792)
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

    private func edit(_ entry: LogEntry) { open(Draft(editing: entry, unit: store.unit, log: store.log)) }

    private func openWantedFeed() {
        guard store.wantsFeed, !store.isEntering else { return }
        store.wantsFeed = false
        open(.newFeed(after: store.log, unit: store.unit))
    }

    private func open(_ new: Draft) {
        store.dismissToast()
        instantly { store.draft = new }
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
