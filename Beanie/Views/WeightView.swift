import Charts
import SwiftUI

/// Every weighing, and how they add up.
struct WeightView: View {
    @Environment(Store.self) private var store
    @Environment(\.isBesideToday) private var isBesideToday
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var isScrolled = false

    var body: some View {
        let weights = store.weights
        List {
            Section {
                if let latest = weights.first { overview(latest, weights).listRowBackground(Color.card) }
            } header: {
                header
            }
            if weights.isEmpty {
                NoWeights()
                    .listRowInsets(.init(top: 32, leading: 0, bottom: 16, trailing: 0))
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
            } else {
                Section {
                    ForEach(Array(weights.enumerated()), id: \.element.id) { index, weight in
                        row(weight, earlier: weights.dropFirst(index + 1).first)
                    }
                }
                .listRowBackground(Color.card)
            }
            // The line everything is measured against.
            if let born = store.born, weights.atBirth(born) == nil {
                Section {
                    Button { open(WeightDraft(born: born)) } label: {
                        Label("Add birth weight", systemImage: "plus").font(.body.weight(.bold)).fontDesign(.rounded).foregroundStyle(.weightText)
                    }
                }
                .listRowBackground(Color.card)
            }
        }
        .listSectionSpacing(12)
        .readable()
        .scrollContentBackground(.hidden)
        .background(.ground)
        .navigationTitle("Weight")
        .toolbarTitleDisplayMode(.inline)
        // Like a day's page: its own header, until that has scrolled away.
        .toolbar {
            ToolbarItem(placement: .principal) {
                Text("Weight").font(.headline).fontDesign(.rounded).opacity(isScrolled ? 1 : 0)
                    .accessibilityHidden(!isScrolled).accessibilityAddTraits(.isHeader)
            }
        }
        .safeAreaBar(edge: .bottom, spacing: 0) {
            VStack(spacing: 12) {
                // Beside today, it's already there.
                if let toast = store.toast, !isBesideToday { ToastView(toast: toast) }
                Button("Add weight") { open(WeightDraft(start: store.weights.first?.ounces)) }
                    .buttonStyle(BigButton(fill: .weight))
                    // Behind the sheet, it would show through the glass.
                    .opacity(store.weightDraft == nil ? 1 : 0)
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 4)
            .frame(maxWidth: 792)
        }
        .animation(.snappy, value: store.toast)
        .animation(.snappy, value: weights)
    }

    private func open(_ draft: WeightDraft) {
        store.dismissToast()
        instantly { store.weightDraft = draft }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text("Weight").font(.largeTitle.bold()).foregroundStyle(.ink).lineLimit(1).minimumScaleFactor(0.6).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            if let age = DaySummary.age(born: store.born, on: store.today) {
                Text(age).font(.subheadline.weight(.bold)).foregroundStyle(.quiet).lineLimit(1).fixedSize()
                    .dynamicTypeSize(...DynamicTypeSize.xLarge)
            }
        }
        .fontDesign(.rounded)
        .textCase(nil)
        .onScrollVisibilityChange(threshold: 0.2) { isVisible in
            withAnimation(.easeOut(duration: 0.15)) { isScrolled = !isVisible }
        }
        .listRowInsets(.init(top: 0, leading: 0, bottom: 8, trailing: 0))
    }

    private func overview(_ latest: Weight, _ weights: [Weight]) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(latest.text)
                .font(.system(size: 42, weight: .heavy, design: .rounded))
                .foregroundStyle(.weightText)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .contentTransition(.numericText())
            if let summary = weights.summary(born: store.born) {
                Text(summary).font(.subheadline.weight(.semibold)).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true)
            }
            // One dot isn't a line yet, and neither are two at the same time.
            if let first = weights.last, latest.at > first.at { WeightChart(weights: weights, birth: weights.atBirth(store.born)).frame(height: 184).padding(.top, 18) }
        }
        .fontDesign(.rounded)
        .padding(.vertical, 8)
    }

    private func row(_ weight: Weight, earlier: Weight?) -> some View {
        let isAlone = store.weights.count { Calendar.current.isDate($0.at, inSameDayAs: weight.at) } == 1
        let day = weight.day(today: store.today) + (isAlone ? "" : ", \(weight.time)")
        let birth = store.weights.atBirth(store.born)
        // Beside each other, the largest sizes would cut off the weight itself.
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2)) : AnyLayout(HStackLayout(spacing: 14))
        return Button { open(WeightDraft(id: weight.id, original: weight)) } label: {
            layout {
                VStack(alignment: .leading, spacing: 1) {
                    Text(day).font(.body.weight(.bold))
                    if let birth, let percent = weight.percent(from: birth) {
                        Text("\(percent) from birth").font(.footnote.weight(.semibold)).foregroundStyle(.quiet)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Text(weight.id == birth?.id ? "Birth weight" : earlier.map(weight.change) ?? "")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(.quiet)
                Text(weight.text).font(.body.weight(.heavy))
            }
            .fontDesign(.rounded)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .frame(minHeight: 32)
            .contentShape(.rect)
            .accessibilityElement(children: .combine)
            .accessibilityHint("Edits this weight")
        }
        .buttonStyle(.plain)
        .swipeActions {
            Button("Delete", systemImage: "trash", role: .destructive) { store.delete(weight) }
        }
    }
}

/// The weighings on a line, with the birth weight to compare them with.
struct WeightChart: View {
    /// Newest first.
    let weights: [Weight]
    let birth: Weight?

    var body: some View {
        let scale = Self.scale(weights.map(\.ounces))
        let isLong = weights.first!.at.timeIntervalSince(weights.last!.at) > 300 * 86400
        Chart {
            if let birth {
                RuleMark(y: .value("Birth weight", birth.ounces))
                    .foregroundStyle(.quiet)
                    .lineStyle(StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [1, 5]))
                    .annotation(position: .top, alignment: .leading, spacing: 2) {
                        // Beside the first dot. From there it nearly always goes down, out of its way.
                        Text("Birth weight").font(.caption.weight(.bold)).foregroundStyle(.quiet).padding(.leading, 18)
                    }
            }
            ForEach(weights) { weight in
                LineMark(x: .value("Day", weight.at), y: .value("Weight", weight.ounces))
                    .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
            }
            ForEach(weights) { weight in
                PointMark(x: .value("Day", weight.at), y: .value("Weight", weight.ounces))
                    .symbolSize(weight.id == weights.first?.id ? 110 : 60)
            }
        }
        .foregroundStyle(.weightText)
        .chartYScale(domain: scale.first!...scale.last!)
        .chartXScale(range: .plotDimension(padding: 8))
        .chartYAxis {
            AxisMarks(position: .trailing, values: scale) { mark in
                AxisGridLine().foregroundStyle(.quiet.opacity(0.2))
                AxisValueLabel {
                    if let ounces = mark.as(Double.self) { label(Self.pounds(ounces) + (ounces == scale.last ? " lb" : "")) }
                }
            }
        }
        .chartXAxis {
            AxisMarks(values: Self.days(weights.map(\.at))) { mark in
                // At the edges they stay inside, or they'd be left out.
                let day = mark.as(Date.self)
                AxisValueLabel(anchor: isSameDay(day, weights.first) ? .topTrailing : isSameDay(day, weights.last) ? .topLeading : .top, collisionResolution: .disabled) {
                    if let day { label(day.formatted(isLong ? .dateTime.month(.abbreviated).year() : .dateTime.month(.abbreviated).day())) }
                }
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        // Every one of them is in the list below.
        .accessibilityHidden(true)
    }

    private func isSameDay(_ day: Date?, _ weight: Weight?) -> Bool {
        guard let day, let weight else { return false }
        return Calendar.current.isDate(day, inSameDayAs: weight.at)
    }

    private func label(_ text: String) -> some View { Text(text).font(.caption.weight(.bold)).fontDesign(.rounded).foregroundStyle(.quiet) }

    /// Round numbers with every weighing between them, in ounces: half pounds to begin with, and pounds later on.
    static func scale(_ ounces: [Double]) -> [Double] {
        guard let least = ounces.min(), let most = ounces.max() else { return [0, 16] }
        let step = [8, 16, 32, 64, 128].first { (most - least) / $0 <= 4 } ?? 256.0
        let (low, high) = (((least - 2) / step).rounded(.down) * step, ((most + 2) / step).rounded(.up) * step)
        return Array(stride(from: max(0, low), through: high, by: step))
    }

    /// "7½"
    static func pounds(_ ounces: Double) -> String {
        let halves = Int((ounces / 8).rounded())
        return "\(halves / 2)\(halves % 2 == 1 ? "½" : "")"
    }

    /// At most three days, evenly apart, ending with the last one. More would run into each other on a phone.
    static func days(_ dates: [Date], calendar: Calendar = .current) -> [Date] {
        guard let first = dates.min(), let last = dates.max(),
              let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: first), to: calendar.startOfDay(for: last)).day else { return [] }
        let step = max(1, (days + 1) / 2)
        return stride(from: 0, through: days, by: step).reversed().compactMap { calendar.date(byAdding: .day, value: -$0, to: last) }.map { max($0, first) }
            // Born late in the evening, the next morning is right beside it.
            .filter { $0 == first || $0.timeIntervalSince(first) > last.timeIntervalSince(first) / 5 }
    }
}

/// On top of Details, below the questions.
struct WeightCard: View {
    @Environment(Store.self) private var store
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let weights = store.weights
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 7) {
                    Image(.scale).resizable().frame(width: 22, height: 22).foregroundStyle(.weightText).accessibilityHidden(true)
                    Text("Weight").font(.headline.weight(.heavy))
                }
                if let latest = weights.first {
                    Text(latest.text).font(.title2.weight(.heavy)).foregroundStyle(.weightText)
                    if weights.count > 1 { quiet(latest.changed(since: weights[1], today: store.today)) }
                } else {
                    quiet("Birth weight and weigh-ins")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if weights.count > 2, weights[0].at > weights[weights.count - 1].at, !typeSize.isAccessibilitySize { Sparkline(weights: weights).frame(width: 88, height: 40) }
        }
        .fontDesign(.rounded)
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
    }

    private func quiet(_ text: String) -> some View { Text(text).font(.subheadline.weight(.semibold)).foregroundStyle(.quiet) }
}

/// Only its shape, so without numbers.
private struct Sparkline: View {
    let weights: [Weight]

    var body: some View {
        Canvas { context, size in
            guard let first = weights.last?.at, let last = weights.first?.at, last > first,
                  let least = weights.map(\.ounces).min(), let most = weights.map(\.ounces).max() else { return }
            let edge = 5.0
            let points = weights.reversed().map { weight in
                CGPoint(x: edge + weight.at.timeIntervalSince(first) / last.timeIntervalSince(first) * (size.width - 2 * edge),
                        y: most == least ? size.height / 2 : edge + (most - weight.ounces) / (most - least) * (size.height - 2 * edge))
            }
            context.stroke(Path { $0.addLines(points) }, with: .color(.weightText), style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
            let end = points[points.count - 1]
            context.fill(Path(ellipseIn: CGRect(x: end.x - 4.5, y: end.y - 4.5, width: 9, height: 9)), with: .color(.weightText))
        }
        .accessibilityHidden(true)
    }
}

private struct NoWeights: View {
    @Environment(Store.self) private var store

    var body: some View {
        VStack(spacing: 14) {
            Group {
                if store.look == .cozy {
                    Image(.mascot).resizable().scaledToFit().frame(height: 76)
                } else {
                    Image(.scale).resizable().frame(width: 40, height: 40).foregroundStyle(.quiet)
                }
            }
            .accessibilityHidden(true)
            VStack(spacing: 4) {
                Text("No weights yet").font(.title3.weight(.heavy)).foregroundStyle(.ink)
                Text("Add one after each weigh-in, and see how they add up.").font(.subheadline.weight(.medium)).foregroundStyle(.quiet)
            }
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
        }
        .fontDesign(.rounded)
        .frame(maxWidth: .infinity)
    }
}
