import Foundation
import Observation
import Testing
@testable import Beanie

private let calendar: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/New_York")!
    return calendar
}()

private func date(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
    calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
}

struct LogTests {
    @Test func countsEachDaySeparately() {
        let log = Log([
            LogEntry(kind: .left, amount: 15, at: date(25, 23, 55), by: "Mom"),
            LogEntry(kind: .handFed, amount: 2, at: date(26, 0, 5), by: "Dad"),
            LogEntry(kind: .both, at: date(26, 1), by: "Dad"),
            LogEntry(kind: .pee, at: date(26, 2), by: "Dad"),
        ], calendar: calendar)
        #expect(log.days.map(\.feeds) == [1, 1])
        #expect(log.days.map(\.diapers) == [2, 0])
        #expect(log.days[0].oldestFirst.map(\.kind) == [.handFed, .both, .pee])
        #expect(log.day(date(24, 12), calendar: calendar).entries.isEmpty)
    }

    @Test func offersTheOtherSideAndTheSameAmount() {
        #expect(Log().nextSide == .left)
        #expect(Log().lastAmount(.handFed) == 2)
        let log = Log([
            LogEntry(kind: .left, amount: 12, at: date(26, 1), by: "Mom"),
            LogEntry(kind: .handFed, amount: 3.5, at: date(26, 3), by: "Dad"),
        ])
        #expect(log.nextSide == .right)
        #expect(log.lastAmount(.right) == 12)
        #expect(log.lastAmount(.handFed) == 3.5)
    }

    @Test func namesDays() {
        let day = Day(start: calendar.startOfDay(for: date(25, 12)), entries: [])
        #expect(day.title(today: date(25, 1), calendar: calendar) == "Today")
        #expect(day.title(today: date(26, 0, 1), calendar: calendar) == "Yesterday")
    }

    @Test func writesAmounts() {
        #expect(Kind.left.text(15, in: .ml) == "15 min")
        #expect(Kind.handFed.text(2.5, in: .oz) == "2.5 oz")
        #expect(Kind.pee.text(0, in: .oz) == "")
    }
}

struct DraftTests {
    @Test func theClockMeansTheLastTimeItSaidThat() {
        let now = date(26, 0, 10) + 20
        var draft = Draft.newDiaper()
        #expect(draft.at(now) == now)
        draft.setClock(date(26, 23, 50), now: now, calendar: calendar)
        #expect(draft.at(now) == date(25, 23, 50))
        draft.setClock(date(26, 0, 5), now: now, calendar: calendar)
        #expect(draft.at(now) == date(26, 0, 5))
        // This minute, and one just ahead, aren't yesterday.
        draft.setClock(date(26, 0, 10), now: now, calendar: calendar)
        #expect(draft.at(now) == date(26, 0, 10))
        draft.setClock(date(26, 0, 11), now: now, calendar: calendar)
        #expect(draft.at(now) == now)
    }

    @Test func millilitresAreStoredAsOunces() {
        var draft = Draft(editing: LogEntry(kind: .handFed, amount: 2, at: .now, by: "Mom"), unit: .ml)
        #expect(draft.amount == 60)
        draft.amount = 70
        let saved = draft.entry(by: "Mom")!
        #expect(saved.amountText(in: .ml) == "70 ml")
        #expect(saved.amountText(in: .oz) == "2.3 oz")
        // Opening and saving it again changes nothing, in either unit.
        for unit in VolumeUnit.allCases { #expect(Draft(editing: saved, unit: unit).entry(by: "Mom") == saved) }
        // Nursing stays in minutes.
        #expect(Draft(editing: LogEntry(kind: .left, amount: 15, at: .now, by: "Mom"), unit: .ml).entry(by: "Mom")?.amount == 15)
    }

    @Test func changingToHandFedUsesOunces() {
        var draft = Draft(editing: LogEntry(kind: .left, amount: 20, at: .now, by: "Mom"), unit: .oz)
        draft.pick(.right, log: Log())
        #expect(draft.amount == 20)
        draft.pick(.handFed, log: Log())
        #expect(draft.amount == 2)
    }

    @Test func editingKeepsWhoLoggedIt() {
        let entry = LogEntry(kind: .pee, at: .now, by: "Dad")
        #expect(Draft(editing: entry, unit: .oz).entry(by: "Mom")?.by == "Dad")
        #expect(Draft(editing: entry, unit: .oz).entry(by: "Mom")?.id == entry.id)
    }
}

@MainActor struct StoreTests {
    let store: Store = {
        let store = Store(inMemory: true, defaults: UserDefaults(suiteName: UUID().uuidString)!)
        store.start(babyName: "Beanie")
        return store
    }()

    @Test func addsChangesDeletesAndUndoes() {
        var entry = LogEntry(kind: .left, amount: 15, at: .now, by: "Mom")
        store.add(entry)
        #expect(store.log.entries == [entry])

        let before = entry
        entry.kind = .handFed
        entry.amount = 2.5
        store.update(entry)
        #expect(store.log.entries == [entry])
        #expect(store.toast?.message == "Changed to Hand fed, 2.5 oz")
        store.undo()
        #expect(store.log.entries == [before])

        store.delete(entry.id)
        #expect(store.log.entries.isEmpty)
        store.undo()
        #expect(store.log.entries == [before])

        store.add(LogEntry(kind: .pee, at: .now, by: "Dad"))
        store.undo()
        #expect(store.log.entries == [before])
        #expect(store.toast == nil)
    }

    @Test func savingAnEntrySomeoneDeletedKeepsIt() {
        let entry = LogEntry(kind: .pee, at: .now, by: "Dad")
        store.add(entry)
        store.delete(entry.id)
        store.update(entry)
        #expect(store.log.entries == [entry])
    }

    @Test func aNewNameRedrawsTheScreens() async {
        await confirmation { redrawn in
            withObservationTracking { _ = store.babyName } onChange: { redrawn() }
            store.rename(baby: "Olive")
        }
        #expect(store.logTitle == "Olive’s log")
        store.rename(baby: "")
        #expect(store.logTitle == "Baby’s log")
    }

    @Test func keepsEachBabysLogApart() {
        store.add(LogEntry(kind: .pee, at: .now, by: "Mom"))
        store.start(babyName: "Poppy")
        #expect(store.babyName == "Poppy")
        #expect(store.log.entries.isEmpty)
        store.choose(store.babies[0])
        #expect(store.log.entries.count == 1)
    }
}
