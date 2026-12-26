import SwiftUI
import WidgetKit

/// The last five days side by side, feeds and diapers each on their own, drawn to one scale.
struct StatsView: View {
    @Environment(\.widgetFamily) private var environmentFamily
    let moment: Moment
    /// Set by tests, which have no widget around the view.
    var family: WidgetFamily?

    var body: some View {
        if moment.isReady {
            let days = moment.log.lastDays(5, before: moment.date)
            let most = max(1, days.map { max($0.feeds, $0.diapers) }.max() ?? 1)
            let isSmall = (family ?? environmentFamily) == .systemSmall
            let layout = isSmall ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 22))
            layout {
                chart("feeds", days, \.feeds, \.feedMarks, ("breast", "hand fed"), most: most, shades: .feeds, key: .feeds, isSmall: isSmall)
                chart("diapers", days, \.diapers, \.diaperMarks, ("pee", "poop"), most: most, shades: .diapers, key: .diapers, isSmall: isSmall)
            }
            .fontDesign(.rounded)
            .foregroundStyle(.ink)
            // The numbers are a fixed size, so the words beside them can only grow so much.
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
        } else {
            Text("Open Beanie Baby to start").font(.headline).fontDesign(.rounded).multilineTextAlignment(.center)
        }
    }

    private func chart(_ name: String, _ days: [Day], _ count: KeyPath<Day, Int>, _ marks: KeyPath<Day, [Day.Mark]>, _ names: (String, String),
                       most: Int, shades: Shades, key: ShadeKey.Kinds, isSmall: Bool) -> some View {
        let average = moment.log.average(count, of: days, today: moment.date)
        return VStack(alignment: .leading, spacing: isSmall ? 4 : 8) {
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(average.map { $0.formatted(.number.precision(.fractionLength(0...1))) } ?? "–")
                    .font(.system(size: isSmall ? 24 : 28, weight: .heavy, design: .rounded))
                Text("\(name) a day").font(.caption.bold()).foregroundStyle(.quiet)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            if !isSmall { ShadeKey(size: 7, font: .system(size: 10, weight: .semibold, design: .rounded), kinds: key) }
            HStack(alignment: .bottom, spacing: 4) {
                ForEach(days) { day in
                    let isToday = day.start == days.last?.start
                    VStack(spacing: 3) {
                        bar(day[keyPath: marks], most: most, shades: shades, showsCount: !isSmall && moment.log.hasStarted(by: day))
                        if !isSmall {
                            Text(isToday ? "Today" : day.start.formatted(.dateTime.weekday(.abbreviated)))
                                .font(.system(size: 9, weight: isToday ? .heavy : .semibold, design: .rounded))
                                .foregroundStyle(isToday ? .ink : .quiet)
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(average.map { "\($0.formatted(.number.precision(.fractionLength(0...1)))) \(name) a day. " } ?? "\(name.capitalized). ")"
            + days.filter(moment.log.hasStarted).map { day in
                let spoken = day[keyPath: marks].spoken(names.0, names.1)
                return "\(day.title(today: moment.date)): \(day[keyPath: count])\(spoken.isEmpty ? "" : ", \(spoken)")"
            }.joined(separator: ". "))
    }

    /// The first shade stands on the ground with the second on top. Some of each is half and half.
    private func bar(_ marks: [Day.Mark], most: Int, shades: Shades, showsCount: Bool) -> some View {
        let count = marks.count
        return GeometryReader { space in
            // The number, and the gaps around it.
            let label = showsCount ? 16.0 : 2
            VStack(spacing: 2) {
                Spacer(minLength: 0)
                if showsCount { Text(count, format: .number).font(.system(size: 11, weight: .heavy, design: .rounded)).frame(height: 12) }
                UnevenRoundedRectangle(topLeadingRadius: 4, topTrailingRadius: 4)
                    .fill(LinearGradient(stops: [.init(color: shades.first, location: marks.firstShare / Double(max(1, count))),
                                                 .init(color: shades.second, location: marks.firstShare / Double(max(1, count)))], startPoint: .bottom, endPoint: .top))
                    .frame(width: min(22, space.size.width), height: max(0, space.size.height - label) * Double(count) / Double(most))
                    .widgetAccentable()
            }
            .frame(maxWidth: .infinity)
        }
    }
}
