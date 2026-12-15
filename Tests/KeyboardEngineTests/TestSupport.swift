import Foundation
import XCTest
@testable import KeyboardEngine

/// The real word lists the keyboard ships (iOS/Resources/Keyboard), loaded
/// from the repository: these tests measure the product, not a toy list.
enum TestLexicons {
    static let english = load("en")
    static let spanish = load("es")

    private static func load(_ language: String) -> Lexicon {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let url = root.appendingPathComponent("iOS/Resources/Keyboard/lexicon-\(language).bin")
        do { return try Lexicon(contentsOf: url) } catch { fatalError("Run scripts/keyboard-lexicon/build.py first: \(error)") }
    }
}

/// How many samples the accuracy benchmarks take. Unoptimised code runs them
/// some thirty times slower, so a plain `swift test` takes a quarter; the
/// numbers quoted in the docs come from `swift test -c release`.
enum Benchmark {
    #if DEBUG
    static let scale = 0.25
    #else
    static let scale = 1.0
    #endif

    static func samples(_ count: Int) -> Int { Int(Double(count) * scale) }
}

/// Deterministic randomness: a failing benchmark must fail the same way twice.
struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    mutating func gaussian() -> Double {
        let u1 = Double.random(in: Double.leastNonzeroMagnitude..<1, using: &self)
        let u2 = Double.random(in: 0..<1, using: &self)
        return (-2 * log(u1)).squareRoot() * cos(2 * .pi * u2)
    }
}

/// A finger sliding over a word: it aims at each letter and misses a little,
/// rounds the corners instead of stopping on every key, and trembles.
struct SwipeSimulator {
    /// How far the finger lands from each key centre (standard deviation, in
    /// key widths). 0.22 is a careless but honest swipe: a key is 1 wide.
    var aim = 0.22
    /// How much of a key width the corners are rounded over.
    var smoothing = 0.7
    var tremble = 0.03

    func path(for word: String, on geometry: KeyboardGeometry, using generator: inout SeededGenerator) -> [KeyboardGeometry.Point]? {
        guard let folded = TextFolding.fold(word) else { return nil }
        let width = geometry.keyWidth
        var aims: [KeyboardGeometry.Point] = []
        var previous: UInt8 = 0
        for letter in folded where letter != previous {
            guard let center = geometry.center(of: letter) else { return nil }
            aims.append(.init(x: center.x + generator.gaussian() * aim * width, y: center.y + generator.gaussian() * aim * width * 0.85))
            previous = letter
        }
        guard aims.count >= 2 else { return nil }

        // Dense straight lines between the aims, then a moving average that
        // rounds the corners the way a moving finger does.
        var dense: [KeyboardGeometry.Point] = []
        for index in 1..<aims.count {
            let from = aims[index - 1], to = aims[index]
            let steps = max(Int(from.distance(to: to) / 2), 1)
            for step in 0..<steps {
                let t = Double(step) / Double(steps)
                dense.append(.init(x: from.x + (to.x - from.x) * t, y: from.y + (to.y - from.y) * t))
            }
        }
        dense.append(aims[aims.count - 1])
        let window = max(Int(smoothing * width / 2), 1)
        var path: [KeyboardGeometry.Point] = []
        var index = 0
        while index < dense.count {
            let low = max(index - window / 2, 0), high = min(index + window / 2, dense.count - 1)
            var x = 0.0, y = 0.0
            for sample in low...high { x += dense[sample].x; y += dense[sample].y }
            let count = Double(high - low + 1)
            path.append(.init(x: x / count + generator.gaussian() * tremble * width, y: y / count + generator.gaussian() * tremble * width))
            index += 3
        }
        return path
    }
}
