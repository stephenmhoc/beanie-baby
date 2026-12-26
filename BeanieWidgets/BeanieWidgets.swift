import AppIntents
import SwiftUI
import WidgetKit

@main
struct BeanieWidgets: WidgetBundle {
    var body: some Widget {
        Glance()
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

/// The app reloads this whenever the log changes; in between, only "2h ago" moves on.
struct Moments: TimelineProvider {
    func placeholder(in context: Context) -> Moment { Moment(date: .now, log: Self.example) }

    func getSnapshot(in context: Context, completion: @escaping (Moment) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : moment(.now, Snapshot.load()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<Moment>) -> Void) {
        let snapshot = Snapshot.load()
        let now = Date.now
        // Each minute while it matters most, then every ten, and on the dot at midnight, when the counts start again.
        var dates = (Array(0..<60) + Array(stride(from: 60, through: 480, by: 10))).map { now + Double($0) * 60 }
        if let midnight = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: now)), midnight < dates.last! {
            dates = (dates + [midnight]).sorted()
        }
        completion(Timeline(entries: dates.map { moment($0, snapshot) }, policy: .atEnd))
    }

    private func moment(_ date: Date, _ snapshot: Snapshot?) -> Moment {
        Moment(date: date, log: Log(snapshot?.entries ?? []), isReady: snapshot != nil)
    }

    private static var example: Log {
        Log([LogEntry(kind: .left, amount: 15, at: .now - 2 * 3600, by: ""), LogEntry(kind: .pee, at: .now - 5400, by: "")])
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
