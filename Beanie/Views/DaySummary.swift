import SwiftUI

/// What pediatricians ask about a day, ready to read out.
struct DaySummary: View {
    @Environment(Store.self) private var store
    let day: Day

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        // Beads of one size on both strands, small enough for the longer one.
        let slots = max(8, day.feeds, day.diapers)
        let columns = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 14)) : AnyLayout(HStackLayout(alignment: .top, spacing: 16))
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text("For the pediatrician").font(.headline.weight(.heavy)).accessibilityAddTraits(.isHeader)
                Spacer()
                if let age = Self.age(born: store.born, on: day.start) {
                    Text(age).font(.subheadline.weight(.bold)).foregroundStyle(.quiet)
                    Image(.mascot).resizable().frame(width: 27, height: 28).accessibilityHidden(true)
                }
            }
            columns {
                fact(day.feeds, day.feeds == 1 ? "feed" : "feeds", .feedText, .feeds, day.feedsInOrder, slots, day.feedDetails(in: store.unit))
                fact(day.diapers, day.diapers == 1 ? "diaper" : "diapers", .diaperText, .diapers, day.diapersInOrder, slots, day.diaperDetails)
            }
        }
        .fontDesign(.rounded)
        .padding(.vertical, 8)
    }

    private func fact(_ count: Int, _ name: String, _ color: Color, _ shades: Shades, _ marks: [Day.Mark], _ slots: Int, _ details: [Day.Detail]) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Text(count, format: .number).font(.system(.largeTitle, design: .rounded, weight: .heavy)).foregroundStyle(color)
                Text(name).font(.body.weight(.heavy))
            }
            if !marks.isEmpty { Strand(marks: marks, shades: shades, slots: slots).padding(.bottom, 5) }
            ForEach(details, id: \.text) { detail in
                HStack(alignment: .firstTextBaseline, spacing: 7) {
                    Bead(mark: detail.mark, shades: shades, size: 8).alignmentGuide(.firstTextBaseline) { $0[.bottom] - 1 }
                    // The count stands out from what it counts.
                    if detail.mark != nil, let space = detail.text.firstIndex(of: " ") {
                        Text("\(Text(detail.text[..<space]).foregroundStyle(.ink).fontWeight(.heavy))\(detail.text[space...])")
                    } else {
                        Text(detail.text)
                    }
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.quiet)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    /// "9 days old", the way it's said at that age.
    static func age(born: Date?, on date: Date, calendar: Calendar = .current) -> String? {
        guard let born else { return nil }
        let (birth, day) = (calendar.startOfDay(for: born), calendar.startOfDay(for: date))
        guard birth <= day, let days = calendar.dateComponents([.day], from: birth, to: day).day,
              let months = calendar.dateComponents([.month], from: birth, to: day).month else { return nil }
        func text(_ count: Int, _ unit: String) -> String { "\(count) \(unit)\(count == 1 ? "" : "s") old" }
        return days == 0 ? "Born this day" : days < 14 ? text(days, "day") : months < 3 ? text(days / 7, "week") : text(months, "month")
    }
}

/// A day's feeds or diapers on a string, first to last.
private struct Strand: View {
    let marks: [Day.Mark]
    let shades: Shades
    let slots: Int

    var body: some View {
        GeometryReader { space in
            let pitch = min(20, space.size.width / Double(slots)), size = pitch * 0.7
            HStack(spacing: pitch - size) {
                ForEach(Array(marks.enumerated()), id: \.offset) { Bead(mark: $1, shades: shades, size: size) }
            }
            .background { Capsule().fill(.stitch).frame(height: 2) }
            .frame(maxHeight: .infinity)
        }
        .frame(height: 18)
        .accessibilityHidden(true)
    }
}

private struct Bead: View {
    let mark: Day.Mark?
    let shades: Shades
    let size: CGFloat

    var body: some View {
        Group {
            // A top-off rides along with its feed. A diaper with both is half and half.
            if mark == .mixed, shades.first == .breast {
                Circle().fill(shades.first).overlay(alignment: .topTrailing) {
                    Circle().fill(shades.second).stroke(.card, lineWidth: size * 0.1)
                        .frame(width: size * 0.64, height: size * 0.64)
                        .offset(x: size * 0.2, y: -size * 0.2)
                }
            } else if let mark {
                Circle().fill(shades.fill(mark))
            } else {
                Color.clear
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

extension Day {
    /// A line of the summary, with the bead it belongs to.
    struct Detail: Equatable {
        var mark: Mark?
        let text: String
    }

    func feedDetails(in unit: VolumeUnit) -> [Detail] {
        let nursed = entries.filter(\.kind.isNursing), byHand = entries.filter(\.kind.isHandFed)
        var lines: [Detail] = []
        if !nursed.isEmpty {
            let times = sittings.count { $0.contains(where: \.kind.isNursing) }
            lines.append(Detail(mark: .first, text: "\(times) breast" + Self.total(nursed, in: unit).prefixed(", ")))
        }
        if !byHand.isEmpty {
            let times = sittings.count { $0.contains(where: \.kind.isHandFed) }
            lines.append(Detail(mark: .second, text: "\(times) hand fed" + Self.total(byHand, in: unit).prefixed(", ")))
            // Or the two would seem to add up to too many.
            let mixed = feedMarks.count { $0 == .mixed }
            if mixed > 0 { lines.append(Detail(mark: .mixed, text: "\(mixed) with a top-off")) }
            let kinds = Dictionary(grouping: byHand, by: \.kind)
            // Worth saying apart only when there was more than one.
            if kinds.count > 1 {
                for (kind, name) in [(Kind.breastMilk, "breast milk"), (.formula, "formula"), (.handFed, "not noted which")] {
                    let total = Self.total(kinds[kind] ?? [], in: unit)
                    if !total.isEmpty { lines.append(Detail(text: "\(total) \(name)")) }
                }
            }
        }
        return lines
    }

    var diaperDetails: [Detail] { diapers == 0 ? [] : [Detail(mark: .first, text: "\(wet) wet"), Detail(mark: .second, text: "\(dirty) poop")] }

    /// "6.5 oz", or "at least 6.5 oz" when an entry doesn't say how much.
    private static func total(_ entries: [LogEntry], in unit: VolumeUnit) -> String {
        guard let kind = entries.first?.kind else { return "" }
        let sum = entries.reduce(0) { $0 + $1.amount }
        guard sum > 0 else { return "" }
        let atLeast = entries.contains { $0.amount <= 0 } ? "at least " : ""
        guard kind.isNursing else { return "\(atLeast)\(kind.text(kind.shown(sum, in: unit), in: unit))" }
        let minutes = Int(sum.rounded())
        return atLeast + (minutes < 60 ? "\(minutes) min" : "\(minutes / 60)h" + (minutes % 60 == 0 ? "" : " \(minutes % 60)m"))
    }
}

private extension String {
    func prefixed(_ start: String) -> String { isEmpty ? "" : start + self }
}
