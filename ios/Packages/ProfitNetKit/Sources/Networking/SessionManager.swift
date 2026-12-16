import Core
import Foundation

/// The single owner of the session: every save, clear and refresh of the
/// tokens goes through this actor (docs/06-flux-onboarding.md §7.1).
///
/// **Single-flight refresh.** When several requests receive 401 at the same
/// time, the first one starts `POST /auth/refresh`; the others await the same
/// task. A request that arrives after the refresh finished notices that the
/// stored access token is no longer the one it failed with and reuses the new
/// token without another refresh.
///
/// **Generation counter.** Establishing or ending a session increments
/// `generation`. A refresh remembers the generation it started in and saves
/// its result only if the generation is unchanged, so a refresh that is in
/// flight during logout cannot bring the closed session back.
///
/// **When the session ends.** Only when the server rejects the refresh with
/// 400, 401 or 403, or when the request repeated after a successful refresh
/// still gets 401. Every other refresh failure (5xx, 429, unreadable body,
/// connectivity) is transient: the session is kept and the caller gets the
/// corresponding error.
public actor SessionManager {
    /// An access token that expires within this many seconds is refreshed
    /// before the request is sent.
    public static let proactiveRefreshWindow: TimeInterval = 60

    private let tokenStore: TokenStore
    private let transport: HTTPTransport
    private let logger: AppLogger
    private let now: @Sendable () -> Date
    private let onSessionExpired: @Sendable () -> Void

    private var generation = 0
    private var refreshTask: Task<String, Error>?
    private var refreshTaskID = 0

    init(
        tokenStore: TokenStore,
        transport: HTTPTransport,
        logger: AppLogger,
        now: @escaping @Sendable () -> Date,
        onSessionExpired: @escaping @Sendable () -> Void
    ) {
        self.tokenStore = tokenStore
        self.transport = transport
        self.logger = logger
        self.now = now
        self.onSessionExpired = onSessionExpired
    }

    // MARK: - Session ownership

    /// Whether tokens are stored. A storage read failure is logged and
    /// reported as "no session"; nothing is deleted in that case.
    public func hasSession() -> Bool {
        do {
            return try tokenStore.load() != nil
        } catch {
            logger.error(.storage, "token_read_failed", error: error)
            return false
        }
    }

    /// Stores the tokens of a new session (after `POST /auth/otp/verify`).
    /// Throws `AppError.storage` if the secure storage fails.
    public func establish(_ tokens: TokenPair) throws {
        generation += 1
        refreshTask = nil
        do {
            try tokenStore.save(StoredSession(tokens: tokens, issuedAt: now()))
        } catch {
            logger.error(.storage, "token_save_failed", error: error)
            throw AppError.storage
        }
    }

    /// Deletes the local session without calling the server and without
    /// signalling expiry. Used at launch (first run after install, UI-test
    /// reset).
    public func clear() {
        endSession()
    }

    /// Logout: ends the local session first, then tells the server
    /// (`POST /auth/logout`) with the access token the session had. The call
    /// is best effort and deliberately bypasses refresh-on-401: a logout must
    /// never start a refresh.
    public func signOut() async {
        var accessToken: String?
        do {
            accessToken = try tokenStore.load()?.accessToken
        } catch {
            logger.error(.storage, "token_read_failed", error: error)
        }
        endSession()

        guard let accessToken else {
            return
        }
        let endpoint = APIEndpoints.logout()
        do {
            let (_, response) = try await transport.perform(
                endpoint,
                accessToken: accessToken,
                idempotencyKey: UUID().uuidString
            )
            logger.info(.session, "logout_sent", operation: endpoint.path, status: response.statusCode)
        } catch {
            // The refresh token family expires server-side anyway.
            logger.info(.session, "logout_not_delivered", operation: endpoint.path)
        }
    }

    // MARK: - Used by APIClient

    /// The access token to attach to a request, or `nil` when there is no
    /// session. If the token expires within `proactiveRefreshWindow`, it is
    /// refreshed first through the same single-flight mechanism; when that
    /// refresh fails transiently the current token is returned.
    func accessTokenForRequest() async throws -> String? {
        guard let session = try loadSession() else {
            return nil
        }
        guard let expiresAt = session.expiresAt,
              expiresAt.timeIntervalSince(now()) < SessionManager.proactiveRefreshWindow
        else {
            return session.accessToken
        }

        do {
            return try await refreshedAccessToken(replacing: session.accessToken)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            // Rejected refresh: the session is gone. Anything else was
            // transient: send the request with the token we still have.
            guard let current = try loadSession() else {
                throw AppError.unauthorized
            }
            return current.accessToken
        }
    }

    /// Returns a usable access token after a request failed with 401 while
    /// using `failedToken` (or before a request, for a proactive refresh).
    func refreshedAccessToken(replacing failedToken: String?) async throws -> String {
        if let refreshTask {
            return try await refreshTask.value
        }
        if let current = try loadSession()?.accessToken, current != failedToken {
            return current
        }

        let startGeneration = generation
        let task = Task<String, Error> {
            try await self.performRefresh(startGeneration: startGeneration)
        }
        refreshTaskID += 1
        let taskID = refreshTaskID
        refreshTask = task

        let result = await task.result
        // Only forget the task if no newer refresh replaced it meanwhile.
        if refreshTaskID == taskID {
            refreshTask = nil
        }
        return try result.get()
    }

    /// Called when the request repeated after a refresh still got 401 while
    /// using `accessToken`: the session is over (docs/06 §7.1).
    func expireSession(usingAccessToken accessToken: String) {
        var current: StoredSession?
        do {
            current = try tokenStore.load()
        } catch {
            logger.error(.storage, "token_read_failed", error: error)
        }
        // If a different session was established meanwhile, leave it alone.
        guard let current, current.accessToken == accessToken else {
            return
        }
        logger.error(.session, "second_401_after_refresh")
        expire()
    }

    // MARK: - Refresh

    private func performRefresh(startGeneration: Int) async throws -> String {
        guard let current = try loadSession() else {
            // Nothing to refresh with and nothing to clear: the session is
            // already gone (for example a previous refresh was rejected).
            throw AppError.unauthorized
        }

        let endpoint = try APIEndpoints.refresh(refreshToken: current.refreshToken)
        let result: (Data, HTTPURLResponse)
        do {
            result = try await transport.perform(
                endpoint,
                accessToken: nil,
                idempotencyKey: UUID().uuidString
            )
        } catch {
            // Connectivity (or cancellation): transient, the session is kept.
            logger.info(.session, "refresh_failed_transport", operation: endpoint.path)
            throw error
        }
        let data = result.0
        let response = result.1

        // The actor was free while the request was in flight. If the session
        // was ended or replaced meanwhile, this result must not be stored.
        guard generation == startGeneration else {
            logger.info(.session, "refresh_discarded_session_changed", operation: endpoint.path)
            throw AppError.unauthorized
        }

        let status = response.statusCode
        if status == 400 || status == 401 || status == 403 {
            logger.info(.session, "refresh_rejected", operation: endpoint.path, status: status)
            expire()
            throw AppError.unauthorized
        }
        guard (200..<300).contains(status) else {
            logger.info(.session, "refresh_failed_transient", operation: endpoint.path, status: status)
            throw ProblemDecoder.error(from: data, response: response)
        }
        guard let tokens = try? JSONCoding.makeDecoder().decode(TokenPair.self, from: data),
              !tokens.accessToken.isEmpty,
              !tokens.refreshToken.isEmpty
        else {
            // A 2xx without usable tokens is treated as transient as well.
            logger.error(.session, "refresh_response_invalid", operation: endpoint.path, status: status)
            throw AppError.decoding
        }

        do {
            try tokenStore.save(StoredSession(tokens: tokens, issuedAt: now()))
        } catch {
            // The server already rotated the refresh token and the new pair
            // cannot be stored, so the stored session is unusable.
            logger.error(.storage, "token_save_failed", error: error)
            expire()
            throw AppError.unauthorized
        }
        logger.info(.session, "refresh_succeeded", operation: endpoint.path, status: status)
        return tokens.accessToken
    }

    // MARK: - Helpers

    /// Reads the stored session. A storage failure is logged and thrown as
    /// `AppError.storage`; it is not the same as "no session" (`nil`).
    private func loadSession() throws -> StoredSession? {
        do {
            return try tokenStore.load()
        } catch {
            logger.error(.storage, "token_read_failed", error: error)
            throw AppError.storage
        }
    }

    /// Ends the session locally: later refresh results are discarded.
    private func endSession() {
        generation += 1
        refreshTask = nil
        do {
            try tokenStore.clear()
        } catch {
            logger.error(.storage, "token_clear_failed", error: error)
        }
    }

    /// Ends the session and tells the app, which returns to Welcome.
    private func expire() {
        endSession()
        onSessionExpired()
    }
}
