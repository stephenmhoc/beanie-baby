import SwiftUI

/// What to ask the pediatrician, and what they said.
struct QuestionsView: View {
    @Environment(Store.self) private var store
    @Environment(\.isBesideToday) private var isBesideToday
    @Environment(\.scenePhase) private var scenePhase
    /// The one being resolved, or whose answer is being changed.
    @State private var answering: Question?
    @State private var dictation = Dictation()
    @State private var isScrolled = false

    /// With the one being answered, even if someone else has just deleted it. Saving brings it back.
    private var questions: [Question] {
        guard let answering, !store.questions.contains(where: { $0.id == answering.id }) else { return store.questions }
        return [answering] + store.questions
    }

    var body: some View {
        ScrollViewReader { scroll in
            List {
                Section {
                    ForEach(Array(questions.enumerated()), id: \.element.id) { index, question in
                        Group {
                            if let answering, answering.id == question.id {
                                AnswerPanel(question: answering, dictation: dictation, settle: settle, close: close) { withAnimation { scroll.scrollTo(question.id, anchor: .center) } }
                                    .listRowInsets(.init(top: 6, leading: 6, bottom: 6, trailing: 6))
                            } else {
                                QuestionRow(question: question, isFirst: index == 0, isLast: index == questions.count - 1,
                                            edit: { open(question) }, resolve: { answer(question) })
                                    .listRowInsets(.init(top: 0, leading: 14, bottom: 0, trailing: 6))
                                    .swipeActions {
                                        Button("Delete", systemImage: "trash", role: .destructive) { store.delete(question) }
                                    }
                            }
                        }
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.card)
                    }
                } header: {
                    header
                }
            }
        }
        .readable()
        .overlay {
            if questions.isEmpty {
                ContentUnavailableView("No questions yet", systemImage: "questionmark.bubble", description: Text("Add one when it comes to mind, and it’s here at the next visit."))
                    .fontDesign(.rounded)
            }
        }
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
        }
        .safeAreaBar(edge: .bottom, spacing: 0) {
            VStack(spacing: 12) {
                // Beside today, it's already there.
                if let toast = store.toast, !isBesideToday { ToastView(toast: toast) }
                // An answer needs the room, and has a microphone of its own.
                if answering == nil { addBar }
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
        .tint(.questionText)
        .onChange(of: dictation.state) { if dictation.state == .off { keepWords(for: answering) } }
        .onChange(of: scenePhase) { if scenePhase == .background { Task { await settle() } } }
        .onDisappear { Task { await settle() } }
    }

    private var header: some View {
        let open = store.questions.count { $0.resolved == nil }
        return HStack(spacing: 8) {
            Text("Questions").font(.largeTitle.bold()).foregroundStyle(.ink).lineLimit(1).minimumScaleFactor(0.6).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            if !store.questions.isEmpty {
                Text(open == 0 ? "All resolved" : "\(open) to ask").font(.body.weight(.heavy)).foregroundStyle(.questionText).lineLimit(1).fixedSize()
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
        // A resolved one is about its answer.
        if let question, question.resolved != nil { return answer(question) }
        store.dismissToast()
        // One microphone at a time.
        Task { await settle() }
        instantly { store.questionDraft = QuestionDraft(id: question?.id ?? UUID(), original: question, talks: talks) }
    }

    private func answer(_ question: Question) {
        store.dismissToast()
        Task {
            await settle()
            answering = question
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

/// Threaded to the ones before and after it, like the entries on a day's page.
private struct QuestionRow: View {
    @Environment(Store.self) private var store
    let question: Question
    let isFirst: Bool
    let isLast: Bool
    let edit: () -> Void
    let resolve: () -> Void

    private var isOpen: Bool { question.resolved == nil }

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            Button(action: edit) {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: isOpen ? "questionmark" : "checkmark")
                        .font(.system(size: 18, weight: .heavy))
                        .foregroundStyle(isOpen ? .questionText : .quiet)
                        .frame(width: 40, height: 40)
                        .background(isOpen ? .questionTint : .well, in: .circle)
                        .accessibilityLabel(isOpen ? "To ask" : "Resolved")
                    VStack(alignment: .leading, spacing: 4) {
                        Text(question.text).font(.body.weight(isOpen ? .bold : .semibold)).foregroundStyle(isOpen ? .ink : .quiet)
                        if let answer = question.answer {
                            Text(answer)
                                .font(.callout.weight(.bold))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(.well, in: .rect(cornerRadius: 12, style: .continuous))
                        }
                        if isOpen || question.answer == nil {
                            Text(question.asked(today: store.today)).font(.footnote.weight(.semibold)).foregroundStyle(.quiet)
                        }
                    }
                    .multilineTextAlignment(.leading)
                    // Never cut short, also right after it was changed.
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
                }
                .contentShape(.rect)
                .accessibilityElement(children: .combine)
            }
            .buttonStyle(.plain)
            .accessibilityHint(isOpen ? "Edits this question" : "Changes the answer")
            if !isOpen {
                Spacer().frame(width: 10)
            } else {
                Button(action: resolve) {
                    Circle().strokeBorder(.questionText, lineWidth: 2.5).frame(width: 27, height: 27).frame(width: 48, height: 44).contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Resolve \(question.text)")
            }
        }
        .fontDesign(.rounded)
        .padding(.vertical, 8)
        .background(alignment: .topLeading) { if store.look == .cozy { thread } }
    }

    private var thread: some View {
        Canvas { context, size in
            let line = Path { $0.move(to: CGPoint(x: 20, y: isFirst ? 28 : 0)); $0.addLine(to: CGPoint(x: 20, y: isLast ? 28 : size.height)) }
            context.stroke(line, with: .color(.stitch), style: StrokeStyle(lineWidth: 2.5, lineCap: .round, dash: [5, 7]))
        }
        .frame(width: 40)
        .accessibilityHidden(true)
    }
}

/// Ticked, and not yet saved. What they said can stay empty.
private struct AnswerPanel: View {
    @Environment(Store.self) private var store
    let question: Question
    let dictation: Dictation
    let settle: () async -> Void
    let close: (_ question: Question, _ savingAs: Question?) -> Void
    /// The keyboard has come up, or the panel has grown.
    let onNeedingRoom: () -> Void
    @FocusState private var isTyping: Bool

    private var wasResolved: Bool { question.resolved != nil }
    private var text: Binding<String> { Binding { store.answerDrafts[question.id] ?? question.answer ?? "" } set: { store.answerDrafts[question.id] = $0 } }

    var body: some View {
        VStack(spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                // Another tap takes it back.
                Button(action: cancel) {
                    Image(systemName: "checkmark")
                        .font(.system(size: 14, weight: .heavy))
                        .foregroundStyle(.white)
                        .frame(width: 27, height: 27)
                        .background(.question, in: .circle)
                        .frame(width: 40, height: 40)
                        .contentShape(.rect.inset(by: -4))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Cancel")
                Text(question.text)
                    .font(.body.weight(.bold))
                    .frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
                    .padding(.trailing, 8)
            }
            HStack(alignment: .bottom, spacing: 8) {
                field
                    .font(.body.weight(.semibold))
                    .padding(.leading, 16)
                    .padding(.vertical, 12)
                    .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                Button(action: listen) { MicrophoneIcon(size: 44, isOn: dictation.isOn) }
                    .buttonStyle(.plain)
                    .accessibilityLabel(dictation.isOn ? "Stop listening" : "Say the answer")
                    .padding(4)
            }
            .background(.card, in: .rect(cornerRadius: 26, style: .continuous))
            if dictation.isOn { Wave(levels: dictation.levels).frame(height: 28) }
            if let trouble = dictation.trouble { TroubleView(trouble: trouble) }
            HStack(spacing: 10) {
                if wasResolved {
                    Button("Ask again") { save(isResolved: false) }
                        .font(.body.weight(.heavy))
                        .buttonStyle(Pillow(tone: .question, height: 56, radius: 22))
                }
                Button(wasResolved ? "Save" : "Resolve") { save(isResolved: true) }
                    .font(.title3.weight(.heavy))
                    .buttonStyle(Pillow(tone: .question, isOn: true, height: 56, radius: 22))
            }
        }
        .fontDesign(.rounded)
        .padding(.leading, 8)
        .padding(.trailing, 10)
        .padding(.top, 2)
        .padding(.bottom, 12)
        .background(.questionTint, in: .rect(cornerRadius: 22, style: .continuous))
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
            TextField("What did they say?", text: text, prompt: Text("What did they say? (optional)").foregroundStyle(.quiet), axis: .vertical)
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
            new.resolved = isResolved ? question.resolved ?? .now : nil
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
