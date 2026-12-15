import KeyboardEngine
import UIKit

/// What the keyboard knows about words: both languages' lists, what to offer
/// for the word being typed and how to read a swipe.
///
/// Spanish and English are active together. The keyboard's language decides
/// the layout (ñ) and breaks ties; the sentence being written decides whose
/// corrections apply, so nobody switches language to answer in the other one
/// (see `SentenceLanguage`).
///
/// The engines are not thread-safe and a keystroke must never wait behind a
/// slow lookup, so one serial queue owns everything here: the bar asks from
/// a background task, the space bar asks from the main thread, and both take
/// about a millisecond.
final class TypingBrain {
    private let queue = DispatchQueue(label: "info.controlv.keyboard.typing", qos: .userInteractive)
    private var language: KeyboardLanguage
    private var geometry: KeyboardGeometry
    private var lexicons: [KeyboardLanguage: Lexicon] = [:]
    private var engines: [KeyboardLanguage: SuggestionEngine] = [:]
    private var decoders: [KeyboardLanguage: SwipeDecoder] = [:]
    private var learned: Set<String>
    private var shortcuts: [String: String] = [:]
    /// Typed words whose correction the user undid: left alone from then on.
    private var keptAsTyped: Set<String> = []
    private var swiped: (word: String, alternatives: [String])?
    private let store: UserDefaults

    private static let learnedKey = "typing.learnedWords"

    /// One for the whole extension: iOS keeps the process and makes a new
    /// view controller every time the keyboard comes up, and the word lists
    /// and their indexes must not be built again each time.
    static let shared = TypingBrain(language: .current)

    init(language: KeyboardLanguage, store: UserDefaults = .standard) {
        self.language = language
        self.store = store
        geometry = .standard(spanish: language == .spanish)
        learned = Set(store.stringArray(forKey: Self.learnedKey) ?? [])
    }

    /// Maps the word lists and builds the swipe index before the first key.
    func warmUp() {
        queue.async { [self] in
            for language in KeyboardLanguage.allCases { _ = decoder(for: language)?.decode([.init(x: 0, y: 0), .init(x: 60, y: 0)]) }
        }
    }

    // MARK: - Configuration

    func setLanguage(_ language: KeyboardLanguage) {
        queue.async { [self] in
            guard language != self.language else { return }
            self.language = language
            resetEngines()
        }
    }

    /// The letter keys as laid out, by lowercase letter, in the keyboard's
    /// coordinate space. Ignored while another layout (numbers) is showing.
    func updateKeyFrames(_ frames: [String: CGRect]) {
        guard frames.count >= 26, let width = frames.values.map(\.width).sorted().dropFirst(frames.count / 2).first, width > 0 else { return }
        var centers: [UInt8: KeyboardGeometry.Point] = [:]
        for (letter, frame) in frames {
            guard let folded = TextFolding.fold(letter), folded.count == 1 else { continue }
            centers[folded[0]] = .init(x: frame.midX, y: frame.midY)
        }
        let geometry = KeyboardGeometry(centers: centers, keyWidth: width)
        queue.async { [self] in
            guard geometry != self.geometry else { return }
            self.geometry = geometry
            resetEngines()
        }
    }

    /// The user's text replacements and contact names (`UILexicon`).
    func setSupplementary(_ entries: [(typed: String, text: String)]) {
        queue.async { [self] in
            shortcuts = [:]
            for entry in entries where !entry.typed.isEmpty && entry.typed != entry.text {
                shortcuts[entry.typed.lowercased()] = entry.text
            }
            // A contact's name is a word the keyboard knows, capital included.
            for entry in entries where entry.typed == entry.text && !entry.text.contains(" ") && entry.text != entry.text.lowercased() {
                shortcuts[entry.text.lowercased()] = entry.text
            }
            engines.values.forEach { $0.shortcuts = shortcuts }
        }
    }

    // MARK: - Asking

    /// What to offer for `typed`, the word at the end of `context`.
    func suggestions(for typed: String, context: String, limit: Int = 3) -> TypingSuggestions {
        queue.sync {
            if let swiped, swiped.word == typed {
                return TypingSuggestions(autocorrection: nil, candidates: Array(swiped.alternatives.prefix(limit)), typedIsKnown: true)
            }
            guard let engine = engine(for: sentenceLanguage(context)) else { return .none }
            let before = context.dropLast(typed.count).trimmingCharacters(in: .whitespaces)
            let startsSentence = before.isEmpty || ".!?¡¿\n".contains(before.last ?? " ")
            var result = engine.suggestions(for: typed, startsSentence: startsSentence, limit: limit)
            if keptAsTyped.contains(typed.lowercased()) { result.autocorrection = nil }
            return result
        }
    }

    /// What usually follows the text before the cursor, for the bar to offer
    /// before anything is typed.
    func predictions(after context: String) -> [String] {
        queue.sync {
            // Nothing to go on at the very start: the keyboard's own language.
            let language = sentenceLanguage(context)
            return NextWords.predictions(after: context, language: language == .english ? .english : .spanish)
        }
    }

    /// The words a swipe may be, best first; `context` is the text before it.
    func swipeWords(for path: [CGPoint], context: String) -> [String] {
        queue.sync {
            let points = path.map { KeyboardGeometry.Point(x: $0.x, y: $0.y) }
            let favoured = sentenceLanguage(context + " ")
            var merged: [(word: String, score: Double)] = []
            for language in KeyboardLanguage.allCases {
                // The sentence's language gets a head start worth a few
                // frequency points: the same path is often a word in both.
                let bonus = language == favoured ? 1.5 : 0
                merged += decoder(for: language)?.decode(points, limit: 4).map { ($0.word, $0.score + bonus) } ?? []
            }
            var words: [String] = []
            for entry in merged.sorted(by: { $0.score > $1.score }) where !words.contains(where: { $0.lowercased() == entry.word.lowercased() }) {
                words.append(entry.word)
            }
            return Array(words.prefix(4))
        }
    }

    /// Remembers what a swipe wrote so the bar can offer what else it could
    /// have been; nil once the user moves on.
    func setSwiped(_ word: String?, alternatives: [String] = []) {
        queue.async { [self] in swiped = word.map { ($0, alternatives) } }
    }

    // MARK: - Learning

    /// A word the user insisted on: valid from now on, and offered.
    func learn(_ word: String) {
        let lower = word.lowercased()
        guard lower.count >= 2, TextFolding.fold(lower) != nil else { return }
        queue.async { [self] in
            guard learned.insert(lower).inserted else { return }
            store.set(Array(learned).sorted(), forKey: Self.learnedKey)
            engines.values.forEach { $0.learnedWords = learned }
        }
    }

    /// The user undid a correction of this word: stop correcting it until
    /// the keyboard next comes up. (Teaching a word for good is a tap on it
    /// in the bar: one stray backspace should not.)
    func keepAsTyped(_ word: String) {
        queue.async { [self] in keptAsTyped.insert(word.lowercased()) }
    }

    /// The keyboard came up again: what was only true of the last text
    /// (an undone correction, the last swipe) is forgotten.
    func beginSession() {
        queue.async { [self] in
            keptAsTyped = []
            swiped = nil
        }
    }

    // MARK: - Private (on the queue)

    private func resetEngines() {
        engines = [:]
        decoders = [:]
    }

    /// The language of the sentence at the end of `context`: the keyboard's
    /// own unless the words written so far say otherwise.
    private func sentenceLanguage(_ context: String) -> KeyboardLanguage {
        let other = language.other
        guard let first = lexicon(for: language), let second = lexicon(for: other) else { return language }
        let evidence = SentenceLanguage.evidence(in: SentenceLanguage.sentenceWords(before: context), first: first, second: second)
        return evidence <= -1 ? other : language
    }

    private func lexicon(for language: KeyboardLanguage) -> Lexicon? {
        if let lexicon = lexicons[language] { return lexicon }
        guard let url = Bundle(for: TypingBrain.self).url(forResource: "lexicon-\(language.code)", withExtension: "bin"),
              let lexicon = try? Lexicon(contentsOf: url) else { return nil }
        lexicons[language] = lexicon
        return lexicon
    }

    private func engine(for language: KeyboardLanguage) -> SuggestionEngine? {
        if let engine = engines[language] { return engine }
        guard let primary = lexicon(for: language) else { return nil }
        let engine = SuggestionEngine(primary: primary, secondary: lexicon(for: language.other), geometry: geometry)
        engine.learnedWords = learned
        engine.shortcuts = shortcuts
        engines[language] = engine
        return engine
    }

    private func decoder(for language: KeyboardLanguage) -> SwipeDecoder? {
        if let decoder = decoders[language] { return decoder }
        guard let lexicon = lexicon(for: language) else { return nil }
        let decoder = SwipeDecoder(lexicon: lexicon, geometry: geometry)
        decoders[language] = decoder
        return decoder
    }
}
