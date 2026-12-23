import Core
import XCTest

final class DisplayNameValidatorTests: XCTestCase {
    func testAcceptsNamesBetweenTwoAndFortyCharacters() {
        XCTAssertEqual(DisplayNameValidator.validated("Io"), "Io")
        XCTAssertEqual(DisplayNameValidator.validated("Ioana"), "Ioana")
        let forty = String(repeating: "a", count: 40)
        XCTAssertEqual(DisplayNameValidator.validated(forty), forty)
    }

    func testRejectsTooShortAndTooLongNames() {
        XCTAssertNil(DisplayNameValidator.validated(""))
        XCTAssertNil(DisplayNameValidator.validated("I"))
        XCTAssertNil(DisplayNameValidator.validated(String(repeating: "a", count: 41)))
    }

    func testTrimsSurroundingWhitespaceBeforeCounting() {
        XCTAssertEqual(DisplayNameValidator.validated("  Ioana \n"), "Ioana")
        XCTAssertNil(DisplayNameValidator.validated("   "))
        XCTAssertNil(DisplayNameValidator.validated(" I "))
    }

    func testCountsCharactersNotBytes() {
        // Two characters, each several UTF-8 bytes long.
        XCTAssertEqual(DisplayNameValidator.validated("Șț"), "Șț")
        let fortyDiacritics = String(repeating: "ș", count: 40)
        XCTAssertTrue(DisplayNameValidator.isValid(fortyDiacritics))
    }

    func testKeepsInnerSpaces() {
        XCTAssertEqual(DisplayNameValidator.validated("Ana Maria"), "Ana Maria")
    }

    func testCountsCodePointsNotGraphemes() {
        // One grapheme, five code points (family emoji with joiners).
        let family = "\u{1F468}\u{200D}\u{1F469}\u{200D}\u{1F467}"
        XCTAssertTrue(DisplayNameValidator.isValid(family))
        XCTAssertEqual(DisplayNameValidator.length(of: family), 5)
        // 21 flags are 21 graphemes but 42 code points: too long.
        let flags = String(repeating: "\u{1F1F7}\u{1F1F4}", count: 21)
        XCTAssertFalse(DisplayNameValidator.isValid(flags))
    }

    func testTrimsUnicodeWhitespaceIncludingNoBreakSpace() {
        XCTAssertEqual(DisplayNameValidator.validated("\u{00A0}Ana\u{202F}"), "Ana")
        XCTAssertNil(DisplayNameValidator.validated("\u{00A0}\u{00A0}"))
    }
}

final class OTPCodeValidatorTests: XCTestCase {
    func testValidCodeIsExactlySixDigits() {
        XCTAssertTrue(OTPCodeValidator.isValid("123456"))
        XCTAssertFalse(OTPCodeValidator.isValid("12345"))
        XCTAssertFalse(OTPCodeValidator.isValid("1234567"))
        XCTAssertFalse(OTPCodeValidator.isValid("12345a"))
        XCTAssertFalse(OTPCodeValidator.isValid(""))
    }

    func testRejectsNonASCIIDigitsAndKeycaps() {
        XCTAssertFalse(OTPCodeValidator.isValid("12345\u{0661}"))
        XCTAssertFalse(OTPCodeValidator.isValid("1\u{FE0F}\u{20E3}2345"))
        XCTAssertEqual(OTPCodeValidator.sanitized("1\u{FE0F}\u{20E3}23456"), "123456")
    }

    func testSanitizedKeepsDigitsAndTruncates() {
        XCTAssertEqual(OTPCodeValidator.sanitized("12 34-56"), "123456")
        XCTAssertEqual(OTPCodeValidator.sanitized("1234567890"), "123456")
        XCTAssertEqual(OTPCodeValidator.sanitized("abc"), "")
    }
}
