import Core
import Foundation

/// The HTTP client used by all repositories.
///
/// - Attaches the access token to authenticated endpoints, refreshing it
///   first when it is about to expire.
/// - On 401 performs one serialised refresh and repeats the request once. A
///   second 401 ends the session.
/// - Sends `Idempotency-Key` on `POST`, `PUT` and `PATCH`: a new UUID per
///   logical call, reused when the call is repeated after a 401.
/// - Maps `application/problem+json` and transport failures to `AppError`.
///   Every error thrown by `send` is an `AppError` (or `CancellationError`).
public final class APIClient: Sendable {
    /// Emits a value every time the session ended on its own: the refresh
    /// was rejected, or a request got a second 401 after a refresh. The app
    /// listens and routes the user back to Welcome. Logout does not emit.
    /// An `AsyncStream` supports a single consumer.
    public let sessionExpired: AsyncStream<Void>

    /// The owner of the session. Repositories use it to store the tokens
    /// after verification and to log out.
    public let sessionManager: SessionManager

    private let transport: HTTPTransport
    private let logger: AppLogger

    /// - Parameters:
    ///   - baseURL: For example `https://api.profitnet.example/v1`.
    ///   - session: The session to use. Pass one created with
    ///     `PinningDelegate` as its delegate to enable public-key pinning.
    ///   - tokenStore: Where the session tokens live.
    ///   - logger: Diagnostics; never receives user data.
    ///   - now: The clock used for token expiry (replaced in tests).
    public init(
        baseURL: URL,
        session: URLSession,
        tokenStore: TokenStore,
        logger: AppLogger = .disabled,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        let (stream, continuation) = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
        self.sessionExpired = stream
        let transport = HTTPTransport(baseURL: baseURL, session: session, logger: logger)
        self.transport = transport
        self.logger = logger
        self.sessionManager = SessionManager(
            tokenStore: tokenStore,
            transport: transport,
            logger: logger,
            now: now,
            onSessionExpired: {
                continuation.yield(())
            }
        )
    }

    /// Performs the call and decodes the JSON response body.
    public func send<Response: Decodable>(
        _ endpoint: Endpoint,
        as type: Response.Type = Response.self
    ) async throws -> Response {
        let body = try await perform(endpoint)
        do {
            return try JSONCoding.makeDecoder().decode(Response.self, from: body)
        } catch {
            logger.error(.network, "response_decoding_failed", operation: endpoint.path, error: error)
            throw AppError.decoding
        }
    }

    /// Performs a call whose successful response has no body (204).
    public func sendExpectingNoContent(_ endpoint: Endpoint) async throws {
        _ = try await perform(endpoint)
    }

    private func perform(_ endpoint: Endpoint) async throws -> Data {
        var accessToken: String?
        if endpoint.requiresAuth {
            guard let token = try await sessionManager.accessTokenForRequest() else {
                throw AppError.unauthorized
            }
            accessToken = token
        }

        // One key per logical call; the repeat after a 401 reuses it.
        let idempotencyKey: String? = endpoint.method.isMutating ? UUID().uuidString : nil

        var (data, response) = try await transport.perform(
            endpoint,
            accessToken: accessToken,
            idempotencyKey: idempotencyKey
        )

        if response.statusCode == 401, endpoint.requiresAuth {
            let newToken = try await sessionManager.refreshedAccessToken(replacing: accessToken)
            (data, response) = try await transport.perform(
                endpoint,
                accessToken: newToken,
                idempotencyKey: idempotencyKey
            )
            if response.statusCode == 401 {
                // Still unauthorized with a fresh token: the session is over.
                await sessionManager.expireSession(usingAccessToken: newToken)
            }
        }

        guard (200..<300).contains(response.statusCode) else {
            logger.info(.network, "request_failed_status", operation: endpoint.path, status: response.statusCode)
            throw ProblemDecoder.error(from: data, response: response)
        }
        return data
    }
}
