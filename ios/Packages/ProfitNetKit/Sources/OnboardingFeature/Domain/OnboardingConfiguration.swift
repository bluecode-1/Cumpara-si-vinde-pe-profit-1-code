import Foundation

/// Values of the onboarding flow that come from the build configuration
/// (docs/06-flux-onboarding.md §3 and §7.6), never from constants in code.
public struct OnboardingConfiguration: Equatable, Sendable {
    /// The policy version sent with every consent (`POLICY_VERSION`).
    public let policyVersion: String
    /// The Terms and conditions document (`LEGAL_TERMS_URL`).
    public let termsURL: URL
    /// The Privacy policy document (`LEGAL_PRIVACY_URL`).
    public let privacyURL: URL

    public init(policyVersion: String, termsURL: URL, privacyURL: URL) {
        self.policyVersion = policyVersion
        self.termsURL = termsURL
        self.privacyURL = privacyURL
    }
}
