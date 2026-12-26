import SwiftUI

struct KindIcon: View {
    let kind: Kind
    var size: CGFloat = 24

    var body: some View {
        Group {
            switch kind {
            case .left: Text("L").font(.system(size: size * 0.8, weight: .semibold, design: .rounded))
            case .right: Text("R").font(.system(size: size * 0.8, weight: .semibold, design: .rounded))
            case .handFed: Image(.bottle).resizable()
            case .pee: Image(.pee).resizable()
            case .poop: Image(.poop).resizable()
            case .both: Image(.both).resizable()
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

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

/// A rounded choice inside an entry sheet.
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
                .font(.body)
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 1) {
                Text(entry.at, format: .dateTime.hour().minute()).font(.callout.bold())
                if !entry.by.isEmpty {
                    Text(entry.by).font(.footnote.weight(.medium)).foregroundStyle(.quiet).lineLimit(1)
                }
            }
        }
        .fontDesign(.rounded)
        .padding(.vertical, 8)
        .frame(minHeight: 58)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Edits this entry")
    }
}
