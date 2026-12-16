import Foundation

/// Helpers that work on Unicode scalars (code points), so that the rules are
/// identical on Android, Flutter and iOS (docs/06-flux-onboarding.md §3).
enum ScalarRules {
    /// `0`...`9` only. A digit followed by a combining mark or an emoji
    /// variation selector is made of several scalars and is never mistaken
    /// for a digit here.
    static func isASCIIDigit(_ scalar: Unicode.Scalar) -> Bool {
        scalar.value >= 48 && scalar.value <= 57
    }

    /// Unicode `White_Space` (includes NBSP, U+2009, U+202F, U+3000, tabs
    /// and line breaks).
    static func isWhitespace(_ scalar: Unicode.Scalar) -> Bool {
        scalar.properties.isWhitespace
    }

    static func string(from scalars: ArraySlice<Unicode.Scalar>) -> String {
        var view = String.UnicodeScalarView()
        view.append(contentsOf: scalars)
        return String(view)
    }
}

/// Normalises Romanian mobile numbers to E.164.
///
/// Every Unicode whitespace character is removed first. Accepted forms are
/// then `07XXXXXXXX`, `7XXXXXXXX` and `+407XXXXXXXX`, ASCII digits only. The
/// result is always `+407XXXXXXXX`. Anything else is rejected and must not
/// reach the server. Shared vectors: `api/test-vectors/phone_number.json`.
public enum PhoneNumberNormalizer {
    public static let countryPrefix = "+40"

    public static func normalize(_ input: String) -> String? {
        let compact: [Unicode.Scalar] = input.unicodeScalars.filter { !ScalarRules.isWhitespace($0) }
        let prefix: [Unicode.Scalar] = Array(countryPrefix.unicodeScalars)
        let zero: Unicode.Scalar = "0"
        let seven: Unicode.Scalar = "7"

        let national: ArraySlice<Unicode.Scalar>
        if compact.count >= prefix.count, Array(compact.prefix(prefix.count)) == prefix {
            national = compact.dropFirst(prefix.count)
        } else if compact.first == zero {
            national = compact.dropFirst(1)
        } else {
            national = compact[...]
        }

        guard national.count == 9, national.first == seven else {
            return nil
        }
        guard national.allSatisfy({ ScalarRules.isASCIIDigit($0) }) else {
            return nil
        }
        return countryPrefix + ScalarRules.string(from: national)
    }

    public static func isValid(_ input: String) -> Bool {
        normalize(input) != nil
    }
}

/// Validates the display name.
///
/// Unicode whitespace is removed from both ends (including NBSP), then the
/// length is counted in Unicode code points (scalars): 2 to 40. No
/// normalisation is applied. Shared vectors: `api/test-vectors/display_name.json`.
public enum DisplayNameValidator {
    public static let minLength = 2
    public static let maxLength = 40

    /// Returns the trimmed name if it is valid, otherwise `nil`.
    public static func validated(_ input: String) -> String? {
        let scalars: [Unicode.Scalar] = Array(input.unicodeScalars)
        var start = 0
        var end = scalars.count
        while start < end, ScalarRules.isWhitespace(scalars[start]) {
            start += 1
        }
        while end > start, ScalarRules.isWhitespace(scalars[end - 1]) {
            end -= 1
        }
        let length = end - start
        guard length >= minLength, length <= maxLength else {
            return nil
        }
        return ScalarRules.string(from: scalars[start..<end])
    }

    public static func isValid(_ input: String) -> Bool {
        validated(input) != nil
    }

    /// The length the contract counts: Unicode code points.
    public static func length(of name: String) -> Int {
        name.unicodeScalars.count
    }
}

/// Validates the SMS code: exactly six ASCII digits.
public enum OTPCodeValidator {
    public static let length = 6

    /// Keeps only ASCII digits and truncates to six characters.
    public static func sanitized(_ input: String) -> String {
        let digits: [Unicode.Scalar] = input.unicodeScalars.filter { ScalarRules.isASCIIDigit($0) }
        return ScalarRules.string(from: digits.prefix(length))
    }

    public static func isValid(_ input: String) -> Bool {
        let scalars = input.unicodeScalars
        return scalars.count == length && scalars.allSatisfy { ScalarRules.isASCIIDigit($0) }
    }
}
