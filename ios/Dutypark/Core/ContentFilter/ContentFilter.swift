import Foundation

/// Keeps prohibited content from being posted, as App Store Guideline 1.2 requires.
///
/// The list from `GET /api/public-content/banned-words` is already normalized, so input must be normalized the
/// same way before matching. Stripping separators is what makes `f.u.c.k` and `시 발` match too. The list rules
/// that keep a plain substring test from flagging everyday text are in
/// `backend/src/main/resources/public-content/README.md`.
nonisolated enum ContentFilter {
    static func normalizeForMatching(_ value: String) -> String {
        let kept = value.precomposedStringWithCompatibilityMapping
            .lowercased()
            .unicodeScalars
            .filter { keptCategories.contains($0.properties.generalCategory) }
        return String(String.UnicodeScalarView(kept))
    }

    /// Kept scalars are spelled out by Unicode general category rather than taken from `Character.isLetter`
    /// and `isNumber`, which are wider than the web's `\p{L}`/`\p{Nd}` and the server's `isLetterOrDigit`.
    /// `〇` is a letter *number* that Swift alone would keep, and any kept character splits a banned word apart.
    private static let keptCategories: Set<Unicode.GeneralCategory> = [
        .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter, .decimalNumber,
    ]

    /// Drops entries that cannot contribute to a match. First occurrence order is retained.
    static func normalizedWords(_ candidates: [String]) -> [String] {
        var seen = Set<String>()
        return candidates.compactMap { candidate in
            let normalized = normalizeForMatching(candidate)
            guard !normalized.isEmpty, seen.insert(normalized).inserted else { return nil }
            return normalized
        }
    }

    static func bannedWord(in values: [String?], words: [String]) -> String? {
        guard !words.isEmpty else { return nil }

        for value in values {
            guard let value, !value.isEmpty else { continue }
            let normalized = normalizeForMatching(value)
            guard !normalized.isEmpty else { continue }

            if let match = words.first(where: { normalized.contains($0) }) {
                return match
            }
        }

        return nil
    }
}
