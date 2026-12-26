import SwiftUI

/// The big filled button at the bottom of a screen.
struct BigButton: ButtonStyle {
    var fill: Color = .feed
    var ink: Color = .white
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.title2.weight(.heavy))
            .foregroundStyle(ink)
            .frame(maxWidth: .infinity, minHeight: 72)
            .background(fill, in: .rect(cornerRadius: 26))
            .opacity(isEnabled ? 1 : 0.4)
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.snappy(duration: 0.15), value: configuration.isPressed)
    }
}

/// A rounded choice.
struct Chip: ButtonStyle {
    var isOn = false
    var onFill: Color = .feed
    var onInk: Color = .white
    var offFill: Color = .well
    var height: CGFloat = 46
    var radius: CGFloat = 18
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .foregroundStyle(isOn ? onInk : .ink)
            .frame(maxWidth: .infinity, minHeight: height)
            .background(isOn ? onFill : offFill, in: .rect(cornerRadius: radius))
            .opacity(isEnabled ? 1 : 0.35)
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .animation(.snappy(duration: 0.15), value: configuration.isPressed)
            .contentShape(.rect)
    }
}

/// An entry on the home screen.
struct EntryRow: View {
    @Environment(Store.self) private var store
    let entry: LogEntry

    var body: some View {
        HStack(spacing: 12) {
            KindIcon(kind: entry.kind)
                .foregroundStyle(entry.kind.isFeed ? .feedText : .diaperText)
                .frame(width: 40, height: 40)
                .background(entry.kind.isFeed ? .feedTint : .diaperTint, in: .circle)
            Text("\(Text(entry.kind.name).bold())  \(Text(entry.amountText(in: store.unit)).foregroundStyle(.quiet))")
            Spacer(minLength: 8)
            EntryTime(entry: entry)
        }
        .fontDesign(.rounded)
        .padding(.vertical, 8)
        .frame(minHeight: 58)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Edits this entry")
    }
}

/// When, and who logged it.
struct EntryTime: View {
    let entry: LogEntry

    var body: some View {
        VStack(alignment: .trailing, spacing: 1) {
            Text(entry.at, format: .dateTime.hour().minute()).font(.callout.bold())
            if !entry.by.isEmpty {
                Text(entry.by).font(.footnote.weight(.medium)).foregroundStyle(.quiet).lineLimit(1)
            }
        }
    }
}

/// An entry on its day's page: threaded to the ones before and after it, with its note.
struct DayEntryRow: View {
    enum Thread { case none, stitches, sameFeed }

    @Environment(Store.self) private var store
    let entry: LogEntry
    var above = Thread.none
    var below = Thread.none
    var isTopOff = false

    var body: some View {
        let note = NoteDraft(entry.note)
        HStack(alignment: .top, spacing: 12) {
            KindArt(kind: entry.kind, size: entry.kind.isHandFed ? 25 : 24)
                .frame(width: 40, height: 40)
                .background(entry.kind.isFeed ? .feedTint : .diaperTint, in: .circle)
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text("\(Text(entry.kind.name).fontWeight(.heavy))  \(Text(entry.amountText(in: store.unit)).foregroundStyle(.quiet))")
                        if isTopOff { Text(entry.kind.isHandFed ? "Top-off" : "Same feed").font(.footnote.weight(.semibold)).foregroundStyle(.quiet) }
                    }
                    .frame(minHeight: 40)
                    Spacer(minLength: 8)
                    EntryTime(entry: entry)
                }
                if !note.picked.isEmpty {
                    Flow(spacing: 6) {
                        ForEach(note.picked, id: \.self) { text in
                            Text(text)
                                .font(.footnote.weight(.bold))
                                .foregroundStyle(entry.kind.isFeed ? .feedText : .diaperText)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 5)
                                .background(entry.kind.isFeed ? .feedTint : .diaperTint, in: .rect(cornerRadius: 9, style: .continuous))
                        }
                    }
                }
                if !note.words.isEmpty {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Image(systemName: "pencil").font(.caption.weight(.bold)).accessibilityHidden(true)
                        Text(note.words).font(.subheadline.weight(.semibold))
                    }
                    .foregroundStyle(.quiet)
                }
            }
        }
        .fontDesign(.rounded)
        .padding(.vertical, 8)
        .background(alignment: .topLeading) { thread }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Edits this entry")
    }

    /// From the middle of one picture to the middle of the next.
    private var thread: some View {
        Canvas { context, size in
            let middle = 28.0
            for (part, from, to) in [(above, 0, middle), (below, middle, size.height)] where part != .none {
                let line = Path { $0.move(to: CGPoint(x: 20, y: from)); $0.addLine(to: CGPoint(x: 20, y: to)) }
                context.stroke(line, with: .color(part == .sameFeed ? .byHand : .stitch), style: StrokeStyle(lineWidth: 2.5, lineCap: .round, dash: part == .sameFeed ? [] : [5, 7]))
            }
        }
        .frame(width: 40)
        .accessibilityHidden(true)
    }

    /// One feed, given in parts, shares a patch of colour.
    var patch: some View {
        let (joinsAbove, joinsBelow) = (above == .sameFeed, below == .sameFeed)
        return ZStack {
            Color.card
            if joinsAbove || joinsBelow {
                UnevenRoundedRectangle(topLeadingRadius: joinsAbove ? 0 : 22, bottomLeadingRadius: joinsBelow ? 0 : 22,
                                       bottomTrailingRadius: joinsBelow ? 0 : 22, topTrailingRadius: joinsAbove ? 0 : 22, style: .continuous)
                    .fill(.sameFeed)
                    .padding(.horizontal, 6)
                    .padding(.top, joinsAbove ? 0 : 2)
                    .padding(.bottom, joinsBelow ? 0 : 2)
            }
        }
    }
}
