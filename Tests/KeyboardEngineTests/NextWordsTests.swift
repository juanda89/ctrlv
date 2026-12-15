import XCTest
@testable import KeyboardEngine

final class NextWordsTests: XCTestCase {
    func test_predictions_followTheLastWord() {
        XCTAssertEqual(NextWords.predictions(after: "", language: .english), ["I", "The", "I'm"])
        XCTAssertEqual(NextWords.predictions(after: "Thank ", language: .english), ["you"])
        XCTAssertEqual(NextWords.predictions(after: "I don’t ", language: .english), ["know", "have", "want"])
        XCTAssertEqual(NextWords.predictions(after: "See you. ", language: .english), ["I", "The", "I'm"], "a new sentence starts over")
        XCTAssertEqual(NextWords.predictions(after: "Muchas ", language: .spanish), ["gracias"])
        XCTAssertEqual(NextWords.predictions(after: "Hola, ", language: .spanish), ["cómo", "buenos", "qué"])
        XCTAssertEqual(NextWords.predictions(after: "the zebra ", language: .english), [], "nothing to say beats a bad guess")
    }

    /// Every word offered must be one the keyboard itself considers a word.
    func test_predictions_areAllRealWords() {
        for (language, lexicon) in [(NextWords.Language.english, TestLexicons.english), (.spanish, TestLexicons.spanish)] {
            for previous in ["", "i ", "you ", "the ", "hola ", "que ", "de ", "no ", "gracias ", "how ", "muy ", "está "] {
                for word in NextWords.predictions(after: previous, language: language) {
                    XCTAssertTrue(lexicon.contains(word: word) || lexicon.contains(word: word.lowercased()), "\(word) after '\(previous)'")
                }
            }
        }
    }
}
