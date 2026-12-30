import AVFoundation
import CoreData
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

    @Test func guideDoesTheMath() {
        #expect(FeedingGuide.hours(8...12) == "2–3 hours")
        #expect(FeedingGuide.hours(6...10) == "2½–4 hours")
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

struct FeedTests {
    private func entry(_ kind: Kind, _ amount: Double, _ hour: Int, _ minute: Int, note: String? = nil) -> LogEntry {
        LogEntry(kind: kind, amount: amount, at: date(26, hour, minute), by: "Mom", note: note)
    }

    private func day(_ entries: LogEntry...) -> Day { Log(entries, calendar: calendar).day(date(26, 12), calendar: calendar) }

    @Test func aTopOffIsTheSameFeed() {
        // Logged as it began, and as it ended.
        #expect(day(entry(.left, 20, 3, 0), entry(.breastMilk, 1, 3, 25)).feeds == 1)
        #expect(day(entry(.left, 20, 3, 20), entry(.breastMilk, 1, 3, 25)).feeds == 1)
        // The other side right after the first, then a little extra.
        let long = day(entry(.left, 20, 3, 0), entry(.right, 20, 3, 22), entry(.formula, 1, 3, 50))
        #expect(long.feeds == 1)
        #expect(long.topOffs.count == 2)
        #expect(long.feedMarks == [.mixed])
        // Half an hour on each side, and the syringe after.
        #expect(day(entry(.bothSides, 60, 3, 0), entry(.breastMilk, 0.1, 4, 5)).feeds == 1)
        #expect(day(entry(.breastMilk, 2, 3, 0), entry(.formula, 1, 3, 20)).feeds == 1)
    }

    @Test func feedsApartStayApart() {
        #expect(day(entry(.left, 15, 3, 0), entry(.breastMilk, 2, 4, 0)).feeds == 2)
        // Nursing often is still nursing often.
        #expect(day(entry(.left, 15, 3, 0), entry(.right, 15, 3, 45), entry(.left, 15, 4, 30)).feeds == 3)
        // Bottles close together don't join up into one that lasts all day.
        #expect(day(entry(.formula, 1, 3, 0), entry(.formula, 1, 3, 25), entry(.formula, 1, 3, 50), entry(.formula, 1, 4, 15)).feeds == 2)
        // Logged at the same minute, whichever way they sort: the hand feed is the top-off.
        for _ in 0..<8 {
            let (nursed, extra) = (entry(.left, 20, 6, 0), entry(.formula, 0.5, 6, 0))
            #expect(day(nursed, extra).topOffs == [extra.id])
        }
        // Side after side with hardly a break: each time back on the first is a new feed.
        #expect(day(entry(.left, 20, 6, 0), entry(.right, 20, 6, 30), entry(.left, 20, 7, 0), entry(.right, 20, 7, 30), entry(.left, 20, 8, 0)).feeds == 3)
        #expect(day(entry(.bothSides, 30, 6, 0), entry(.left, 10, 6, 35)).feeds == 2)
        #expect(day().feeds == 0)
    }

    @Test func afterATopOffComesTheOtherSide() {
        let now = Date.now
        let nursed = LogEntry(kind: .left, amount: 15, at: now - 7200, by: "Mom"), extra = LogEntry(kind: .formula, amount: 1, at: now - 7200 + 1200, by: "Dad")
        #expect(Log([nursed, extra]).nextFeed == .right)
        #expect(Log([extra]).nextFeed == .formula)
    }

    @Test func theOtherSideAlsoComesNextAcrossMidnight() {
        let log = Log([LogEntry(kind: .left, amount: 15, at: date(25, 23, 50), by: ""), LogEntry(kind: .formula, amount: 1, at: date(26, 0, 10), by: "")], calendar: calendar)
        #expect(log.nextFeed == .right)
        // Each day still counts what was given on it, so its page adds up.
        #expect(log.days.map(\.feeds) == [1, 1])
    }

    @Test func aTopOffDoesNotMoveTheAmounts() {
        let now = Date.now
        func bottle(_ hoursAgo: Double, _ amount: Double) -> LogEntry { LogEntry(kind: .formula, amount: amount, at: now - hoursAgo * 3600, by: "") }
        let topOff = [LogEntry(kind: .left, amount: 15, at: now - 1800, by: ""), bottle(0.2, 0.5)]
        let bottles = [bottle(3, 3), bottle(6, 2.5), bottle(9, 4)]
        let log = Log(topOff + bottles, born: now - 20 * 86400)
        #expect(log.lastAmount(.formula) == 3)
        #expect(log.quickAmounts(.formula, unit: .oz) == [1.5, 2, 2.5, 3, 4])
        // One small bottle doesn't either.
        #expect(Log([bottle(1, 1)] + bottles, born: now - 20 * 86400).quickAmounts(.formula, unit: .oz) == [1.5, 2, 2.5, 3, 4])
        // When every one is a top-off, that's the usual amount.
        #expect(Log(topOff).lastAmount(.breastMilk) == 0.5)
    }

    @Test func aBirthdayIsTheSameDateAndTimeEverywhere() {
        let zones = ["Pacific/Auckland", "Pacific/Kiritimati", "America/New_York", "Pacific/Pago_Pago", "Asia/Kolkata"].map { TimeZone(identifier: $0)! }
        for from in zones {
            var here = Calendar(identifier: .gregorian)
            here.timeZone = from
            for hour in [0, 9, 23] {
                let picked = here.date(from: DateComponents(year: 2026, month: 12, day: 17, hour: hour))!
                for to in zones {
                    var there = Calendar(identifier: .gregorian)
                    there.timeZone = to
                    let read = Date.clock(of: Date.clock(of: picked, from: from, to: .gmt), from: .gmt, to: to)
                    #expect(there.dateComponents([.month, .day, .hour], from: read) == DateComponents(month: 12, day: 17, hour: hour))
                }
            }
        }
    }

    @Test func shadesSayWhatItWas() {
        let day = day(entry(.formula, 2, 1, 0), entry(.left, 15, 4, 0), entry(.pee, 0, 1, 0), entry(.both, 0, 2, 0), entry(.poop, 0, 3, 0), entry(.pee, 0, 4, 0))
        #expect(day.feedMarks == [.first, .second])
        #expect(day.diaperMarks == [.first, .first, .mixed, .second])
        #expect(day.diaperMarks.firstShare == 2.5)
        #expect(day.diaperMarks.spoken("pee", "poop") == "2 pee, 1 poop, 1 with both")
        #expect((day.wet, day.dirty) == (3, 2))
    }

    @Test func sumsUpADay() {
        let day = day(entry(.left, 20, 1, 0), entry(.breastMilk, 1.5, 1, 25), entry(.bothSides, 45, 5, 0), entry(.formula, 2, 9, 0), entry(.both, 0, 2, 0), entry(.pee, 0, 3, 0))
        #expect(day.feeds == 3)
        #expect(day.feedDetails(in: .oz).map(\.text) == ["2 breast, 1h 5m", "2 hand fed, 3.5 oz", "1 with a top-off", "1.5 oz breast milk", "2 oz formula"])
        #expect(day.feedDetails(in: .ml)[1].text == "2 hand fed, 105 ml")
        #expect(day.diaperDetails.map(\.text) == ["2 wet", "1 poop"])
        // It says when it doesn't know everything.
        #expect(self.day(entry(.left, 0, 1, 0), entry(.right, 10, 5, 0)).feedDetails(in: .oz).map(\.text) == ["2 breast, at least 10 min"])
        #expect(self.day(entry(.left, 0, 1, 0)).feedDetails(in: .oz).map(\.text) == ["1 breast"])
        #expect(self.day().feedDetails(in: .oz).isEmpty)
    }

    @Test func theNightLastsUntilMorning() {
        let log = Log([LogEntry(kind: .pee, at: date(25, 17), by: ""), LogEntry(kind: .left, amount: 15, at: date(25, 23, 50), by: ""), LogEntry(kind: .pee, at: date(26, 0, 10), by: "")], calendar: calendar)
        #expect(log.lastNight(date(26, 0, 40), calendar: calendar).map(\.at) == [date(25, 23, 50)])
        #expect(log.lastNight(date(26, 6, 59), calendar: calendar).count == 1)
        #expect(log.lastNight(date(26, 7), calendar: calendar).isEmpty)
        #expect(log.lastNight(date(25, 23, 55), calendar: calendar).isEmpty)
    }
}

struct MuseTests {
    private let now = date(26, 14, 30)
    private func read(_ text: String) throws -> [MuseLine] { try MuseLine.read(text, now: now, calendar: calendar) }

    @Test func putsTheLogInWords() {
        let log = Log([
            LogEntry(kind: .left, amount: 15, at: date(26, 13), by: "Mom", note: "Bad latch\nsleepy"),
            LogEntry(kind: .formula, amount: 2, at: date(26, 13, 20), by: "Dad"),
            LogEntry(kind: .both, at: date(25, 23), by: "Dad"),
            LogEntry(kind: .pee, at: date(23, 9), by: "Dad"),
        ], born: date(17, 3), calendar: calendar)
        #expect(log.text(unit: .ml, days: 3, now: now, calendar: calendar) == """
        Baby log as of Sat, Dec 26 at 2:30 PM EST, 2026.
        The baby is 9 days old.
        Last feed: Nursed left 15 min, Sat, Dec 26 at 1:00 PM; topped off with Formula 60 ml, Sat, Dec 26 at 1:20 PM.
        Last diaper: Pee and poop, Fri, Dec 25 at 11:00 PM.

        Each day. A feed with a top-off is one feed, though it’s listed under both breast and hand fed:
        Sat, Dec 26 so far: 1 feed, 0 diapers (1 breast, 15 min; 1 hand fed, 60 ml; 1 with a top-off)
        Fri, Dec 25: 0 feeds, 1 diaper (1 wet; 1 poop)
        Thu, Dec 24: 0 feeds, 0 diapers
        Wed, Dec 23 (the log starts this day): 0 feeds, 1 diaper (1 wet; 0 poop)

        Every entry so far, newest first:
        Sat, Dec 26 at 1:20 PM: Formula 60 ml (top-off)
        Sat, Dec 26 at 1:00 PM: Nursed left 15 min. Note: Bad latch sleepy
        Fri, Dec 25 at 11:00 PM: Pee and poop
        Wed, Dec 23 at 9:00 AM: Pee
        """)
        // Only today and yesterday.
        let short = log.text(unit: .ml, days: 1, now: now, calendar: calendar)
        #expect(short.contains("Every entry since Fri, Dec 25 at 12:00 AM") && !short.contains("Dec 24") && !short.contains("Dec 23"))
        #expect(short.contains("This covers today and the 1 day before. The log itself goes back further."))
        // Whatever number a shortcut fills in.
        for days in [Int.min, -2, 0, Int.max] { #expect(log.text(unit: .ml, days: days, now: now, calendar: calendar).contains("Sat, Dec 26 so far: 1 feed")) }
        #expect(Log().text(unit: .oz, days: 3, now: now, calendar: calendar).hasSuffix("Nothing logged yet."))
        // The second side is no top-off.
        let both = Log([LogEntry(kind: .left, amount: 10, at: date(26, 13), by: ""), LogEntry(kind: .right, amount: 8, at: date(26, 13, 12), by: "")], calendar: calendar)
            .text(unit: .oz, days: 3, now: now, calendar: calendar)
        #expect(both.contains("1:00 PM; then Nursed right 8 min") && both.contains("(same feed as the one before)") && !both.contains("topped off"))
    }

    @Test func readsWhatMuseWrites() throws {
        #expect(try read("Beanie log: 2026-12-26 14:10 formula 3 oz") == [MuseLine(kind: .formula, amount: 3, at: date(26, 14, 10), note: nil)])
        #expect(try read("\n**Beanie log:** 2026-12-26 09:05 Breast milk 60\u{A0}ml - spit up a little**") == [MuseLine(kind: .breastMilk, amount: 2, at: date(26, 9, 5), note: "spit up a little")])
        #expect(try read("beanie log: 2026-12-26 04:50 both sides 20 mins\nBeanie log: 2026-12-26 5:15 pee and poop.").map(\.kind) == [.bothSides, .both])
        #expect(try read("Beanie log: now formula 3 oz - spit up").first == MuseLine(kind: .formula, amount: 3, at: now, note: "spit up"))
        // Nursing that's just over began its minutes ago. Any other time is when it began.
        #expect(try read("Beanie log: now left 15 min").first?.at == now - 15 * 60)
        // One side after the other. The same one twice is only Muse repeating itself.
        #expect(try read("Beanie log: now left 10 min\nBeanie log: now right 15 min").map(\.at) == [now - 25 * 60, now - 15 * 60])
        #expect(try read("Beanie log: now left 15 min\nBeanie log: now left 15 min").map(\.at) == [now - 15 * 60, now - 15 * 60])
        #expect(try read("Beanie log: 2026-12-26 14:10 left 15 min").first?.at == date(26, 14, 10))
        // A clock that runs a little ahead.
        #expect(try read("Beanie log: 2026-12-26 14:33 pee").first?.at == date(26, 14, 33))
    }

    @Test func theSameLineIsTheSameEntryOnEveryPhone() {
        func line(_ kind: Kind, _ minute: Int) -> MuseLine { MuseLine(kind: kind, amount: 0, at: date(26, 14, minute), note: nil) }
        #expect(line(.pee, 10).id == line(.pee, 10).id)
        #expect(Set([line(.pee, 10).id, line(.pee, 11).id, line(.poop, 10).id]).count == 3)
    }

    @Test func theHourThatComesTwiceIsTheLaterOne() throws {
        let first = calendar.date(from: DateComponents(year: 2026, month: 11, day: 1, hour: 1, minute: 30))!
        func at(_ now: Date) throws -> Date? { try MuseLine.read("Beanie log: 2026-11-01 01:30 pee", now: now, calendar: calendar).first?.at }
        #expect(try at(first + 600) == first)
        #expect(try at(first + 4200) == first + 3600)
    }

    @Test func refusesWhatIsNotExactlyRight() {
        func unclear(_ problem: MuseLine.Problem) -> Bool { if case .unclear = problem { true } else { false } }
        func time(_ problem: MuseLine.Problem) -> Bool { if case .time = problem { true } else { false } }
        func amount(_ problem: MuseLine.Problem) -> Bool { if case .amount = problem { true } else { false } }
        func noLine(_ problem: MuseLine.Problem) -> Bool { problem == .noLine }
        let line = "2026-12-26 14:10"
        let cases: [(String, (MuseLine.Problem) -> Bool)] = [
            ("Baby log as of Sat, Dec 26", noLine),
            ("Okay, I won’t log Beanie log: \(line) formula 3 oz.", noLine),
            ("Beanie log: formula 3 oz", unclear),
            ("Beanie log: \(line) formula 3 oz or 4", unclear),
            ("Beanie log: \(line) formula 3 oz - or 2 oz?", unclear),
            ("Beanie log: \(line) left 15 min - right 10 min", unclear),
            ("Beanie log: \(line) pee Beanie log: \(line) poop", unclear),
            ("Beanie log: \(line) pee...", unclear),
            (Array(repeating: "Beanie log: \(line) pee", count: 5).joined(separator: "\n"), { $0 == .tooMany }),
            ("Beanie log: \(line) pee 3 oz", unclear),
            ("Beanie log: \(line) formula", amount),
            ("Beanie log: \(line) formula 15 min", amount),
            ("Beanie log: \(line) left 3 oz", amount),
            ("Beanie log: \(line) formula 0 oz", amount),
            ("Beanie log: 2026-12-26 18:00 pee", time),
            ("Beanie log: 2026-12-26 25:00 pee", time),
            // Meant as ten past two in the afternoon.
            ("Beanie log: 2026-12-26 02:10 pee", time),
            ("Beanie log: 2020-01-01 14:10 formula 3 oz", time),
            ("Should I log this?\nBeanie log: \(line) formula 3 oz", unclear),
            ("Beanie log: \(line) formula 3 oz\nBeanie: \(line) pee", unclear),
        ]
        for (text, isRight) in cases {
            #expect(throws: (any Error).self, "\(text)") { try read(text) }
            do { _ = try read(text) } catch { #expect((error as? MuseLine.Problem).map(isRight) == true, "\(text): \(error)") }
        }
    }
}

@MainActor struct AgeTests {
    private func stage(_ day: Int, _ hour: Int = 1) -> Stage? { Stage(born: date(1, 12), now: date(day, hour), calendar: calendar) }

    @Test func followsTheGuide() {
        // Born at noon on the 1st: by the hour, and weeks 2 and 3 from 8 days old.
        #expect([(1, 13), (2, 11), (2, 12), (3, 11), (3, 12), (6, 11), (6, 12), (9, 11), (9, 12), (31, 12)].map { stage($0.0, $0.1) }
            == [.firstDay, .firstDay, .secondDay, .secondDay, .thirdDay, .thirdDay, .seventhDay, .seventhDay, .firstMonth, .firstMonth])
        // Without a time it's noon, also before noon that day.
        #expect(stage(1, 8) == .firstDay)
        #expect(Stage(born: date(1, 12), now: date(1, 12) + 31 * 86400, calendar: calendar) == .firstHalfYear)
        #expect(Stage(born: date(1, 12), now: date(1, 12) + 183 * 86400, calendar: calendar) == .older)
        #expect(Stage(born: date(2, 12), now: date(1, 12), calendar: calendar) == nil)
        #expect(Stage.allCases.count == FeedingGuide.ages.count)
        // What's offered first is what the guide says for that age.
        for (stage, age) in zip(Stage.allCases, FeedingGuide.ages) {
            let ounces = stage.usualAmount(.oz), range = age.milliliters.map { $0.lowerBound / 30...$0.upperBound / 30 } ?? age.ounces!
            #expect(range.contains(ounces), "\(age.name): \(ounces)")
        }
    }

    @Test func offersWhatSuitsTheAgeAndTheBaby() {
        #expect(Stage.seventhDay.quickAmounts(.oz, near: nil) == [1, 1.5, 2, 2.5, 3])
        #expect(Stage.seventhDay.quickAmounts(.ml, near: 60) == [30, 45, 60, 75, 90])
        // One who takes less, or more, than most.
        #expect(Stage.seventhDay.quickAmounts(.ml, near: 15) == [10, 20, 30, 45, 60])
        #expect(Stage.seventhDay.quickAmounts(.oz, near: 5) == [2, 3, 4, 5, 6])
        #expect(Stage.firstDay.quickAmounts(.ml, near: 0.5) == [1, 3, 5, 10])
        #expect(Stage.older.quickAmounts(.oz, near: 12) == [3, 4, 5, 6, 8])
        for stage in Stage.allCases { for unit in VolumeUnit.allCases { #expect(stage.quickAmounts(unit) == stage.quickAmounts(unit).sorted()) } }

        let now = Date.now
        #expect(Log().quickAmounts(.formula, unit: .ml) == VolumeUnit.ml.quickAmounts)
        #expect(Log(born: now - 40 * 86400).quickAmounts(.formula, unit: .oz) == [2, 3, 4, 5, 6])
        #expect(Log(born: now - 40 * 86400).lastAmount(.formula) == 3)
        #expect(Log(born: now - 40 * 86400).quickAmounts(.left, unit: .oz) == [5, 10, 15, 20, 30])
        #expect(Log([LogEntry(kind: .formula, amount: 1, at: now, by: "")], born: now - 40 * 86400).quickAmounts(.formula, unit: .oz) == [1, 1.5, 2, 2.5, 3])
    }

    @Test func saysHowOld() {
        #expect(DaySummary.age(born: date(1, 12), on: date(1, 0), calendar: calendar) == "Born this day")
        #expect(DaySummary.age(born: date(1, 12), on: date(2, 0), calendar: calendar) == "1 day old")
        #expect(DaySummary.age(born: date(1, 12), on: date(14, 0), calendar: calendar) == "13 days old")
        #expect(DaySummary.age(born: date(1, 12), on: date(22, 0), calendar: calendar) == "3 weeks old")
        #expect(DaySummary.age(born: date(1, 12), on: date(1, 0) + 100 * 86400, calendar: calendar) == "3 months old")
        #expect(DaySummary.age(born: date(5, 12), on: date(1, 0), calendar: calendar) == nil)
        #expect(DaySummary.age(born: nil, on: date(1, 0), calendar: calendar) == nil)
    }
}

struct NoteTextTests {
    @Test func readsBackWhatItWrote() {
        for text in ["Tar", "Tar, Runny", "Tar, more than usual, I think", "more than usual, Tar", "Bad latch, Bad latch", "tar"] {
            #expect(NoteDraft(text).text == text)
        }
        #expect(NoteDraft("Tar, Runny, a lot").picked == ["Tar", "Runny"])
        #expect(NoteDraft("Tar, Runny, a lot").words == "a lot")
        #expect(NoteDraft().text == nil)
        var note = NoteDraft()
        note.toggle("Fussy")
        note.words = " spit up\ntwice "
        #expect(note.text == "Fussy, spit up twice")
        note.toggle("Fussy")
        note.words = "  "
        #expect(note.text == nil)
    }

    @Test func offersWhatFits() {
        #expect(NoteDraft.choices(for: .left, isFeed: true, stage: nil).contains("Bad latch"))
        #expect(!NoteDraft.choices(for: .formula, isFeed: true, stage: nil).contains("Bad latch"))
        #expect(NoteDraft.choices(for: .poop, isFeed: false, stage: .firstDay).first == "Tar")
        #expect(NoteDraft.choices(for: .poop, isFeed: false, stage: .firstMonth).last == "Tar")
        #expect(!NoteDraft.choices(for: .pee, isFeed: false, stage: nil).contains("Tar"))
        // A new diaper isn't pee or poop yet, so each is there, once.
        let all = NoteDraft.choices(for: nil, isFeed: false, stage: nil)
        #expect(Set(all).count == all.count && Set(all).isSubset(of: NoteDraft.pee + NoteDraft.poop + ["Tar"]))
        // Everything offered is recognized when it's read back.
        for kind in Kind.allCases {
            for choice in NoteDraft.choices(for: kind, isFeed: kind.isFeed, stage: nil) { #expect(NoteDraft(choice).picked == [choice]) }
        }
    }

    @Test func aDraftKeepsItsNote() {
        let entry = LogEntry(kind: .poop, at: date(26, 1), by: "Dad", note: "Tar, a lot")
        #expect(Draft(editing: entry, unit: .oz).entry(by: "Mom") == entry)
    }

    @Test func widgetsStillReadWhatAnOlderVersionLeft() throws {
        let old = #"{"entries":[{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","kind":"pee","amount":0,"at":0,"by":""}]}"#
        #expect(try JSONDecoder().decode(Snapshot.self, from: Data(old.utf8)).entries.first?.note == nil)
    }
}

/// The logs already on people's phones have to open in this version, with everything in them.
@MainActor struct UpdateTests {
    @Test func opensALogFromBeforeNotes() throws {
        let folder = try #require(Bundle(for: Baby.self).url(forResource: "Beanie", withExtension: "momd"))
        let old = try #require(NSManagedObjectModel(contentsOf: folder.appending(path: "Beanie.mom")))
        #expect(old.entitiesByName["Entry"]?.attributesByName["note"] == nil)
        #expect(Store.model.entitiesByName["Entry"]?.attributesByName["note"] != nil)
        #expect(Store.model.entitiesByName["Baby"]?.attributesByName["born"] != nil)
        let file = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).sqlite")
        defer { for end in ["", "-shm", "-wal"] { try? FileManager.default.removeItem(atPath: file.path() + end) } }

        func open(_ model: NSManagedObjectModel) throws -> NSPersistentContainer {
            let container = NSPersistentContainer(name: "Old", managedObjectModel: model)
            let description = NSPersistentStoreDescription(url: file)
            description.setOption(true as NSNumber, forKey: NSPersistentHistoryTrackingKey)
            description.shouldAddStoreAsynchronously = false
            container.persistentStoreDescriptions = [description]
            var failure: Error?
            container.loadPersistentStores { failure = $1 }
            if let failure { throw failure }
            return container
        }
        let id = UUID()
        do {
            let container = try open(old)
            let baby = NSEntityDescription.insertNewObject(forEntityName: "Baby", into: container.viewContext)
            baby.setValue("Olive", forKey: "name")
            let entry = NSEntityDescription.insertNewObject(forEntityName: "Entry", into: container.viewContext)
            entry.setValuesForKeys(["id": id, "kind": "formula", "amount": 2.0, "at": date(26, 1), "by": "Dad", "baby": baby])
            try container.viewContext.save()
            for store in container.persistentStoreCoordinator.persistentStores { try container.persistentStoreCoordinator.remove(store) }
        }
        let container = try open(Store.model)
        let entry = try #require(try container.viewContext.fetch(NSFetchRequest<NSManagedObject>(entityName: "Entry")).first)
        #expect(entry.value(forKey: "id") as? UUID == id)
        #expect(entry.value(forKey: "amount") as? Double == 2)
        #expect(entry.value(forKey: "note") == nil)
        #expect((entry.value(forKey: "baby") as? NSManagedObject)?.value(forKey: "name") as? String == "Olive")
        entry.setValue("Spit up", forKey: "note")
        try container.viewContext.save()
    }
}

struct DraftTests {
    @Test func stepsToRoundAmounts() {
        // 50 ml, logged on a phone that uses millilitres.
        var draft = Draft(editing: LogEntry(kind: .handFed, amount: 50 / 30, at: .now, by: "Dad"), unit: .oz)
        draft.step(.handFed, up: true)
        #expect(draft.amount == 2)
        draft.step(.handFed, up: true)
        #expect(draft.amount == 2.5)
        draft.volume = 50 / 30
        draft.step(.handFed, up: false)
        #expect(draft.amount == 1.5)
        // The first days are fractions of an ounce.
        for _ in 0..<2 { draft.step(.handFed, up: false) }
        #expect(draft.amount == 0.75)
        for _ in 0..<5 { draft.step(.handFed, up: false) }
        #expect(draft.amount == 0.25)
        for _ in 0..<4 { draft.step(.handFed, up: true) }
        #expect(draft.amount == 1.5)

        // Millilitres go one at a time, there and back.
        var syringe = Draft(editing: LogEntry(kind: .handFed, amount: 5 / 30, at: .now, by: "Dad"), unit: .ml)
        for _ in 0..<3 { syringe.step(.handFed, up: true) }
        #expect(syringe.amount == 8)
        for _ in 0..<9 { syringe.step(.handFed, up: false) }
        #expect(syringe.amount == 1)
        // A bottle goes by five.
        syringe.volume = 28
        for _ in 0..<4 { syringe.step(.handFed, up: true) }
        #expect(syringe.amount == 40)
        for _ in 0..<4 { syringe.step(.handFed, up: false) }
        #expect(syringe.amount == 28)
    }

    @Test func offersAnotherBottleAfterABottle() {
        let log = Log([LogEntry(kind: .left, amount: 12, at: date(26, 1), by: "Mom"), LogEntry(kind: .handFed, amount: 3, at: date(26, 3), by: "Dad")])
        let draft = Draft.newFeed(after: log, unit: .ml)
        // The note or older build that logged it didn't say which milk.
        #expect(log.nextFeed == .breastMilk)
        #expect(draft.volume == 90)
        // So it doesn't talk about when nursing started, either.
        #expect(!draft.startsBefore && draft.at(date(26, 4)) == date(26, 4))
        // Changing an amount says which it is before a side or milk does.
        var changed = draft
        changed.step(.nursed, up: true)
        #expect(changed.startsBefore)
        changed.step(.handFed, up: true)
        #expect(!changed.startsBefore)
    }

    @Test func eachWayToFeedKeepsItsOwnAmount() {
        let log = Log([LogEntry(kind: .formula, amount: 2.5, at: date(26, 1), by: "Dad"), LogEntry(kind: .left, amount: 12, at: date(26, 3), by: "Mom")])
        var draft = Draft.newFeed(after: log, unit: .oz)
        // Nothing is chosen before it's tapped.
        #expect(draft.kind == nil && draft.entry(by: "Mom") == nil)
        #expect(draft.minutes == 12 && draft.volume == 2.5)
        draft.step(.nursed, up: true)
        draft.step(.handFed, up: true)
        #expect(draft.kind == nil)
        draft.kind = .right
        #expect(draft.entry(by: "Mom")?.amount == 15)
        draft.kind = .formula
        #expect(draft.entry(by: "Mom")?.amount == 3)
        // Another amount for the same kind changes nothing else. One for the other kind doesn't say which side or milk.
        draft.step(.handFed, up: true)
        #expect(draft.kind == .formula)
        draft.step(.nursed, up: true)
        #expect(draft.kind == nil && draft.entry(by: "Mom") == nil)
        // Editing one kind offers last time's amount for the other.
        draft = Draft(editing: log.entries[0], unit: .oz, log: log)
        #expect(draft.amount == 12)
        draft.kind = .breastMilk
        #expect(draft.amount == 2.5)
        // Changing the other kind's amount means it was that kind.
        draft = Draft(editing: log.entries[0], unit: .oz, log: log)
        draft.step(.nursed, up: true)
        #expect(draft.kind == .left)
        draft.step(.handFed, up: true)
        #expect(draft.kind == .formula && draft.amount == 3)
        draft.set(.nursed, to: 20)
        #expect(draft.kind == .left && draft.amount == 20)
        draft = Draft(editing: LogEntry(kind: .left, amount: 20, at: .now, by: "Mom"), unit: .oz)
        draft.kind = .breastMilk
        #expect(draft.amount == 2)
    }

    @Test func anEntryKeepsNotSayingWhichMilk() {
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

    @Test func nursingGoesByFiveMinutes() {
        var draft = Draft(editing: LogEntry(kind: .left, amount: 12, at: .now, by: "Mom"), unit: .ml)
        draft.step(.nursed, up: false)
        #expect(draft.minutes == 10)
        draft.step(.nursed, up: false)
        #expect(draft.minutes == 5 && !draft.canGoDown(.nursed))
        for _ in 0..<3 { draft.step(.nursed, up: true) }
        #expect(draft.minutes == 20)
        // From a time in between, to the next one.
        draft.set(.nursed, to: 22)
        draft.step(.nursed, up: true)
        #expect(draft.minutes == 25)
    }

    @Test func nursingStartedItsMinutesAgo() {
        let now = date(26, 15)
        var draft = Draft.newFeed(after: Log(), unit: .oz)
        #expect(draft.at(now) == date(26, 14, 45))
        draft.kind = .right
        draft.set(.nursed, to: 20)
        #expect(draft.entry(by: "Mom", now: now)?.at == date(26, 14, 40))
        #expect(draft.at(date(26, 0, 5)) == date(25, 23, 45))
        // Nobody says how long a bottle took.
        draft.kind = .formula
        #expect(draft.at(now) == now)
        // Put aside, it ended when it was picked, however its minutes change.
        draft.kind = .left
        draft.end = date(26, 14, 30)
        draft.step(.nursed, up: true)
        #expect(draft.at(now) == date(26, 14, 5))
        // A time someone sets is when it began, and stays.
        draft.setClock(date(26, 14, 20), now: now, calendar: calendar)
        draft.set(.nursed, to: 30)
        #expect(draft.at(now) == date(26, 14, 20))
        draft.setClock(date(26, 15), now: now, calendar: calendar)
        #expect(draft.at(now) == now)
        // A little ahead means it's only starting.
        draft.setClock(date(26, 15, 5), now: now, calendar: calendar)
        #expect(draft.at(now) == now)
        // Changing how long an old one took doesn't move it.
        var old = Draft(editing: LogEntry(kind: .left, amount: 15, at: date(26, 9), by: "Mom"), unit: .oz)
        old.set(.nursed, to: 25)
        #expect(old.at(now) == date(26, 9))
    }

    @Test func theSideThatEndedLastDecidesTheNext() {
        // Logged one right after the other: the longer right side seems to have begun first.
        let left = LogEntry(kind: .left, amount: 10, at: date(26, 14, 50), by: "Mom"), right = LogEntry(kind: .right, amount: 20, at: date(26, 14, 40) + 5, by: "Mom")
        #expect(Log([left, right]).nextSide == .left)
        #expect(Log([left, right]).lastNursed == .right)
        #expect(Log([left, right]).days.first?.feeds == 1)
        let long = LogEntry(kind: .left, amount: 50, at: date(26, 14, 10) + 5, by: "Mom"), short = LogEntry(kind: .right, amount: 10, at: date(26, 14, 50), by: "Mom")
        #expect(Log([long, short]).nextSide == .right)
    }

    @Test func millilitresAreStoredAsOunces() {
        var draft = Draft(editing: LogEntry(kind: .handFed, amount: 2, at: .now, by: "Mom"), unit: .ml)
        #expect(draft.amount == 60)
        draft.volume = 70
        let saved = draft.entry(by: "Mom")!
        #expect(saved.amountText(in: .ml) == "70 ml")
        #expect(saved.amountText(in: .oz) == "2.3 oz")
        // Opening and saving it again changes nothing, in either unit.
        for unit in VolumeUnit.allCases { #expect(Draft(editing: saved, unit: unit).entry(by: "Mom") == saved) }
        // Nursing stays in minutes.
        #expect(Draft(editing: LogEntry(kind: .left, amount: 15, at: .now, by: "Mom"), unit: .ml).entry(by: "Mom")?.amount == 15)
    }

    @Test func editingKeepsWhoLoggedIt() {
        let entry = LogEntry(kind: .pee, at: .now, by: "Dad")
        #expect(Draft(editing: entry, unit: .oz).entry(by: "Mom")?.by == "Dad")
        #expect(Draft(editing: entry, unit: .oz).entry(by: "Mom")?.id == entry.id)
    }
}

struct ExportTests {
    private func lines(_ export: Export) -> [String] { export.csv.components(separatedBy: "\r\n") }

    @Test func putsEverythingInOneTable() {
        let log = Log([
            LogEntry(kind: .left, amount: 15, at: date(26, 15, 10), by: "Mom", note: "Bad latch, Sleepy"),
            LogEntry(kind: .formula, amount: 0.1, at: date(26, 15, 10), by: "Dad"),
            LogEntry(kind: .handFed, at: date(27, 0, 5), by: "Dad"),
            LogEntry(kind: .both, at: date(26, 16), by: "Dad", note: "Tar"),
        ], born: date(25, 9, 30), calendar: calendar)
        let weights = [Weight(ounces: 106.5, at: date(28, 9), by: "Dad"), Weight(ounces: 114, at: date(25, 9, 31), by: "Mom", isBirth: true)]
        let questions = [
            Question(text: "Is this okay?", at: date(26, 20), by: "Mom"),
            Question(text: "Can we call at night?", at: date(26, 19), by: "Dad", resolved: date(28, 10), answer: "Yes, \"any time\""),
        ]
        var export = Export(log: log, questions: questions, weights: weights, babyName: "Beanie", unit: .oz, timeZone: calendar.timeZone)
        #expect(lines(export) == [
            "\u{FEFF}Date,Time,Category,Details,Minutes,Hand fed (oz),Weight (oz),Note,Logged by,Answer,Resolved",
            "2026-12-25,09:30,Born,Beanie,,,,,,,",
            "2026-12-25,09:31,Weight,\"7 lb 2 oz, birth weight\",,,114,,Mom,,",
            "2026-12-26,15:10,Feed,Left,15,,,\"Bad latch, Sleepy\",Mom,,",
            "2026-12-26,15:10,Feed,Formula,,0.1,,,Dad,,",
            "2026-12-26,16:00,Diaper,Pee and poop,,,,Tar,Dad,,",
            "2026-12-26,19:00,Question,Can we call at night?,,,,,Dad,\"Yes, \"\"any time\"\"\",2026-12-28 10:00",
            "2026-12-26,20:00,Question,Is this okay?,,,,,Mom,,",
            "2026-12-27,00:05,Feed,Hand fed,,,,,Dad,,",
            "2026-12-28,09:00,Weight,6 lb 11 oz,,,106.5,,Dad,,",
            "",
        ])
        export.unit = .ml
        #expect(lines(export)[0].contains("Hand fed (ml)"))
        #expect(lines(export)[4] == "2026-12-26,15:10,Feed,Formula,,3,,,Dad,,")
    }

    @Test func wordsStayWords() {
        func note(_ note: String) -> String {
            let csv = Export(log: Log([LogEntry(kind: .pee, at: date(26, 1), by: "Dad", note: note)]), questions: [], weights: [], babyName: "", unit: .oz, timeZone: calendar.timeZone).csv
            return String(csv.split(separator: "Pee,,,,")[1].dropLast(",Dad,,\r\n".count))
        }
        #expect(note("Größe 🍼") == "Größe 🍼")
        #expect(note("one\ntwo") == "\"one\ntwo\"")
        #expect(note("one\r\ntwo") == "\"one\r\ntwo\"")
        #expect(note("=1+1") == "'=1+1")
        #expect(note("- fussy, then slept") == "\"'- fussy, then slept\"")
    }
}

@MainActor struct StoreTests {
    let store: Store = {
        let store = Store(inMemory: true, defaults: UserDefaults(suiteName: UUID().uuidString)!)
        store.start(babyName: "Beanie")
        return store
    }()

    @Test func keepsItsLook() {
        #expect(store.look == .cozy)
        store.look = .simple
        #expect(Store(inMemory: true, defaults: store.defaults).look == .simple)
    }

    @Test func followsItsPersonToAnotherDevice() {
        final class Account: AccountValues {
            var values: [String: String] = [:]
            func string(forKey key: String) -> String? { values[key] }
            func set(_ value: String?, forKey key: String) { values[key] = value }
            func synchronize() -> Bool { true }
        }
        func device(_ account: Account, _ has: [String: String] = [:]) -> Store {
            let defaults = UserDefaults(suiteName: UUID().uuidString)!
            has.forEach { defaults.set($1, forKey: $0) }
            return Store(inMemory: true, defaults: defaults, account: account)
        }
        // A phone from before this was kept hands over what it has, and no more.
        let account = Account()
        let phone = device(account, ["myName": "Dad", "unit": "ml"])
        #expect(account.values == ["myName": "Dad", "unit": "ml"])
        // A new iPad knows who it is.
        let pad = device(account)
        #expect(pad.myName == "Dad" && pad.unit == .ml && pad.look == .cozy)
        // One set up before iCloud answered says nothing until it does, and then follows.
        let late = Account()
        let early = device(late)
        #expect(early.myName.isEmpty && late.values.isEmpty)
        late.values = account.values
        early.takeFromAccount()
        #expect(early.myName == "Dad")
        #expect(early.defaults.string(forKey: "myName") == "Dad")
        // Later choices go both ways.
        pad.look = .simple
        phone.takeFromAccount()
        #expect(phone.look == .simple)
    }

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

    @Test func exportsToAFile() throws {
        #expect(!store.hasSomethingToExport)
        store.add(LogEntry(kind: .pee, at: .now, by: "Dad"))
        #expect(store.hasSomethingToExport)
        store.rename(baby: "A/B \"C\"")
        let file = try store.export(now: Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 26, hour: 12))!)
        #expect(file.lastPathComponent == "A-B -C-’s log 2026-12-26.csv")
        #expect(try String(contentsOf: file, encoding: .utf8).contains(",Diaper,Pee,"))
        // Only the latest is kept.
        let next = try store.export(now: date(28, 12))
        #expect(try FileManager.default.contentsOfDirectory(atPath: next.deletingLastPathComponent().path) == [next.lastPathComponent])
    }

    @Test func questionsStayOutOfTheLog() throws {
        store.add(LogEntry(kind: .pee, at: .now, by: "Dad"))
        let asked = Date(timeIntervalSinceReferenceDate: 800_000_000)
        let question = Question(text: "Is she warm enough?", at: asked, by: "Mom")
        store.add(question)
        #expect(store.questions == [question])
        #expect(store.log.entries.map(\.kind) == [.pee])
        #expect(store.toast?.message == "Question saved")
        // Versions from before there were questions read entries like this, and leave out what they don't know.
        #expect(Kind(rawValue: Question.kind) == nil)

        // Resolved, with nothing more to say about it.
        var resolved = question
        resolved.resolved = asked + 60
        store.update(resolved, from: question)
        #expect(store.questions == [resolved])
        var answered = resolved
        answered.answer = "Yes.\nOne layer more than us."
        store.update(answered, from: resolved)
        #expect(store.questions == [answered])
        #expect(store.toast?.message == "Note saved")
        // Back on the list and resolved again, the note stays.
        var again = answered
        again.resolved = nil
        store.update(again, from: answered)
        #expect(store.questions == [again])
        store.update(answered, from: again)
        #expect(store.questions == [answered])
        store.update(resolved, from: answered)
        #expect(store.questions == [resolved])
        store.update(question, from: resolved)
        #expect(store.toast?.message == "Back on the list")
        #expect(store.questions == [question])

        store.delete(question)
        #expect(store.questions.isEmpty)
        store.undo()
        #expect(store.questions == [question])
        #expect(store.log.entries.count == 1)
    }

    @Test func twoPeopleCanChangeOneQuestion() throws {
        let original = Question(text: "Vitamin D?", at: .now, by: "Mom")
        store.add(original)
        var dads = original
        (dads.resolved, dads.answer) = (Date(timeIntervalSinceReferenceDate: 800_000_000), "Yes, daily")
        store.update(dads, from: original)
        // Opened before that arrived.
        var moms = original
        moms.text = "Vitamin D drops?"
        store.update(moms, from: original)
        #expect(store.questions.map(\.text) == ["Vitamin D drops?"])
        #expect(store.questions.map(\.answer) == ["Yes, daily"])
        #expect(store.questions[0].resolved != nil)
        // Each in an entry of its own, so iCloud never has to choose between a new wording and an answer.
        let rows = try store.context.fetch(Entry.fetchRequest())
        #expect(Set(rows.map(\.note)) == ["Vitamin D drops?", "Yes, daily"])
        #expect(Set(rows.map(\.id)) == [original.id])
        // Both resolved it offline: the one that says something counts.
        let other = Entry(context: store.context)
        (other.id, other.kind, other.at, other.note, other.amount) = (original.id, Question.answerKind, original.at, "", 900_000_000)
        #expect(Question.all(in: rows + [other]).map(\.answer) == ["Yes, daily"])
        store.context.delete(other)
        // Deleted by one while the other changed it.
        store.delete(store.questions[0])
        #expect(try store.context.count(for: Entry.fetchRequest()) == 0)
        store.update(moms, from: original)
        #expect(store.questions.map(\.text) == ["Vitamin D drops?"])
    }

    @Test func weightsStayOutOfTheLog() throws {
        store.add(LogEntry(kind: .pee, at: .now, by: "Dad"))
        let day = Date(timeIntervalSinceReferenceDate: 800_000_000)
        let first = Weight(ounces: 114, at: day, by: "Mom"), second = Weight(ounces: 106, at: day + 2 * 86400, by: "Dad")
        store.add(first)
        #expect(store.toast?.message == "Saved 7 lb 2 oz")
        store.add(second)
        #expect(store.weights == [second, first])
        // Among the diapers it would be counted as one. Versions from before there were weights skip it.
        #expect(store.log.entries.map(\.kind) == [.pee])
        #expect(store.log.days.map(\.diapers) == [1])
        #expect(store.questions.isEmpty)
        #expect(Kind(rawValue: Weight.kind) == nil)

        var changed = second
        changed.ounces = 107
        store.update(changed, from: second)
        #expect(store.toast?.message == "Changed to 6 lb 11 oz")
        #expect(store.weights == [changed, first])
        store.undo()
        #expect(store.weights == [second, first])

        store.delete(first)
        #expect(store.toast?.message == "Deleted 7 lb 2 oz")
        #expect(store.weights == [second])
        store.undo()
        #expect(store.weights == [second, first])

        var birth = first
        birth.isBirth = true
        store.update(birth, from: first)
        #expect(store.weights == [second, birth])
        #expect(store.weights.atBirth(nil) == birth)
    }

    @Test func twoPeopleCanChangeOneWeight() throws {
        let original = Weight(ounces: 114, at: Date(timeIntervalSinceReferenceDate: 800_000_000), by: "Mom")
        store.add(original)
        var dads = original, moms = original
        dads.ounces = 116
        store.update(dads, from: original)
        // Opened before that arrived.
        moms.at += 3600
        store.update(moms, from: original)
        #expect(store.weights == [Weight(id: original.id, ounces: 116, at: moms.at, by: "Mom")])
        // Deleted by one while the other changed it.
        store.delete(original)
        #expect(try store.context.count(for: Entry.fetchRequest()) == 0)
        store.update(moms, from: original)
        #expect(store.weights == [moms])
    }

    @Test func weightsReadTheWayPeopleSayThem() {
        #expect([125, 112, 15, 124.6].map(Weight.text) == ["7 lb 13 oz", "7 lb", "15 oz", "7 lb 13 oz"])
        func weight(_ ounces: Double, _ day: Int) -> Weight { Weight(ounces: ounces, at: date(day, 12), by: "Mom") }
        let birth = weight(114, 3), all = [weight(125, 24), weight(120, 19), weight(115, 14), weight(106, 5), birth]
        #expect(all[0].change(from: all[1]) == "+5 oz")
        #expect(all[3].change(from: birth) == "−8 oz")
        #expect(all[0].change(from: all[3]) == "+1 lb 3 oz")
        #expect(birth.change(from: birth) == "No change")
        #expect(all.map { $0.percent(from: birth) } == ["+9.6%", "+5.3%", "+0.9%", "−7%", nil])
        #expect(weight(228, 24).percent(from: birth) == "+100%")
        #expect(all[0].changed(since: all[1], today: date(24, 18), calendar: calendar) == "+5 oz since Saturday")
        #expect(all[0].changed(since: weight(125, 23), today: date(24, 18), calendar: calendar) == "Same as yesterday")

        #expect(weight(116, 24).changed(since: Weight(ounces: 114, at: date(24, 8), by: ""), today: date(24, 18), calendar: calendar).hasPrefix("+2 oz since "))
        #expect(!weight(116, 24).changed(since: Weight(ounces: 114, at: date(24, 8), by: ""), today: date(24, 18), calendar: calendar).contains("today"))
        // In another time zone it may be another day, and then it's still the birth weight.
        let marked = Weight(ounces: 114, at: date(3, 21), by: "", isBirth: true)
        #expect([weight(106, 5), marked].atBirth(date(4, 2), calendar: calendar) == marked)
        // Later that day doesn't make it another birth weight.
        #expect(([weight(113, 4)] + [Weight(ounces: 112, at: date(3, 20), by: ""), birth]).atBirth(date(3, 4), calendar: calendar) == birth)
        #expect(all.atBirth(date(2, 4), calendar: calendar) == nil)
        #expect(all.atBirth(nil) == nil)
        #expect(all.before(date(19, 12))?.ounces == 115)
        #expect(all.before(date(24, 18), except: all[0].id) == all[1])

        #expect(all.summary(born: date(3, 4), calendar: calendar)?.hasPrefix("+11 oz (+9.6%) from birth weight. About 1 oz a day since ") == true)
        // Not counted from the days when they all lose some.
        #expect(([weight(115, 13)] + all.suffix(2)).summary(born: date(3, 4), calendar: calendar) == "+1 oz (+0.9%) from birth weight")
        #expect(all.summary(born: nil) == nil)
        // A week later, but earlier in the day.
        #expect([Weight(ounces: 122, at: date(21, 9), by: ""), Weight(ounces: 115, at: date(14, 15), by: ""), birth].summary(born: date(3, 4), calendar: calendar)?.contains("About 1 oz a day") == true)
        #expect(Array(all.suffix(2)).summary(born: date(3, 4), calendar: calendar) == "−8 oz (−7%) from birth weight")
        #expect([birth].summary(born: date(3, 4), calendar: calendar) == "At birth")
        #expect([birth].summary(born: nil) == nil)
        #expect([Weight]().summary(born: nil) == nil)
    }

    @Test func weightChartHasRoundNumbers() {
        #expect(WeightChart.scale([114, 106, 125]) == [104, 112, 120, 128])
        #expect(WeightChart.scale([112]) == [104, 112, 120])
        #expect(WeightChart.scale([114, 330]) == [64, 128, 192, 256, 320, 384])
        #expect([104, 112].map(WeightChart.pounds) == ["6½", "7"])
        #expect(WeightChart.days([date(3, 12), date(24, 9)], calendar: calendar) == [date(13, 9), date(24, 9)])
        #expect(WeightChart.days([date(4, 12), date(24, 9)], calendar: calendar) == [date(4, 12), date(14, 9), date(24, 9)])
        #expect(WeightChart.days([date(3, 12), date(4, 9)], calendar: calendar) == [date(3, 12), date(4, 9)])
        // Late one evening, and early in the morning two days on: the day between would be over the first.
        #expect(WeightChart.days([date(3, 23), date(5, 1)], calendar: calendar) == [date(3, 23), date(5, 1)])
        #expect(WeightChart.days([date(3, 12), date(3, 18)], calendar: calendar) == [date(3, 18)])
        for length in 1...60 { #expect(WeightChart.days([date(1, 12), date(1, 12) + Double(length) * 86400], calendar: calendar).count <= 3) }
    }

    @Test func whatIsLeftToAskComesFirst() {
        func question(_ text: String, _ day: Int, resolved: Int? = nil) -> Question {
            Question(text: text, at: date(day, 12), by: "Mom", resolved: resolved.map { date($0, 12) })
        }
        let all = [question("a", 20), question("b", 24, resolved: 25), question("c", 23), question("d", 19, resolved: 26)]
        #expect(Question.inOrder(all).map(\.text) == ["c", "a", "d", "b"])
        // Two copies of one, after a deletion crossed with an edit.
        var copy = all[0]
        copy.resolved = date(26, 12)
        #expect(Question.inOrder([all[0], copy]) == [copy])
        #expect(Question.inOrder([copy, all[0]]) == [copy])
        #expect(all[0].asked(today: date(20, 18), calendar: calendar).hasPrefix("Mom, today at "))
        #expect(all[0].asked(today: date(21, 18), calendar: calendar).hasPrefix("Mom, yesterday at "))
        #expect(all[0].asked(today: date(23, 18), calendar: calendar).hasPrefix("Mom, Sunday at "))
        #expect(Question(text: "a", at: date(20, 12), by: "").asked(today: date(20, 18), calendar: calendar).hasPrefix("Today at "))
    }

    @Test func soundKeepsItsLengthWhenConverted() throws {
        let from = try #require(AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 1))
        let to = try #require(AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16000, channels: 1, interleaved: true))
        let converter = Converter(to: to)
        var frames = 0
        for _ in 0..<50 {
            let buffer = try #require(AVAudioPCMBuffer(pcmFormat: from, frameCapacity: 4800))
            buffer.frameLength = 4800
            frames += Int(converter.convert(buffer)?.frameLength ?? 0)
        }
        // Five seconds, give or take what's still inside.
        #expect(abs(frames - 80000) < 200)
    }

    @Test func hearsWordsAsTheySettle() {
        var heard = Heard()
        heard.take(.init(text: "Is it", isSettled: false))
        heard.take(.init(text: "Is it okay", isSettled: false))
        #expect(heard.text == "Is it okay" && heard.settled.isEmpty)
        heard.take(.init(text: "Is she okay?", isSettled: true))
        heard.take(.init(text: " And", isSettled: false))
        #expect(heard.text == "Is she okay? And")
        // Without a space of its own.
        heard.take(.init(text: "And warm", isSettled: true))
        heard.take(.init(text: "?", isSettled: false))
        #expect(heard.text == "Is she okay? And warm?")
        #expect("Also: ".adding(heard.text) == "Also: Is she okay? And warm?")
        #expect("Typed".adding("") == "Typed" && "".adding(" Said ") == "Said")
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

    @Test func keepsNotesThroughEverything() {
        let entry = LogEntry(kind: .poop, at: .now - 60, by: "Mom", note: "Tar")
        store.add(entry)
        #expect(store.log.entries == [entry])
        // Dad adds to the note while Mom, who opened it before, fixes the time.
        var dads = entry, moms = entry
        dads.note = "Tar, Blowout"
        store.update(dads, from: entry)
        moms.at = .now - 1800
        store.update(moms, from: entry)
        #expect(store.log.entries.first?.note == "Tar, Blowout")
        store.delete(entry.id)
        store.undo()
        #expect(store.log.entries.first?.note == "Tar, Blowout")
        dads.note = nil
        store.update(dads)
        #expect(store.log.entries.first?.note == nil)
        store.undo()
        #expect(store.log.entries.first?.note == "Tar, Blowout")
    }

    @Test func givesMuseTheLogEveryTime() throws {
        #expect(store.museUpdate().hasSuffix("Nothing logged yet."))
        store.add(LogEntry(kind: .formula, amount: 2, at: .now - 600, by: "Dad"))
        #expect(store.museUpdate(isFresh: false).contains("may be missing"))
        // Also when nothing changed, or a shortcut run twice would send a blank email.
        for _ in 0..<2 { #expect(store.museUpdate().contains("Formula 2 oz")) }
        #expect(!store.museUpdate().contains("Dad"))
        #expect(store.museQuestion("Is that a lot?").hasPrefix("Is that a lot?\n\nAnswer from this log.\n\nBaby log as of"))
    }

    @Test func logsFromMuseOnce() throws {
        func when(_ ago: Double) -> String {
            let parts = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day, .hour, .minute], from: .now - ago * 60)
            return String(format: "%04d-%02d-%02d %02d:%02d", parts.year!, parts.month!, parts.day!, parts.hour!, parts.minute!)
        }
        #expect(try store.logMuse("Beanie log: \(when(30)) formula 3 oz - Spit up") .hasPrefix("Saved Formula, 3 oz, "))
        #expect(store.log.entries.first?.note == "Spit up")
        // Again, or logged by hand while waiting for it.
        for again in ["\(when(30)) formula 3 oz", "\(when(26)) formula 4 oz", "\(when(26)) breast milk 3 oz"] {
            #expect(try store.logMuse("Beanie log: \(again)").hasPrefix("Already logged: Formula, 3 oz, "))
        }
        #expect(store.log.entries.count == 1)
        // One bad line, and none of them count. Nor do amounts that Siri would ask about.
        #expect(throws: MuseLine.Problem.self) { try store.logMuse("Beanie log: \(when(5)) pee\nBeanie log: \(when(5)) left") }
        #expect(throws: MuseLine.Problem.self) { try store.logMuse("Beanie log: \(when(5)) formula 12 oz") }
        #expect(store.log.entries.count == 1)
        #expect(throws: MuseLine.Problem.self) { try store.logMuse("Beanie log: \(when(5)) left 50 min") }
        // One side after the other is no repeat.
        let said = try store.logMuse("Beanie log: \(when(5)) left 10 min\nBeanie log: \(when(1)) right 10 min\nBeanie log: now pee")
        #expect(said.contains("Saved Left, 10 min, ") && said.contains("Saved Right, 10 min, ") && said.contains("Saved Pee, "))
        #expect(store.log.entries.count == 4)
    }

    @Test func museKnowsBothSidesLoggedByHandAsOne() throws {
        _ = store.quickLog(.bothSides, amount: 30)
        #expect(!(try store.logMuse("Beanie log: now left 15 min\nBeanie log: now right 15 min").contains("Saved")))
        #expect(store.log.entries.count == 1)
    }

    @Test func aGivenTimeIsWhenNursingBegan() {
        let time = Date.now - 3600
        _ = store.quickLog(.left, amount: 15, at: time)
        #expect(abs(store.log.lastFeed!.at.timeIntervalSince(time)) < 1)
        _ = store.quickLog(.formula, amount: 2)
        #expect(abs(store.log.lastFeed!.at.timeIntervalSinceNow) < 5)
    }

    @Test func museKnowsAFeedLoggedByHandWithOtherMinutes() throws {
        _ = store.quickLog(.left, amount: 25)
        #expect(try store.logMuse("Beanie log: now left 10 min").hasPrefix("Already logged: Left, 25 min, "))
        #expect(store.log.entries.count == 1)
    }

    @Test func remembersTheBirthday() {
        #expect(store.log.stage() == nil)
        store.setBorn(.now)
        #expect(store.log.stage() == .firstDay)
        #expect(Calendar.current.isDateInToday(store.born!))
        let born = Date.now - 6 * 86400
        store.setBorn(born)
        #expect(store.log.stage() == .seventhDay)
        #expect(abs(store.born!.timeIntervalSince(born)) < 60)
        store.setBorn(nil)
        #expect(store.born == nil)
        #expect(store.log.born == nil)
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
        #expect(abs(store.log.lastFeed!.at.timeIntervalSinceNow + 15 * 60) < 5)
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
        let log = Log(zip([3, 2, 1, 0], [(2, 1), (9, 6), (12, 8), (5, 3)]).flatMap { back, count -> [LogEntry] in
            let start = noon - Double(back) * 86400
            // An hour apart, or they'd be one feed.
            let feeds = (0..<count.0).map { index in
                LogEntry(kind: index % 3 == 2 ? .formula : .left, amount: 15, at: start + Double(index - 6) * 3600, by: "")
            }
            let kinds: [Kind] = [.pee, .both, .poop]
            return feeds + (0..<count.1).map { index in LogEntry(kind: kinds[index % 3], at: start + Double(index), by: "") }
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

struct EntrySheetTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func aTopOffAtTheSameMinuteIsAboveItsFeed() {
        for _ in 0..<20 {
            let nursed = LogEntry(kind: .bothSides, amount: 20, at: now, by: "")
            let topOff = LogEntry(kind: .breastMilk, amount: 0.5, at: now, by: "")
            #expect(Log([nursed, topOff]).entries.map(\.kind) == [.breastMilk, .bothSides])
        }
    }

    @Test func aNewFeedOffersNotesForEitherWay() {
        let choices = NoteDraft.choices(for: nil, isFeed: true, stage: nil)
        #expect(Set(choices) == Set(NoteDraft.nursing + NoteDraft.byHand))
        #expect(Set(choices).count == choices.count)
    }

    @Test func minutesAreRememberedAfterABottle() {
        let log = Log([
            LogEntry(kind: .formula, amount: 2, at: now, by: ""),
            LogEntry(kind: .bothSides, amount: 0, at: now - 3 * 3600, by: ""),
            LogEntry(kind: .bothSides, amount: 30, at: now - 6 * 3600, by: ""),
        ])
        #expect(Draft.newFeed(after: log, unit: .oz).minutes == 30)
    }
}
