import SwiftUI

/// What babies usually need, by age. Every number comes from the Cleveland Clinic page linked at the bottom;
/// what that page doesn't say isn't here either.
struct FeedingGuide: View {
    /// By itself, over whatever was open.
    struct Sheet: View {
        @Environment(\.dismiss) private var dismiss
        var body: some View { NavigationStack { FeedingGuide().toolbar { Button("Done") { dismiss() } } } }
    }

    @Environment(Store.self) private var store

    static let source = URL(string: "https://my.clevelandclinic.org/health/articles/9693-feeding-your-baby-the-first-year")!

    struct Age: Identifiable {
        let name: String
        /// The first days are syringes, so always millilitres. Later ones are ounces, shown in this phone's unit.
        var milliliters: ClosedRange<Double>?
        var ounces: ClosedRange<Double>?
        var daily: ClosedRange<Double>?
        var atLeast: Double?
        var id: String { name }

        func each(_ unit: VolumeUnit) -> String {
            if let milliliters { return Self.text(milliliters, .ml) }
            return ounces.map { Self.text($0, in: unit) } ?? ""
        }

        func total(_ unit: VolumeUnit) -> String? {
            if let atLeast { return "Varies, \(Self.text(atLeast...atLeast, in: unit).replacing(" ", with: "+ ")) a day" }
            return daily.map { "\(Self.text($0, in: unit)) a day" }
        }

        private static func text(_ ounces: ClosedRange<Double>, in unit: VolumeUnit) -> String {
            let scale = unit == .ml ? VolumeUnit.mlPerOunce : 1
            return text(ounces.lowerBound * scale...ounces.upperBound * scale, unit)
        }

        private static func text(_ range: ClosedRange<Double>, _ unit: VolumeUnit) -> String {
            let (low, high) = (Int(range.lowerBound), Int(range.upperBound))
            return "\(low == high ? "\(low)" : "\(low)–\(high)") \(unit.rawValue)"
        }
    }

    static let ages = [
        Age(name: "First 24 hours", milliliters: 2...10),
        Age(name: "24 to 48 hours", milliliters: 5...15),
        Age(name: "72 hours", ounces: 1...1),
        Age(name: "Day 7", ounces: 1...2, daily: 10...20),
        Age(name: "Weeks 2 and 3", ounces: 2...3, daily: 15...25),
        Age(name: "1 to 6 months", ounces: 3...4, daily: 24...30),
        Age(name: "6 months and up", ounces: 3...4, atLeast: 18),
    ]

    var body: some View {
        let stage = store.log.stage()
        List {
            section("How much, each feed") {
                ForEach(Array(Self.ages.enumerated()), id: \.offset) { index, age in
                    let isNow = index == stage?.rawValue
                    HStack {
                        Text(age.name).bold()
                        if isNow {
                            Text("Now").font(.caption.weight(.heavy)).foregroundStyle(.white)
                                .padding(.horizontal, 8).padding(.vertical, 3).background(.feed, in: .capsule)
                        }
                        Spacer()
                        VStack(alignment: .trailing) {
                            Text(age.each(store.unit)).bold().foregroundStyle(.feedText)
                            if let total = age.total(store.unit) { Text(total).font(.caption).foregroundStyle(.quiet) }
                        }
                    }
                    .accessibilityElement(children: .combine)
                    .listRowBackground(isNow ? Color.feedTint : .card)
                }
            }
            section("How often, first two months") {
                often("Breastfed", 8...12)
                often("Formula", 6...10)
            }
            section("Hungry or full?") {
                fact("Hungry", "Hands to mouth, smacking lips, turning toward the breast, fussing. Crying comes late.")
                fact("Full", "Closes their mouth, turns away, relaxes their hands.")
                fact("Too much", "Spit-up, gas or a sore tummy can mean they had more than they needed.")
            }
            section("Later") {
                fact("Around 6 months", "Solid foods can start, when they sit up with little help and hold their head steady.")
                fact("Not in the first year", "Honey, cow’s milk to drink, or juice. Never put cereal in a bottle.")
            }
            section("Call your pediatrician") {
                fact("Any time you’re unsure", "Especially if they seem to eat too little or too much, or poop is watery or has mucus. If they were born early or have a medical condition, ask what’s right for them.")
            }
            Section {
                Link(destination: Self.source) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Cleveland Clinic").bold()
                            Text("Feeding Your Baby: The First Year").font(.subheadline).foregroundStyle(.quiet)
                        }
                        Spacer()
                        Image(systemName: "arrow.up.right").accessibilityHidden(true)
                    }
                }
            } footer: {
                Text("Summarized from this page, last updated in September 2023. It measured the amounts with breast milk. Every baby is different, and this isn’t medical advice.")
            }
            .listRowBackground(Color.card)
        }
        .fontDesign(.rounded)
        .scrollContentBackground(.hidden)
        .background(.ground)
        .navigationTitle("Feeding guide")
        .toolbarTitleDisplayMode(.inline)
        .foregroundStyle(.ink)
    }

    private func section(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        Section {
            content().fontDesign(.rounded)
        } header: {
            Text(title).font(.title3.weight(.heavy)).fontDesign(.rounded).foregroundStyle(.ink).textCase(nil)
        }
        .listRowBackground(Color.card)
    }

    private func often(_ name: String, _ times: ClosedRange<Int>) -> some View {
        HStack {
            Text(name).bold()
            Spacer()
            VStack(alignment: .trailing) {
                Text("Every \(Self.hours(times))").bold().foregroundStyle(.feedText)
                Text("\(times.lowerBound)–\(times.upperBound) times a day").font(.caption).foregroundStyle(.quiet)
            }
        }
        .accessibilityElement(children: .combine)
    }

    /// 8 to 12 times a day is every 2–3 hours, to the half hour.
    static func hours(_ times: ClosedRange<Int>) -> String {
        func text(_ times: Int) -> String {
            let halves = Int((48 / Double(times)).rounded())
            return "\(halves / 2)\(halves % 2 == 1 ? "½" : "")"
        }
        return "\(text(times.upperBound))–\(text(times.lowerBound)) hours"
    }

    private func fact(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).bold()
            Text(text).font(.subheadline).foregroundStyle(.quiet)
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }
}
