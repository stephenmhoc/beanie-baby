import AppIntents
import SwiftUI
import WidgetKit

@main
struct BeanieWidgets: WidgetBundle {
    var body: some Widget {
        Glance()
        Stats()
        FeedControl()
        PeeControl()
        PoopControl()
        BothControl()
    }
}

struct Glance: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "glance", provider: Moments()) { moment in
            GlanceView(moment: moment).containerBackground(.card, for: .widget)
        }
        .configurationDisplayName("Today")
        .description("Feeds and diapers at a glance. The wider one logs diapers with one tap.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular])
    }
}

struct Stats: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "stats", provider: Moments(isDaily: true)) { moment in
            StatsView(moment: moment).containerBackground(.card, for: .widget)
        }
        .configurationDisplayName("Last 5 days")
        .description("Feeds and diapers for each day, and how many there usually are.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

/// The app reloads this whenever the log changes; in between, only "2h ago" moves on.
struct Moments: TimelineProvider {
    /// Nothing that says "2h ago", so it only moves on at midnight.
    var isDaily = false

    func placeholder(in context: Context) -> Moment { Moment(date: .now, log: Self.example) }

    func getSnapshot(in context: Context, completion: @escaping (Moment) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : moment(.now, Snapshot.load()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<Moment>) -> Void) {
        let snapshot = Snapshot.load()
        let now = Date.now
        // Each minute while it matters most, then every ten, and on the dot at midnight, when the counts start again.
        var dates = isDaily ? [now] : (Array(0..<60) + Array(stride(from: 60, through: 480, by: 10))).map { now + Double($0) * 60 }
        if let midnight = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: now)), isDaily || midnight < dates.last! {
            dates = (dates + [midnight]).sorted()
        }
        completion(Timeline(entries: dates.map { moment($0, snapshot) }, policy: .atEnd))
    }

    private func moment(_ date: Date, _ snapshot: Snapshot?) -> Moment {
        Moment(date: date, log: Log(snapshot?.entries ?? []), isReady: snapshot != nil)
    }

    private static var example: Log {
        let midnight = Calendar.current.startOfDay(for: .now)
        var entries = [LogEntry(kind: .left, amount: 15, at: max(midnight, .now - 2 * 3600), by: ""), LogEntry(kind: .pee, at: max(midnight, .now - 5400), by: "")]
        for day in 1...4 {
            let start = midnight + 3600 - Double(day) * 86400
            for index in 0..<(7 + day % 3) { entries.append(LogEntry(kind: index % 3 == 2 ? .breastMilk : .left, amount: 15, at: start + Double(index) * 7200, by: "")) }
            for index in 0..<(5 + day % 2) { entries.append(LogEntry(kind: index % 3 == 2 ? .poop : .pee, at: start + Double(index) * 7200, by: "")) }
        }
        return Log(entries)
    }
}

struct FeedControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "feed") {
            ControlWidgetButton(action: OpenFeed()) { Label("Feed", systemImage: "waterbottle.fill") }
        }
        .displayName("Add a feed")
    }
}

struct PeeControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "pee") {
            ControlWidgetButton(action: LogDiaper(.pee)) { Label("Pee", systemImage: "drop.fill") }
        }
        .displayName("Log pee")
    }
}

struct PoopControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "poop") {
            ControlWidgetButton(action: LogDiaper(.poop)) { Label("Poop", systemImage: "toilet.fill") }
        }
        .displayName("Log poop")
    }
}

struct BothControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "both") {
            ControlWidgetButton(action: LogDiaper(.both)) { Label("Pee and poop", systemImage: "drop.circle.fill") }
        }
        .displayName("Log both")
    }
}
