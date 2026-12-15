import Foundation

/// What the bar above the keys offers for the word being typed, and what a
/// space will turn that word into.
public struct TypingSuggestions: Equatable {
    /// The replacement a space or punctuation applies; nil keeps the word.
    public var autocorrection: String?
    /// Words to offer, best first. Never the typed word itself; the
    /// autocorrection, when there is one, comes first.
    public var candidates: [String]
    /// The typed word is one the keyboard knows.
    public var typedIsKnown: Bool

    public init(autocorrection: String?, candidates: [String], typedIsKnown: Bool) {
        self.autocorrection = autocorrection
        self.candidates = candidates
        self.typedIsKnown = typedIsKnown
    }

    public static let none = TypingSuggestions(autocorrection: nil, candidates: [], typedIsKnown: true)
}

/// Completions and corrections for one language, with a second language kept
/// in mind: people who translate write in both, and a keyboard set to Spanish
/// must not "fix" an English word into a Spanish one.
///
/// A word is corrected only when it is not a word: missing accents
/// ("tambien" → "también"), missing apostrophes ("dont" → "don't"), names
/// typed lowercase ("juan" → "Juan") and typos, where a slip onto a
/// neighbouring key costs less than any other wrong letter. The one exception
/// is a real word whose accented twin is far commoner ("mas" → "más").
///
/// Not thread-safe: use one engine from one queue.
public final class SuggestionEngine {
    public struct Tuning {
        /// How much rarer (in frequency points) each letter still to type
        /// makes a completion.
        public var completionLetterCost = 3.0
        /// Frequency points one whole edit is worth: a correction must be
        /// that much commoner per unit of typing error.
        public var editCost = 70.0
        /// A word still being typed completes itself on a space only when it
        /// needs at most this many more letters.
        public var automaticCompletionLetters = 3
        /// A real word gives way to its accented twin from this frequency gap.
        public var accentGap = 30
        /// How far ahead of the runner-up a typo fix must be to apply itself.
        public var confidenceGap = 12.0
        /// The same for finishing a word left half typed, which is a bolder guess.
        public var completionGap = 18.0
        /// A real word with n gives way to its twin with ñ from this frequency
        /// gap ("ano" → "año", but "campana" stays).
        public var enyeGap = 60
        /// A rare word gives way to a common one only when that one is a
        /// mere slip away and this far ahead ("carful" → "careful";
        /// "arthroscope" stays).
        public var rareWordGap = 60.0
        /// The same for a rare word and its accented twin.
        public var rareAccentGap = 50
        /// Twins accented on their last vowel that may still be imposed
        /// (see `mayImpose`): nobody types "mas" meaning "but".
        public var finalAccentTwins: Set<String> = ["más"]
        /// Completions from the other language rank this much lower.
        public var secondaryPenalty = 25.0
        /// The other language vouches for a typed word from this frequency.
        public var secondaryKnownFrequency = 90
        /// A lowercase word that is only a name becomes that name from this
        /// frequency; rarer names compete with typo fixes instead.
        public var nameFrequency = 100

        public init() {}
    }

    public var tuning = Tuning()
    /// A wider opinion on whether a typed word exists, for hosts that have
    /// one. The keyboard does not: the system spell checker costs it 14 MB,
    /// which a keyboard extension cannot spare; the rare words of the list
    /// do that job instead.
    public var isKnownWord: ((String) -> Bool)?
    /// Words the user taught the keyboard, lowercase.
    public var learnedWords: Set<String> = []
    /// The user's text replacements ("omw" → "On my way!"), keys lowercase.
    public var shortcuts: [String: String] = [:]

    private let primary: Lexicon
    private let secondary: Lexicon?
    private let geometry: KeyboardGeometry

    public init(primary: Lexicon, secondary: Lexicon? = nil, geometry: KeyboardGeometry) {
        self.primary = primary
        self.secondary = secondary
        self.geometry = geometry
    }

    /// `startsSentence` is false when the word sits mid-sentence: a capital
    /// there is a choice (a name), not the keyboard's doing.
    public func suggestions(for typed: String, startsSentence: Bool = true, limit: Int = 3) -> TypingSuggestions {
        guard !typed.isEmpty, let folded = TextFolding.fold(typed), typed.unicodeScalars.count <= 32 else { return .none }
        let lower = typed.lowercased()
        var pool = CandidatePool(typed: typed)
        var result = TypingSuggestions(autocorrection: nil, candidates: [], typedIsKnown: false)

        if let expansion = shortcuts[lower] {
            result.autocorrection = expansion
            pool.add(expansion, score: 500, keepCase: true)
        }
        let completions = addCompletions(folded: folded, from: primary, penalty: 0, to: &pool)
        if let secondary { addCompletions(folded: folded, from: secondary, penalty: tuning.secondaryPenalty, to: &pool) }
        for word in learnedWords where word.hasPrefix(lower) && word != lower { pool.add(word, score: 120) }

        let verdict = classify(typed: typed, lower: lower, folded: folded, startsSentence: startsSentence, completions: completions, pool: &pool)
        result.typedIsKnown = verdict.known
        if result.autocorrection == nil, Self.mayCorrect(typed) { result.autocorrection = verdict.correction.map(pool.cased) }

        result.candidates = pool.ranked(first: result.autocorrection, limit: limit)
        return result
    }

    // MARK: - Is it a word, and what should it be

    private struct Verdict {
        var known: Bool
        var correction: String?
    }

    private func classify(typed: String, lower: String, folded: [UInt8], startsSentence: Bool,
                          completions: Completions, pool: inout CandidatePool) -> Verdict {
        // Same letters, different surface: accents, apostrophes, capitals.
        var exact: Int?
        var rare: Int?
        var properCase: (word: String, frequency: Int)?
        var bestVariant: (word: String, frequency: Int)?
        for index in primary.indices(matchingFolded: folded) {
            let word = primary.word(at: index), frequency = primary.frequency(at: index)
            if word == lower || word == typed {
                if primary.isRare(at: index) { rare = max(rare ?? 0, frequency) } else { exact = max(exact ?? 0, frequency) }
            } else if word.lowercased() == lower {
                if frequency > (properCase?.frequency ?? -1) { properCase = (word, frequency) }
            } else if primary.isSuggestable(at: index) {
                if frequency > (bestVariant?.frequency ?? -1) { bestVariant = (word, frequency) }
                pool.add(word, score: Double(frequency) + 30)
            }
        }

        // An accent that was typed is never taken away, nor moved: only plain
        // letters gain one.
        let typedPlain = lower.unicodeScalars.allSatisfy { $0.isASCII || $0 == "ñ" }
        if let exact {
            // A word: it only gives way to a far commoner accented twin.
            if typedPlain, let bestVariant, bestVariant.frequency >= exact + tuning.accentGap, mayImpose(twin: bestVariant.word) {
                return Verdict(known: true, correction: bestVariant.word)
            }
            if typedPlain, let twin = enyeTwin(of: folded, pool: &pool), twin.frequency >= exact + tuning.enyeGap { return Verdict(known: true, correction: twin.word) }
            return Verdict(known: true, correction: nil)
        }
        if learnedWords.contains(lower) { return Verdict(known: true, correction: nil) }
        if folded.count >= 2, knownInSecondary(lower: lower, folded: folded) { return Verdict(known: true, correction: nil) }
        if let forced = primary.forcedCorrection(for: lower) {
            pool.add(forced, score: 400)
            return Verdict(known: false, correction: forced)
        }
        if let properCase, properCase.frequency >= tuning.nameFrequency || typed != lower {
            // A name: capitalised for whoever typed it all lowercase.
            pool.add(properCase.word, score: Double(properCase.frequency) + 40, keepCase: true)
            return Verdict(known: true, correction: typed == lower ? properCase.word : nil)
        }
        if isKnownWord?(typed) == true { return Verdict(known: true, correction: nil) }
        if let bestVariant {
            // Not a word without its accent ("tambien"): give it back. A rare
            // word ("acelero") keeps its letters unless the twin is a common
            // word far ahead of it ("numero" → "número").
            guard let rare else { return Verdict(known: false, correction: bestVariant.word) }
            if typedPlain, bestVariant.frequency >= tuning.nameFrequency, bestVariant.frequency >= rare + tuning.rareAccentGap,
               mayImpose(twin: bestVariant.word) {
                return Verdict(known: true, correction: bestVariant.word)
            }
        }

        // Not a common word. It may be a slip, a word left unfinished, a rare
        // word or a rare name ("Yeats" next to "years"): one reading applies
        // itself only when clearly ahead of the others.
        if let properCase { pool.add(properCase.word, score: Double(properCase.frequency) + 10, keepCase: true) }
        let typo = typoCorrection(folded: folded, pool: &pool)
        let known = rare != nil
        // A capital in the middle of a sentence was typed on purpose: a name
        // the keyboard has never seen. So was an accent on a real word.
        // Offer, never impose.
        if !startsSentence, typed != lower { return Verdict(known: known, correction: nil) }
        if known, !typedPlain { return Verdict(known: true, correction: nil) }
        let nameScore = properCase.map { Double($0.frequency) + 10 } ?? -.infinity
        let rareScore = rare.map { Double($0) + 10 } ?? -.infinity
        if let fix = typo.best, typo.automatic {
            // The smallest slips (a doubled letter) need half the lead; a
            // real word, however rare, gives way only to a far commoner one.
            let lead = fix.score - max(typo.runnerUp, completions.best?.score ?? -.infinity, nameScore, rareScore)
            let needed = known ? tuning.rareWordGap : (fix.cost <= 0.5 ? tuning.confidenceGap / 2 : tuning.confidenceGap)
            if lead >= needed, !known || fix.cost <= 0.8 { return Verdict(known: known, correction: fix.word) }
        }
        if known { return Verdict(known: true, correction: nil) }
        if let completion = completions.best, folded.count >= 3, completion.extra <= tuning.automaticCompletionLetters,
           completion.score - max(completions.runnerUp, typo.best?.score ?? -.infinity, nameScore) >= tuning.completionGap {
            return Verdict(known: false, correction: completion.word)
        }
        if let properCase, nameScore >= max(typo.best?.score ?? -.infinity, completions.best?.score ?? -.infinity) {
            return Verdict(known: false, correction: properCase.word)
        }
        return Verdict(known: false, correction: nil)
    }

    /// Spanish verbs differ by an accent on the last vowel and both forms are
    /// everyday words: "busco" (I look for) and "buscó" (he looked for). The
    /// word lists come from written text, where the past is commoner, so
    /// frequency would turn every "te ayudo" into "te ayudó". Those twins
    /// are offered and never imposed; the few plain forms hardly anyone
    /// means are listed in `Tuning.finalAccentTwins`.
    private func mayImpose(twin: String) -> Bool {
        let lower = twin.lowercased()
        guard let accent = lower.lastIndex(where: { "áéíóú".contains($0) }) else { return true }
        let endsOnAccent = !lower[lower.index(after: accent)...].contains(where: { "aeiouáéíóúü".contains($0) })
        return !endsOnAccent || tuning.finalAccentTwins.contains(lower)
    }

    /// The commonest word that differs only by ñ where n was typed ("ano" →
    /// "año"), offered always and imposed only when far commoner.
    private func enyeTwin(of folded: [UInt8], pool: inout CandidatePool) -> (word: String, frequency: Int)? {
        var best: (word: String, frequency: Int)?
        for position in folded.indices where folded[position] == UInt8(ascii: "n") {
            var twin = folded
            twin[position] = TextFolding.enye
            for index in primary.indices(matchingFolded: twin) where primary.isSuggestable(at: index) {
                let frequency = primary.frequency(at: index)
                pool.add(primary.word(at: index), score: Double(frequency) + 20)
                if frequency > (best?.frequency ?? -1) { best = (primary.word(at: index), frequency) }
            }
        }
        return best
    }

    /// A plain word of the other language ("the" on the Spanish keyboard);
    /// its names do not count ("Juan" is English too, and still gets its capital).
    private func knownInSecondary(lower: String, folded: [UInt8]) -> Bool {
        guard let secondary else { return false }
        return secondary.indices(matchingFolded: folded).contains {
            secondary.frequency(at: $0) >= tuning.secondaryKnownFrequency && secondary.word(at: $0) == lower
        }
    }

    /// Deliberate capitals inside a word (iPhone, McDonald) are the user's
    /// business; a word typed in capitals throughout is still just a word.
    private static func mayCorrect(_ typed: String) -> Bool {
        let rest = typed.dropFirst()
        guard rest.contains(where: \.isUppercase) else { return true }
        return !rest.contains(where: \.isLowercase) && typed.first?.isLowercase != true
    }

    // MARK: - Completions

    struct Completions {
        var best: (word: String, score: Double, extra: Int)?
        var runnerUp = -Double.infinity
    }

    @discardableResult
    private func addCompletions(folded: [UInt8], from lexicon: Lexicon, penalty: Double, to pool: inout CandidatePool) -> Completions {
        var result = Completions()
        let range = lexicon.range(withFoldedPrefix: folded)
        // One typed letter matches thousands of words: only the common ones matter.
        let floor = range.count > 4000 ? 110 : 0
        for index in range where lexicon.frequency(at: index) >= floor && lexicon.isSuggestable(at: index) {
            let extra = lexicon.folded(at: index).count - folded.count
            guard extra > 0 else { continue }
            let word = lexicon.word(at: index)
            let score = Double(lexicon.frequency(at: index)) - tuning.completionLetterCost * Double(extra) - penalty
            pool.add(word, score: score)
            if score > (result.best?.score ?? -.infinity) {
                if let best = result.best, best.word.lowercased() != word.lowercased() { result.runnerUp = best.score }
                result.best = (word, score, extra)
            } else if score > result.runnerUp, result.best?.word.lowercased() != word.lowercased() {
                result.runnerUp = score
            }
        }
        return result
    }

    // MARK: - Typos

    /// The largest typing error worth offering a fix for, by word length.
    static func maxEditCost(length: Int) -> Double {
        switch length {
        case ..<3: 0
        case 3: 0.85
        case 4...5: 1.0
        case 6...8: 1.6
        default: 2.0
        }
    }

    /// The largest typing error a space fixes by itself: short words have too
    /// many neighbours to guess more than a slip.
    static func maxAutomaticCost(length: Int) -> Double {
        switch length {
        case ..<5: 0.85
        case 5: 1.0
        case 6...8: 1.3
        default: 1.7
        }
    }

    struct TypoSearch {
        var best: (word: String, score: Double, cost: Double)?
        var runnerUp = -Double.infinity
        /// The best fix is small enough for a space to apply by itself.
        var automatic = false
    }

    /// Looks among the words that start on (or next to) the typed first letter
    /// for the ones a small slip away, adds them to the pool and reports the
    /// best one and how far behind the next is.
    private func typoCorrection(folded typed: [UInt8], pool: inout CandidatePool) -> TypoSearch {
        let maxCost = Self.maxEditCost(length: typed.count)
        guard maxCost > 0 else { return TypoSearch() }
        var firstLetters = Set(geometry.letters(near: geometry.center(of: typed[0]) ?? .init(x: 0, y: 0), radius: 1.2).map(\.letter))
        firstLetters.insert(TextFolding.letterIndex(typed[0]))
        // An extra or swapped first letter leaves the real one second.
        firstLetters.insert(TextFolding.letterIndex(typed[1]))

        var best: (word: String, score: Double, cost: Double)?
        var runnerUp = -Double.infinity
        for letter in firstLetters {
            for index in primary.range(forFirstLetter: letter) where primary.isSuggestable(at: index) {
                let candidate = primary.folded(at: index)
                // Cost 0 is the same letters with other accents: a twin, not
                // a typo, and twins have their own rules.
                guard abs(candidate.count - typed.count) <= 2,
                      let cost = editCost(typed: typed, candidate: candidate, limit: maxCost), cost > 0 else { continue }
                let word = primary.word(at: index)
                // Acronyms are never what a typo meant; names rarely are.
                guard let capitals = Self.capitalPenalty(word) else { continue }
                let score = Double(primary.frequency(at: index)) - tuning.editCost * cost - capitals
                pool.add(word, score: score)
                if score > (best?.score ?? -.infinity) {
                    if let best, best.word.lowercased() != word.lowercased() { runnerUp = max(runnerUp, best.score) }
                    best = (word, score, cost)
                } else if score > runnerUp, best?.word.lowercased() != word.lowercased() {
                    runnerUp = score
                }
            }
        }
        let automatic = (best?.score ?? 0) >= 10 && (best?.cost ?? 9) <= Self.maxAutomaticCost(length: typed.count)
        return TypoSearch(best: best, runnerUp: runnerUp, automatic: automatic)
    }

    private static func capitalPenalty(_ word: String) -> Double? {
        guard word.contains(where: \.isUppercase) else { return 0 }
        return word.dropFirst().contains(where: \.isUppercase) ? nil : 20
    }

    /// Weighted edit distance between what was typed and a word. Slips cost
    /// less than arbitrary errors: the key next door, a letter doubled or a
    /// double typed once, two letters swapped, letters still missing at the
    /// end. Errors on the first letter cost more: people get that one right.
    /// Nil when the distance exceeds `limit`.
    func editCost(typed: [UInt8], candidate: UnsafeBufferPointer<UInt8>, limit: Double) -> Double? {
        let rows = typed.count, columns = candidate.count
        guard rows > 0, columns > 0, rows < 32, columns < 32 else { return nil }
        return withUnsafeTemporaryAllocation(of: Double.self, capacity: 3 * (columns + 1)) { buffer -> Double? in
            // Three rolling rows: two back (for swaps), previous, current.
            var twoBack = 0, previous = columns + 1, current = 2 * (columns + 1)
            buffer[previous] = 0
            for column in 1...columns {
                buffer[previous + column] = buffer[previous + column - 1] + missingCost(candidate, at: column - 1, typedLength: rows, atEnd: false)
            }
            var previousBest = 0.0
            for row in 1...rows {
                let letter = typed[row - 1]
                let extra = extraCost(typed, at: row - 1)
                buffer[current] = buffer[previous] + extra
                var rowBest = buffer[current]
                for column in 1...columns {
                    let other = candidate[column - 1]
                    var cost = buffer[previous + column - 1] + (letter == other ? 0 : substitutionCost(letter, other, first: row == 1 && column == 1))
                    cost = min(cost, buffer[previous + column] + extra)
                    cost = min(cost, buffer[current + column - 1] + missingCost(candidate, at: column - 1, typedLength: rows, atEnd: row == rows))
                    if row > 1, column > 1, letter == candidate[column - 2], typed[row - 2] == other, letter != other {
                        cost = min(cost, buffer[twoBack + column - 2] + (row == 2 && column == 2 ? 0.8 : 0.6))
                    }
                    buffer[current + column] = cost
                    rowBest = min(rowBest, cost)
                }
                // A swap reaches back two rows, so one bad row is not the end.
                if rowBest > limit, previousBest > limit { return nil }
                previousBest = rowBest
                (twoBack, previous, current) = (previous, current, twoBack)
            }
            let total = buffer[previous + columns]
            return total <= limit ? total : nil
        }
    }

    private func substitutionCost(_ typed: UInt8, _ intended: UInt8, first: Bool) -> Double {
        // n for ñ is how Spanish gets typed in a hurry, or on a layout without ñ.
        if typed == UInt8(ascii: "n"), intended == TextFolding.enye { return 0.3 }
        let neighbours = geometry.distance(between: typed, and: intended) <= 1.2
        if first { return neighbours ? 0.8 : 1.4 }
        return neighbours ? 0.55 : 1.2
    }

    /// A letter typed that the word does not have: cheap when it repeats the
    /// one before (a double tap) or sits next to a neighbour in the word (two
    /// keys under one finger).
    private func extraCost(_ typed: [UInt8], at index: Int) -> Double {
        guard index > 0 else { return 1.2 }
        if typed[index] == typed[index - 1] { return 0.45 }
        let nearPrevious = geometry.distance(between: typed[index], and: typed[index - 1]) <= 1.2
        let nearNext = index + 1 < typed.count && geometry.distance(between: typed[index], and: typed[index + 1]) <= 1.2
        return nearPrevious || nearNext ? 0.7 : 1.3
    }

    /// A letter of the word that was not typed: cheap for the second of a
    /// double ("adress") and for letters still to come at the end.
    private func missingCost(_ candidate: UnsafeBufferPointer<UInt8>, at index: Int, typedLength: Int, atEnd: Bool) -> Double {
        guard index > 0 else { return 1.2 }
        if candidate[index] == candidate[index - 1] { return 0.45 }
        return atEnd && typedLength >= 3 ? 0.5 : 0.8
    }
}

/// Candidate words with their best score, deduplicated without regard to
/// case, and dressed in the capitals of what was typed.
private struct CandidatePool {
    let typed: String
    private let typedLower: String
    private var entries: [String: (word: String, score: Double, keepCase: Bool)] = [:]

    init(typed: String) {
        self.typed = typed
        typedLower = typed.lowercased()
    }

    mutating func add(_ word: String, score: Double, keepCase: Bool = false) {
        let key = word.lowercased()
        if let existing = entries[key], existing.score >= score { return }
        entries[key] = (word, score, keepCase)
    }

    func ranked(first: String?, limit: Int) -> [String] {
        var result: [String] = []
        if let first { result.append(first) }
        for entry in entries.values.sorted(by: { ($0.score, $1.word) > ($1.score, $0.word) }) {
            let word = entry.keepCase ? entry.word : cased(entry.word)
            if word == typed || result.contains(word) { continue }
            result.append(word)
            if result.count >= limit { break }
        }
        return Array(result.prefix(limit))
    }

    /// "Hel" → "Hello", "HEL" → "HELLO"; words with their own capitals
    /// (iPhone, WhatsApp) keep them.
    func cased(_ word: String) -> String {
        if typed.count > 1, typed == typed.uppercased(), typed != typedLower { return word.uppercased() }
        guard let first = typed.first, first.isUppercase, word == word.lowercased() else { return word }
        return word.prefix(1).uppercased() + word.dropFirst()
    }
}
