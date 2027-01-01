import SwiftUI

/// A note as it's being written: ready-made ones that are switched on, and words of one's own.
/// It's saved as one plain line, "Tar, Runny, more than usual", so it reads the same anywhere.
struct NoteDraft: Equatable {
    var picked: [String] = []
    var words = ""

    static let nursing = ["Bad latch", "Good latch", "Sleepy", "Fussy", "Spit up", "Sore"]
    static let byHand = ["Spit up", "Sleepy", "Fussy", "Gassy", "Slow", "Didn’t finish"]
    static let pee = ["Dark", "Small", "Big", "Leaked", "Rash"]
    static let poop = ["Runny", "Hard", "Green", "Yellow", "Brown", "Small", "Big", "Blowout", "Rash"]
    private static let all = Set(nursing + byHand + pee + poop + ["Tar"])

    /// Tar is what the first days bring, so it's first then and last once it would be odd.
    static func choices(for kind: Kind?, isFeed: Bool, stage: Stage?) -> [String] {
        if isFeed {
            guard let kind else { return nursing + byHand.filter { !nursing.contains($0) } }
            return kind.isHandFed ? byHand : nursing
        }
        if kind == .pee { return pee }
        let isNew = stage.map { $0.rawValue <= Stage.thirdDay.rawValue } ?? true
        if kind == .poop { return isNew ? ["Tar"] + poop : poop + ["Tar"] }
        // Not yet known, or both: what's most worth noting about either.
        return (isNew ? ["Tar"] : []) + ["Runny", "Hard", "Green", "Yellow", "Brown", "Blowout", "Rash"] + (isNew ? [] : ["Tar"])
    }

    init(_ note: String? = nil) {
        guard let note else { return }
        var parts = note.components(separatedBy: ", ")
        while let part = parts.first, Self.all.contains(part), !picked.contains(part) { picked.append(parts.removeFirst()) }
        words = parts.joined(separator: ", ")
    }

    var text: String? {
        let own = words.split(whereSeparator: \.isNewline).joined(separator: " ").trimmed
        let note = (picked + (own.isEmpty ? [] : [own])).joined(separator: ", ")
        return note.isEmpty ? nil : note
    }

    mutating func toggle(_ choice: String) {
        if let index = picked.firstIndex(of: choice) { picked.remove(at: index) } else { picked.append(choice) }
    }
}

/// Ready-made notes to tap, and a place for one's own words.
struct NoteField: View {
    @Binding var note: NoteDraft
    let choices: [String]
    /// Offered as well once somebody is writing.
    var more: [String] = []
    let fill: Color
    let picked: Color
    /// Otherwise the last chip opens the field.
    @State var startsWriting: Bool
    @FocusState private var isWriting: Bool

    var body: some View {
        VStack(spacing: 8) {
            Flow(spacing: 8, fillsRows: true) {
                // Ones that belong to another kind stay, as long as they're on.
                ForEach(shown + note.picked.filter { !shown.contains($0) }, id: \.self) { choice in
                    let isOn = note.picked.contains(choice)
                    Button { note.toggle(choice) } label: {
                        HStack(spacing: 7) {
                            if let color = Self.colors[choice] {
                                Circle().fill(color).strokeBorder(.white.opacity(0.45), lineWidth: 1).frame(width: 14, height: 14).padding(.leading, -3)
                            }
                            Text(choice)
                        }
                        .chip(isOn ? picked : fill, isOn ? .pickedInk : .ink)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isOn ? .isSelected : [])
                }
                if !startsWriting {
                    Button {
                        startsWriting = true
                        isWriting = true
                    } label: {
                        Label("Note", systemImage: "pencil").chip(fill, .quiet)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Write a note")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .sensoryFeedback(.selection, trigger: note.picked)
            if startsWriting {
                TextField("Note", text: $note.words, prompt: Text("Something else"), axis: .vertical)
                    .font(.body.weight(.semibold))
                    .lineLimit(1...4)
                    .submitLabel(.done)
                    .accessibilityLabel("Note")
                    .focused($isWriting)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .background(fill, in: .rect(cornerRadius: 18))
                    .staysInSight()
                    // A field that grows takes Return as a new line. Here it means done.
                    .onChange(of: note.words) {
                        guard note.words.contains(where: \.isNewline) else { return }
                        note.words = note.words.split(whereSeparator: \.isNewline).joined(separator: " ")
                        isWriting = false
                    }
            }
        }
    }

    private var shown: [String] {
        startsWriting ? (choices + more).reduce(into: []) { if !$0.contains($1) { $0.append($1) } } : choices
    }

    /// Notes that name a colour show it.
    private static let colors: [String: Color] = [
        "Green": Color(red: 0.37, green: 0.61, blue: 0.29), "Yellow": Color(red: 0.95, green: 0.76, blue: 0.19), "Brown": Color(red: 0.52, green: 0.33, blue: 0.17), "Tar": Color(red: 0.16, green: 0.15, blue: 0.13),
    ]
}

private extension View {
    func chip(_ fill: Color, _ ink: Color) -> some View {
        font(.callout.weight(.bold))
            .foregroundStyle(ink)
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(fill, in: .capsule)
            .contentShape(.capsule)
    }
}

/// Rows of things as wide as they need to be, like words in a paragraph.
struct Flow: Layout {
    var spacing: CGFloat = 8
    /// Shares out what's left of each row, for things that can stretch.
    var fillsRows = false

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let frames = frames(in: proposal.width ?? .infinity, subviews)
        return CGSize(width: proposal.width ?? frames.map(\.maxX).max() ?? 0, height: frames.map(\.maxY).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, frame) in zip(subviews, frames(in: bounds.width, subviews)) {
            view.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), proposal: ProposedViewSize(frame.size))
        }
    }

    private func frames(in width: CGFloat, _ subviews: Subviews) -> [CGRect] {
        var (x, y, row) = (0.0, 0.0, 0.0)
        let frames = subviews.map { view in
            let ideal = view.sizeThatFits(.unspecified)
            let size = ideal.width > width ? view.sizeThatFits(ProposedViewSize(width: width, height: nil)) : ideal
            if x > 0, x + size.width > width { (x, y, row) = (0, y + row + spacing, 0) }
            defer { (x, row) = (x + size.width + spacing, max(row, size.height)) }
            return CGRect(origin: CGPoint(x: x, y: y), size: size)
        }
        guard fillsRows, width.isFinite else { return frames }
        return Dictionary(grouping: frames, by: \.minY).values.sorted { $0[0].minY < $1[0].minY }.flatMap { row in
            let extra = max(0, width - row[row.count - 1].maxX) / Double(row.count)
            return row.enumerated().map { CGRect(x: $1.minX + Double($0) * extra, y: $1.minY, width: $1.width + extra, height: $1.height) }
        }
    }
}
