import Core
import XCTest

final class StoredSessionTests: XCTestCase {
    func testDecodesTheFormatStoredByEarlierVersions() throws {
        // Earlier versions stored a bare `TokenPair`, without `expiresAt`.
        let legacy = Data(#"{"accessToken":"a","refreshToken":"r","expiresInSeconds":900}"#.utf8)

        let session = try JSONDecoder().decode(StoredSession.self, from: legacy)

        XCTAssertEqual(session.tokens, TokenPair(accessToken: "a", refreshToken: "r", expiresInSeconds: 900))
        XCTAssertNil(session.expiresAt)
    }

    func testRoundTripsWithExpiry() throws {
        let issuedAt = Date(timeIntervalSince1970: 1_800_000_000)
        let session = StoredSession(
            tokens: TokenPair(accessToken: "a", refreshToken: "r", expiresInSeconds: 900),
            issuedAt: issuedAt
        )
        XCTAssertEqual(session.expiresAt, issuedAt.addingTimeInterval(900))

        let data = try JSONEncoder().encode(session)
        let decoded = try JSONDecoder().decode(StoredSession.self, from: data)

        XCTAssertEqual(decoded, session)
        // The stored value is still readable as a plain token pair.
        XCTAssertEqual(try JSONDecoder().decode(TokenPair.self, from: data), session.tokens)
    }
}

final class OnboardingProgressExpiryTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    func testProgressYoungerThan24HoursIsKept() {
        let progress = OnboardingProgress(step: .phone, phone: "+40712345678", updatedAt: now.addingTimeInterval(-23 * 3600))
        XCTAssertFalse(progress.isExpired(at: now))
    }

    func testProgressOlderThan24HoursExpires() {
        let progress = OnboardingProgress(step: .phone, phone: "+40712345678", updatedAt: now.addingTimeInterval(-25 * 3600))
        XCTAssertTrue(progress.isExpired(at: now))
    }

    func testProgressWithoutTimestampCountsAsExpired() {
        XCTAssertTrue(OnboardingProgress(step: .phone, phone: "+40712345678").isExpired(at: now))
    }
}

final class DeadlineTests: XCTestCase {
    func testReturnsTheResultWhenInTime() async throws {
        let value = try await Deadline.run(seconds: 5) { 42 }
        XCTAssertEqual(value, 42)
    }

    func testPassesErrorsThrough() async {
        do {
            _ = try await Deadline.run(seconds: 5) { () async throws -> Int in throw AppError.network }
            XCTFail("Expected an error")
        } catch {
            XCTAssertEqual(error as? AppError, .network)
        }
    }

    func testTimesOutWithoutWaitingForTheOperation() async {
        let start = Date()
        do {
            _ = try await Deadline.run(seconds: 0.1) { () async throws -> Int in
                // Ignores cancellation on purpose, like a refresh in flight.
                await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                    DispatchQueue.global().asyncAfter(deadline: .now() + 2) {
                        continuation.resume()
                    }
                }
                return 1
            }
            XCTFail("Expected a timeout")
        } catch {
            XCTAssertEqual(error as? AppError, .timeout)
        }
        XCTAssertLessThan(Date().timeIntervalSince(start), 1.5)
    }
}
