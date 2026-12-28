import AVFoundation
import Speech

/// Turns speech into text on this device. What's said never leaves it.
struct Recognizer: Sendable {
    /// Words as they're recognized. Until they're settled, the next piece takes their place.
    struct Piece: Equatable, Sendable {
        let text: String
        let isSettled: Bool
    }

    let module: any LocaleDependentSpeechModule
    /// To call once, before it gets to hear anything. Ends once everything heard has been worked out.
    let pieces: @Sendable () -> AsyncStream<Piece>

    /// The newest one that's already on this device.
    static func installed(for locale: Locale = .current) async -> Recognizer? {
        for one in await all(for: locale) where await AssetInventory.status(forModules: [one.module]) == .installed {
            // Someone else, like Siri, may have put it there. This keeps it for this app too.
            for locale in one.module.selectedLocales { _ = try? await AssetInventory.reserve(locale: locale) }
            return one
        }
        return nil
    }

    /// Downloads one, which takes as long as the connection makes it. Nil when that fails, or there's none for this language.
    static func fetched(for locale: Locale = .current) async -> Recognizer? {
        for one in await all(for: locale) {
            do {
                try await AssetInventory.assetInstallationRequest(supporting: [one.module])?.downloadAndInstall()
                if await AssetInventory.status(forModules: [one.module]) == .installed { return one }
            } catch { continue }
        }
        return nil
    }

    private static func all(for locale: Locale) async -> [Recognizer] {
        var all: [Recognizer] = []
        if SpeechTranscriber.isAvailable, let locale = await SpeechTranscriber.supportedLocale(equivalentTo: locale) {
            let transcriber = SpeechTranscriber(locale: locale, preset: .progressiveTranscription)
            all.append(Recognizer(module: transcriber, pieces: { read(transcriber.results) { ($0.text, $0.isFinal) } }))
        }
        // What older devices have.
        if let locale = await DictationTranscriber.supportedLocale(equivalentTo: locale) {
            let transcriber = DictationTranscriber(locale: locale, preset: .progressiveLongDictation)
            all.append(Recognizer(module: transcriber, pieces: { read(transcriber.results) { ($0.text, $0.isFinal) } }))
        }
        return all
    }

    private static func read<S: AsyncSequence & Sendable>(_ results: S, _ piece: @escaping @Sendable (S.Element) -> (AttributedString, Bool)) -> AsyncStream<Piece> where S.Element: Sendable {
        AsyncStream { stream in
            let task = Task {
                // An error also ends it. What was understood until then stays.
                do { for try await result in results {
                    let (text, isSettled) = piece(result)
                    stream.yield(Piece(text: String(text.characters), isSettled: isSettled))
                } } catch {}
                stream.finish()
            }
            stream.onTermination = { _ in task.cancel() }
        }
    }
}

/// What has been said so far.
struct Heard: Equatable, Sendable {
    private(set) var settled = ""
    /// May still turn out differently.
    private(set) var rest = ""

    mutating func take(_ piece: Recognizer.Piece) {
        if piece.isSettled { settled = joined(piece.text) }
        rest = piece.isSettled ? "" : piece.text
    }

    /// With a space before a next word, whether or not it came with one.
    private func joined(_ words: String) -> String {
        let words = words.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard let first = words.first, !settled.isEmpty else { return settled + words }
        return settled + (first.isLetter || first.isNumber ? " " : "") + words
    }

    var text: String { joined(rest) }
}
