#if DEBUG
import Foundation

extension Store {
    /// A week of believable entries, for previews and for launching with `-sample`.
    static func sample() -> Store {
        let defaults = UserDefaults(suiteName: "sample")!
        defaults.removePersistentDomain(forName: "sample")
        let store = Store(inMemory: true, defaults: defaults)
        if ProcessInfo.processInfo.arguments.contains("-empty") { return store }
        store.myName = "Mom"
        store.start(babyName: "Beanie")
        store.setBorn(.now - 9 * 86400)
        let notes: [Double: String] = [2: "Bad latch, Sleepy", 7.3: "Dark", 9.8: "Tar, Runny", 12: "Spit up, took it much faster than the last one", 20: "Blowout"]
        let day: [(Kind, Double, Double, String)] = [
            (.pee, 0, 1.5, "Dad"), (.left, 15, 2, "Mom"), (.both, 0, 4, "Dad"), (.breastMilk, 2, 4.5, "Dad"),
            (.right, 20, 7, "Mom"), (.pee, 0, 7.3, "Mom"), (.left, 15, 9.5, "Mom"), (.poop, 0, 9.8, "Dad"),
            (.breastMilk, 2.5, 12, "Dad"), (.pee, 0, 12.3, "Dad"), (.right, 15, 14.8, "Mom"), (.pee, 0, 17, "Mom"),
            (.left, 10, 17.5, "Mom"), (.both, 0, 20, "Dad"), (.right, 15, 20.5, "Mom"), (.formula, 2, 22.8, "Dad"),
            (.formula, 0.5, 14.5, "Dad"),
        ]
        if ProcessInfo.processInfo.arguments.contains("-busy") {
            // More than a screenful, all today, whatever time it is.
            let midnight = Calendar.current.startOfDay(for: .now)
            for (index, (kind, amount, _, who)) in day.reversed().enumerated() {
                store.add(LogEntry(kind: kind, amount: amount, at: midnight + Date.now.timeIntervalSince(midnight) * Double(index) / Double(day.count), by: who))
            }
            store.dismissToast()
            return store
        }
        for back in 0..<7 {
            for (index, (kind, amount, hours, who)) in day.enumerated() where (index + back) % 8 != 7 {
                store.add(LogEntry(kind: kind, amount: amount, at: .now - (Double(back) * 24 + hours) * 3600, by: who, note: notes[hours]))
            }
        }
        for (text, days, who, answer) in [
            ("Is all this sneezing okay?", 0.2, "Mom", nil), ("How long can she sleep before we wake her to eat?", 1.1, "Dad", nil),
            ("Do we need vitamin D drops if she gets both breast milk and formula? The hospital said yes, but the formula already has some in it, and we don’t want to give her too much.", 3, "Mom", nil),
            ("Is the peeling skin on her feet normal?", 4, "Dad", "Yes, it goes away by itself."), ("Can we call at night?", 5, "Mom", "Any time, on the main number. At night a nurse calls back within the hour."),
        ] as [(String, Double, String, String?)] {
            store.add(Question(text: text, at: .now - days * 86400, by: who, resolved: answer.map { _ in .now - days * 86400 + 3600 }, answer: answer))
        }
        // Down at first, as they all are, and then up.
        for (day, ounces) in [(0, 114), (2, 106), (4, 107), (6, 109), (8, 112)] as [(Double, Double)] {
            store.add(Weight(ounces: ounces, at: .now - (9 - day) * 86400 + 60, by: day < 3 ? "Mom" : "Dad", isBirth: day == 0))
        }
        store.dismissToast()
        return store
    }
}
#endif
