import Foundation

/// Turns a finger path over the letter keys into words ("swipe typing").
///
/// Every candidate word has an ideal path: straight lines between the centres
/// of its letters. The decoder looks for the words whose ideal path lies
/// closest to the finger's, and breaks ties with how common the word is. It
/// narrows the list fast (the word must start and end near where the finger
/// did, and be about as long), compares coarsely, then finely.
///
/// Not thread-safe: use one decoder from one queue.
public final class SwipeDecoder {
    public struct Candidate: Equatable {
        public let word: String
        /// Higher is better; only comparable within one decode.
        public let score: Double
    }

    public struct Tuning {
        /// How far, in key widths, the finger may start or end from a word's
        /// first or last letter.
        public var endpointRadius = 1.35
        /// A path may be this much shorter (cut corners) or longer (wobble)
        /// than the ideal one, plus `lengthSlack` key widths either way.
        public var shortestRatio = 0.62
        public var longestRatio = 1.45
        public var lengthSlack = 0.9
        /// Words kept after the coarse pass.
        public var shortlist = 90
        /// Cost per squared key width of average distance between the paths.
        public var distanceWeight = 42.0
        /// Extra cost per squared key width at the two ends, where fingers aim.
        public var endpointWeight = 12.0
        /// Cost for a path longer or shorter than the ideal one (per unit of
        /// log ratio).
        public var lengthWeight = 2.2
        /// Gain per frequency point (the lexicon's scale is logarithmic).
        public var frequencyWeight = 0.1

        public init() {}
    }

    public var tuning = Tuning()
    private let lexicon: Lexicon
    private let geometry: KeyboardGeometry

    private static let finePoints = 45
    private static let coarseStep = 4  // 12 coarse points out of the 45
    private var templateX = [Double](repeating: 0, count: 64)
    private var templateY = [Double](repeating: 0, count: 64)
    private var sampleX = [Double](repeating: 0, count: SwipeDecoder.finePoints)
    private var sampleY = [Double](repeating: 0, count: SwipeDecoder.finePoints)

    public init(lexicon: Lexicon, geometry: KeyboardGeometry) {
        self.lexicon = lexicon
        self.geometry = geometry
    }

    /// The likeliest words for a path, best first. Empty when the path is too
    /// short to be a swipe (a tap that slid).
    public func decode(_ path: [KeyboardGeometry.Point], limit: Int = 4) -> [Candidate] {
        let width = geometry.keyWidth
        let points = path.map { KeyboardGeometry.Point(x: $0.x / width, y: $0.y / width) }
        guard let first = points.first, let last = points.last else { return [] }
        let length = Self.length(of: points)
        guard length >= 0.45 else { return [] }

        var userX = [Double](repeating: 0, count: Self.finePoints)
        var userY = [Double](repeating: 0, count: Self.finePoints)
        Self.resample(points.map(\.x), points.map(\.y), count: points.count, length: length, intoX: &userX, y: &userY)

        let starts = geometry.letters(near: path[0], radius: tuning.endpointRadius)
        let ends = geometry.letters(near: path[path.count - 1], radius: tuning.endpointRadius)
        var coarse: [(index: UInt32, score: Double)] = []
        for start in starts {
            for end in ends {
                for index in lexicon.swipeCandidates(first: start.letter, last: end.letter) {
                    guard let templateLength = loadTemplate(Int(index)),
                          templateLength <= length * (1 / tuning.shortestRatio) + tuning.lengthSlack,
                          templateLength >= length * (1 / tuning.longestRatio) - tuning.lengthSlack else { continue }
                    let distance = sampledDistance(userX, userY, templateLength: templateLength, step: Self.coarseStep)
                    coarse.append((index, score(index: Int(index), distance: distance, endpoints: 0, length: length, templateLength: templateLength)))
                }
            }
        }
        coarse.sort { $0.score > $1.score }

        var fine: [(index: UInt32, score: Double)] = []
        for candidate in coarse.prefix(tuning.shortlist) {
            guard let templateLength = loadTemplate(Int(candidate.index)) else { continue }
            let distance = sampledDistance(userX, userY, templateLength: templateLength, step: 1)
            let startGap = squaredDistance(first, toTemplatePoint: 0)
            let endGap = squaredDistance(last, toTemplatePoint: templateCount - 1)
            fine.append((candidate.index, score(index: Int(candidate.index), distance: distance, endpoints: startGap + endGap,
                                                length: length, templateLength: templateLength)))
        }
        fine.sort { $0.score > $1.score }
        return distinctWords(fine, limit: limit)
    }

    // MARK: - Scoring

    private func score(index: Int, distance: Double, endpoints: Double, length: Double, templateLength: Double) -> Double {
        let ratio = abs(log(max(length, 0.3) / max(templateLength, 0.3)))
        return -tuning.distanceWeight * distance - tuning.endpointWeight * endpoints - tuning.lengthWeight * ratio
            + tuning.frequencyWeight * Double(lexicon.frequency(at: index))
    }

    /// Words that share a path (esta/está, to/too) arrive in score order, so
    /// the commoner one is first; the rest stay as alternatives.
    private func distinctWords(_ ranked: [(index: UInt32, score: Double)], limit: Int) -> [Candidate] {
        var result: [Candidate] = []
        for entry in ranked {
            let word = lexicon.word(at: Int(entry.index))
            // Nobody swipes an acronym (PR, GDS): those are typed.
            if word.dropFirst().contains(where: \.isUppercase) { continue }
            if result.contains(where: { $0.word == word }) { continue }
            result.append(Candidate(word: word, score: entry.score))
            if result.count == limit { break }
        }
        return result
    }

    // MARK: - Templates

    private var templateCount = 0

    /// Loads a word's ideal path (key centres in key widths, repeated letters
    /// merged) into the template buffers and returns its length; nil when a
    /// letter has no key or the word is a single key.
    private func loadTemplate(_ index: Int) -> Double? {
        let folded = lexicon.folded(at: index)
        guard folded.count <= templateX.count else { return nil }
        let width = geometry.keyWidth
        var count = 0
        var previous: UInt8 = 0
        var length = 0.0
        for letter in folded where letter != previous {
            guard let center = geometry.centers[TextFolding.letterIndex(letter)] else { return nil }
            let x = center.x / width, y = center.y / width
            if count > 0 {
                let dx = x - templateX[count - 1], dy = y - templateY[count - 1]
                length += (dx * dx + dy * dy).squareRoot()
            }
            templateX[count] = x
            templateY[count] = y
            count += 1
            previous = letter
        }
        templateCount = count
        return count >= 2 ? length : nil
    }

    /// Mean squared distance between the finger's path and the loaded
    /// template, both sampled at even steps along their length.
    private func sampledDistance(_ userX: [Double], _ userY: [Double], templateLength: Double, step: Int) -> Double {
        Self.resample(templateX, templateY, count: templateCount, length: templateLength, intoX: &sampleX, y: &sampleY)
        var total = 0.0
        var samples = 0
        var position = 0
        while position < Self.finePoints {
            let dx = userX[position] - sampleX[position], dy = userY[position] - sampleY[position]
            total += dx * dx + dy * dy
            samples += 1
            position += step
        }
        return total / Double(samples)
    }

    private func squaredDistance(_ point: KeyboardGeometry.Point, toTemplatePoint index: Int) -> Double {
        let dx = point.x - templateX[index], dy = point.y - templateY[index]
        return dx * dx + dy * dy
    }

    // MARK: - Geometry

    private static func length(of points: [KeyboardGeometry.Point]) -> Double {
        var total = 0.0
        for index in 1..<max(points.count, 1) { total += points[index].distance(to: points[index - 1]) }
        return total
    }

    /// `finePoints` points at even steps along a polyline of `count` vertices.
    private static func resample(_ x: [Double], _ y: [Double], count: Int, length: Double, intoX outX: inout [Double], y outY: inout [Double]) {
        let step = length / Double(finePoints - 1)
        var segment = 1
        var travelled = 0.0  // length of the segments before `segment`
        var segmentLength = count > 1 ? ((x[1] - x[0]) * (x[1] - x[0]) + (y[1] - y[0]) * (y[1] - y[0])).squareRoot() : 0
        for output in 0..<finePoints {
            let target = step * Double(output)
            while segment < count - 1, travelled + segmentLength < target {
                travelled += segmentLength
                segment += 1
                let dx = x[segment] - x[segment - 1], dy = y[segment] - y[segment - 1]
                segmentLength = (dx * dx + dy * dy).squareRoot()
            }
            let fraction = segmentLength > 0 ? min(max((target - travelled) / segmentLength, 0), 1) : 0
            outX[output] = x[segment - 1] + (x[segment] - x[segment - 1]) * fraction
            outY[output] = y[segment - 1] + (y[segment] - y[segment - 1]) * fraction
        }
    }
}
