import SwiftUI

/// The question being added or changed.
struct QuestionDraft: Identifiable, Equatable {
    var id = UUID()
    var original: Question?
    /// Opened with the microphone rather than the keyboard.
    var talks = false
}

extension View {
    func questionSheet(_ draft: Binding<QuestionDraft?>) -> some View {
        fullScreenCover(item: draft) { QuestionSheet(draft: $0).presentationBackground(.clear) }
    }
}

/// Say it or type it, then Save. Which of the two it starts with is up to the button that opened it, and it can change halfway.
struct QuestionSheet: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    let draft: QuestionDraft
    @State private var dictation = Dictation()
    /// Without what's being said right now.
    @State private var text: String
    @State private var isOpen = true
    @State private var isSaved = false
    @State private var problem: String?
    @FocusState private var isTyping: Bool

    init(draft: QuestionDraft) {
        self.draft = draft
        _text = State(initialValue: draft.original?.text ?? "")
    }

    private var isEditing: Bool { draft.original != nil }
    private var whole: String { text.adding(dictation) }

    var body: some View {
        Blanket(hem: .question, rib: .questionLip, isOpen: $isOpen, isHeld: whole != (draft.original?.text ?? "")) { dismiss() } header: {
            HStack {
                Text(title)
                    .font(.title.weight(.heavy))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button("Close", systemImage: "xmark") { isOpen = false }
                    .labelStyle(.iconOnly)
                    .font(.callout.weight(.heavy))
                    .frame(width: 44, height: 44)
                    .contentShape(.circle)
                    .glassEffect(.regular.interactive(), in: .circle)
            }
        } content: {
            words
            if dictation.isOn { Wave(levels: dictation.levels).frame(height: 52) }
            if let trouble = dictation.trouble { TroubleView(trouble: trouble) }
            if let problem { Text(problem).font(.callout.bold()).foregroundStyle(.red) }
        } footer: {
            buttons
        }
        .fontDesign(.rounded)
        .foregroundStyle(.ink)
        .tint(.questionText)
        .animation(.smooth(duration: 0.25), value: dictation.state)
        .task { if draft.talks { dictation.start() } else { isTyping = true } }
        .onChange(of: dictation.state) { if dictation.state == .off { keepWords() } }
        .onChange(of: scenePhase) { if scenePhase == .background { Task { await dictation.stop() } } }
        .onChange(of: isOpen) { if !isOpen { dictation.cancel() } }
        // A feed asked for by a widget or Siri waits for this one.
        .onAppear { store.isEntering = true }
        .onDisappear {
            store.isEntering = false
            dictation.cancel()
        }
    }

    private var buttons: some View {
        HStack(spacing: 10) {
            if isEditing {
                Button("Delete", systemImage: "trash", role: .destructive, action: delete)
                    .labelStyle(.iconOnly)
                    .buttonStyle(.plain)
                    .font(.title3.weight(.bold))
                    .foregroundStyle(.red)
                    .frame(width: 64, height: 64)
                    .contentShape(.circle)
                    .glassEffect(.regular.interactive(), in: .circle)
            }
            Button(action: switchOver) {
                Label(dictation.isOn ? "Type" : "Talk", systemImage: dictation.isOn ? "keyboard" : "mic.fill")
                    .font(.body.weight(.heavy))
                    .labelIconToTitleSpacing(8)
                    .padding(.horizontal, 14)
            }
            .buttonStyle(Pillow(tone: .question, height: 68))
            .fixedSize(horizontal: true, vertical: false)
            Button("Save", action: save)
                .font(.title2.weight(.heavy))
                .buttonStyle(Pillow(tone: .question, isOn: true, height: 68))
                .disabled(whole.isEmpty)
                // Faded over glass, it would take on whatever is behind.
                .background(whole.isEmpty ? .ground : .clear, in: .rect(cornerRadius: 26, style: .continuous))
        }
        // Any larger, and they wouldn't fit beside each other.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }

    private var title: String {
        switch dictation.state {
        case .starting: "Getting ready"
        case .listening: "Listening"
        case .off: isEditing ? "Edit question" : "New question"
        }
    }

    /// In one place, however they come in.
    @ViewBuilder private var words: some View {
        Group {
            if dictation.isOn {
                let settled = text.adding(dictation.heard.settled), rest = dictation.heard.rest.trimmed
                Group {
                    if settled.isEmpty, rest.isEmpty {
                        Text(dictation.state == .listening ? "What do you want to ask?" : " ").foregroundStyle(.quiet)
                    } else {
                        Text("\(settled)\(settled.isEmpty || rest.isEmpty ? "" : " ")\(Text(rest).foregroundStyle(.quiet))")
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 108, alignment: .topLeading)
                .contentShape(.rect)
                .onTapGesture(perform: startTyping)
                .accessibilityAction(named: "Type", startTyping)
            } else {
                TextField("Question", text: $text, prompt: Text("What do you want to ask?").foregroundStyle(.quiet), axis: .vertical)
                    .lineLimit(1...7)
                    .submitLabel(.done)
                    .accessibilityLabel("Question")
                    .focused($isTyping)
                    .frame(maxWidth: .infinity, minHeight: 108, alignment: .topLeading)
                    .contentShape(.rect)
                    .onTapGesture { isTyping = true }
                    .staysInSight()
                    // A field that grows takes Return as a new line. Here it means done.
                    .onChange(of: text) {
                        guard text.contains(where: \.isNewline) else { return }
                        text = text.oneLine
                        isTyping = false
                    }
            }
        }
        .font(.title2.weight(.heavy))
        .padding(.horizontal, 4)
        .padding(.top, 2)
    }

    private func switchOver() {
        guard !isSaved else { return }
        if dictation.isOn { startTyping() } else { talk() }
    }

    private func talk() {
        isTyping = false
        dictation.start()
    }

    private func startTyping() {
        Task {
            await dictation.stop()
            isTyping = true
        }
    }

    /// Listening is over: what was said is now ordinary text.
    private func keepWords() {
        text = whole
        dictation.forget()
        // Nothing to say it with, so there's the keyboard.
        if dictation.trouble != nil { isTyping = true }
    }

    private func delete() {
        guard !isSaved, isOpen, let original = draft.original else { return }
        isSaved = true
        store.delete(original)
        isOpen = false
    }

    private func save() {
        // While the sheet goes away, a second tap would save it twice.
        guard !isSaved, isOpen, !whole.isEmpty else { return }
        isSaved = true
        Task {
            await dictation.stop()
            keepWords()
            // It was only noise.
            guard !text.oneLine.isEmpty else { return isSaved = false }
            var question = draft.original ?? Question(id: draft.id, text: "", at: .now, by: store.myName)
            question.text = text.oneLine
            if draft.original.map({ store.update(question, from: $0) }) ?? store.add(question) {
                isOpen = false
                return
            }
            // Still open, so nothing said is lost. An alert couldn't appear over this sheet.
            isSaved = false
            problem = store.problem
            store.problem = nil
        }
    }
}

extension String {
    /// Followed by what's being said.
    func adding(_ words: String) -> String {
        let (own, new) = (trimmed, words.trimmed)
        return own.isEmpty ? new : new.isEmpty ? own : "\(own) \(new)"
    }

    @MainActor func adding(_ dictation: Dictation) -> String { adding(dictation.heard.text) }
}

/// What the microphone hears, so it's plain to see that it does.
struct Wave: View {
    let levels: [Double]

    var body: some View {
        GeometryReader { space in
            HStack(spacing: 4) {
                ForEach(Array(levels.enumerated()), id: \.offset) { _, level in
                    Capsule().fill(.questionText).frame(width: 5, height: max(5, space.size.height * level))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .animation(.linear(duration: 0.1), value: levels)
        .accessibilityHidden(true)
    }
}

/// Why it isn't listening, and what to do about it.
struct TroubleView: View {
    let trouble: Dictation.Trouble
    @Environment(\.openURL) private var openURL

    private var message: String {
        switch trouble {
        case .notAllowed: "To talk instead, let Beanie Baby use the microphone."
        case .stillFetching: "Talking needs a download the first time, and it’s still going. You can type for now."
        case .unavailable: "Talking doesn’t work right now. You can type it."
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(message)
                .font(.callout.weight(.semibold))
                .foregroundStyle(.quiet)
            if trouble == .notAllowed {
                Button("Open Settings") { if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) } }
                    .font(.callout.weight(.heavy))
                    .foregroundStyle(.questionText)
                    .frame(minHeight: 44)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 4)
    }
}
