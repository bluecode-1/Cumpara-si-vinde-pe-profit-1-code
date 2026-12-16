import Foundation

/// The single error type surfaced to the UI.
///
/// `code` is the stable machine-readable string from `application/problem+json`
/// (or one of the client-side codes below). User-facing text is looked up in
/// the app's string resources from `code` and `status`; server `detail` is
/// never shown.
public struct AppError: Error, Equatable, Hashable, Sendable {
    public let code: String
    public let status: Int?
    /// Seconds to wait before trying again. Set for rate-limited responses
    /// (from the `Retry-After` header, else the problem body, else
    /// `defaultRetryAfterSeconds`).
    public let retryAfterSeconds: Int?
    /// Field-level validation messages (`errors` of the problem body), keyed
    /// by field name. The messages are never shown; only the keys are used.
    public let fieldErrors: [String: [String]]

    public init(
        code: String,
        status: Int? = nil,
        retryAfterSeconds: Int? = nil,
        fieldErrors: [String: [String]] = [:]
    ) {
        self.code = code
        self.status = status
        self.retryAfterSeconds = retryAfterSeconds
        self.fieldErrors = fieldErrors
    }

    /// The wait used when a rate-limited response carries no retry value.
    /// The same default is used on all platforms (docs/06 §7.3).
    public static let defaultRetryAfterSeconds = 60

    /// Known error codes. Server codes are upper snake case as in the contract.
    public enum Code {
        public static let otpInvalid = "OTP_INVALID"
        public static let rateLimited = "RATE_LIMITED"
        public static let validationFailed = "VALIDATION_FAILED"
        /// Server: the refresh token was rejected.
        public static let refreshTokenInvalid = "REFRESH_TOKEN_INVALID"
        /// Client-side: the request never reached the server.
        public static let network = "NETWORK"
        /// Client-side: the connection timed out.
        public static let timeout = "TIMEOUT"
        /// There is no valid session (refresh rejected, no tokens, or a 401).
        public static let unauthorized = "UNAUTHORIZED"
        /// Client-side: a response body could not be decoded.
        public static let decoding = "DECODING"
        /// Client-side: the secure storage or the local database failed.
        public static let storage = "STORAGE"
        /// Client-side: the server's identity was not accepted (certificate
        /// pinning or trust evaluation failed).
        public static let untrustedServer = "UNTRUSTED_SERVER"
        /// Client-side: anything else.
        public static let unknown = "UNKNOWN"
    }

    public static let network = AppError(code: Code.network)
    public static let timeout = AppError(code: Code.timeout)
    public static let unauthorized = AppError(code: Code.unauthorized, status: 401)
    public static let decoding = AppError(code: Code.decoding)
    public static let storage = AppError(code: Code.storage)
    public static let untrustedServer = AppError(code: Code.untrustedServer)
    public static let unknown = AppError(code: Code.unknown)

    /// True for `RATE_LIMITED` and for any 429 response.
    public var isRateLimited: Bool {
        code == Code.rateLimited || status == 429
    }

    /// The wait to apply after a rate-limited response.
    public var effectiveRetryAfterSeconds: Int {
        max(0, retryAfterSeconds ?? AppError.defaultRetryAfterSeconds)
    }

    /// Wraps any thrown error into an `AppError`.
    public static func wrapping(_ error: Error) -> AppError {
        if let appError = error as? AppError {
            return appError
        }
        return .unknown
    }
}
