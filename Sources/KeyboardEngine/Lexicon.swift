import Foundation

/// A language's word list: every word with its frequency, sorted by folded
/// form (see `TextFolding`). Built by scripts/keyboard-lexicon/build.py and
/// read straight from the mapped file: a keyboard extension has little memory
/// and must be ready the moment it appears, so nothing is parsed or copied.
///
/// Layout (little-endian): "CVLX", version, count, words length, folded
/// length, corrections length; then one frequency byte and one flag byte per
/// word, padding to 4, the word offsets and the folded offsets (count + 1
/// each), the words (UTF-8), the folded forms and the forced corrections
/// ("typed\treplacement\n").
public final class Lexicon {
    public enum LoadError: Error { case malformed }

    /// Bit 0 of a word's flags: valid when typed, never offered (profanity).
    /// Bit 1: a rare word, known so it is left alone when typed, never offered.
    private static let noSuggestFlag: UInt8 = 1
    private static let rareFlag: UInt8 = 2

    public let count: Int
    private let storage: NSData
    private let frequencies: UnsafePointer<UInt8>
    private let flags: UnsafePointer<UInt8>
    private let wordOffsets: UnsafeRawPointer
    private let foldedOffsets: UnsafeRawPointer
    private let words: UnsafePointer<UInt8>
    private let foldedBytes: UnsafePointer<UInt8>
    private let forced: [String: String]
    private lazy var swipeIndex = buildSwipeIndex()
    private lazy var letterRanges = buildLetterRanges()

    public convenience init(contentsOf url: URL) throws {
        try self.init(storage: NSData(contentsOf: url, options: .alwaysMapped))
    }

    public convenience init(data: Data) throws {
        try self.init(storage: data as NSData)
    }

    private init(storage: NSData) throws {
        let header = 24
        guard storage.length >= header else { throw LoadError.malformed }
        let base = storage.bytes
        func field(_ index: Int) -> Int { Int(base.loadUnaligned(fromByteOffset: 4 * index, as: UInt32.self).littleEndian) }
        guard base.loadUnaligned(as: UInt32.self).littleEndian == 0x584C_5643, field(1) == 1 else { throw LoadError.malformed }
        let count = field(2), wordsLength = field(3), foldedLength = field(4), correctionsLength = field(5)
        let offsets = (header + 2 * count + 3) & ~3
        let wordsStart = offsets + 8 * (count + 1)
        guard storage.length == wordsStart + wordsLength + foldedLength + correctionsLength else { throw LoadError.malformed }

        self.storage = storage
        self.count = count
        frequencies = (base + header).assumingMemoryBound(to: UInt8.self)
        flags = (base + header + count).assumingMemoryBound(to: UInt8.self)
        wordOffsets = base + offsets
        foldedOffsets = base + offsets + 4 * (count + 1)
        words = (base + wordsStart).assumingMemoryBound(to: UInt8.self)
        foldedBytes = (base + wordsStart + wordsLength).assumingMemoryBound(to: UInt8.self)
        let corrections = UnsafeBufferPointer(start: foldedBytes + foldedLength, count: correctionsLength)
        forced = Self.parseCorrections(String(decoding: corrections, as: UTF8.self))
    }

    // MARK: - Words

    public func word(at index: Int) -> String {
        let start = offset(wordOffsets, index), end = offset(wordOffsets, index + 1)
        return String(decoding: UnsafeBufferPointer(start: words + start, count: end - start), as: UTF8.self)
    }

    /// 0-255 on a logarithmic scale: 15 points is roughly eight times as common.
    @inline(__always)
    public func frequency(at index: Int) -> Int {
        Int(frequencies[index])
    }

    /// False for words that are valid when typed but never offered: rare
    /// ones and the ones nobody wants a keyboard to volunteer.
    @inline(__always)
    public func isSuggestable(at index: Int) -> Bool {
        flags[index] == 0
    }

    /// A word too rare to offer. Typed, it stands, unless a far commoner word
    /// is one slip away ("fro" is a word; whoever types it meant "for").
    @inline(__always)
    public func isRare(at index: Int) -> Bool {
        flags[index] & Self.rareFlag != 0
    }

    /// The folded form, valid while the lexicon is alive.
    @inline(__always)
    public func folded(at index: Int) -> UnsafeBufferPointer<UInt8> {
        let start = offset(foldedOffsets, index)
        return UnsafeBufferPointer(start: foldedBytes + start, count: offset(foldedOffsets, index + 1) - start)
    }

    // MARK: - Search

    /// Every word whose folded form starts with `prefix`.
    public func range(withFoldedPrefix prefix: [UInt8]) -> Range<Int> {
        let lower = partitionPoint { compare(self.folded(at: $0), toPrefix: prefix) >= 0 }
        let upper = partitionPoint { compare(self.folded(at: $0), toPrefix: prefix) > 0 }
        return lower..<upper
    }

    /// Every word with exactly this folded form: "esta" finds esta, está, ésta.
    public func indices(matchingFolded folded: [UInt8]) -> Range<Int> {
        let prefixRange = range(withFoldedPrefix: folded)
        var end = prefixRange.lowerBound
        while end < prefixRange.upperBound, self.folded(at: end).count == folded.count { end += 1 }
        return prefixRange.lowerBound..<end
    }

    /// Words starting with a letter (by `TextFolding.letterIndex`).
    public func range(forFirstLetter letter: Int) -> Range<Int> {
        letterRanges[letter]
    }

    public func contains(word: String) -> Bool {
        guard let folded = TextFolding.fold(word) else { return false }
        return indices(matchingFolded: folded).contains { self.word(at: $0) == word }
    }

    /// What a typed non-word must become ("dont" → "don't"); keys are lowercase.
    public func forcedCorrection(for typed: String) -> String? {
        forced[typed.lowercased()]
    }

    /// Indices of the suggestable words that start and end with these letters
    /// (`TextFolding.letterIndex`), which is how a swipe narrows its guesses.
    public func swipeCandidates(first: Int, last: Int) -> [UInt32] {
        swipeIndex[first * TextFolding.alphabetSize + last]
    }

    // MARK: - Private

    @inline(__always)
    private func offset(_ table: UnsafeRawPointer, _ index: Int) -> Int {
        Int(table.loadUnaligned(fromByteOffset: 4 * index, as: UInt32.self).littleEndian)
    }

    /// Negative, zero or positive as `folded` sorts before, starts with, or
    /// sorts after `prefix`.
    private func compare(_ folded: UnsafeBufferPointer<UInt8>, toPrefix prefix: [UInt8]) -> Int {
        for position in 0..<min(folded.count, prefix.count) where folded[position] != prefix[position] {
            return Int(folded[position]) - Int(prefix[position])
        }
        return folded.count >= prefix.count ? 0 : -1
    }

    /// First index for which `predicate` holds; it must be false then true.
    private func partitionPoint(_ predicate: (Int) -> Bool) -> Int {
        var low = 0, high = count
        while low < high {
            let middle = (low + high) / 2
            if predicate(middle) { high = middle } else { low = middle + 1 }
        }
        return low
    }

    private func buildLetterRanges() -> [Range<Int>] {
        (0..<TextFolding.alphabetSize).map { range(withFoldedPrefix: [UInt8($0 + 0x61)]) }
    }

    private func buildSwipeIndex() -> [[UInt32]] {
        var buckets = [[UInt32]](repeating: [], count: TextFolding.alphabetSize * TextFolding.alphabetSize)
        for index in 0..<count where isSuggestable(at: index) {
            let folded = self.folded(at: index)
            guard let first = folded.first, let last = folded.last else { continue }
            buckets[TextFolding.letterIndex(first) * TextFolding.alphabetSize + TextFolding.letterIndex(last)].append(UInt32(index))
        }
        return buckets
    }

    private static func parseCorrections(_ text: String) -> [String: String] {
        var result: [String: String] = [:]
        for line in text.split(separator: "\n") {
            let parts = line.split(separator: "\t", maxSplits: 1)
            if parts.count == 2 { result[String(parts[0])] = String(parts[1]) }
        }
        return result
    }
}
