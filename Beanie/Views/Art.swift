import SwiftUI

extension EnvironmentValues {
    @Entry var isOnFill = false
}

/// What an entry was, as a small filled picture. The home screen and widgets have the plainer `KindIcon`.
struct KindArt: View {
    let kind: Kind
    var size: CGFloat = 46
    /// On a button that's filled with its own colour.
    @Environment(\.isOnFill) private var isOnFill

    var body: some View {
        Group {
            switch kind {
            case .left, .right, .bothSides:
                HStack(spacing: size * 0.11) {
                    side(isOn: kind != .right)
                    side(isOn: kind != .left)
                }
            case .handFed, .breastMilk, .formula: bottle
            case .pee: drop(size)
            case .poop: swirl(size)
            case .both:
                HStack(alignment: .bottom, spacing: 0) {
                    drop(size * 0.74)
                    swirl(size * 0.83)
                }
                // As high as the other two, so the names under them line up.
                .frame(height: size)
            }
        }
        .accessibilityHidden(true)
    }

    private func side(isOn: Bool) -> some View {
        let width = size * 0.48
        return Circle()
            .fill(isOn ? AnyShapeStyle(isOnFill ? .white : Color.feedText) : AnyShapeStyle(.clear))
            .strokeBorder(isOn ? .clear : isOnFill ? .white.opacity(0.55) : .ring, lineWidth: width * 0.14)
            .frame(width: width, height: width)
    }

    private func drop(_ size: CGFloat) -> some View {
        ZStack {
            Drawing(path: .drop, box: 40).fill(isOnFill ? .cream : .pee)
            Drawing(path: .dropShine, box: 40).fill(.white.opacity(0.6))
        }
        .frame(width: size, height: size)
    }

    private func swirl(_ size: CGFloat) -> some View {
        ZStack {
            Drawing(path: .swirl, box: 40).fill(isOnFill ? .poop : .swirl)
            Drawing(path: .swirlShine, box: 40).fill(.white.opacity(0.35))
        }
        .frame(width: size, height: size)
    }

    private var bottle: some View {
        ZStack {
            Drawing(path: .teat, box: 44).fill(.hemDiaper)
            Drawing(path: Path(roundedRect: CGRect(x: 7, y: 7, width: 18, height: 6.5), cornerRadius: 3), box: 44).fill(isOnFill ? .white : .feed)
            Drawing(path: .bottle, box: 44).fill(.bottle)
            if kind == .breastMilk { Drawing(path: .milk, box: 44).fill(.white) }
            if kind == .formula { Drawing(path: .marks, box: 44).fill(.white) }
        }
        .frame(width: size * 32 / 44, height: size)
    }
}

/// A path drawn in a box this high, scaled to the space there is.
private struct Drawing: Shape {
    let path: Path
    let box: CGFloat

    func path(in rect: CGRect) -> Path { path.applying(CGAffineTransform(scaleX: rect.height / box, y: rect.height / box)) }
}

private extension Path {
    static let drop = Path {
        $0.move(to: CGPoint(x: 20, y: 3.5))
        $0.addCurve(to: CGPoint(x: 32, y: 25.2), control1: CGPoint(x: 27.5, y: 12.5), control2: CGPoint(x: 32, y: 19))
        $0.addCurve(to: CGPoint(x: 20, y: 37.2), control1: CGPoint(x: 32, y: 31.83), control2: CGPoint(x: 26.63, y: 37.2))
        $0.addCurve(to: CGPoint(x: 8, y: 25.2), control1: CGPoint(x: 13.37, y: 37.2), control2: CGPoint(x: 8, y: 31.83))
        $0.addCurve(to: CGPoint(x: 20, y: 3.5), control1: CGPoint(x: 8, y: 19), control2: CGPoint(x: 12.5, y: 12.5))
        $0.closeSubpath()
    }
    static let dropShine = Path {
        $0.move(to: CGPoint(x: 13.6, y: 25.5))
        $0.addCurve(to: CGPoint(x: 18.2, y: 31.5), control1: CGPoint(x: 13.72, y: 28.27), control2: CGPoint(x: 15.56, y: 30.66))
    }.strokedPath(StrokeStyle(lineWidth: 2.6, lineCap: .round))
    static let swirl = Path {
        $0.move(to: CGPoint(x: 21.5, y: 3.5))
        $0.addCurve(to: CGPoint(x: 24.7, y: 11.7), control1: CGPoint(x: 25.1, y: 5.7), control2: CGPoint(x: 26.1, y: 8.7))
        $0.addCurve(to: CGPoint(x: 28.1, y: 18.9), control1: CGPoint(x: 28.3, y: 12.2), control2: CGPoint(x: 30.1, y: 15.9))
        $0.addCurve(to: CGPoint(x: 31.7, y: 27.7), control1: CGPoint(x: 32.7, y: 19.5), control2: CGPoint(x: 34.5, y: 24.5))
        $0.addCurve(to: CGPoint(x: 27.7, y: 36), control1: CGPoint(x: 34.5, y: 31.1), control2: CGPoint(x: 32.1, y: 36))
        $0.addLine(to: CGPoint(x: 12.3, y: 36))
        $0.addCurve(to: CGPoint(x: 8.3, y: 27.7), control1: CGPoint(x: 7.9, y: 36), control2: CGPoint(x: 5.5, y: 31.1))
        $0.addCurve(to: CGPoint(x: 11.9, y: 18.9), control1: CGPoint(x: 5.5, y: 24.5), control2: CGPoint(x: 7.3, y: 19.5))
        $0.addCurve(to: CGPoint(x: 15.9, y: 11.7), control1: CGPoint(x: 9.9, y: 15.9), control2: CGPoint(x: 12.1, y: 12))
        $0.addCurve(to: CGPoint(x: 21.5, y: 3.5), control1: CGPoint(x: 19.3, y: 11.2), control2: CGPoint(x: 21.3, y: 8.1))
        $0.closeSubpath()
    }
    static let swirlShine = Path {
        $0.move(to: CGPoint(x: 12.5, y: 19.4))
        $0.addLine(to: CGPoint(x: 21.5, y: 19.4))
        $0.move(to: CGPoint(x: 9.6, y: 27.9))
        $0.addLine(to: CGPoint(x: 22.6, y: 27.9))
    }.strokedPath(StrokeStyle(lineWidth: 2.4, lineCap: .round))
    static let teat = Path {
        $0.move(to: CGPoint(x: 12.5, y: 7.5))
        $0.addCurve(to: CGPoint(x: 16, y: 2), control1: CGPoint(x: 12.5, y: 4.5), control2: CGPoint(x: 13.7, y: 2))
        $0.addCurve(to: CGPoint(x: 19.5, y: 7.5), control1: CGPoint(x: 18.3, y: 2), control2: CGPoint(x: 19.5, y: 4.5))
        $0.closeSubpath()
    }
    static let bottle = Path {
        $0.move(to: CGPoint(x: 6, y: 21.5))
        $0.addCurve(to: CGPoint(x: 13, y: 14.5), control1: CGPoint(x: 6, y: 17.63), control2: CGPoint(x: 9.13, y: 14.5))
        $0.addLine(to: CGPoint(x: 19, y: 14.5))
        $0.addCurve(to: CGPoint(x: 26, y: 21.5), control1: CGPoint(x: 22.87, y: 14.5), control2: CGPoint(x: 26, y: 17.63))
        $0.addLine(to: CGPoint(x: 26, y: 36))
        $0.addCurve(to: CGPoint(x: 19.5, y: 42.5), control1: CGPoint(x: 26, y: 39.59), control2: CGPoint(x: 23.09, y: 42.5))
        $0.addLine(to: CGPoint(x: 12.5, y: 42.5))
        $0.addCurve(to: CGPoint(x: 6, y: 36), control1: CGPoint(x: 8.91, y: 42.5), control2: CGPoint(x: 6, y: 39.59))
        $0.closeSubpath()
    }
    static let milk = Path {
        $0.move(to: CGPoint(x: 16, y: 21.5))
        $0.addCurve(to: CGPoint(x: 20.4, y: 29.4), control1: CGPoint(x: 18.8, y: 24.9), control2: CGPoint(x: 20.4, y: 27.1))
        $0.addCurve(to: CGPoint(x: 16, y: 33.8), control1: CGPoint(x: 20.4, y: 31.83), control2: CGPoint(x: 18.43, y: 33.8))
        $0.addCurve(to: CGPoint(x: 11.6, y: 29.4), control1: CGPoint(x: 13.57, y: 33.8), control2: CGPoint(x: 11.6, y: 31.83))
        $0.addCurve(to: CGPoint(x: 16, y: 21.5), control1: CGPoint(x: 11.6, y: 27.1), control2: CGPoint(x: 13.2, y: 24.9))
        $0.closeSubpath()
    }
    static let marks = Path {
        $0.move(to: CGPoint(x: 19, y: 22.5))
        $0.addLine(to: CGPoint(x: 22.5, y: 22.5))
        $0.move(to: CGPoint(x: 17, y: 28.5))
        $0.addLine(to: CGPoint(x: 22.5, y: 28.5))
        $0.move(to: CGPoint(x: 19, y: 34.5))
        $0.addLine(to: CGPoint(x: 22.5, y: 34.5))
    }.strokedPath(StrokeStyle(lineWidth: 2.4, lineCap: .round))
}
