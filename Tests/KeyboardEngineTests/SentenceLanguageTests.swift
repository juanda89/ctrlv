import XCTest
@testable import KeyboardEngine

final class SentenceLanguageTests: XCTestCase {
    private func evidence(_ text: String) -> Double {
        SentenceLanguage.evidence(in: SentenceLanguage.sentenceWords(before: text), first: TestLexicons.english, second: TestLexicons.spanish)
    }

    func test_evidence_followsTheSentence() {
        XCTAssertGreaterThanOrEqual(evidence("how are you doing "), 1)
        XCTAssertGreaterThanOrEqual(evidence("I'll send the report "), 1)
        XCTAssertLessThanOrEqual(evidence("hola como estas "), -1)
        XCTAssertLessThanOrEqual(evidence("te mando el reporte mañana "), -1)
        XCTAssertLessThan(abs(evidence("no ")), 1, "one shared word is no evidence")
        XCTAssertLessThan(abs(evidence("")), 1)
        // Only the sentence being written counts.
        XCTAssertLessThanOrEqual(evidence("See you tomorrow. Gracias por todo, nos vemos "), -1)
    }

    func test_sentenceWords_leaveOutTheWordBeingTyped() {
        XCTAssertEqual(SentenceLanguage.sentenceWords(before: "Hola. Como est"), ["Como"])
        XCTAssertEqual(SentenceLanguage.sentenceWords(before: "I don't know "), ["I", "don't", "know"])
        XCTAssertEqual(SentenceLanguage.sentenceWords(before: ""), [])
    }
}
