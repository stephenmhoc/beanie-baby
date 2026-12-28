import Foundation

/// Something to ask the pediatrician.
struct Question: Identifiable, Equatable, Sendable {
    var id = UUID()
    var text: String
    var at: Date
    var by: String
    /// Nil while it's still to be asked.
    var resolved: Date?
    /// What the pediatrician said, if anyone noted it.
    var answer: String?

    /// To ask first, then what's resolved, each newest first. Two copies of one question sort the same way on every phone.
    private var order: (Int, Date, String, String) { (resolved == nil ? 1 : 0, resolved ?? at, id.uuidString, "\(text) \(answer ?? "")") }

    static func inOrder(_ questions: [Question]) -> [Question] {
        // Of two copies, one that's resolved knows more.
        var seen = Set<UUID>()
        let one = questions.sorted { ($0.resolved != nil ? 1 : 0, $0.order.3) > ($1.resolved != nil ? 1 : 0, $1.order.3) }.filter { seen.insert($0.id).inserted }
        return one.sorted { $0.order > $1.order }
    }

    /// This question with only what differs between two others, so two people's changes to different parts both survive.
    func applying(changesFrom a: Question, to b: Question) -> Question {
        var new = self
        if a.text != b.text { new.text = b.text }
        if a.resolved != b.resolved { new.resolved = b.resolved }
        if a.answer != b.answer { new.answer = b.answer }
        return new
    }

    /// "Mom, today at 3:10 AM"
    func asked(today: Date, calendar: Calendar = .current) -> String {
        let day = Day(start: calendar.startOfDay(for: at), entries: []).title(today: today, calendar: calendar)
        let when = "\(["Today", "Yesterday"].contains(day) ? day.lowercased() : day) at \(at.formatted(date: .omitted, time: .shortened))"
        return by.isEmpty ? when.prefix(1).uppercased() + when.dropFirst() : "\(by), \(when)"
    }
}

/// Questions are kept among the entries, so they reach everyone who shares the log, and iCloud needs no new kind of record.
/// Versions from before there were questions skip them, as they do any kind they don't know.
/// The answer is an entry of its own with the same id, so a new wording and an answer from two phones both survive.
extension Question {
    static let kind = "question"
    /// Its amount is when the question was resolved, or 0 while it's to be asked again.
    static let answerKind = "answer"

    static func all(in rows: [Entry]) -> [Question] {
        let answers = Dictionary(grouping: rows.filter { $0.kind == answerKind }, by: \.id)
        return rows.compactMap { row in
            guard row.kind == kind, let id = row.id, let at = row.at, let text = row.note, !text.isEmpty else { return nil }
            var question = Question(id: id, text: text, at: at, by: row.by ?? "")
            // Two when both resolved it offline. One that says something is worth more.
            if let answer = answers[id]?.max(by: { ($0.note?.isEmpty == false ? 1 : 0, $0.amount, $0.note ?? "") < ($1.note?.isEmpty == false ? 1 : 0, $1.amount, $1.note ?? "") }) {
                question.resolved = answer.amount > 0 ? Date(timeIntervalSinceReferenceDate: answer.amount) : nil
                question.answer = answer.note.flatMap { $0.isEmpty ? nil : $0 }
            }
            return question
        }
    }
}

extension String {
    var oneLine: String { split(whereSeparator: \.isNewline).joined(separator: " ").trimmed }
}
