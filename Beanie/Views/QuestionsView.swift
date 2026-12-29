import SwiftUI

/// What to ask the pediatrician, and what they said.
struct QuestionsView: View {
    @Environment(Store.self) private var store
    @Environment(\.isBesideToday) private var isBesideToday
    @Environment(\.scenePhase) private var scenePhase
    /// The one whose note is being written.
    @State private var answering: Question?
    @State private var dictation = Dictation()
    @State private var isScrolled = false
    /// Either what's still to ask, as every visit starts with, or what's done.
    @State private var showsResolved = false

    /// With the one being answered, even if someone else has just deleted it. Saving brings it back.
    private var questions: [Question] {
        guard let answering, !store.questions.contains(where: { $0.id == answering.id }) else { return store.questions }
        return [answering] + store.questions
    }

    /// The one being answered stays, even if someone else has just put it back on the list.
    private var shown: [Question] {
        questions.filter { showsResolved ? $0.resolved != nil || $0.id == answering?.id : $0.resolved == nil }
    }

    var body: some View {
        ScrollViewReader { scroll in
            List {
                Section {
                    ForEach(shown) { row($0, scroll) }
                    // In the list, so that it stays below the header.
                    if shown.isEmpty {
                        NoQuestions(reason: questions.isEmpty ? .noneYet : showsResolved ? .noneResolved : .allResolved)
                            .listRowInsets(.init(top: 44, leading: 0, bottom: 24, trailing: 0))
                            .listRowSeparator(.hidden)
                            .listRowBackground(Color.clear)
                    }
                } header: {
                    header
                }
            }
        }
        .readable()
        .scrollContentBackground(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .background(.ground)
        .navigationTitle("Questions")
        .toolbarTitleDisplayMode(.inline)
        // Like a day's page: its own header, until that has scrolled away.
        .toolbar {
            ToolbarItem(placement: .principal) {
                Text("Questions").font(.headline).fontDesign(.rounded).opacity(isScrolled ? 1 : 0)
                    .accessibilityHidden(!isScrolled).accessibilityAddTraits(.isHeader)
            }
            if !questions.isEmpty { ToolbarItem(placement: .topBarTrailing) { filter } }
        }
        .safeAreaBar(edge: .bottom, spacing: 0) {
            VStack(spacing: 12) {
                // Beside today, it's already there.
                if let toast = store.toast, !isBesideToday { ToastView(toast: toast) }
                // An answer needs the room, and has a microphone of its own.
                // Hidden behind the sheet, or they'd show around it and through the keyboard.
                if answering == nil || !showsResolved { addBar.opacity(store.questionDraft == nil ? 1 : 0) }
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 4)
            .frame(maxWidth: 792)
        }
        // The keyboard of the sheet on top is no reason to move. One for an answer is.
        .ignoresSafeArea(.keyboard, edges: store.questionDraft == nil ? [] : .bottom)
        .animation(.snappy, value: store.toast)
        .animation(.snappy, value: answering?.id)
        .animation(.snappy, value: store.questions)
        .animation(.snappy, value: showsResolved)
        .tint(.questionText)
        .onChange(of: dictation.state) { if dictation.state == .off { keepWords(for: answering) } }
        .onChange(of: showsResolved) { if answering != nil { leaveAnswer() } }
        .onChange(of: store.questionDraft?.id) { old, new in
            // One that was just added is where it can be seen.
            if new == nil, let old, store.questions.contains(where: { $0.id == old && $0.resolved == nil }) { showsResolved = false }
        }
        .onChange(of: scenePhase) { if scenePhase == .background { Task { await settle() } } }
        .onDisappear { Task { await settle() } }
    }

    /// Each on a card of its own.
    private func row(_ question: Question, _ scroll: ScrollViewProxy) -> some View {
        Group {
            if let answering, showsResolved, answering.id == question.id {
                AnswerPanel(question: answering, dictation: dictation, settle: settle, close: close) {
                    // Once it's saved, the list stays where it is.
                    if self.answering?.id == question.id { withAnimation { scroll.scrollTo(question.id, anchor: .center) } }
                }
            } else {
                QuestionRow(question: question, edit: { open(question) }, tick: { tick(question) })
                    .swipeActions {
                        Button("Delete", systemImage: "trash", role: .destructive) { store.delete(question) }
                    }
            }
        }
        .listRowInsets(.init(top: 5, leading: 0, bottom: 5, trailing: 0))
        .listRowSeparator(.hidden)
        .listRowBackground(Color.clear)
    }

    /// Like the one in Phone: out of the way, and coloured while it shows something else than usual.
    private var filter: some View {
        Menu {
            Picker("Show", selection: $showsResolved) {
                Label("Unresolved", systemImage: "circle").tag(false)
                Label("Resolved", systemImage: "checkmark.circle").tag(true)
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } label: {
            // Read out, as a value on it isn't up in the bar.
            Label(showsResolved ? "Filter: Resolved" : "Filter: Unresolved", systemImage: "line.3.horizontal.decrease")
        }
        .tint(showsResolved ? .questionText : .ink)
    }

    private var header: some View {
        let count = store.questions.count { ($0.resolved != nil) == showsResolved }
        return HStack(spacing: 8) {
            Text("Questions").font(.largeTitle.bold()).foregroundStyle(.ink).lineLimit(1).minimumScaleFactor(0.6).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            if count > 0 {
                Text("\(count) \(showsResolved ? "resolved" : "to ask")").font(.body.weight(.heavy)).foregroundStyle(.questionText).lineLimit(1).fixedSize()
                    .dynamicTypeSize(...DynamicTypeSize.xLarge)
            }
        }
        .fontDesign(.rounded)
        .textCase(nil)
        .onScrollVisibilityChange(threshold: 0.2) { isVisible in
            withAnimation(.easeOut(duration: 0.15)) { isScrolled = !isVisible }
        }
        .listRowInsets(.init(top: 0, leading: 0, bottom: 8, trailing: 0))
    }

    /// Like Feed and Diaper on the home screen.
    private var addBar: some View {
        HStack(spacing: 12) {
            Button("Type") { open(nil) }
                .accessibilityLabel("Type a question")
            Button("Talk") { open(nil, talks: true) }
                .accessibilityLabel("Talk to add a question")
        }
        .buttonStyle(BigButton(fill: .question, ink: .white))
    }

    private func open(_ question: Question?, talks: Bool = false) {
        // A resolved one is about its note.
        if let question, question.resolved != nil { return answer(question) }
        store.dismissToast()
        // One microphone at a time.
        Task { await settle() }
        instantly { store.questionDraft = QuestionDraft(id: question?.id ?? UUID(), original: question, talks: talks) }
    }

    /// Resolved with one tap, and to ask again with another. Its note stays.
    private func tick(_ question: Question) {
        // A second tap on a card that's already on its way.
        guard store.questions.first(where: { $0.id == question.id })?.resolved == question.resolved else { return }
        var new = question
        new.resolved = question.resolved == nil ? .now : nil
        store.update(new, from: question)
    }

    private func answer(_ question: Question) {
        store.dismissToast()
        Task {
            await settle()
            // The other list may be showing by now.
            if showsResolved { answering = question }
        }
    }

    /// Done with the one being answered: saved with these changes, or without any left as it was.
    private func close(_ question: Question, savingAs new: Question?) {
        // While the panel goes away, a second tap would save it twice.
        guard answering?.id == question.id else { return }
        if let new, !store.update(new, from: question) { return }
        store.answerDrafts[question.id] = nil
        answering = nil
    }

    /// The other list is showing. What was written so far stays with its question, as when leaving the page.
    private func leaveAnswer() {
        Task {
            await settle()
            // Unless it's back by now.
            if !showsResolved { answering = nil }
        }
    }

    /// Stops listening. What was said stays with its question.
    private func settle() async {
        let question = answering
        await dictation.stop()
        keepWords(for: question)
    }

    private func keepWords(for question: Question?) {
        if let question, !dictation.heard.text.isEmpty {
            store.answerDrafts[question.id] = (store.answerDrafts[question.id] ?? question.answer ?? "").adding(dictation)
        }
        dictation.forget()
    }
}

/// In place of the questions, when there are none to show.
private struct NoQuestions: View {
    enum Reason { case noneYet, allResolved, noneResolved }

    @Environment(Store.self) private var store
    let reason: Reason

    var body: some View {
        VStack(spacing: 22) {
            picture.accessibilityHidden(true)
            VStack(spacing: 6) {
                Text(title).font(.title2.weight(.heavy)).foregroundStyle(.ink).accessibilityAddTraits(.isHeader)
                Text(message).font(.body.weight(.medium)).foregroundStyle(.quiet).frame(maxWidth: 300)
            }
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
        }
        .fontDesign(.rounded)
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder private var picture: some View {
        if store.look == .cozy {
            Image(.mascot).resizable().scaledToFit().frame(height: 106)
                .offset(y: -4)
                .frame(width: 164, height: 164)
                .background(.questionTint, in: .circle)
                .overlay(alignment: .bottomTrailing) {
                    // Clear of her face.
                    symbol.font(.system(size: 18, weight: .heavy)).foregroundStyle(.white)
                        .frame(width: 40, height: 40)
                        .background(.question, in: .circle)
                        .padding(5)
                        .background(.ground, in: .circle)
                        .offset(x: 6, y: 2)
                }
        } else {
            symbol.font(.system(size: 34, weight: .bold)).foregroundStyle(.questionText)
                .frame(width: 88, height: 88)
                .background(.questionTint, in: .circle)
        }
    }

    private var symbol: Image { Image(systemName: reason == .allResolved ? "checkmark" : "questionmark") }

    private var title: String {
        switch reason {
        case .noneYet: "No questions yet"
        case .allResolved: "Nothing left to ask"
        case .noneResolved: "Nothing resolved yet"
        }
    }

    private var message: String {
        switch reason {
        case .noneYet: "Add one when it comes to mind, and it’s here at the next visit."
        case .allResolved: "You’re all set. Add a question whenever one comes to mind."
        case .noneResolved: "Tap the circle next to a question once it’s answered, and it moves here."
        }
    }
}

struct MicrophoneIcon: View {
    let size: CGFloat
    /// While it listens, tapping it stops that.
    var isOn = false

    var body: some View {
        Image(systemName: isOn ? "stop.fill" : "mic.fill")
            .font(.system(size: size * 0.42, weight: .bold))
            .foregroundStyle(.white)
            .contentTransition(.symbolEffect(.replace))
            .frame(width: size, height: size)
            .background(.question, in: .circle)
            .contentShape(.circle)
    }
}

private struct QuestionRow: View {
    @Environment(Store.self) private var store
    let question: Question
    let edit: () -> Void
    let tick: () -> Void

    private var isOpen: Bool { question.resolved == nil }

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            Button(action: tick) { QuestionTick(isOn: !isOpen) }
                .buttonStyle(.plain)
                .accessibilityLabel("\(isOpen ? "Resolve" : "Ask again:") \(question.text)")
            Button(action: edit) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(question.text).font(isOpen ? .body.weight(.semibold) : .callout.weight(.medium)).lineSpacing(3).foregroundStyle(isOpen ? .ink : .quiet)
                    if let answer = question.answer {
                        Text(answer).font(.body.weight(.semibold)).lineSpacing(3)
                    }
                    if isOpen {
                        Text(question.asked(today: store.today)).font(.footnote.weight(.medium)).foregroundStyle(.quiet)
                    } else if question.answer == nil {
                        Text("Add a note").font(.footnote.weight(.bold)).foregroundStyle(.questionText)
                    }
                }
                .multilineTextAlignment(.leading)
                // Never cut short, also right after it was changed.
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 16)
                .padding(.trailing, 18)
                .contentShape(.rect)
                .accessibilityElement(children: .combine)
            }
            .buttonStyle(.plain)
            .accessibilityHint(isOpen ? "Edits this question" : "Opens its note")
        }
        .fontDesign(.rounded)
        .background(.card, in: .rect(cornerRadius: 26, style: .continuous))
    }
}

/// In the card's corner, level with the first line, and easy to hit.
private struct QuestionTick: View {
    let isOn: Bool
    @ScaledMetric(relativeTo: .body) private var line = 22

    var body: some View {
        ZStack {
            if isOn {
                Circle().fill(.question)
                Image(systemName: "checkmark").font(.system(size: 13, weight: .heavy)).foregroundStyle(.white)
            } else {
                Circle().strokeBorder(.questionText, lineWidth: 2.5)
            }
        }
        .frame(width: 26, height: 26)
        .frame(width: 54, height: 32 + line)
        .contentShape(.rect)
    }
}

/// What they said, for a resolved question. Can stay empty.
private struct AnswerPanel: View {
    @Environment(Store.self) private var store
    let question: Question
    let dictation: Dictation
    let settle: () async -> Void
    let close: (_ question: Question, _ savingAs: Question?) -> Void
    /// The keyboard has come up, or the panel has grown.
    let onNeedingRoom: () -> Void
    @FocusState private var isTyping: Bool

    private var text: Binding<String> { Binding { store.answerDrafts[question.id] ?? question.answer ?? "" } set: { store.answerDrafts[question.id] = $0 } }

    var body: some View {
        VStack(spacing: 12) {
            HStack(alignment: .top, spacing: 0) {
                Button { save(isResolved: false) } label: { QuestionTick(isOn: true) }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Ask again: \(question.text)")
                Text(question.text)
                    .font(.body.weight(.semibold))
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 16)
                    .padding(.trailing, 18)
            }
            Group {
                HStack(alignment: .bottom, spacing: 8) {
                    field
                        .font(.body.weight(.semibold))
                        .padding(.leading, 16)
                        .padding(.vertical, 12)
                        .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                    Button(action: listen) { MicrophoneIcon(size: 44, isOn: dictation.isOn) }
                        .buttonStyle(.plain)
                        .accessibilityLabel(dictation.isOn ? "Stop listening" : "Say the note")
                        .padding(4)
                }
                .background(.card, in: .rect(cornerRadius: 26, style: .continuous))
                if dictation.isOn { Wave(levels: dictation.levels).frame(height: 28) }
                if let trouble = dictation.trouble { TroubleView(trouble: trouble) }
                HStack(spacing: 10) {
                    Button("Cancel", action: cancel)
                        .font(.body.weight(.heavy))
                        .buttonStyle(Pillow(tone: .question, height: 56, radius: 22))
                    Button("Save") { save(isResolved: true) }
                        .font(.title3.weight(.heavy))
                        .buttonStyle(Pillow(tone: .question, isOn: true, height: 56, radius: 22))
                }
            }
            .padding(.horizontal, 12)
        }
        .fontDesign(.rounded)
        .padding(.bottom, 14)
        .background(.questionTint, in: .rect(cornerRadius: 26, style: .continuous))
        .onChange(of: dictation.state) {
            if dictation.state == .off, dictation.trouble != nil { onNeedingRoom() }
        }
        .task(id: isTyping) {
            // Once the keyboard is there.
            try? await Task.sleep(for: .milliseconds(isTyping ? 350 : 50))
            if !Task.isCancelled { onNeedingRoom() }
        }
    }

    @ViewBuilder private var field: some View {
        if dictation.isOn {
            let whole = text.wrappedValue.adding(dictation)
            Text(whole.isEmpty ? dictation.state == .listening ? "Listening" : "Getting ready" : whole).foregroundStyle(whole.isEmpty ? .quiet : .ink)
                .onTapGesture {
                    Task {
                        await settle()
                        isTyping = true
                    }
                }
        } else {
            TextField("What did they say?", text: text, prompt: Text("What did they say?").foregroundStyle(.quiet), axis: .vertical)
                .lineLimit(1...6)
                .submitLabel(.done)
                .accessibilityLabel("What did they say?")
                .focused($isTyping)
                .onChange(of: text.wrappedValue) {
                    guard text.wrappedValue.contains(where: \.isNewline) else { return }
                    text.wrappedValue = text.wrappedValue.oneLine
                    isTyping = false
                }
        }
    }

    private func listen() {
        isTyping = false
        if dictation.isOn { Task { await settle() } } else { dictation.start() }
    }

    private func cancel() {
        dictation.cancel()
        close(question, nil)
    }

    private func save(isResolved: Bool) {
        isTyping = false
        Task {
            await settle()
            var new = question
            if !isResolved { new.resolved = nil }
            new.answer = text.wrappedValue.oneLine.isEmpty ? nil : text.wrappedValue.oneLine
            close(question, new)
        }
    }
}

/// The way in, on top of the days.
struct QuestionsCard: View {
    @Environment(Store.self) private var store

    var body: some View {
        let open = store.questions.filter { $0.resolved == nil }
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text("For the pediatrician").font(.headline.weight(.heavy))
                if !open.isEmpty {
                    Text(open.count, format: .number)
                        .font(.subheadline.weight(.heavy))
                        .foregroundStyle(.questionText)
                        .padding(.horizontal, 7)
                        .frame(minWidth: 26, minHeight: 26)
                        .background(.questionTint, in: .capsule)
                        .accessibilityLabel("\(open.count) to ask")
                }
            }
            Text(open.first?.text ?? (store.questions.isEmpty ? "Questions for the next visit" : "Nothing left to ask"))
                .font(.subheadline.weight(.semibold)).foregroundStyle(.quiet).lineLimit(2)
        }
        .fontDesign(.rounded)
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
    }
}
