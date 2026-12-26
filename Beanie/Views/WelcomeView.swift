import SwiftUI

/// First launch. Say who you are and you're logging.
struct WelcomeView: View {
    @Environment(Store.self) private var store
    @State private var babyName = ""
    @State private var myName = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Image(.mascot).resizable().scaledToFit().frame(height: 120).accessibilityHidden(true)
                Text("Who’s logging?").font(.largeTitle.weight(.heavy))
                MyNameField(name: $myName)
                NameField(title: "Baby’s name, now or later", text: $babyName)
                Text("Got an invite? Tap its link and you’ll join that log instead.")
                    .font(.callout.weight(.medium)).foregroundStyle(.quiet)
            }
            .padding(24)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(.ground)
        .onChange(of: store.myName, initial: true) { if myName.isEmpty { myName = store.myName } }
        .safeAreaInset(edge: .bottom) {
            Button("Start logging") {
                store.myName = myName.trimmed
                store.start(babyName: babyName.trimmed)
            }
            .buttonStyle(BigButton())
            .disabled(myName.trimmed.isEmpty)
            .padding(16)
            .frame(maxWidth: 560)
        }
    }
}

/// Shown once to someone who has just joined.
struct NameView: View {
    @Environment(Store.self) private var store
    @State private var name = ""
    @State private var hasArrived = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Image(.mascot).resizable().scaledToFit().frame(height: 160).accessibilityHidden(true)
                    .scaleEffect(hasArrived ? 1 : 0.6)
                    .animation(.bouncy, value: hasArrived)
                Text("You’re in \(store.logTitle)").font(.system(size: 42, weight: .heavy, design: .rounded))
                MyNameField(name: $name)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(24)
            .padding(.top, 20)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .onAppear { hasArrived = true }
        .sensoryFeedback(.success, trigger: hasArrived)
        .background(.ground)
        .safeAreaInset(edge: .bottom) {
            Button("Start logging") { store.myName = name.trimmed }
                .buttonStyle(BigButton())
                .disabled(name.trimmed.isEmpty)
                .padding(16)
                .frame(maxWidth: 560)
        }
    }
}

/// Something is on its way from iCloud. There is always a way out.
struct WaitingView: View {
    let message: String
    let giveUp: String
    let onGiveUp: () -> Void

    var body: some View {
        VStack(spacing: 20) {
            ProgressView().controlSize(.large)
            Text(message).font(.title2.bold()).multilineTextAlignment(.center)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.ground)
        .safeAreaInset(edge: .bottom) {
            Button(giveUp, action: onGiveUp).font(.body.bold()).frame(minHeight: 60).padding(16)
        }
    }
}

private struct MyNameField: View {
    @Binding var name: String

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            NameField(title: "Everyone sees you as", text: $name)
            HStack(spacing: 8) {
                ForEach(["Mom", "Dad", "Grandma", "Grandpa"], id: \.self) { choice in
                    Button(choice) { name = choice }
                        .buttonStyle(Chip(isOn: name == choice, offFill: .card, height: 48))
                        .font(.callout.bold())
                }
            }
        }
    }
}

private struct NameField: View {
    let title: String
    @Binding var text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.headline).foregroundStyle(.quiet).accessibilityHidden(true)
            TextField(title, text: $text, prompt: Text(""))
                .font(.title2.weight(.heavy))
                .accessibilityLabel(title)
                .textInputAutocapitalization(.words)
                .autocorrectionDisabled()
                .submitLabel(.done)
                .padding(.horizontal, 20)
                .frame(minHeight: 62)
                .background(.card, in: .rect(cornerRadius: 22))
                .overlay { RoundedRectangle(cornerRadius: 22).stroke(.quiet.opacity(0.5), lineWidth: 1.5) }
        }
    }
}

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}
