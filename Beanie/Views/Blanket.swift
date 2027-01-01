import SwiftUI

extension View {
    /// Presents an entry sheet. The system's own sheets put a pane of glass behind the baby.
    func entrySheet(_ draft: Binding<Draft?>) -> some View {
        fullScreenCover(item: draft) { EntrySheet(draft: $0).presentationBackground(.clear) }
    }
}

private let writingID = "writing"

private extension FocusedValues {
    @Entry var isWriting: Bool?
}

extension View {
    /// For a sheet's text field: in sight for as long as it's being written in.
    func staysInSight() -> some View { id(writingID).focusedValue(\.isWriting, true) }
}

/// Without the system's animation, because the blanket has its own.
@MainActor func instantly(_ change: () -> Void) {
    var transaction = Transaction()
    transaction.disablesAnimations = true
    withTransaction(transaction, change)
}

/// An entry sheet: a blanket with a knitted hem, and the baby asleep under it. In the simple look, a plain pane of glass.
struct Blanket<Header: View, Content: View, Footer: View>: View {
    let hem: Color
    let rib: Color
    /// Set to false to put it away. The screen behind is told once it's gone.
    @Binding var isOpen: Bool
    /// With something picked but not saved, a stray tap beside the sheet doesn't put it away.
    let isHeld: Bool
    let onClosed: () -> Void
    @ViewBuilder let header: Header
    @ViewBuilder let content: Content
    /// Stays in sight, however long the rest is.
    @ViewBuilder let footer: Footer
    @Environment(Store.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isShown = false
    @State private var isUp = false
    /// Not before it has come to rest: the second tap of a double tap on Feed would pick one.
    @State private var isReady = false
    @State private var height: CGFloat = 780
    @State private var footerHeight: CGFloat = 68
    /// From the top of the screen's safe area to its bottom edge.
    @State private var room: CGFloat = 790
    /// Down to the hat, when the sheet needs the room.
    @State private var isTuckedIn = false
    @State private var pull: CGFloat = 0
    @GestureState private var isPulling = false
    @FocusedValue(\.isWriting) private var isWriting

    var body: some View {
        ScrollViewReader { scroll in
            sheetOverDim
                // The system only does this when writing begins. Turning an iPad makes its keyboard larger after that, and so does one that comes back.
                .onChange(of: room) { if isWriting == true { withAnimation { scroll.scrollTo(writingID) } } }
        }
    }

    private var sheetOverDim: some View {
        ZStack(alignment: .bottom) {
            Color.dim
                .ignoresSafeArea()
                .opacity(isShown ? 1 : 0)
                .onTapGesture { if isReady, !isHeld { isOpen = false } }
                .accessibilityHidden(true)
            ScrollView {
                sheet
                    // For the pompom, which bounces a little higher.
                    .padding(.top, 6)
                    .padding(.horizontal, 5)
                    .padding(.bottom, 8)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: {
                        height = $0
                        tuckIn()
                    }
                    // It goes on under the footer.
                    .padding(.bottom, -footerHeight - Self.aroundFooter)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
            // Not an overlay: what's being typed has to stay clear of it.
            .safeAreaInset(edge: .bottom, spacing: 0) { bar }
            .scrollClipDisabled(pull > 0 || !isReady || !isShown)
            // Any wider than the widest iPhone, and it's no longer something to reach with a thumb.
            .frame(maxWidth: 460, maxHeight: height)
            .offset(y: isShown || reduceMotion ? pull : height + 60)
            .opacity(isShown || !reduceMotion ? 1 : 0)
            .allowsHitTesting(isReady && isOpen)
        }
        .accessibilityElement(children: .contain)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: {
            room = $0
            tuckIn()
        }
        .ignoresSafeArea(.container, edges: .bottom)
        .accessibilityAction(.escape) { isOpen = false }
        .onAppear {
            withAnimation(isSimple ? .smooth(duration: 0.32) : .spring(duration: 0.42, bounce: 0.14)) { isShown = true }
            withAnimation(.spring(duration: 0.6, bounce: 0.35).delay(0.14)) { isUp = true }
        }
        .task {
            try? await Task.sleep(for: .seconds(0.35))
            isReady = true
        }
        // Also when a call or Control Center cuts the drag short.
        .onChange(of: isPulling) {
            if !isPulling, isOpen { withAnimation(.spring(duration: 0.35, bounce: 0.3)) { pull = 0 } }
        }
        .onChange(of: isOpen) {
            guard !isOpen else { return }
            withAnimation(.smooth(duration: 0.26)) { isShown = false } completion: { instantly(onClosed) }
        }
    }

    /// Lies in the room the blanket leaves for it. With more above than fits, that scrolls away under it.
    private var bar: some View {
        footer
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { footerHeight = $0 }
            .padding(.top, Self.aroundFooter - 26)
            .padding(.horizontal, 24)
            .padding(.bottom, 26)
            .background {
                LinearGradient(stops: [.init(color: .ground.opacity(0), location: 0), .init(color: .ground.opacity(0.96), location: 0.3)], startPoint: .top, endPoint: .bottom)
                    .clipShape(.rect(bottomLeadingRadius: 38, bottomTrailingRadius: 38, style: .continuous))
                    .padding(.horizontal, 8)
                    .padding(.bottom, 8)
                    .opacity(height > room + 1 ? 1 : 0)
                    .allowsHitTesting(false)
            }
    }

    private var isSimple: Bool { store.look == .simple }

    /// Above and below it.
    private static var aroundFooter: CGFloat { 40 }
    private static var hat: CGFloat { 50 }
    private static var face: CGFloat { 118 }
    private var peek: CGFloat { isTuckedIn ? Self.hat : Self.face }

    /// The whole face, if everything still fits below it.
    private func tuckIn() { isTuckedIn = !isSimple && height - peek + Self.face > room }

    @ViewBuilder private var sheet: some View {
        if isSimple {
            VStack(spacing: 0) {
                Capsule().fill(.quiet.opacity(0.4)).frame(width: 36, height: 5)
                    .frame(maxWidth: .infinity, minHeight: 22)
                    .contentShape(.rect)
                    .gesture(pulling)
                    .accessibilityHidden(true)
                inside
            }
            .modifier(Pane(radius: 38))
        } else {
            blanket
        }
    }

    private var inside: some View {
        VStack(spacing: 12) {
            header.contentShape(.rect).gesture(pulling)
            content
            Color.clear.frame(height: footerHeight)
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 18)
        .frame(maxWidth: .infinity)
    }

    /// What's knitted is solid: the hem, and the buttons for what it was and to save it. The rest is glass, with the screen behind it showing through.
    private var blanket: some View {
        ZStack(alignment: .top) {
            Image(.mascot)
                .resizable()
                .frame(width: 124, height: 130)
                .offset(y: isUp || reduceMotion ? 0 : 80)
                // The sheet is glass, and the rest of the baby would show through it.
                .mask(alignment: .top) { Rectangle().frame(height: peek + 20) }
                .accessibilityHidden(true)
            VStack(spacing: -20) {
                hemline.zIndex(1)
                inside.padding(.top, 32).modifier(Pane(radius: 22))
            }
            .padding(.top, peek)
        }
        // Beside the baby there's nothing but the screen behind, and tapping that closes it.
        .background(alignment: .top) { Color.clear.frame(height: peek).contentShape(.rect).onTapGesture { if !isHeld { isOpen = false } }.accessibilityHidden(true) }
        .animation(isReady ? .spring(duration: 0.45, bounce: 0.25) : nil, value: isTuckedIn)
    }

    /// By the hem or the title. Lower down, letting go over a button would pick something.
    private var pulling: some Gesture {
        DragGesture(minimumDistance: 8, coordinateSpace: .global)
            .updating($isPulling) { _, isPulling, _ in isPulling = true }
            .onChanged { pull = max(0, $0.translation.height) }
            .onEnded { drag in
                if drag.translation.height > 110 || drag.predictedEndTranslation.height > 260 { isOpen = false }
            }
    }

    private var hemline: some View {
        Canvas { context, size in
            let gap = 15.0
            let count = max(0, Int((size.width - 30) / gap))
            let start = (size.width - Double(count) * gap) / 2
            var ribs = Path()
            for index in 0...count {
                let x = start + Double(index) * gap
                ribs.move(to: CGPoint(x: x, y: 12))
                ribs.addLine(to: CGPoint(x: x, y: size.height - 15))
            }
            context.stroke(ribs, with: .color(rib), style: StrokeStyle(lineWidth: 4.5, lineCap: .round))
        }
        .background(hem)
        .overlay(alignment: .bottom) { Color.black.opacity(0.1).frame(height: 5) }
        .frame(height: 42)
        .clipShape(.capsule)
        .shadow(color: .black.opacity(0.12), radius: 0, y: 3)
        .contentShape(.rect)
        .gesture(pulling)
        .accessibilityHidden(true)
    }
}

/// The glass an entry sheet is made of.
private struct Pane: ViewModifier {
    /// Of the top corners.
    let radius: CGFloat

    func body(content: Content) -> some View {
        content
            // A tap that just misses a button only puts the keyboard away.
            .background {
                Color.clear.contentShape(.rect)
                    .onTapGesture { UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil) }
                    .accessibilityHidden(true)
            }
            .glassEffect(.regular.tint(.sheetTint), in: UnevenRoundedRectangle(topLeadingRadius: radius, bottomLeadingRadius: 38, bottomTrailingRadius: 38, topTrailingRadius: radius, style: .continuous))
            .padding(.horizontal, 3)
    }
}

/// What an entry sheet is about, for its colours.
enum Tone { case feed, diaper, question, weight }

/// A soft button that gives when it's pressed. In the simple look it's flat.
struct Pillow: ButtonStyle {
    let tone: Tone
    /// Filled with the full colour. Otherwise it only is for as long as it's held down.
    var isOn = false
    var height: CGFloat = 92
    var radius: CGFloat = 26
    @Environment(Store.self) private var store
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let isDown = configuration.isPressed
        let isSoft = store.look == .cozy
        let depth: CGFloat = isSoft ? 5 : 0
        let isFilled = isOn || isDown
        let (fill, lip, ink): (Color, Color, Color) = switch tone {
        case .feed: isFilled ? (.feed, .feedLip, .white) : (.pillow, .pillowLip, .feedText)
        case .diaper: isFilled ? (.diaper, .diaperLip, .onDiaper) : (.pillowDiaper, .pillowDiaperLip, .diaperText)
        case .question: isFilled ? (.question, .questionLip, .white) : (.pillow, .pillowQuestionLip, .questionText)
        case .weight: isFilled ? (.weight, .weightLip, .white) : (.pillow, .pillowLip, .weightText)
        }
        return configuration.label
            .environment(\.isOnFill, isFilled)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .padding(.horizontal, 4)
            .foregroundStyle(ink)
            .frame(maxWidth: .infinity, minHeight: height - depth)
            .background(fill, in: .rect(cornerRadius: radius, style: .continuous))
            // Light catches the top edge, as it does on the glass around it.
            .overlay {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(LinearGradient(colors: [.white.opacity(isSoft ? 0.5 : 0), .white.opacity(0)], startPoint: .top, endPoint: .center), lineWidth: 1)
            }
            .offset(y: isDown ? depth * 0.8 : 0)
            .padding(.bottom, depth)
            .background { RoundedRectangle(cornerRadius: radius, style: .continuous).fill(isSoft ? lip : .clear).padding(.top, isDown ? depth * 0.8 : 0) }
            .opacity(isEnabled ? 1 : 0.4)
            .scaleEffect(x: isDown ? isSoft ? 1.02 : 0.98 : 1, y: isDown ? isSoft ? 0.97 : 0.98 : 1, anchor: isSoft ? .bottom : .center)
            // Filled at once, so that a quick tap shows too, whatever else is moving.
            .animation(isFilled ? .easeOut(duration: 0.04) : .spring(duration: 0.3, bounce: isSoft ? 0.4 : 0), value: isFilled)
            .animation(isDown ? .easeOut(duration: 0.06) : .spring(duration: 0.3, bounce: isSoft ? 0.4 : 0), value: isDown)
            .contentShape(.rect)
    }
}
