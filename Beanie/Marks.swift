import SwiftUI

/// The two shades of each colour: breast and by hand, pee and poop.
struct Shades {
    let first: Color
    let second: Color

    static let feeds = Shades(first: .breast, second: .byHand)
    static let diapers = Shades(first: .pee, second: .poop)

    /// Some of each is half and half.
    func fill(_ mark: Day.Mark) -> AnyShapeStyle {
        switch mark {
        case .first: AnyShapeStyle(first)
        case .second: AnyShapeStyle(second)
        case .mixed: AnyShapeStyle(LinearGradient(stops: [.init(color: first, location: 0.5), .init(color: second, location: 0.5)], startPoint: .leading, endPoint: .trailing))
        }
    }
}

extension [Day.Mark] {
    /// For VoiceOver, which can't see the shades.
    func spoken(_ first: String, _ second: String) -> String {
        [(Day.Mark.first, first), (.second, second), (.mixed, "with both")]
            .compactMap { mark, name in count { $0 == mark } > 0 ? "\(count { $0 == mark }) \(name)" : nil }.joined(separator: ", ")
    }

    /// How many there are of the first kind, with half of every mixed one.
    var firstShare: Double { reduce(0) { $0 + ($1 == .first ? 1 : $1 == .mixed ? 0.5 : 0) } }
}

/// Which shade is which.
struct ShadeKey: View {
    var size: CGFloat = 9
    var font: Font = .footnote.weight(.semibold)
    var kinds: Kinds = .all
    enum Kinds { case all, feeds, diapers }

    var body: some View {
        HStack(spacing: size * 1.4) {
            if kinds != .diapers {
                item("Breast", Circle(), .breast)
                item("Hand fed", Circle(), .byHand)
            }
            if kinds != .feeds {
                item("Pee", RoundedRectangle(cornerRadius: 2), .pee)
                item("Poop", RoundedRectangle(cornerRadius: 2), .poop)
            }
        }
        .font(font)
        .foregroundStyle(.quiet)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .accessibilityHidden(true)
    }

    private func item(_ name: String, _ shape: some Shape, _ color: Color) -> some View {
        HStack(spacing: size * 0.55) {
            shape.fill(color).frame(width: size, height: size)
            Text(name)
        }
    }
}
