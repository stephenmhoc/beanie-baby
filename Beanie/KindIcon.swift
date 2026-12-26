import SwiftUI

struct KindIcon: View {
    let kind: Kind
    var size: CGFloat = 24

    var body: some View {
        Group {
            switch kind {
            case .left: Text("L").font(.system(size: size * 0.8, weight: .semibold, design: .rounded))
            case .right: Text("R").font(.system(size: size * 0.8, weight: .semibold, design: .rounded))
            case .bothSides: Text("LR").font(.system(size: size * 0.62, weight: .semibold, design: .rounded)).fixedSize()
            case .handFed, .breastMilk, .formula: Image(.bottle).resizable()
            case .pee: Image(.pee).resizable()
            case .poop: Image(.poop).resizable()
            case .both: Image(.both).resizable()
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}
