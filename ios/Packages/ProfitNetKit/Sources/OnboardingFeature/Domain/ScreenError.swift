import Core
import DesignSystem
import Foundation

/// An error shown on a screen. Each occurrence has its own identity so that
/// showing the same message twice is still announced twice.
public struct ScreenError: Equatable, Sendable {
    public let key: L10nKey
    public let id: UUID

    public init(_ key: L10nKey, id: UUID = UUID()) {
        self.key = key
        self.id = id
    }
}

/// Maps errors to user-facing message keys (docs/06-flux-onboarding.md §7.8).
/// Server `detail` is never shown.
public enum ErrorMessages {
    public static func key(for error: Error) -> L10nKey {
        let appError = AppError.wrapping(error)
        let code = appError.code
        let status = appError.status ?? 0

        if code == AppError.Code.otpInvalid {
            return .errorOtpInvalid
        }
        if appError.isRateLimited {
            return .errorRateLimited
        }
        if code == AppError.Code.validationFailed {
            return .errorValidation
        }
        if code == AppError.Code.unauthorized
            || code == AppError.Code.refreshTokenInvalid
            || status == 401 {
            return .errorSessionExpired
        }
        if status == 400 || status == 422 {
            // A validation status without a code the app knows.
            return .errorValidation
        }
        if status >= 500 {
            return .errorServer
        }
        if code == AppError.Code.timeout {
            return .errorTimeout
        }
        if code == AppError.Code.network {
            return .errorNetwork
        }
        return .errorGeneric
    }
}
