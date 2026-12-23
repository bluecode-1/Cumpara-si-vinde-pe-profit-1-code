import Core
import Networking
import XCTest

final class ProblemDecoderTests: XCTestCase {
    func testUsesCodeFromBodyAndStatusFromResponse() {
        let body = Data(
            """
            {"type":"about:blank","title":"t","status":400,"detail":"must not be shown","code":"SOME_CODE"}
            """.utf8
        )
        // The HTTP status wins over the `status` member of the body.
        XCTAssertEqual(ProblemDecoder.error(from: body, status: 409), AppError(code: "SOME_CODE", status: 409))
    }

    func testEmptyBodyFallsBackToUnknown() {
        XCTAssertEqual(
            ProblemDecoder.error(from: Data(), status: 500),
            AppError(code: AppError.Code.unknown, status: 500)
        )
    }

    func testNonJSONBodyFallsBackToUnknown() {
        XCTAssertEqual(
            ProblemDecoder.error(from: Data("<html>Bad gateway</html>".utf8), status: 502),
            AppError(code: AppError.Code.unknown, status: 502)
        )
    }

    func testMissingOrEmptyCodeFallsBackByStatus() {
        let noCode = Data(#"{"type":"about:blank","title":"t","status":429}"#.utf8)
        XCTAssertEqual(
            ProblemDecoder.error(from: noCode, status: 429),
            // A 429 always carries a wait; 60 s when the response has none.
            AppError(code: AppError.Code.rateLimited, status: 429, retryAfterSeconds: 60)
        )
        let emptyCode = Data(#"{"code":""}"#.utf8)
        XCTAssertEqual(
            ProblemDecoder.error(from: emptyCode, status: 401),
            AppError(code: AppError.Code.unauthorized, status: 401)
        )
    }

    // MARK: - Retry-After (docs/06 §7.3)

    func testRetryAfterHeaderComesFirst() {
        let body = Data(#"{"code":"RATE_LIMITED","retryAfterSeconds":30}"#.utf8)
        let error = ProblemDecoder.error(from: body, status: 429, retryAfterHeader: "45")
        XCTAssertEqual(error.retryAfterSeconds, 45)
        XCTAssertEqual(error.effectiveRetryAfterSeconds, 45)
    }

    func testRetryAfterFromBodyWhenThereIsNoHeader() {
        let body = Data(#"{"code":"RATE_LIMITED","retryAfterSeconds":30}"#.utf8)
        XCTAssertEqual(ProblemDecoder.error(from: body, status: 429).retryAfterSeconds, 30)
    }

    func testRetryAfterDefaultsTo60Seconds() {
        XCTAssertEqual(ProblemDecoder.error(from: Data(), status: 429).retryAfterSeconds, 60)
        let noValue = Data(#"{"code":"RATE_LIMITED"}"#.utf8)
        XCTAssertEqual(ProblemDecoder.error(from: noValue, status: 400).retryAfterSeconds, 60)
    }

    func testRetryAfterIsOnlySetForRateLimitedResponses() {
        let body = Data(#"{"code":"OTP_INVALID","retryAfterSeconds":30}"#.utf8)
        XCTAssertNil(ProblemDecoder.error(from: body, status: 422, retryAfterHeader: "10").retryAfterSeconds)
    }

    func testParseRetryAfterAcceptsWholeSecondsOnly() {
        XCTAssertEqual(ProblemDecoder.parseRetryAfter("120"), 120)
        XCTAssertEqual(ProblemDecoder.parseRetryAfter(" 7 "), 7)
        XCTAssertEqual(ProblemDecoder.parseRetryAfter("0"), 0)
        XCTAssertNil(ProblemDecoder.parseRetryAfter(nil))
        XCTAssertNil(ProblemDecoder.parseRetryAfter(""))
        XCTAssertNil(ProblemDecoder.parseRetryAfter("-5"))
        XCTAssertNil(ProblemDecoder.parseRetryAfter("1.5"))
        // The HTTP-date form is not used by the API; it falls back.
        XCTAssertNil(ProblemDecoder.parseRetryAfter("Wed, 21 Oct 2026 07:28:00 GMT"))
    }

    func testUnparsableHeaderFallsBackToBodyThenDefault() {
        let body = Data(#"{"code":"RATE_LIMITED","retryAfterSeconds":30}"#.utf8)
        XCTAssertEqual(
            ProblemDecoder.error(from: body, status: 429, retryAfterHeader: "soon").retryAfterSeconds,
            30
        )
        XCTAssertEqual(
            ProblemDecoder.error(from: Data(), status: 429, retryAfterHeader: "soon").retryAfterSeconds,
            60
        )
    }

    // MARK: - Field errors (docs/06 §7.8)

    func testKeepsFieldErrors() {
        let body = Data(
            #"{"code":"VALIDATION_FAILED","errors":{"displayName":["too long"]}}"#.utf8
        )
        let error = ProblemDecoder.error(from: body, status: 422)
        XCTAssertEqual(error.code, AppError.Code.validationFailed)
        XCTAssertEqual(error.fieldErrors, ["displayName": ["too long"]])
    }

    func testMalformedFieldErrorsDoNotHideTheCode() {
        let body = Data(#"{"code":"VALIDATION_FAILED","errors":"oops"}"#.utf8)
        let error = ProblemDecoder.error(from: body, status: 422)
        XCTAssertEqual(error.code, AppError.Code.validationFailed)
        XCTAssertTrue(error.fieldErrors.isEmpty)
    }
}
