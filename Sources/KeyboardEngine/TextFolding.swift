import Foundation

/// The form words are searched by: lowercase, no accents, no apostrophes or
/// hyphens, with ñ kept as a letter of its own. "Canción", "cancion" and
/// "CANCION" fold to the same bytes; "año" and "ano" do not.
///
/// scripts/keyboard-lexicon/build.py folds the word lists the same way: the
/// two must agree, or typed words stop matching.
public enum TextFolding {
    /// ñ, placed right after z so folded forms stay single-byte and sortable.
    public static let enye: UInt8 = 0x7B
    /// a...z plus ñ.
    public static let alphabetSize = 27

    /// Nil when the word has anything that is not a letter (digits, symbols,
    /// letters with no plain form such as ß or ø).
    public static func fold(_ word: String) -> [UInt8]? {
        var out: [UInt8] = []
        out.reserveCapacity(word.utf8.count)
        for scalar in word.lowercased().precomposedStringWithCanonicalMapping.unicodeScalars {
            switch scalar {
            case "a"..."z":
                out.append(UInt8(scalar.value))
            case "ñ":
                out.append(enye)
            case "'", "’", "-", ".":
                continue
            default:
                guard let base = baseLetter(of: scalar) else { return nil }
                out.append(base)
            }
        }
        return out.isEmpty ? nil : out
    }

    /// 0 for a ... 25 for z, 26 for ñ.
    @inline(__always)
    public static func letterIndex(_ byte: UInt8) -> Int {
        Int(byte) - 0x61
    }

    /// The readable form of folded bytes (ñ restored), for logs and tests.
    public static func string(_ folded: [UInt8]) -> String {
        String(folded.map { $0 == enye ? "ñ" : Character(UnicodeScalar($0)) })
    }

    private static func baseLetter(of scalar: Unicode.Scalar) -> UInt8? {
        let parts = Array(String(scalar).decomposedStringWithCanonicalMapping.unicodeScalars)
        guard parts.count > 1, let first = parts.first, ("a"..."z").contains(first),
              parts.dropFirst().allSatisfy({ $0.properties.generalCategory == .nonspacingMark }) else { return nil }
        return UInt8(first.value)
    }
}
