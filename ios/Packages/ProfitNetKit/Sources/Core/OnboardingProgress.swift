import Foundation

/// The steps of the onboarding flow, in order. The raw value is persisted.
public enum OnboardingStep: String, Codable, Sendable, CaseIterable {
    case welcome
    case phone
    case code
    case consents
    case name
    case location
    case interests
    case completed

    /// Steps that are only reachable with a valid session.
    public var requiresSession: Bool {
        switch self {
        case .welcome, .phone, .code:
            return false
        case .consents, .name, .location, .interests, .completed:
            return true
        }
    }
}

/// Locally persisted onboarding state, used to resume the flow.
public struct OnboardingProgress: Equatable, Sendable {
    public var step: OnboardingStep
    /// E.164 phone number entered by the user. Kept only until the code was
    /// verified (docs/06 §7.5); `nil` afterwards.
    public var phone: String?
    /// Display name known so far (used for the greeting on the home screen).
    public var displayName: String?
    /// When the progress was last saved. Set by the store when loading;
    /// ignored when saving.
    public var updatedAt: Date?

    public init(
        step: OnboardingStep,
        phone: String? = nil,
        displayName: String? = nil,
        updatedAt: Date? = nil
    ) {
        self.step = step
        self.phone = phone
        self.displayName = displayName
        self.updatedAt = updatedAt
    }

    /// How long a session-less progress row (and the phone number in it) is
    /// kept: 24 hours.
    public static let sessionlessLifetime: TimeInterval = 24 * 60 * 60

    /// True when the progress was saved more than `sessionlessLifetime` ago.
    /// A row without a timestamp is treated as expired.
    public func isExpired(at now: Date) -> Bool {
        guard let updatedAt else {
            return true
        }
        return now.timeIntervalSince(updatedAt) > OnboardingProgress.sessionlessLifetime
    }
}
