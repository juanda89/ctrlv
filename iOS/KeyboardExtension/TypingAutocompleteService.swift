import Foundation
import KeyboardEngine
import KeyboardKit

/// Feeds KeyboardKit's suggestion bar from `TypingBrain`. KeyboardKit calls
/// it after every change with the text before the cursor.
///
/// The bar reads like the system's: the word as typed in quotes when a space
/// would change it (or when the keyboard does not know it), the word a space
/// will apply highlighted, then the next best.
final class TypingAutocompleteService: AutocompleteService {
    var locale: Locale = .current
    private let brain: TypingBrain
    /// Requests are answered on background tasks that may finish out of
    /// order; only the answer to the newest one reaches the bar.
    private let lock = NSLock()
    private var newestRequest = 0

    init(brain: TypingBrain) {
        self.brain = brain
    }

    func autocomplete(_ text: String) async throws -> Autocomplete.ServiceResult {
        let request = lock.withLock { () -> Int in
            newestRequest += 1
            return newestRequest
        }
        let suggestions = suggestions(for: text)
        return .init(inputText: text, suggestions: suggestions, isOutdated: lock.withLock { request != newestRequest })
    }

    private func suggestions(for text: String) -> [Autocomplete.Suggestion] {
        let typed = text.wordFragmentAtEnd
        guard !typed.isEmpty else {
            // Between words: what usually comes next. Only after a space (or
            // at the very start), never glued to punctuation.
            let ready = text.isEmpty || text.last?.isWhitespace == true
            return (ready ? brain.predictions(after: text) : []).map { Autocomplete.Suggestion(text: $0) }
        }
        return Self.bar(for: typed, brain.suggestions(for: typed, context: text))
    }

    /// Three slots at most.
    static func bar(for typed: String, _ result: TypingSuggestions) -> [Autocomplete.Suggestion] {
        var bar: [Autocomplete.Suggestion] = []
        var others = result.candidates
        if let correction = result.autocorrection {
            bar.append(.init(text: typed, type: .unknown))
            bar.append(.init(text: correction, type: .autocorrect))
            others.removeAll { $0 == correction }
        } else if !result.typedIsKnown {
            bar.append(.init(text: typed, type: .unknown))
        }
        bar += others.map { Autocomplete.Suggestion(text: $0) }
        return Array(bar.prefix(3))
    }

    // Learning goes through `TypingBrain` (the action handler knows when a
    // word was insisted on); KeyboardKit's own hooks stay unused.
    var canIgnoreWords: Bool { false }
    var canLearnWords: Bool { false }
    var ignoredWords: [String] { [] }
    var learnedWords: [String] { [] }
    func hasIgnoredWord(_ word: String) -> Bool { false }
    func hasLearnedWord(_ word: String) -> Bool { false }
    func ignoreWord(_ word: String) {}
    func learnWord(_ word: String) {}
    func removeIgnoredWord(_ word: String) {}
    func unlearnWord(_ word: String) {}
}
