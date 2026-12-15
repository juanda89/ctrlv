import Foundation

/// Which of two languages a sentence is being written in, judged by its
/// words: "the" and "what" are only English, "que" and "pero" only Spanish,
/// "no" and "me" say nothing. People who translate switch language mid
/// conversation; the keyboard follows instead of asking.
public enum SentenceLanguage {
    /// Positive when the words favour `first`, negative for `second`; under 1
    /// either way is no evidence. Only the last few words count: the sentence
    /// being written, not the whole message.
    public static func evidence(in words: [String], first: Lexicon, second: Lexicon) -> Double {
        var total = 0.0
        for word in words.suffix(6) {
            guard let folded = TextFolding.fold(word) else { continue }
            let inFirst = frequency(of: folded, in: first), inSecond = frequency(of: folded, in: second)
            switch (inFirst >= wordFloor, inSecond >= wordFloor) {
            case (true, false): total += 1
            case (false, true): total -= 1
            case (true, true): total += max(-0.5, min(0.5, Double(inFirst - inSecond) / 80))
            case (false, false): break
            }
        }
        return total
    }

    /// The words of the sentence the cursor is in, oldest first, without the
    /// word being typed.
    public static func sentenceWords(before context: String) -> [String] {
        let sentence = context.split(omittingEmptySubsequences: false, whereSeparator: { ".!?¡¿\n".contains($0) }).last ?? ""
        var words = sentence.split(whereSeparator: { !$0.isLetter && $0 != "'" && $0 != "’" }).map(String.init)
        if let last = sentence.last, last.isLetter || last == "'" || last == "’" { words.removeLast() }
        return words
    }

    /// Under this frequency a match is likelier a rare homograph than a sign.
    private static let wordFloor = 80

    private static func frequency(of folded: [UInt8], in lexicon: Lexicon) -> Int {
        lexicon.indices(matchingFolded: folded).map { lexicon.frequency(at: $0) }.max() ?? 0
    }
}
