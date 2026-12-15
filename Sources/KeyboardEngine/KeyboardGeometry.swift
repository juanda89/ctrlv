import Foundation

/// Where the letter keys are, in points. The keyboard reports the frames it
/// actually laid out; `standard` reproduces the iPhone layout for tests and
/// for the moments before the first report.
public struct KeyboardGeometry: Equatable {
    public struct Point: Equatable {
        public var x: Double
        public var y: Double

        public init(x: Double, y: Double) {
            self.x = x
            self.y = y
        }

        @inline(__always)
        func distance(to other: Point) -> Double {
            ((x - other.x) * (x - other.x) + (y - other.y) * (y - other.y)).squareRoot()
        }
    }

    /// Key centers by `TextFolding.letterIndex`; nil for letters without a key
    /// (ñ on the English layout).
    public private(set) var centers: [Point?]
    /// Distance between neighbouring keys of a row: the unit every swipe and
    /// typo distance is measured in.
    public let keyWidth: Double

    public init(centers: [UInt8: Point], keyWidth: Double) {
        var table = [Point?](repeating: nil, count: TextFolding.alphabetSize)
        for (letter, center) in centers { table[TextFolding.letterIndex(letter)] = center }
        // ñ is typed from n (long press) where it has no key of its own.
        if table[26] == nil { table[26] = table[TextFolding.letterIndex(UInt8(ascii: "n"))] }
        self.centers = table
        self.keyWidth = keyWidth
    }

    /// The iPhone letter layout: ten keys across the top row, the middle row
    /// centred (or full with ñ), the bottom row between shift and backspace.
    public static func standard(spanish: Bool, width: Double = 402, rowHeight: Double = 54) -> KeyboardGeometry {
        let keyWidth = width / 10
        let rows = ["qwertyuiop", spanish ? "asdfghjkl{" : "asdfghjkl", "zxcvbnm"]
        var centers: [UInt8: Point] = [:]
        for (rowIndex, row) in rows.enumerated() {
            let inset = (width - Double(row.count) * keyWidth) / 2
            for (column, letter) in row.utf8.enumerated() {
                centers[letter] = Point(x: inset + (Double(column) + 0.5) * keyWidth, y: (Double(rowIndex) + 0.5) * rowHeight)
            }
        }
        return KeyboardGeometry(centers: centers, keyWidth: keyWidth)
    }

    @inline(__always)
    public func center(of letter: UInt8) -> Point? {
        centers[TextFolding.letterIndex(letter)]
    }

    /// Letters whose key is within `radius` key widths of a point, nearest first.
    public func letters(near point: Point, radius: Double) -> [(letter: Int, distance: Double)] {
        var found: [(letter: Int, distance: Double)] = []
        // 26 = ñ only counts where it has a key of its own.
        let hasEnye = centers[26] != centers[TextFolding.letterIndex(UInt8(ascii: "n"))]
        for letter in 0..<(hasEnye ? 27 : 26) {
            guard let center = centers[letter] else { continue }
            let distance = center.distance(to: point) / keyWidth
            if distance <= radius { found.append((letter, distance)) }
        }
        return found.sorted { $0.distance < $1.distance }
    }

    /// How close two keys are, in key widths (0 for the same key); a large
    /// number when either letter has no key.
    public func distance(between a: UInt8, and b: UInt8) -> Double {
        guard let first = center(of: a), let second = center(of: b) else { return 99 }
        return first.distance(to: second) / keyWidth
    }
}
