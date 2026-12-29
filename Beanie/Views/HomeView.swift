import SwiftUI

/// What opens on top of today, or beside it.
enum Page: Hashable {
    case days, day(Date), questions, weight

    @MainActor @ViewBuilder var view: some View {
        switch self {
        case .days: DaysView()
        case .day(let date): DayView(date: date)
        case .questions: QuestionsView()
        case .weight: WeightView()
        }
    }
}

extension EnvironmentValues {
    /// On an iPad with room for two columns, for what's in the second one.
    @Entry var isBesideToday = false
}

/// Today. On an iPad with the room for it, with all the days beside it.
struct HomeView: View {
    @Environment(Store.self) private var store
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var width: CGFloat = 0
    /// One for both layouts, so that turning the iPad keeps the day that's open.
    @State private var path: [Page] = []

    var body: some View {
        @Bindable var store = store
        Group {
            if UIDevice.current.userInterfaceIdiom == .pad {
                let isWide = width >= (typeSize.isAccessibilitySize ? 1000 : 780)
                HStack(spacing: 0) {
                    TodayView(path: isWide ? .constant([]) : $path, showDay: isWide ? { path = [.day($0)] } : nil)
                        .frame(width: isWide ? min(560, max(390, width * 0.42)) : nil)
                    if isWide {
                        Rectangle().fill(.quiet.opacity(0.25)).frame(width: 1).ignoresSafeArea()
                        NavigationStack(path: Binding { path.filter { $0 != .days } } set: { path = $0 }) {
                            DaysView().navigationDestination(for: Page.self, destination: \.view)
                        }
                        .environment(\.isBesideToday, true)
                    }
                }
                .background(.ground)
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            } else {
                TodayView(path: $path)
            }
        }
        // Out here, because a column can go away while something is being entered.
        .entrySheet($store.draft)
        .questionSheet($store.questionDraft)
        .weightSheet($store.weightDraft)
    }
}

extension View {
    /// Keeps a list no wider than is comfortable to read, in the middle. Only an iPad has that much room.
    func readable(margin: CGFloat? = nil) -> some View { modifier(Readable(margin: margin)) }
}

private struct Readable: ViewModifier {
    /// Where there's no room to spare. Nil is the system's own.
    let margin: CGFloat?
    @State private var width: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .contentMargins(.horizontal, width > Self.widest + 40 ? (width - Self.widest) / 2 : margin, for: .scrollContent)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }

    static let widest: CGFloat = 760
}
