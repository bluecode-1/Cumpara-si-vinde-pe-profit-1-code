import Core
import Networking
import XCTest

/// A clock the tests can set; read from the URL loading threads.
final class TestNow: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Date

    init(_ value: Date = Date(timeIntervalSince1970: 1_800_000_000)) {
        self.value = value
    }

    var now: Date {
        lock.lock()
        defer { lock.unlock() }
        return value
    }
}

/// Session behaviour of `APIClient` and `SessionManager`: token attachment,
/// the single-flight refresh on 401, the single retry, which refresh
/// failures end the session, proactive refresh, logout, request headers and
/// error mapping (docs/06-flux-onboarding.md §7.1–7.3).
final class APIClientTests: XCTestCase {
    private let oldTokens = TokenPair(accessToken: "access-1", refreshToken: "refresh-1", expiresInSeconds: 900)
    /// The access token inside `auth_refresh.200.json`.
    private let refreshedAccessToken = "fixture.access.token.2"

    private let mePath = "/v1/me"
    private let refreshPath = "/v1/auth/refresh"
    private let logoutPath = "/v1/auth/logout"

    override func tearDown() {
        StubURLProtocol.reset()
        super.tearDown()
    }

    private func makeClient(
        session storedSession: StoredSession?,
        clock: TestNow = TestNow()
    ) throws -> (APIClient, InMemoryTokenStore) {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubURLProtocol.self]
        let store = InMemoryTokenStore(session: storedSession)
        let baseURL = try XCTUnwrap(URL(string: "https://api.test/v1"))
        let client = APIClient(
            baseURL: baseURL,
            session: URLSession(configuration: configuration),
            tokenStore: store,
            now: { clock.now }
        )
        return (client, store)
    }

    /// A client whose stored session has an unknown expiry (no proactive refresh).
    private func makeClient(tokens: TokenPair?) throws -> (APIClient, InMemoryTokenStore) {
        try makeClient(session: tokens.map { StoredSession(tokens: $0) })
    }

    /// A server where `/me` accepts only the refreshed token and
    /// `/auth/refresh` answers with `refreshResponse`.
    private func installServer(
        refreshResponse: StubResponse,
        refreshDelay: TimeInterval = 0,
        onRefresh: @escaping () -> Void = {}
    ) throws {
        let meBody = try Fixture.data("me.new.200")
        let validAuthorization = "Bearer " + refreshedAccessToken
        let mePath = self.mePath
        let refreshPath = self.refreshPath
        let logoutPath = self.logoutPath
        StubURLProtocol.setHandler { request in
            if request.path == refreshPath {
                onRefresh()
                if refreshDelay > 0 {
                    Thread.sleep(forTimeInterval: refreshDelay)
                }
                return refreshResponse
            }
            if request.path == logoutPath {
                return .empty(204)
            }
            if request.path == mePath {
                if request.authorization == validAuthorization {
                    return .json(200, meBody)
                }
                return .problem(401, code: "TOKEN_EXPIRED")
            }
            return .problem(404, code: "NOT_FOUND")
        }
    }

    private func assertThrows(
        _ expected: AppError,
        file: StaticString = #filePath,
        line: UInt = #line,
        _ operation: () async throws -> Void
    ) async {
        do {
            try await operation()
            XCTFail("Expected \(expected) to be thrown", file: file, line: line)
        } catch {
            XCTAssertEqual(error as? AppError, expected, file: file, line: line)
        }
    }

    /// Runs `operation` and returns the `AppError` it threw.
    private func appError(
        file: StaticString = #filePath,
        line: UInt = #line,
        _ operation: () async throws -> Void
    ) async -> AppError? {
        do {
            try await operation()
            XCTFail("Expected an error", file: file, line: line)
            return nil
        } catch {
            return error as? AppError
        }
    }

    /// Waits for one value of `sessionExpired` (it is buffered until consumed).
    private func assertSessionExpirySignalled(_ client: APIClient) async {
        var iterator = client.sessionExpired.makeAsyncIterator()
        let signal: Void? = await iterator.next()
        XCTAssertTrue(signal != nil)
    }

    // MARK: - Token attachment

    func testAttachesAccessTokenToAuthenticatedRequests() async throws {
        let meBody = try Fixture.data("me.new.200")
        StubURLProtocol.setHandler { _ in .json(200, meBody) }
        let (client, _) = try makeClient(tokens: oldTokens)

        let me = try await client.send(APIEndpoints.me(), as: Me.self)

        XCTAssertEqual(me.phone, "+40712345678")
        XCTAssertEqual(StubURLProtocol.requests.count, 1)
        XCTAssertEqual(StubURLProtocol.requests.first?.method, "GET")
        XCTAssertEqual(StubURLProtocol.requests.first?.authorization, "Bearer access-1")
    }

    func testDoesNotAttachTokenToPublicEndpoints() async throws {
        let body = try Fixture.data("categories.200")
        StubURLProtocol.setHandler { _ in .json(200, body) }
        let (client, _) = try makeClient(tokens: oldTokens)

        let categories = try await client.send(APIEndpoints.categories(), as: [CatalogCategory].self)

        XCTAssertEqual(categories.count, 8)
        XCTAssertNil(StubURLProtocol.requests.first?.authorization)
    }

    func testAuthenticatedRequestWithoutSessionFailsWithoutNetworkCall() async throws {
        StubURLProtocol.setHandler { _ in .empty(200) }
        let (client, _) = try makeClient(tokens: nil)

        await assertThrows(.unauthorized) {
            _ = try await client.send(APIEndpoints.me(), as: Me.self)
        }
        XCTAssertTrue(StubURLProtocol.requests.isEmpty)
    }

    // MARK: - Refresh on 401

    func testRefreshesOnceAndRetriesOnceAfter401() async throws {
        try installServer(refreshResponse: .json(200, Fixture.data("auth_refresh.200")))
        let clock = TestNow()
        let (client, store) = try makeClient(session: StoredSession(tokens: oldTokens), clock: clock)

        let me = try await client.send(APIEndpoints.me(), as: Me.self)

        XCTAssertEqual(me.id, "0193f6a0-2a00-7000-8000-000000000001")
        XCTAssertEqual(StubURLProtocol.requestCount(path: refreshPath), 1)
        XCTAssertEqual(StubURLProtocol.requestCount(path: mePath), 2)

        // The request was first sent with the old token, then with the new one.
        let meRequests = StubURLProtocol.requests.filter { $0.path == mePath }
        XCTAssertEqual(meRequests.map(\.authorization), ["Bearer access-1", "Bearer " + refreshedAccessToken])

        // The refresh call carries the refresh token and no access token.
        let refreshRequest = try XCTUnwrap(StubURLProtocol.requests.first { $0.path == refreshPath })
        XCTAssertEqual(refreshRequest.method, "POST")
        XCTAssertNil(refreshRequest.authorization)
        let refreshBody = try XCTUnwrap(refreshRequest.body)
        let refreshObject = try JSONSerialization.jsonObject(with: refreshBody) as? [String: String]
        XCTAssertEqual(refreshObject, ["refreshToken": "refresh-1"])

        // The rotated pair was stored as one value, with its expiry.
        let stored = try XCTUnwrap(try store.load())
        XCTAssertEqual(stored.accessToken, refreshedAccessToken)
        XCTAssertEqual(stored.refreshToken, "fixture-refresh-token-2")
        XCTAssertEqual(stored.expiresAt, clock.now.addingTimeInterval(900))
    }

    func testConcurrent401sRefreshOnlyOnce() async throws {
        try installServer(
            refreshResponse: .json(200, Fixture.data("auth_refresh.200")),
            refreshDelay: 0.1
        )
        let (client, store) = try makeClient(tokens: oldTokens)
        let requestCount = 8

        let phones = try await withThrowingTaskGroup(of: String.self) { group -> [String] in
            for _ in 0..<requestCount {
                group.addTask {
                    try await client.send(APIEndpoints.me(), as: Me.self).phone
                }
            }
            var results: [String] = []
            for try await phone in group {
                results.append(phone)
            }
            return results
        }

        XCTAssertEqual(phones.count, requestCount)
        XCTAssertEqual(StubURLProtocol.requestCount(path: refreshPath), 1)
        XCTAssertEqual(try store.load()?.accessToken, refreshedAccessToken)
        // No request was retried more than once.
        XCTAssertLessThanOrEqual(StubURLProtocol.requestCount(path: mePath), requestCount * 2)
    }

    // MARK: - Which refresh failures end the session (§7.1)

    func testRefreshRejectedWith400Or401Or403ClearsSessionAndSignalsExpiry() async throws {
        for status in [400, 401, 403] {
            try installServer(refreshResponse: .problem(status, code: "REFRESH_TOKEN_INVALID"))
            let (client, store) = try makeClient(tokens: oldTokens)

            await assertThrows(.unauthorized) {
                _ = try await client.send(APIEndpoints.me(), as: Me.self)
            }

            XCTAssertNil(try store.load(), "status \(status)")
            XCTAssertEqual(StubURLProtocol.requestCount(path: refreshPath), 1, "status \(status)")
            // The original request is not repeated after a rejected refresh.
            XCTAssertEqual(StubURLProtocol.requestCount(path: mePath), 1, "status \(status)")
            await assertSessionExpirySignalled(client)
        }
    }

    func testRefreshAnswered503KeepsSession() async throws {
        try installServer(refreshResponse: .problem(503, code: "SERVICE_UNAVAILABLE"))
        let (client, store) = try makeClient(tokens: oldTokens)

        await assertThrows(AppError(code: "SERVICE_UNAVAILABLE", status: 503)) {
            _ = try await client.send(APIEndpoints.me(), as: Me.self)
        }

        XCTAssertEqual(try store.load()?.tokens, oldTokens)
        XCTAssertEqual(StubURLProtocol.requestCount(path: mePath), 1)
    }

    func testRefreshAnswered429KeepsSessionAndCarriesRetryAfter() async throws {
        let body = try Fixture.data("problem_rate_limited.429")
        try installServer(
            refreshResponse: .httpWithHeaders(
                status: 429,
                body: body,
                headers: ["Content-Type": "application/problem+json", "Retry-After": "17"]
            )
        )
        let (client, store) = try makeClient(tokens: oldTokens)

        let error = await appError {
            _ = try await client.send(APIEndpoints.me(), as: Me.self)
        }

        XCTAssertEqual(error?.code, AppError.Code.rateLimited)
        XCTAssertEqual(error?.status, 429)
        XCTAssertEqual(error?.retryAfterSeconds, 17)
        XCTAssertEqual(try store.load()?.tokens, oldTokens)
    }

    func testRefreshAnsweredWithUnreadableErrorPageKeepsSession() async throws {
        try installServer(
            refreshResponse: .http(status: 502, body: Data("<html>Bad gateway</html>".utf8), contentType: "text/html")
        )
        let (client, store) = try makeClient(tokens: oldTokens)

        await assertThrows(AppError(code: AppError.Code.unknown, status: 502)) {
            _ = try await client.send(APIEndpoints.me(), as: Me.self)
        }
        XCTAssertEqual(try store.load()?.tokens, oldTokens)
    }

    func testRefresh2xxWithoutTokensIsTransientAndKeepsSession() async throws {
        try installServer(refreshResponse: .json(200, Data("{}".utf8)))
        let (client, store) = try makeClient(tokens: oldTokens)

        await assertThrows(.decoding) {
            _ = try await client.send(APIEndpoints.me(), as: Me.self)
        }
        XCTAssertEqual(try store.load()?.tokens, oldTokens)
    }

    func testConnectivityFailureDuringRefreshKeepsSession() async throws {
        try installServer(refreshResponse: .failure(URLError(.notConnectedToInternet)))
        let (client, store) = try makeClient(tokens: oldTokens)

        await assertThrows(.network) {
            _ = try await client.send(APIEndpoints.me(), as: Me.self)
        }
        XCTAssertEqual(try store.load()?.tokens, oldTokens)
    }

    func testConcurrentRequestsWithRejectedRefreshAllFailAndRefreshOnce() async throws {
        try installServer(
            refreshResponse: .problem(401, code: "REFRESH_TOKEN_INVALID"),
            refreshDelay: 0.1
        )
        let (client, store) = try makeClient(tokens: oldTokens)

        let failures = await withTaskGroup(of: Bool.self) { group -> Int in
            for _ in 0..<5 {
                group.addTask {
                    do {
                        _ = try await client.send(APIEndpoints.me(), as: Me.self)
                        return false
                    } catch {
                        return (error as? AppError) == .unauthorized
                    }
                }
            }
            var count = 0
            for await failed in group where failed {
                count += 1
            }
            return count
        }

        XCTAssertEqual(failures, 5)
        XCTAssertNil(try store.load())
        XCTAssertEqual(StubURLProtocol.requestCount(path: refreshPath), 1)
    }

    // MARK: - Second 401 (§7.1, I-9)

    func testSecond401AfterSuccessfulRefreshClearsSessionAndSignalsExpiry() async throws {
        let refreshBody = try Fixture.data("auth_refresh.200")
        let refreshPath = self.refreshPath
        StubURLProtocol.setHandler { request in
            if request.path == refreshPath {
                return .json(200, refreshBody)
            }
            return .problem(401, code: "TOKEN_EXPIRED")
        }
        let (client, store) = try makeClient(tokens: oldTokens)

        await assertThrows(AppError(code: "TOKEN_EXPIRED", status: 401)) {
            _ = try await client.send(APIEndpoints.me(), as: Me.self)
        }
        // Not retried a second time.
        XCTAssertEqual(StubURLProtocol.requestCount(path: refreshPath), 1)
        XCTAssertEqual(StubURLProtocol.requestCount(path: mePath), 2)
        XCTAssertNil(try store.load())
        await assertSessionExpirySignalled(client)
    }

    func test401OnPublicEndpointDoesNotRefresh() async throws {
        StubURLProtocol.setHandler { _ in .problem(401, code: "SOMETHING") }
        let (client, store) = try makeClient(tokens: oldTokens)

        await assertThrows(AppError(code: "SOMETHING", status: 401)) {
            _ = try await client.send(
                APIEndpoints.verifyOTP(challengeId: "c", code: "000000"),
                as: AuthSession.self
            )
        }
        XCTAssertEqual(StubURLProtocol.requests.count, 1)
        XCTAssertEqual(try store.load()?.tokens, oldTokens)
    }

    // MARK: - Logout and session ownership (§7.1, X-3)

    func testLogoutDuringInFlightRefreshDoesNotRestoreTokens() async throws {
        let refreshStarted = expectation(description: "refresh started")
        try installServer(
            refreshResponse: .json(200, Fixture.data("auth_refresh.200")),
            refreshDelay: 0.5,
            onRefresh: { refreshStarted.fulfill() }
        )
        let (client, store) = try makeClient(tokens: oldTokens)

        let request = Task {
            try await client.send(APIEndpoints.me(), as: Me.self)
        }
        await fulfillment(of: [refreshStarted], timeout: 5)

        // Logout while the refresh response is still on its way.
        await client.sessionManager.signOut()
        XCTAssertNil(try store.load())

        do {
            _ = try await request.value
            XCTFail("The request must not succeed after logout")
        } catch {
            XCTAssertEqual(error as? AppError, .unauthorized)
        }

        // The refreshed pair arrived after logout and was discarded.
        XCTAssertNil(try store.load())
        let hasSession = await client.sessionManager.hasSession()
        XCTAssertFalse(hasSession)
    }

    func testLogoutSendsTheOldTokenAndNeverRefreshes() async throws {
        let logoutPath = self.logoutPath
        StubURLProtocol.setHandler { request in
            if request.path == logoutPath {
                // Even an expired token: logout must not start a refresh.
                return .problem(401, code: "TOKEN_EXPIRED")
            }
            return .problem(404, code: "NOT_FOUND")
        }
        let (client, store) = try makeClient(tokens: oldTokens)

        await client.sessionManager.signOut()

        XCTAssertNil(try store.load())
        XCTAssertEqual(StubURLProtocol.requestCount(path: refreshPath), 0)
        let logout = try XCTUnwrap(StubURLProtocol.requests.first { $0.path == logoutPath })
        XCTAssertEqual(logout.method, "POST")
        XCTAssertEqual(logout.authorization, "Bearer access-1")
    }

    func testEstablishStoresTheSessionWithItsExpiry() async throws {
        let clock = TestNow()
        let (client, store) = try makeClient(session: nil, clock: clock)

        try await client.sessionManager.establish(oldTokens)

        let stored = try XCTUnwrap(try store.load())
        XCTAssertEqual(stored.tokens, oldTokens)
        XCTAssertEqual(stored.expiresAt, clock.now.addingTimeInterval(900))
        let hasSession = await client.sessionManager.hasSession()
        XCTAssertTrue(hasSession)
    }

    // MARK: - Proactive refresh (§7.1, X-10)

    func testRefreshesBeforeTheRequestWhenTheTokenExpiresWithin60Seconds() async throws {
        try installServer(refreshResponse: .json(200, Fixture.data("auth_refresh.200")))
        let clock = TestNow()
        let session = StoredSession(tokens: oldTokens, expiresAt: clock.now.addingTimeInterval(30))
        let (client, store) = try makeClient(session: session, clock: clock)

        _ = try await client.send(APIEndpoints.me(), as: Me.self)

        // One refresh first, then a single request with the new token.
        XCTAssertEqual(StubURLProtocol.requests.map(\.path), [refreshPath, mePath])
        XCTAssertEqual(StubURLProtocol.requests.last?.authorization, "Bearer " + refreshedAccessToken)
        XCTAssertEqual(try store.load()?.accessToken, refreshedAccessToken)
    }

    func testNoProactiveRefreshWhenTheTokenIsValidLongEnough() async throws {
        let meBody = try Fixture.data("me.new.200")
        StubURLProtocol.setHandler { _ in .json(200, meBody) }
        let clock = TestNow()
        let session = StoredSession(tokens: oldTokens, expiresAt: clock.now.addingTimeInterval(120))
        let (client, _) = try makeClient(session: session, clock: clock)

        _ = try await client.send(APIEndpoints.me(), as: Me.self)

        XCTAssertEqual(StubURLProtocol.requests.map(\.path), [mePath])
    }

    func testTransientProactiveRefreshFailureSendsTheCurrentToken() async throws {
        let meBody = try Fixture.data("me.new.200")
        let refreshPath = self.refreshPath
        StubURLProtocol.setHandler { request in
            if request.path == refreshPath {
                return .problem(503, code: "SERVICE_UNAVAILABLE")
            }
            return .json(200, meBody)
        }
        let clock = TestNow()
        let session = StoredSession(tokens: oldTokens, expiresAt: clock.now.addingTimeInterval(10))
        let (client, store) = try makeClient(session: session, clock: clock)

        _ = try await client.send(APIEndpoints.me(), as: Me.self)

        XCTAssertEqual(StubURLProtocol.requests.map(\.path), [refreshPath, mePath])
        XCTAssertEqual(StubURLProtocol.requests.last?.authorization, "Bearer access-1")
        XCTAssertEqual(try store.load()?.tokens, oldTokens)
    }

    // MARK: - Request headers (§7.2)

    func testIdempotencyKeyOnMutatingRequestsOnly() async throws {
        let meBody = try Fixture.data("me.new.200")
        StubURLProtocol.setHandler { request in
            if request.method == "PUT" {
                return StubResponse.empty(204)
            }
            return StubResponse.json(200, meBody)
        }
        let (client, _) = try makeClient(tokens: oldTokens)

        _ = try await client.send(APIEndpoints.me(), as: Me.self)
        _ = try await client.send(APIEndpoints.updateMe(MeUpdate(displayName: "Ioana")), as: Me.self)
        try await client.sendExpectingNoContent(
            APIEndpoints.setConsents([ConsentInput(purpose: .terms, granted: true, policyVersion: "2026-11")])
        )

        let requests = StubURLProtocol.requests
        XCTAssertEqual(requests.map(\.method), ["GET", "PATCH", "PUT"])
        XCTAssertNil(requests[0].idempotencyKey)
        let patchKey = try XCTUnwrap(requests[1].idempotencyKey)
        let putKey = try XCTUnwrap(requests[2].idempotencyKey)
        XCTAssertNotNil(UUID(uuidString: patchKey))
        XCTAssertNotNil(UUID(uuidString: putKey))
        // A new key for every logical call.
        XCTAssertNotEqual(patchKey, putKey)
    }

    func testIdempotencyKeyIsStableAcrossThe401Retry() async throws {
        let refreshBody = try Fixture.data("auth_refresh.200")
        let meBody = try Fixture.data("me.new.200")
        let refreshPath = self.refreshPath
        let validAuthorization = "Bearer " + refreshedAccessToken
        StubURLProtocol.setHandler { request in
            if request.path == refreshPath {
                return .json(200, refreshBody)
            }
            if request.authorization == validAuthorization {
                return .json(200, meBody)
            }
            return .problem(401, code: "TOKEN_EXPIRED")
        }
        let (client, _) = try makeClient(tokens: oldTokens)

        _ = try await client.send(APIEndpoints.updateMe(MeUpdate(displayName: "Ioana")), as: Me.self)
        _ = try await client.send(APIEndpoints.updateMe(MeUpdate(displayName: "Ana")), as: Me.self)

        let patches = StubURLProtocol.requests.filter { $0.path == mePath }
        XCTAssertEqual(patches.count, 3)
        // The first call was sent twice (401, then retry) with the same key.
        XCTAssertNotNil(patches[0].idempotencyKey)
        XCTAssertEqual(patches[0].idempotencyKey, patches[1].idempotencyKey)
        // The next logical call has a new key.
        XCTAssertNotEqual(patches[2].idempotencyKey, patches[0].idempotencyKey)
    }

    func testPublicPostCarriesIdempotencyKeyAndEveryRequestAcceptLanguage() async throws {
        let body = try Fixture.data("auth_otp_request.202")
        StubURLProtocol.setHandler { _ in .json(202, body) }
        let (client, _) = try makeClient(tokens: nil)

        _ = try await client.send(APIEndpoints.requestOTP(phone: "+40712345678"), as: OTPChallenge.self)

        let request = try XCTUnwrap(StubURLProtocol.requests.first)
        XCTAssertNotNil(request.idempotencyKey)
        let language = try XCTUnwrap(request.acceptLanguage)
        XCTAssertTrue(["ro", "en"].contains(language))
    }

    // MARK: - Error mapping

    func testProblemResponseBecomesAppError() async throws {
        let body = try Fixture.data("problem_otp_invalid.422")
        StubURLProtocol.setHandler { _ in
            .http(status: 422, body: body, contentType: "application/problem+json")
        }
        let (client, _) = try makeClient(tokens: nil)

        await assertThrows(AppError(code: "OTP_INVALID", status: 422)) {
            _ = try await client.send(
                APIEndpoints.verifyOTP(challengeId: "c", code: "000000"),
                as: AuthSession.self
            )
        }
    }

    func testRateLimitedProblemCarriesRetryAfterFromTheBody() async throws {
        let body = try Fixture.data("problem_rate_limited.429")
        StubURLProtocol.setHandler { _ in
            .http(status: 429, body: body, contentType: "application/problem+json")
        }
        let (client, _) = try makeClient(tokens: nil)

        await assertThrows(AppError(code: "RATE_LIMITED", status: 429, retryAfterSeconds: 60)) {
            _ = try await client.send(APIEndpoints.requestOTP(phone: "+40712345678"), as: OTPChallenge.self)
        }
    }

    func testRetryAfterHeaderWinsOverTheBody() async throws {
        let body = try Fixture.data("problem_rate_limited.429")
        StubURLProtocol.setHandler { _ in
            .httpWithHeaders(
                status: 429,
                body: body,
                headers: ["Content-Type": "application/problem+json", "Retry-After": "120"]
            )
        }
        let (client, _) = try makeClient(tokens: nil)

        let error = await appError {
            _ = try await client.send(APIEndpoints.requestOTP(phone: "+40712345678"), as: OTPChallenge.self)
        }
        XCTAssertEqual(error?.retryAfterSeconds, 120)
    }

    func testNoConnectionBecomesNetworkError() async throws {
        StubURLProtocol.setHandler { _ in .failure(URLError(.notConnectedToInternet)) }
        let (client, _) = try makeClient(tokens: nil)

        await assertThrows(.network) {
            _ = try await client.send(APIEndpoints.requestOTP(phone: "+40712345678"), as: OTPChallenge.self)
        }
    }

    func testTimeoutBecomesTimeoutError() async throws {
        StubURLProtocol.setHandler { _ in .failure(URLError(.timedOut)) }
        let (client, _) = try makeClient(tokens: nil)

        await assertThrows(.timeout) {
            _ = try await client.send(APIEndpoints.requestOTP(phone: "+40712345678"), as: OTPChallenge.self)
        }
    }

    /// I-2: a rejected server identity (pin mismatch) makes URLSession
    /// report `.cancelled`. That must be an error the UI shows, not a
    /// `CancellationError` that view models ignore.
    func testSessionCancellationWithoutTaskCancellationIsAnError() async throws {
        StubURLProtocol.setHandler { _ in .failure(URLError(.cancelled)) }
        let (client, _) = try makeClient(tokens: nil)

        await assertThrows(.untrustedServer) {
            _ = try await client.send(APIEndpoints.requestOTP(phone: "+40712345678"), as: OTPChallenge.self)
        }
    }

    func testUndecodableSuccessBodyBecomesDecodingError() async throws {
        StubURLProtocol.setHandler { _ in .json(200, Data("[]".utf8)) }
        let (client, _) = try makeClient(tokens: nil)

        await assertThrows(.decoding) {
            _ = try await client.send(APIEndpoints.requestOTP(phone: "+40712345678"), as: OTPChallenge.self)
        }
    }

    func testAcceptedResponseDecodes() async throws {
        let body = try Fixture.data("auth_otp_request.202")
        StubURLProtocol.setHandler { _ in .json(202, body) }
        let (client, _) = try makeClient(tokens: nil)

        let challenge = try await client.send(
            APIEndpoints.requestOTP(phone: "+40712345678"),
            as: OTPChallenge.self
        )

        XCTAssertEqual(challenge.retryAfterSeconds, 30)
        XCTAssertEqual(StubURLProtocol.requests.first?.path, "/v1/auth/otp/request")
    }

    func testNoContentResponseSucceeds() async throws {
        StubURLProtocol.setHandler { _ in .empty(204) }
        let (client, _) = try makeClient(tokens: oldTokens)

        try await client.sendExpectingNoContent(
            APIEndpoints.setConsents([ConsentInput(purpose: .terms, granted: true, policyVersion: "2026-11")])
        )

        XCTAssertEqual(StubURLProtocol.requests.first?.method, "PUT")
        XCTAssertEqual(StubURLProtocol.requests.first?.path, "/v1/me/consents")
        XCTAssertEqual(StubURLProtocol.requests.first?.authorization, "Bearer access-1")
    }
}
