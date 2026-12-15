import XCTest
@testable import KeyboardEngine

final class LexiconTests: XCTestCase {
    func test_fold_dropsAccentsAndApostrophes_keepsEnye() {
        XCTAssertEqual(TextFolding.fold("Canción").map(TextFolding.string), "cancion")
        XCTAssertEqual(TextFolding.fold("don’t").map(TextFolding.string), "dont")
        XCTAssertEqual(TextFolding.fold("AÑO").map(TextFolding.string), "año")
        XCTAssertNotEqual(TextFolding.fold("año"), TextFolding.fold("ano"))
        XCTAssertEqual(TextFolding.fold("pingüino").map(TextFolding.string), "pinguino")
        XCTAssertEqual(TextFolding.fold("e\u{301}l"), TextFolding.fold("él"), "decomposed accents fold the same")
        XCTAssertNil(TextFolding.fold("MP3"))
        XCTAssertNil(TextFolding.fold("'"))
    }

    func test_lexicon_findsWordsByFoldedForm() {
        let spanish = TestLexicons.spanish
        let matches = spanish.indices(matchingFolded: TextFolding.fold("esta")!).map { spanish.word(at: $0) }
        XCTAssertTrue(matches.contains("esta") && matches.contains("está"), "\(matches)")
        XCTAssertTrue(spanish.contains(word: "canción"))
        XCTAssertFalse(spanish.contains(word: "cancion"), "only the accented form is a word")
        XCTAssertTrue(spanish.contains(word: "año"))
        XCTAssertTrue(TestLexicons.english.contains(word: "don't"))
        XCTAssertFalse(TestLexicons.english.contains(word: "dont"))
    }

    func test_lexicon_prefixRange_isSortedAndComplete() {
        let english = TestLexicons.english
        let range = english.range(withFoldedPrefix: TextFolding.fold("hel")!)
        let words = range.map { english.word(at: $0) }
        XCTAssertTrue(words.contains("hello") && words.contains("help") && words.contains("he'll"), "\(words.prefix(20))")
        XCTAssertTrue(words.allSatisfy { TextFolding.fold($0)!.starts(with: TextFolding.fold("hel")!) })
        XCTAssertEqual(english.range(withFoldedPrefix: TextFolding.fold("zzzzzz")!).count, 0)
        // Every word is inside the range of its own first letter.
        XCTAssertEqual((0..<TextFolding.alphabetSize).map { english.range(forFirstLetter: $0).count }.reduce(0, +), english.count)
    }

    func test_lexicon_forcedCorrections_andBlockedWords() {
        let english = TestLexicons.english
        XCTAssertEqual(english.forcedCorrection(for: "alot"), "a lot")
        XCTAssertEqual(english.forcedCorrection(for: "Im"), "I'm")
        XCTAssertEqual(english.forcedCorrection(for: "i"), "I")
        XCTAssertNil(english.forcedCorrection(for: "nut"), "real words next to a commoner one are left alone")
        let spanish = TestLexicons.spanish
        let blocked = spanish.indices(matchingFolded: TextFolding.fold("mierda")!)
        XCTAssertFalse(blocked.isEmpty)
        XCTAssertTrue(blocked.allSatisfy { !spanish.isSuggestable(at: $0) })
        XCTAssertTrue(spanish.indices(matchingFolded: TextFolding.fold("serie")!).contains { spanish.isSuggestable(at: $0) })
    }

    func test_lexicon_rejectsMalformedData() {
        XCTAssertThrowsError(try Lexicon(data: Data([1, 2, 3])))
        XCTAssertThrowsError(try Lexicon(data: Data(repeating: 0, count: 64)))
    }
}
