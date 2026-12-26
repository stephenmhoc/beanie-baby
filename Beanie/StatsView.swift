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
                chart("feeds", days, \.feeds, most: most, color: .feedText, isSmall: isSmall)
                chart("diapers", days, \.diapers, most: most, color: .diaper, isSmall: isSmall)
            }
            .fontDesign(.rounded)
            .foregroundStyle(.ink)
            // The numbers are a fixed size, so the words beside them can only grow so much.
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
        } else {
            Text("Open Beanie Baby to start").font(.headline).fontDesign(.rounded).multilineTextAlignment(.center)
        }
    }

    private func chart(_ name: String, _ days: [Day], _ count: KeyPath<Day, Int>, most: Int, color: Color, isSmall: Bool) -> some View {
        let average = moment.log.average(count, of: days, today: moment.date)
        return VStack(alignment: .leading, spacing: isSmall ? 4 : 8) {
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(average.map { $0.formatted(.number.precision(.fractionLength(0...1))) } ?? "–")
                    .font(.system(size: isSmall ? 24 : 28, weight: .heavy, design: .rounded))
                Text("\(name) a day").font(.caption.bold()).foregroundStyle(.quiet)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            HStack(alignment: .bottom, spacing: 4) {
                ForEach(days) { day in
                    let isToday = day.start == days.last?.start
                    VStack(spacing: 3) {
                        bar(day[keyPath: count], most: most, color: color.opacity(isToday ? 0.55 : 1), showsCount: !isSmall && moment.log.hasStarted(by: day))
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
            + days.filter(moment.log.hasStarted).map { "\($0.title(today: moment.date)): \($0[keyPath: count])" }.joined(separator: ", "))
    }

    private func bar(_ count: Int, most: Int, color: Color, showsCount: Bool) -> some View {
        GeometryReader { space in
            let label = showsCount ? 14.0 : 0
            VStack(spacing: 2) {
                Spacer(minLength: 0)
                if showsCount { Text(count, format: .number).font(.system(size: 11, weight: .heavy, design: .rounded)).frame(height: 12) }
                UnevenRoundedRectangle(topLeadingRadius: 4, topTrailingRadius: 4)
                    .fill(color)
                    .frame(width: min(22, space.size.width), height: max(0, space.size.height - label) * Double(count) / Double(most))
                    .widgetAccentable()
            }
            .frame(maxWidth: .infinity)
        }
    }
}
