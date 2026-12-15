import XCTest
@testable import KeyboardEngine

final class SuggestionEngineTests: XCTestCase {
    private let english = SuggestionEngine(primary: TestLexicons.english, secondary: TestLexicons.spanish, geometry: .standard(spanish: false))
    private let spanish = SuggestionEngine(primary: TestLexicons.spanish, secondary: TestLexicons.english, geometry: .standard(spanish: true))

    // MARK: - What a space does

    func test_autocorrection_restoresAccentsAndApostrophes() {
        XCTAssertEqual(spanish.suggestions(for: "tambien").autocorrection, "también")
        XCTAssertEqual(spanish.suggestions(for: "cancion").autocorrection, "canción")
        XCTAssertEqual(spanish.suggestions(for: "Tambien").autocorrection, "También")
        XCTAssertEqual(spanish.suggestions(for: "TAMBIEN").autocorrection, "TAMBIÉN")
        XCTAssertEqual(spanish.suggestions(for: "manana").autocorrection, "mañana")
        XCTAssertEqual(english.suggestions(for: "dont").autocorrection, "don't")
        XCTAssertEqual(english.suggestions(for: "im").autocorrection, "I'm")
        XCTAssertEqual(english.suggestions(for: "i").autocorrection, "I")
        XCTAssertEqual(english.suggestions(for: "cant").autocorrection, "can't")
    }

    func test_autocorrection_leavesRealWordsAlone() {
        for word in ["esta", "si", "el", "tu", "que", "como", "hola", "perro", "año", "Hola", "serie"] {
            XCTAssertNil(spanish.suggestions(for: word).autocorrection, word)
            XCTAssertTrue(spanish.suggestions(for: word).typedIsKnown, word)
        }
        for word in ["its", "were", "well", "hell", "the", "nut", "Hello", "HELLO", "form", "from"] {
            XCTAssertNil(english.suggestions(for: word).autocorrection, word)
        }
        // The accented twin is offered, not imposed.
        XCTAssertEqual(spanish.suggestions(for: "esta").candidates.first, "está")
        XCTAssertEqual(spanish.suggestions(for: "mas").autocorrection, "más", "far commoner twin")
        XCTAssertEqual(spanish.suggestions(for: "ano").autocorrection, "año")
        XCTAssertNil(spanish.suggestions(for: "campana").autocorrection, "a bell is not a campaign")
        XCTAssertTrue(spanish.suggestions(for: "campana").candidates.contains("campaña"))
    }

    func test_autocorrection_capitalisesNames_keepsDeliberateCapitals() {
        XCTAssertEqual(spanish.suggestions(for: "juan").autocorrection, "Juan")
        XCTAssertEqual(english.suggestions(for: "whatsapp").autocorrection, "WhatsApp")
        XCTAssertNil(english.suggestions(for: "iPhone").autocorrection)
        XCTAssertNil(english.suggestions(for: "McFly").autocorrection)
    }

    func test_autocorrection_fixesTypos() {
        XCTAssertEqual(english.suggestions(for: "teh").autocorrection, "the")
        XCTAssertEqual(english.suggestions(for: "becuase").autocorrection, "because")
        XCTAssertEqual(english.suggestions(for: "tomorow").autocorrection, "tomorrow")
        XCTAssertEqual(english.suggestions(for: "helllo").autocorrection, "hello")
        XCTAssertEqual(english.suggestions(for: "thamks").autocorrection, "thanks")
        XCTAssertEqual(english.suggestions(for: "recieve").autocorrection, "receive")
        XCTAssertEqual(english.suggestions(for: "wich").autocorrection, "which")
        XCTAssertEqual(english.suggestions(for: "definately").autocorrection, "definitely")
        XCTAssertEqual(spanish.suggestions(for: "grscias").autocorrection, "gracias")
        XCTAssertEqual(spanish.suggestions(for: "qeu").autocorrection, "que")
        XCTAssertEqual(spanish.suggestions(for: "reunon").autocorrection, "reunión")
    }

    func test_autocorrection_respectsTheOtherLanguage_andTheUser() {
        // Spanish keyboard, English words: not Spanish typos.
        for word in ["the", "what", "meeting", "hello", "thanks"] {
            XCTAssertNil(spanish.suggestions(for: word).autocorrection, word)
        }
        for word in ["que", "hola", "gracias", "pero"] {
            XCTAssertNil(english.suggestions(for: word).autocorrection, word)
        }
        let engine = SuggestionEngine(primary: TestLexicons.english, geometry: .standard(spanish: false))
        XCTAssertNotNil(engine.suggestions(for: "zorgblat").candidates)
        engine.learnedWords = ["vizcaya"]
        XCTAssertNil(engine.suggestions(for: "vizcaya").autocorrection)
        XCTAssertTrue(engine.suggestions(for: "viz").candidates.contains("vizcaya"))
        engine.isKnownWord = { $0 == "teh" }
        XCTAssertNil(engine.suggestions(for: "teh").autocorrection, "the system dictionary vouches for it")
        engine.shortcuts = ["omw": "On my way!"]
        XCTAssertEqual(engine.suggestions(for: "omw").autocorrection, "On my way!")
    }

    func test_rareWords_standUnlessACommonWordIsOneSlipAway() {
        // Words too rare to offer are still words.
        for word in ["arthroscope", "sideburns", "timonera", "admisibles"] {
            let engine = TestLexicons.spanish.contains(word: word) ? spanish : english
            XCTAssertNil(engine.suggestions(for: word).autocorrection, word)
            XCTAssertTrue(engine.suggestions(for: word).typedIsKnown, word)
        }
        XCTAssertFalse(english.suggestions(for: "arthrosco", limit: 8).candidates.contains("arthroscope"), "known, never offered")
        XCTAssertNil(english.suggestions(for: "aglow").autocorrection, "not a slip away from anything")
        // Spanish verb forms differ by an accent and both are meant: "acelero"
        // (I speed up) is not "aceleró" (it sped up), and a typed accent stays.
        for word in ["acelero", "acerqué", "afirmé", "abdico", "él", "sí", "está", "busco", "ayudo", "compro", "acepto", "hablo", "mamó", "cobré"] {
            XCTAssertNil(spanish.suggestions(for: word).autocorrection, word)
        }
        // Unless the plain form is hardly ever meant.
        XCTAssertEqual(spanish.suggestions(for: "numero").autocorrection, "número")
        XCTAssertEqual(spanish.suggestions(for: "tenia").autocorrection, "tenía")
        XCTAssertEqual(spanish.suggestions(for: "articulo").autocorrection, "artículo")
        XCTAssertEqual(spanish.suggestions(for: "busco").candidates.first, "buscó", "the twin is still one tap away")
        // A capital mid-sentence is a name the keyboard has not met.
        XCTAssertNil(english.suggestions(for: "Thamks", startsSentence: false).autocorrection)
        XCTAssertEqual(english.suggestions(for: "Thamks", startsSentence: true).autocorrection, "Thanks")
        XCTAssertEqual(spanish.suggestions(for: "Tambien", startsSentence: false).autocorrection, "También", "an accent still comes back")
    }

    func test_suggestions_neverOfferBlockedWords_orTheTypedWord() {
        for prefix in ["mierd", "put", "fuc", "shi"] {
            let offered = spanish.suggestions(for: prefix, limit: 8).candidates + english.suggestions(for: prefix, limit: 8).candidates
            for word in offered {
                let lexicon = TestLexicons.spanish.contains(word: word.lowercased()) ? TestLexicons.spanish : TestLexicons.english
                let indices = lexicon.indices(matchingFolded: TextFolding.fold(word)!)
                XCTAssertFalse(indices.contains { lexicon.word(at: $0) == word.lowercased() && !lexicon.isSuggestable(at: $0) }, word)
            }
        }
        XCTAssertNil(spanish.suggestions(for: "mierda").autocorrection, "typed on purpose, left alone")
        XCTAssertFalse(english.suggestions(for: "hello").candidates.contains("hello"))
    }

    // MARK: - Completions

    func test_completions_offerTheCommonestContinuations() {
        XCTAssertEqual(english.suggestions(for: "tomor").candidates.first, "tomorrow")
        XCTAssertTrue(english.suggestions(for: "th").candidates.contains("the"))
        XCTAssertEqual(english.suggestions(for: "Tomor").candidates.first, "Tomorrow")
        XCTAssertEqual(spanish.suggestions(for: "grac").candidates.first, "gracias")
        XCTAssertEqual(spanish.suggestions(for: "grac").autocorrection, "gracias", "a space finishes a word that can only be one")
        XCTAssertNil(spanish.suggestions(for: "cas").autocorrection, "casa, caso, casi: too close to call")
        XCTAssertNil(english.suggestions(for: "admin").autocorrection ?? spanish.suggestions(for: "admin").autocorrection)
        XCTAssertEqual(spanish.suggestions(for: "cancio").candidates.first, "canción")
        XCTAssertTrue(spanish.suggestions(for: "wha", limit: 5).candidates.contains("what"), "the other language completes too")
        XCTAssertEqual(english.suggestions(for: "MP3"), .none)
    }

    // MARK: - Benchmarks

    /// Typos of the commonest words: how many come back right, how many
    /// turn into another word (the failure people remember).
    func test_typoBenchmark_english() {
        let result = measureTypos(engine: SuggestionEngine(primary: TestLexicons.english, geometry: .standard(spanish: false)),
                                  lexicon: TestLexicons.english, spanish: false, seed: 3)
        print("typos en:", result)
        XCTAssertGreaterThanOrEqual(result.fixed, 0.80)
        XCTAssertLessThanOrEqual(result.wrong, 0.06)
    }

    func test_typoBenchmark_spanish() {
        let result = measureTypos(engine: SuggestionEngine(primary: TestLexicons.spanish, geometry: .standard(spanish: true)),
                                  lexicon: TestLexicons.spanish, spanish: true, seed: 5)
        print("typos es:", result)
        XCTAssertGreaterThanOrEqual(result.fixed, 0.80)
        XCTAssertLessThanOrEqual(result.wrong, 0.06)
    }

    /// No common word, typed right, may be changed (twins with accents aside).
    func test_commonWords_typedRight_areNeverChanged() {
        for (engine, lexicon, name) in [(english, TestLexicons.english, "en"), (spanish, TestLexicons.spanish, "es")] {
            var changed: [String] = []
            let words = SwipeDecoderTests.commonSwipeWords(lexicon, count: Benchmark.samples(4000))
            for word in words {
                if let correction = engine.suggestions(for: word).autocorrection, TextFolding.fold(correction) != TextFolding.fold(word) {
                    changed.append("\(word)→\(correction)")
                }
            }
            XCTAssertTrue(changed.isEmpty, "\(name): \(changed.prefix(20))")
        }
    }

    struct TypoAccuracy: CustomStringConvertible {
        var fixed = 0.0, wrong = 0.0, left = 0.0, samples = 0, millisecondsPerWord = 0.0
        var byKind: [String: (fixed: Int, total: Int)] = [:]
        var failures: [String] = []
        var description: String {
            let kinds = byKind.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value.fixed)/\($0.value.total)" }.joined(separator: ", ")
            return String(format: "fixed %.1f%% wrong %.1f%% left %.1f%% over %d typos (%@), %.2f ms each; e.g. %@",
                          fixed * 100, wrong * 100, left * 100, samples, kinds, millisecondsPerWord, failures.prefix(20).joined(separator: " "))
        }
    }

    private func measureTypos(engine: SuggestionEngine, lexicon: Lexicon, spanish: Bool, seed: UInt64) -> TypoAccuracy {
        let geometry = KeyboardGeometry.standard(spanish: spanish)
        var generator = SeededGenerator(seed: seed)
        var result = TypoAccuracy()
        let words = SwipeDecoderTests.commonSwipeWords(lexicon, count: Benchmark.samples(3000)).filter { $0.count >= 4 && $0 == $0.lowercased() }
        let started = Date()
        for word in words {
            let kind = ["neighbour", "swap", "dropped", "doubled", "plain"][Int.random(in: 0..<5, using: &generator)]
            guard let typo = Self.typo(of: word, kind: kind, geometry: geometry, using: &generator), typo != word,
                  !lexicon.contains(word: typo) else { continue }
            let correction = engine.suggestions(for: typo).autocorrection
            result.samples += 1
            var entry = result.byKind[kind] ?? (0, 0)
            entry.total += 1
            if correction == word {
                result.fixed += 1
                entry.fixed += 1
            } else if correction == nil {
                result.left += 1
                result.failures.append("\(typo)→∅(\(word))")
            } else {
                result.wrong += 1
                result.failures.append("\(typo)→\(correction!)(\(word))")
            }
            result.byKind[kind] = entry
        }
        result.millisecondsPerWord = Date().timeIntervalSince(started) * 1000 / Double(max(result.samples, 1))
        let total = Double(max(result.samples, 1))
        result.fixed /= total; result.wrong /= total; result.left /= total
        return result
    }

    /// One slip of the kinds fingers make: the key next door, two letters
    /// swapped, one dropped, one doubled, or the accents left out ("plain").
    private static func typo(of word: String, kind: String, geometry: KeyboardGeometry, using generator: inout SeededGenerator) -> String? {
        var letters = Array(word)
        let position = Int.random(in: 1..<letters.count, using: &generator)
        switch kind {
        case "neighbour":
            guard let folded = TextFolding.fold(String(letters[position])), folded.count == 1, let center = geometry.center(of: folded[0]) else { return nil }
            let near = geometry.letters(near: center, radius: 1.15).filter { $0.distance > 0.1 }
            guard let pick = near.randomElement(using: &generator) else { return nil }
            letters[position] = pick.letter == 26 ? "ñ" : Character(UnicodeScalar(UInt8(pick.letter + 0x61)))
        case "swap":
            guard position + 1 < letters.count, letters[position] != letters[position + 1] else { return nil }
            letters.swapAt(position, position + 1)
        case "dropped":
            letters.remove(at: position)
        case "doubled":
            letters.insert(letters[position], at: position)
        default:
            let plain = String(TextFolding.fold(word)!.map { $0 == TextFolding.enye ? "ñ" : Character(UnicodeScalar($0)) })
            return plain == word ? nil : plain
        }
        return String(letters)
    }
}
