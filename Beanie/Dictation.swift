import AVFoundation
import Observation
import Speech

/// Listens to the microphone and writes down what's said, until it's told to stop.
@MainActor @Observable
final class Dictation {
    enum State { case off, starting, listening }
    enum Trouble { case notAllowed, stillFetching, unavailable }

    private(set) var state = State.off
    private(set) var heard = Heard()
    private(set) var trouble: Trouble?
    /// How loud it has been lately, from 0 to 1, for something to look at.
    private(set) var levels = Dictation.quiet

    static let quiet = [Double](repeating: 0, count: 33)
    /// With nobody saying anything, it stops by itself.
    private static let patience = 30.0
    /// The first time, there may be something to download. Longer than this, and typing is quicker.
    private static let fetchingTime = 12.0

    @ObservationIgnored private var microphone: Microphone?
    /// Once it has started.
    @ObservationIgnored private var analyzer: SpeechAnalyzer?
    @ObservationIgnored private var work: Task<Void, Never>?
    /// Stopping happens once, however many ask for it.
    @ObservationIgnored private var ending: Task<Void, Never>?
    /// Which time around this is. What's left of an earlier one has no more say.
    @ObservationIgnored private var turn = 0

    var isOn: Bool { state != .off }

    func start() {
        guard state == .off else { return }
        turn += 1
        (state, heard, trouble, levels) = (.starting, Heard(), nil, Self.quiet)
        work = Task { [turn] in await listen(turn) }
    }

    /// Returns once the last words are in, or if that takes too long.
    func stop() async {
        guard state != .off else { return }
        let ending = ending ?? Task { await end() }
        self.ending = ending
        await ending.value
    }

    /// Nobody needs what was said.
    func cancel() {
        if state != .off { finish() }
        forget()
    }

    private func end() async {
        guard state != .off else { return }
        let stopping = turn
        microphone?.close()
        if state == .listening, microphone != nil {
            // Stopped right after the first words, the analyzer may still have to start on them.
            var deadline = Date.now + 4
            var finalizing: Task<Void, Never>?
            while turn == stopping, Date.now < deadline {
                if finalizing == nil, let analyzer {
                    finalizing = Task { try? await analyzer.finalizeAndFinishThroughEndOfInput() }
                    deadline = .now + 2
                }
                try? await Task.sleep(for: .milliseconds(20))
            }
            finalizing?.cancel()
        }
        if turn == stopping { finish() }
    }

    /// Once what was heard is kept elsewhere.
    func forget() { heard = Heard() }

    private func finish(_ trouble: Trouble? = nil) {
        turn += 1
        work?.cancel()
        microphone?.close()
        if let analyzer { Task { await analyzer.cancelAndFinishNow() } }
        (state, self.trouble, levels, work, ending, microphone, analyzer) = (.off, trouble, Self.quiet, nil, nil, nil, nil)
    }

    private func listen(_ mine: Int) async {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-sample") { return await pretend(mine) }
        #endif
        guard await AVAudioApplication.requestRecordPermission() else { return mine == turn ? finish(.notAllowed) : () }
        guard mine == turn else { return }
        var found = await Recognizer.installed()
        if found == nil {
            // Goes on by itself, so it's there the next time.
            let fetching = Fetching()
            let deadline = Date.now + Self.fetchingTime
            while mine == turn, !fetching.isDone, Date.now < deadline { try? await Task.sleep(for: .milliseconds(100)) }
            guard mine == turn else { return }
            guard fetching.isDone else { return finish(.stillFetching) }
            found = fetching.found
        }
        guard mine == turn else { return }
        guard let recognizer = found else { return finish(.unavailable) }
        let pieces = recognizer.pieces()
        let microphone = Microphone(), analyzer = SpeechAnalyzer(modules: [recognizer.module])
        self.microphone = microphone
        do {
            // Listening before the analyzer is ready, so it gets the first words too.
            let sound = try await microphone.open(for: recognizer.module)
            guard mine == turn else { return microphone.close() }
            state = .listening
            follow(sound.levels, mine)
            try await analyzer.start(inputSequence: sound.input)
            guard mine == turn else { return await analyzer.cancelAndFinishNow() }
            self.analyzer = analyzer
        } catch {
            return mine == turn ? finish(.unavailable) : ()
        }
        for await piece in pieces where mine == turn {
            heard.take(piece)
            lastHeard = .now
        }
        if mine == turn { finish() }
    }

    @ObservationIgnored private var lastHeard = Date.now

    private func follow(_ sound: AsyncStream<Double>, _ mine: Int) {
        lastHeard = .now
        Task {
            for await level in sound {
                guard mine == turn else { return }
                levels = levels.dropFirst() + [level]
                if lastHeard < .now - Self.patience { break }
            }
            // A call came in, or it has been quiet for a while.
            if mine == turn { await stop() }
        }
    }

    #if DEBUG
    /// For sample data: nobody talks to a simulator.
    private func pretend(_ mine: Int) async {
        if ProcessInfo.processInfo.arguments.contains("-nomic") { return finish(.notAllowed) }
        state = .listening
        let words = ["Should", "we", "wake", "her", "at", "night", "to", "eat?"]
        for count in 1...words.count {
            try? await Task.sleep(for: .milliseconds(120))
            guard mine == turn else { return }
            levels = levels.indices.map { [0.2, 0.5, 0.9, 0.6, 0.3, 0.7, 1, 0.4][($0 + count) % 8] }
            heard.take(.init(text: words.prefix(count).joined(separator: " "), isSettled: count == words.count))
        }
    }
    #endif
}

/// A download that outlives whoever waits for it.
@MainActor private final class Fetching {
    private(set) var isDone = false
    private(set) var found: Recognizer?

    init() {
        Task {
            found = await Recognizer.fetched()
            isDone = true
        }
    }
}

/// The microphone, as something a recognizer can read. Whatever else is playing, like white noise, goes on.
private final class Microphone: @unchecked Sendable {
    private let engine = AVAudioEngine()
    private let lock = NSLock()
    private var isClosed = false
    private var ending: (@Sendable () -> Void)?
    private var observers: [any NSObjectProtocol] = []

    enum Failure: Error { case noSound }
    private typealias Take = @Sendable (AVAudioPCMBuffer) -> Void

    /// The app has one audio session. It's let go only once no microphone needs it, one step after the other.
    private static let session = DispatchQueue(label: "audio session")
    nonisolated(unsafe) private static var users = 0

    private static func hold() throws {
        try session.sync {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playAndRecord, options: [.mixWithOthers, .defaultToSpeaker, .allowBluetoothA2DP])
            try session.setActive(true)
            users += 1
        }
    }

    private static func letGo() {
        session.async {
            users -= 1
            if users == 0 { try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation) }
        }
    }

    /// Off the main thread: waking up the microphone takes a moment.
    @concurrent func open(for module: any SpeechModule) async throws -> (input: AsyncStream<AnalyzerInput>, levels: AsyncStream<Double>) {
        try Self.hold()
        var isBegun = false
        defer { if !isBegun { Self.letGo() } }
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [module], considering: engine.inputNode.outputFormat(forBus: 0)) else { throw Failure.noSound }
        let (input, feed) = AsyncStream<AnalyzerInput>.makeStream()
        let (levels, meter) = AsyncStream<Double>.makeStream(bufferingPolicy: .bufferingNewest(4))
        let converter = Converter(to: format)
        try begin { buffer in
            meter.yield(Self.level(buffer))
            if let converted = converter.convert(buffer) { feed.yield(AnalyzerInput(buffer: converted)) }
        } end: {
            feed.finish()
            meter.finish()
        }
        isBegun = true
        return (input, levels)
    }

    private func begin(take: @escaping Take, end: @escaping @Sendable () -> Void) throws {
        try lock.withLock {
            guard !isClosed else { throw Failure.noSound }
            try tap(take)
            ending = end
            // A call, or the audio system starting over. Not on its own thread, which may be waiting for this.
            observers = [AVAudioSession.interruptionNotification, AVAudioSession.mediaServicesWereResetNotification].map {
                NotificationCenter.default.addObserver(forName: $0, object: nil, queue: nil) { [weak self] note in
                    // The end of a call is no reason to stop.
                    if let type = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt, type != AVAudioSession.InterruptionType.began.rawValue { return }
                    DispatchQueue.global().async { [weak self] in self?.close() }
                }
            } + [
                // Headphones that come or go stop the engine, and may bring another format.
                NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil) { [weak self] _ in
                    DispatchQueue.global().async { [weak self] in self?.carryOn(take) }
                },
            ]
        }
    }

    private func tap(_ take: @escaping Take) throws {
        let natural = engine.inputNode.outputFormat(forBus: 0)
        guard natural.sampleRate > 0, natural.channelCount > 0 else { throw Failure.noSound }
        // In whatever format there is: naming one that has just changed would crash.
        if #available(iOS 27, *) {
            try engine.inputNode.__installTap(onBus: 0, bufferSize: 4096, format: nil, error: ()) { buffer, _ in take(buffer) }
        } else {
            engine.inputNode.installTap(onBus: 0, bufferSize: 4096, format: nil) { buffer, _ in take(buffer) }
        }
        engine.prepare()
        try engine.start()
    }

    private func carryOn(_ take: @escaping Take) {
        let isLost = lock.withLock {
            guard !isClosed, !engine.isRunning else { return false }
            engine.inputNode.removeTap(onBus: 0)
            do { try tap(take) } catch { return true }
            return false
        }
        if isLost { close() }
    }

    func close() {
        lock.withLock {
            guard !isClosed else { return }
            isClosed = true
            // Closed before it was open.
            guard let ending else { return }
            observers.forEach(NotificationCenter.default.removeObserver)
            engine.inputNode.removeTap(onBus: 0)
            engine.stop()
            ending()
            Self.letGo()
        }
    }

    private static func level(_ buffer: AVAudioPCMBuffer) -> Double {
        guard let samples = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return 0 }
        let sum = (0..<Int(buffer.frameLength)).reduce(Float(0)) { $0 + samples[$1] * samples[$1] }
        let decibels = 10 * log10(Double(sum) / Double(buffer.frameLength) + 1e-9)
        return min(1, max(0, (decibels + 55) / 40))
    }
}

/// From what the microphone gives to what the recognizer takes. Only ever used by the microphone, one buffer at a time.
final class Converter: @unchecked Sendable {
    private let format: AVAudioFormat
    private var converter: AVAudioConverter?

    init(to format: AVAudioFormat) { self.format = format }

    func convert(_ buffer: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        // Headphones that come or go may bring another format.
        if converter?.inputFormat != buffer.format {
            converter = AVAudioConverter(from: buffer.format, to: format)
            // Or the start would get lost.
            converter?.primeMethod = .none
        }
        guard let converter else { return nil }
        let ratio = converter.outputFormat.sampleRate / converter.inputFormat.sampleRate
        guard let result = AVAudioPCMBuffer(pcmFormat: converter.outputFormat, frameCapacity: AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 32) else { return nil }
        nonisolated(unsafe) var isGiven = false
        nonisolated(unsafe) let source = buffer
        var failure: NSError?
        converter.convert(to: result, error: &failure) { _, status in
            status.pointee = isGiven ? .noDataNow : .haveData
            defer { isGiven = true }
            return isGiven ? nil : source
        }
        return failure == nil && result.frameLength > 0 ? result : nil
    }
}
