import Foundation
import Observation
import SwiftUI
import Testing
import WidgetKit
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
        #expect(log.days[0].entries.map(\.kind) == [.pee, .both, .handFed])
        #expect(log.day(date(24, 12), calendar: calendar).entries.isEmpty)
    }

    @Test func guideSpeaksThisPhonesUnit() {
        #expect(FeedingGuide.ages.map { $0.each(.oz) } == ["2–10 ml", "5–15 ml", "1 oz", "1–2 oz", "2–3 oz", "3–4 oz", "3–4 oz"])
        #expect(FeedingGuide.ages.map { $0.each(.ml) } == ["2–10 ml", "5–15 ml", "30 ml", "30–60 ml", "60–90 ml", "90–120 ml", "90–120 ml"])
        #expect(FeedingGuide.ages.compactMap { $0.total(.oz) } == ["10–20 oz a day", "15–25 oz a day", "24–30 oz a day", "Varies, 18+ oz a day"])
    }

    @Test func averagesOnlyFullDays() {
        func pees(_ day: Int, _ count: Int) -> [LogEntry] { (0..<count).map { LogEntry(kind: .pee, at: date(day, 1, $0), by: "") } }
        // Nothing on the 25th counts; the 22nd, before there was a log, and the 23rd, when it started, don't.
        let log = Log(pees(23, 4) + pees(24, 5) + pees(26, 7), calendar: calendar)
        let days = log.lastDays(5, before: date(26, 12), calendar: calendar)
        #expect(days.map(\.diapers) == [0, 4, 5, 0, 7])
        #expect(days.map(log.hasStarted) == [false, true, true, true, true])
        #expect(log.average(\.diapers, of: days, today: date(26, 12), calendar: calendar) == 2.5)
        #expect(log.average(\.diapers, of: [days[4]], today: date(26, 12), calendar: calendar) == nil)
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

    @Test func saysHowLongAgo() {
        #expect(date(26, 1).ago(from: date(26, 3, 5)) == "2h 5m ago")
        #expect(date(26, 3, 5).ago(from: date(26, 3, 5) + 40) == "just now")
        #expect(date(26, 3, 5).ago(from: date(26, 3)) == "just now")
    }

    @Test func everyPhonePicksTheSameCopy() {
        let unsure = LogEntry(kind: .handFed, amount: 2, at: date(26, 1), by: "Dad")
        var sure = unsure
        sure.kind = .formula
        #expect(Log([unsure, sure]).entries == [sure])
        #expect(Log([sure, unsure]).entries == [sure])
    }

    @Test func countsACopiedEntryOnce() {
        let entry = LogEntry(kind: .pee, at: date(26, 1), by: "Mom")
        #expect(Log([entry, entry], calendar: calendar).day(date(26, 1), calendar: calendar).diapers == 1)
    }

    @Test func todayIncludesAPhoneThatRunsAhead() {
        let log = Log([LogEntry(kind: .pee, at: date(26, 0, 0) + 10, by: "Dad")], calendar: calendar)
        #expect(log.since(date(25, 23, 59), calendar: calendar).diapers == 1)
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
        // 1 ml, on a phone that shows ounces.
        #expect(LogEntry(kind: .handFed, amount: Kind.handFed.stored(1, in: .ml), at: .now, by: "").amountText(in: .oz) == "0.03 oz")
        #expect(Kind.handFed.shown(Log().lastAmount(.handFed, unit: .ml), in: .ml) == 5)
    }
}

/// The shapes are from a real note; the days and amounts are made up.
struct NoteTests {
    private let now = date(26, 4)

    private func read(_ note: String) -> [NoteReader.Found] { NoteReader(note, now: now, calendar: calendar).found }

    private func expect(_ line: String, _ kind: Kind, _ amount: Double, _ at: Date, sourceLocation: SourceLocation = #_sourceLocation) {
        let entries = read("12/24\n" + line).map(\.entry)
        #expect(entries.count == 1 && entries[0].kind == kind && abs(entries[0].amount - amount) < 0.001 && entries[0].at == at, "\(entries)", sourceLocation: sourceLocation)
    }

    @Test func readsFeeds() {
        expect("10:40 pm - right side for 12 minutes", .right, 12, date(24, 22, 40))
        expect("4-4:20 am - tried both, held right", .right, 20, date(24, 4))
        expect("4:10 am - 4:35 - brief latch on left, better latch on right", .bothSides, 25, date(24, 4, 10))
        expect("1:45am - 20 min one side and then the other", .bothSides, 40, date(24, 1, 45))
        expect("8:05am - 8:50: 10 minutes each side x 2.", .bothSides, 40, date(24, 8, 5))
        expect("9:10-9:40am: right side only.", .right, 30, date(24, 9, 10))
        expect("11:40-12:25pm: breast feed", .bothSides, 45, date(24, 11, 40))
        expect("8:25pm: breast, both sides. Burped after.", .bothSides, 0, date(24, 20, 25))
        expect("5:00pm: 3ml hand fed", .handFed, 0.1, date(24, 17))
        expect("6pm bottle 2 oz", .handFed, 2, date(24, 18))
        expect("6pm: 2 oz formula", .formula, 2, date(24, 18))
        expect("6pm: 2oz pumped breast milk by hand", .breastMilk, 2, date(24, 18))
    }

    @Test func splitsNursingFromTheSyringeButCountsOneFeed() {
        let found = read("12/24\n1:05am - 20 min on each side and 2.5ml hand feed").map(\.entry)
        #expect(found.map(\.kind) == [.bothSides, .handFed])
        #expect(found[0].amount == 40)
        #expect(found[1].amountText(in: .ml) == "2.5 ml")
        #expect(Log(found, calendar: calendar).days.first?.feeds == 1)
    }

    @Test func splitsTwoTimesOnOneLine() {
        let found = read("12/24\nAttempted at 3am - wouldn’t latch either side   3:36 am - 3:57 - left")
        #expect(found.map(\.isAttempt) == [true, false])
        #expect(found.map(\.entry.at) == [date(24, 3), date(24, 3, 36)])
    }

    @Test func theNightStaysUnderTheDateItStarted() {
        let found = read("12/25\n7:50pm: pee\n8:35: poop\n12:24 pm: left 5 min\n1:40am: 4ml hand fed")
        #expect(found.map(\.entry.at) == [date(25, 19, 50), date(25, 20, 35), date(26, 0, 24), date(26, 1, 40)])
        #expect(found.map { $0.doubt != nil } == [false, true, true, false])
    }

    @Test func readsDiapers() {
        #expect(read("12/24\nNo times kept: 2 pees and 3 poops throughout day").map(\.entry.kind) == [.pee, .pee, .poop, .poop, .poop])
        expect("4:50pm: big poop, black tar", .poop, 0, date(24, 16, 50))
        expect("2:45pm: pee and poop", .both, 0, date(24, 14, 45))
    }

    @Test func leavesOutWhatIsNotAnEntry() {
        let reader = NoteReader("Name\n12/24\n10:00: delivery!\n5:00pm: home for the first time", now: now, calendar: calendar)
        #expect(reader.found.isEmpty)
        #expect(reader.leftOut == ["Name", "10:00: delivery!", "5:00pm: home for the first time"])
    }

    @Test func handFeedsAloneAreNotNursing() {
        for line in ["3pm: bottle fed 2oz", "3pm: formula feed 2 oz", "3pm fed 2oz by hand", "3pm: 2oz formula, 1oz left", "- 3pm: bottle 2oz", "around 3pm: bottle 2oz", "3.00pm: bottle 2oz"] {
            let found = read("12/24\n" + line)
            #expect(found.count == 1 && found[0].entry.kind.isHandFed && found[0].entry.amount == 2 && found[0].entry.at == date(24, 15), "\(line): \(found)")
        }
        expect("3pm: 30ml BM", .breastMilk, 1, date(24, 15))
        #expect(read("12/24\n3pm: left 10 min, then 2oz bottle").map(\.entry.kind) == [.left, .handFed])
    }

    @Test func addsUpMinutes() {
        expect("3pm: 15 min left, 10 min right", .bothSides, 25, date(24, 15))
        expect("3pm: 20 min left then 10 on the other", .bothSides, 40, date(24, 15))
        expect("3pm: nursed 1.5 hours", .bothSides, 90, date(24, 15))
        expect("10 min left at 3pm", .left, 10, date(24, 15))
    }

    @Test func readsShorthand() {
        expect("3p: L 10 min, R 15 min", .bothSides, 25, date(24, 15))
        expect("3pm: 1/2 oz formula", .formula, 0.5, date(24, 15))
        expect("3pm: 1 1/2 oz formula", .formula, 1.5, date(24, 15))
        expect("15:30: pee", .pee, 0, date(24, 15, 30))
        expect("00:30: pee", .pee, 0, date(24, 0, 30))
        expect("2 oz formula at 3:15pm", .formula, 2, date(24, 15, 15))
        expect("3pm: 10 min left, burped a couple times", .left, 10, date(24, 15))
        expect("3pm: pee, no poop", .pee, 0, date(24, 15))
        #expect(read("12/24\n3pm: no pee or poop").isEmpty)
    }

    @Test func diapersNextToOtherWords() {
        expect("2:45pm: poop right after feed", .poop, 0, date(24, 14, 45))
        expect("2:45pm: both pee and poop", .both, 0, date(24, 14, 45))
        #expect(read("12/24\n6pm: still hasn't pooped").isEmpty)
    }

    @Test func readsHeadings() {
        for heading in ["12/24", "12/24/26", "12-24", "Dec 24", "December 24th", "Thursday, 12/24", "Thu Dec 24", "12/24 – home!", "Dec 24:"] {
            #expect(read("12/20\n" + heading + "\n9am: pee").map(\.entry.at) == [date(24, 9)], "\(heading)")
        }
        #expect(read("12/24 9am: pee").map(\.entry.at) == [date(24, 9)])
        #expect(read("12/24\n4-4:20 am left").map(\.entry.at) == [date(24, 4)])
    }

    @Test func aNewestFirstNoteStaysOnItsDay() {
        let found = read("12/24\n8pm: left\n11:30am: right\n9am: pee")
        #expect(found.map(\.entry.at) == [date(24, 20), date(24, 11, 30), date(24, 9)])
        #expect(found.map { $0.doubt != nil } == [false, true, true])
    }

    @Test func untimedDiapersKeepTheirIDs() {
        let morning = NoteReader("12/25\n2 pees", now: date(25, 8), calendar: calendar).found
        #expect(morning.allSatisfy { $0.entry.at == date(25, 8) })
        #expect(morning.map(\.id) == read("12/25\n2 pees").map(\.id))
    }

    @Test func datesAreInThePast() {
        #expect(read("12/27\n9am: pee").map(\.entry.at) == [calendar.date(byAdding: .year, value: -1, to: date(27, 9))!])
    }

    @Test func readingAgainGivesTheSameEntries() {
        let note = "12/24\n9am: pee\n9am: 2 pees"
        #expect(read(note) == read(note))
        #expect(Set(read(note).map(\.id)).count == 3)
    }
}

struct DraftTests {
    @Test func stepsToRoundAmounts() {
        // 50 ml, logged on a phone that uses millilitres.
        var draft = Draft(editing: LogEntry(kind: .handFed, amount: 50 / 30, at: .now, by: "Dad"), unit: .oz)
        draft.step(up: true)
        #expect(draft.amount == 2)
        draft.step(up: true)
        #expect(draft.amount == 2.5)
        draft.amount = 50 / 30
        draft.step(up: false)
        #expect(draft.amount == 1.5)
        for _ in 0..<5 { draft.step(up: false) }
        #expect(draft.amount == 0.5)

        // Millilitres go one at a time, there and back.
        var syringe = Draft(editing: LogEntry(kind: .handFed, amount: 5 / 30, at: .now, by: "Dad"), unit: .ml)
        for _ in 0..<3 { syringe.step(up: true) }
        #expect(syringe.amount == 8)
        for _ in 0..<9 { syringe.step(up: false) }
        #expect(syringe.amount == 1)
    }

    @Test func offersAnotherBottleAfterABottle() {
        let log = Log([LogEntry(kind: .left, amount: 12, at: date(26, 1), by: "Mom"), LogEntry(kind: .handFed, amount: 3, at: date(26, 3), by: "Dad")])
        let draft = Draft.newFeed(after: log, unit: .ml)
        // The note or older build that logged it didn't say which milk.
        #expect(draft.kind == .breastMilk)
        #expect(draft.amount == 90)
    }

    @Test func leftAndRightTogetherAreBothSides() {
        var draft = Draft(editing: LogEntry(kind: .left, amount: 20, at: .now, by: "Mom"), unit: .oz)
        func tap(_ kind: Kind) -> Kind? {
            draft.pick(kind, log: Log())
            return draft.kind
        }
        #expect(tap(.left) == .left)
        #expect(tap(.right) == .bothSides)
        #expect(tap(.left) == .right)
        #expect(tap(.right) == .right)
        #expect(tap(.left) == .bothSides)
        #expect(tap(.right) == .left)
        #expect(draft.amount == 20)
        #expect(tap(.handFed) == .breastMilk)
        #expect(tap(.right) == .right)
    }

    @Test func remembersTheMilk() {
        let log = Log([LogEntry(kind: .formula, amount: 2.5, at: date(26, 1), by: "Dad"), LogEntry(kind: .left, amount: 12, at: date(26, 3), by: "Mom")])
        var draft = Draft.newFeed(after: log, unit: .oz)
        #expect(draft.kind == .right)
        draft.pick(.handFed, log: log)
        #expect(draft.kind == .formula)
        #expect(draft.amount == 2.5)
        draft.amount = 3
        draft.pick(.breastMilk, log: log)
        draft.pick(.handFed, log: log)
        #expect(draft.kind == .breastMilk)
        #expect(draft.amount == 3)

        // An entry that never said keeps not saying, until somebody does.
        let old = LogEntry(kind: .handFed, amount: 2, at: date(26, 1), by: "Dad")
        #expect(Draft(editing: old, unit: .oz).entry(by: "Mom") == old)
    }

    @Test func theClockMeansTheLastTimeItSaidThat() {
        let now = date(26, 0, 10) + 20
        var draft = Draft.newDiaper()
        #expect(draft.at(now) == now)
        draft.setClock(date(26, 23, 50), now: now, calendar: calendar)
        #expect(draft.at(now) == date(25, 23, 50))
        draft.setClock(date(26, 0, 5), now: now, calendar: calendar)
        #expect(draft.at(now) == date(26, 0, 5))
        // This minute, and one a little ahead, aren't yesterday.
        draft.setClock(date(26, 0, 10), now: now, calendar: calendar)
        #expect(draft.at(now) == date(26, 0, 10))
        for ahead in [11, 13, 24] {
            draft.setClock(date(26, 0, ahead), now: now, calendar: calendar)
            #expect(draft.time == nil)
        }
        draft.setClock(date(26, 0, 40), now: now, calendar: calendar)
        #expect(draft.at(now) == date(25, 0, 40))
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

    @Test func editsToDifferentPartsBothSurvive() {
        let original = LogEntry(kind: .handFed, amount: 2, at: .now - 3600, by: "Mom")
        store.add(original)
        var dads = original
        dads.amount = 3
        store.update(dads, from: original)
        // Mom opened it before Dad's change arrived, and only moves the time.
        var moms = original
        moms.at = .now - 1800
        store.update(moms, from: original)
        #expect(store.log.entries.first?.amount == 3)
        #expect(store.log.entries.first?.at == moms.at)
        store.undo()
        #expect(store.log.entries == [dads])
    }

    @Test func twoEmptyLogsNeverBothGiveWay() throws {
        try arrive("Olive", createdAt: .now + 60)
        #expect(store.babies.count == 2)
    }

    private func arrive(_ name: String, createdAt: Date = .now - 86400) throws {
        let baby = Baby(context: store.container.viewContext)
        baby.id = UUID()
        baby.name = name
        baby.createdAt = createdAt
        try store.container.viewContext.save()
        store.refreshToday()
    }

    @Test func theRealLogReplacesAnEmptyOne() throws {
        try arrive("Olive")
        #expect(store.babies.count == 1)
        #expect(store.babyName == "Olive")
    }

    @Test func importsOnceAndUndoesTogether() {
        let own = LogEntry(kind: .pee, at: .now, by: "Mom")
        store.add(own)
        let entries = [LogEntry(kind: .left, amount: 10, at: .now - 7200, by: ""), LogEntry(kind: .poop, at: .now - 3600, by: "")]
        store.add(imported: entries)
        #expect(store.toast?.message == "Imported 2 entries")
        #expect(store.log.entries.count == 3)
        store.add(imported: entries)
        #expect(store.log.entries.count == 3)
        store.undo()
        #expect(store.log.entries.count == 3)
        #expect(store.log.hasLike(LogEntry(kind: .right, at: .now - 7300, by: "")))
        #expect(!store.log.hasLike(LogEntry(kind: .pee, at: .now - 7200, by: "")))
    }

    @Test func undoesAnImport() {
        store.add(imported: [LogEntry(kind: .left, amount: 10, at: .now, by: ""), LogEntry(kind: .poop, at: .now, by: "")])
        store.undo()
        #expect(store.log.entries.isEmpty)
    }

    @Test func logsFromAWidget() async throws {
        Quick.log = { [store] in store.quickLog($0) }
        defer { Quick.log = nil }
        store.myName = "Dad"
        _ = try await LogDiaper(.poop).perform()
        #expect(store.log.entries.map(\.kind) == [.poop])
        #expect(store.log.entries.first?.by == "Dad")
        #expect(store.quickLog(nil) == "Saved Left, 15 min")
        #expect(store.log.lastFeed?.kind == .left)
        #expect(store.log.lastFeed?.amount == 15)
        store.undo()
        #expect(store.log.lastFeed == nil)
        // Never claims to have logged what it couldn't.
        Quick.log = nil
        await #expect(throws: Quick.Failure.self) { _ = try await LogDiaper(.pee).perform() }
    }

    @Test func aLogWithEntriesIsKeptUntilRemoved() async throws {
        store.add(LogEntry(kind: .pee, at: .now, by: "Mom"))
        try arrive("Olive")
        #expect(store.babies.count == 2)
        #expect(store.babyName == "Beanie")
        try await store.removeLog()
        #expect(store.babies.count == 1)
        #expect(store.babyName == "Olive")
        // The last one can't be removed.
        try await store.removeLog()
        #expect(store.babies.count == 1)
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

    @Test func logsAndAnswersForSiri() {
        store.unit = .ml
        #expect(store.answer(for: store.log.lastFeed, none: "No feeds yet.") == "No feeds yet.")
        #expect(store.quickLog(.formula, amount: 60, at: .now - 3900) == "Saved Formula, 60 ml")
        #expect(store.log.entries.first?.amount == 2)
        #expect(store.answer(for: store.log.lastFeed, none: "").hasPrefix("Formula, 60 ml, 1 hour, 5 minutes ago, at "))
        // Twice as much as last time, or a lot by itself, is asked about first.
        #expect(!store.isUnusual(90, for: .formula))
        #expect(store.isUnusual(125, for: .breastMilk))
        #expect(!store.isUnusual(30, for: .left))
        #expect(store.isUnusual(50, for: .left))
        for kind in [FeedKind.left, .right, .bothSides, .breastMilk, .formula] { #expect(kind.kind.isFeed) }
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

/// Pictures of the widgets, to look at. They have to draw something, but that's all this can tell.
@MainActor struct WidgetPictures {
    @Test(arguments: [("small", WidgetFamily.systemSmall, 170.0, 170.0), ("medium", .systemMedium, 364, 170), ("lock", .accessoryRectangular, 172, 76)], [ColorScheme.light, .dark])
    func draws(widget: (name: String, family: WidgetFamily, width: Double, height: Double), scheme: ColorScheme) throws {
        let log = Log([LogEntry(kind: .left, amount: 15, at: .now - 7500, by: ""), LogEntry(kind: .both, at: .now - 3000, by: "")])
        let renderer = ImageRenderer(content: GlanceView(moment: Moment(date: .now, log: log), family: widget.family)
            .padding(widget.name == "lock" ? 0 : 16)
            .frame(width: widget.width, height: widget.height)
            .background(.card)
            .environment(\.colorScheme, scheme))
        renderer.scale = 2
        let png = try #require(renderer.uiImage?.pngData())
        Attachment.record(png, named: "widget \(widget.name) \(scheme).png")
    }

    @Test(arguments: [("small", WidgetFamily.systemSmall, 170.0), ("medium", .systemMedium, 364)], [ColorScheme.light, .dark])
    func drawsStats(widget: (name: String, family: WidgetFamily, width: Double), scheme: ColorScheme) throws {
        let noon = Calendar.current.startOfDay(for: .now) + 12 * 3600
        let log = Log(zip([3, 2, 1, 0], [(2, 1), (9, 6), (12, 8), (5, 3)]).flatMap { back, count in
            (0..<count.0).map { LogEntry(kind: .left, amount: 15, at: noon - Double(back) * 86400 + Double($0), by: "") }
                + (0..<count.1).map { LogEntry(kind: .pee, at: noon - Double(back) * 86400 + Double($0), by: "") }
        })
        let renderer = ImageRenderer(content: StatsView(moment: Moment(date: noon, log: log), family: widget.family)
            .padding(16)
            .frame(width: widget.width, height: 170)
            .background(.card)
            .environment(\.colorScheme, scheme))
        renderer.scale = 2
        let png = try #require(renderer.uiImage?.pngData())
        Attachment.record(png, named: "stats \(widget.name) \(scheme).png")
    }
}
