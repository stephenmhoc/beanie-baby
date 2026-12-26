import SwiftUI
import WidgetKit

struct Moment: TimelineEntry {
    let date: Date
    let log: Log
    /// False until the app has been opened once.
    var isReady = true
}

struct GlanceView: View {
    @Environment(\.widgetFamily) private var environmentFamily
    let moment: Moment
    /// Set by tests, which have no widget around the view.
    var family: WidgetFamily?

    var body: some View {
        if moment.isReady { glance } else { Text("Open Beanie Baby to start").font(.headline).fontDesign(.rounded).multilineTextAlignment(.center) }
    }

    @ViewBuilder private var glance: some View {
        let today = moment.log.since(moment.date)
        switch family ?? environmentFamily {
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 2) {
                line(moment.log.lastFeed, none: "No feeds yet")
                line(moment.log.lastDiaper, none: "No diapers yet")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .fontDesign(.rounded)
        case .systemMedium:
            HStack(spacing: 16) {
                totals(today)
                VStack(spacing: 8) {
                    HStack(spacing: 8) {
                        diaper(.pee)
                        diaper(.poop)
                        diaper(.both)
                    }
                    Button(intent: OpenFeed()) {
                        Text("Feed").font(.headline.weight(.heavy)).frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    .foregroundStyle(.white)
                    .background(.feed, in: .rect(cornerRadius: 16))
                }
                .buttonStyle(.plain)
            }
            .fontDesign(.rounded)
        default:
            totals(today).fontDesign(.rounded)
        }
    }

    private func line(_ entry: LogEntry?, none: String) -> some View {
        HStack(spacing: 6) {
            if let entry {
                KindIcon(kind: entry.kind, size: 18)
                Text(entry.at.ago(from: moment.date)).font(.headline)
            } else {
                Text(none).font(.subheadline)
            }
        }
        .widgetAccentable()
    }

    private func totals(_ day: Day) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            total(day.feeds, day.feeds == 1 ? "feed" : "feeds", last: moment.log.lastFeed, color: .feedText)
            total(day.diapers, day.diapers == 1 ? "diaper" : "diapers", last: moment.log.lastDiaper, color: .diaperText)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private func total(_ count: Int, _ label: String, last: LogEntry?, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(count, format: .number).font(.system(size: 34, weight: .heavy, design: .rounded)).foregroundStyle(color)
                    .contentTransition(.numericText())
                Text(label).font(.subheadline.bold()).foregroundStyle(.ink)
            }
            Text(last.map { "\($0.kind.name), \($0.at.ago(from: moment.date))" } ?? "None yet")
                .font(.caption.weight(.semibold)).foregroundStyle(.quiet)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .accessibilityElement(children: .combine)
    }

    private func diaper(_ diaper: DiaperKind) -> some View {
        Button(intent: LogDiaper(diaper)) {
            VStack(spacing: 2) {
                KindIcon(kind: diaper.kind, size: 26)
                Text(diaper.kind.name).font(.caption.weight(.heavy))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .foregroundStyle(.onDiaper)
        .background(.diaper, in: .rect(cornerRadius: 16))
        .accessibilityLabel("Log \(diaper.kind.name)")
    }
}
