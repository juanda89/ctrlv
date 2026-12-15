import XCTest
@testable import KeyboardEngine

final class SwipeDecoderTests: XCTestCase {
    func test_decode_readsCleanSwipes() {
        let geometry = KeyboardGeometry.standard(spanish: false)
        let decoder = SwipeDecoder(lexicon: TestLexicons.english, geometry: geometry)
        var generator = SeededGenerator(seed: 1)
        let clean = SwipeSimulator(aim: 0.05, smoothing: 0.4, tremble: 0.01)
        for word in ["hello", "world", "keyboard", "the", "because", "tomorrow", "people", "it"] {
            let path = clean.path(for: word, on: geometry, using: &generator)!
            XCTAssertEqual(decoder.decode(path).first?.word, word)
        }
    }

    func test_decode_ignoresATapThatSlid() {
        let geometry = KeyboardGeometry.standard(spanish: false)
        let decoder = SwipeDecoder(lexicon: TestLexicons.english, geometry: geometry)
        let start = geometry.center(of: UInt8(ascii: "g"))!
        XCTAssertTrue(decoder.decode([start, .init(x: start.x + 6, y: start.y + 3)]).isEmpty)
    }

    /// The measure of the feature: careless swipes over the commonest words.
    func test_decode_accuracy_english() {
        let result = measure(TestLexicons.english, spanish: false, words: Benchmark.samples(1500), seed: 7)
        print("swipe en:", result)
        XCTAssertGreaterThanOrEqual(result.top1, 0.85)
        XCTAssertGreaterThanOrEqual(result.top3, 0.95)
    }

    func test_decode_accuracy_spanish() {
        let result = measure(TestLexicons.spanish, spanish: true, words: Benchmark.samples(1500), seed: 11)
        print("swipe es:", result)
        XCTAssertGreaterThanOrEqual(result.top1, 0.85)
        XCTAssertGreaterThanOrEqual(result.top3, 0.95)
    }

    // MARK: - Benchmark

    struct Accuracy: CustomStringConvertible {
        var top1 = 0.0, top3 = 0.0, samples = 0, millisecondsPerSwipe = 0.0
        var misses: [String] = []
        var description: String {
            String(format: "top1 %.1f%% top3 %.1f%% over %d swipes, %.1f ms each; misses: %@",
                   top1 * 100, top3 * 100, samples, millisecondsPerSwipe, misses.prefix(25).joined(separator: " "))
        }
    }

    /// Swipes the commonest words that own their path (of "to"/"too" only
    /// "to" can ever be first: they are the same path) and counts hits. A hit
    /// is the same letters: esta/está share a path and both are offered.
    private func measure(_ lexicon: Lexicon, spanish: Bool, words count: Int, seed: UInt64) -> Accuracy {
        let geometry = KeyboardGeometry.standard(spanish: spanish)
        let decoder = SwipeDecoder(lexicon: lexicon, geometry: geometry)
        let simulator = SwipeSimulator()
        var generator = SeededGenerator(seed: seed)
        var result = Accuracy()
        let started = Date()
        for word in Self.commonSwipeWords(lexicon, count: count) {
            guard let path = simulator.path(for: word, on: geometry, using: &generator) else { continue }
            let decoded = decoder.decode(path, limit: 3).map { TextFolding.fold($0.word)! }
            let target = TextFolding.fold(word)!
            result.samples += 1
            if decoded.first == target { result.top1 += 1 } else { result.misses.append("\(word)→\(decoder.decode(path, limit: 1).first?.word ?? "∅")") }
            if decoded.contains(target) { result.top3 += 1 }
        }
        result.millisecondsPerSwipe = Date().timeIntervalSince(started) * 1000 / Double(max(result.samples, 1))
        result.top1 /= Double(result.samples)
        result.top3 /= Double(result.samples)
        return result
    }

    /// The `count` most frequent suggestable words of two letters or more,
    /// one per distinct key path (the most frequent of each).
    static func commonSwipeWords(_ lexicon: Lexicon, count: Int) -> [String] {
        var best: [[UInt8]: (word: String, frequency: Int)] = [:]
        for index in 0..<lexicon.count where lexicon.isSuggestable(at: index) {
            var keys: [UInt8] = []
            for letter in lexicon.folded(at: index) where letter != keys.last { keys.append(letter) }
            guard keys.count >= 2 else { continue }
            let frequency = lexicon.frequency(at: index)
            if frequency > (best[keys]?.frequency ?? -1) { best[keys] = (lexicon.word(at: index), frequency) }
        }
        return best.values.sorted { ($0.frequency, $1.word) > ($1.frequency, $0.word) }.prefix(count).map(\.word)
    }
}
