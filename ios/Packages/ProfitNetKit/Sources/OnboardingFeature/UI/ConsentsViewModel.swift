import Core
import DesignSystem
import Foundation
import Observation

public struct ConsentsScreenState: Equatable, Sendable {
    // Required.
    public var terms: Bool = false
    public var privacy: Bool = false
    // Optional; unchecked by default (consent cannot be presumed).
    public var marketing: Bool = false
    public var analytics: Bool = false
    public var aiPhotoProcessing: Bool = false

    public var isSubmitting: Bool = false
    public var error: ScreenError?

    public init() {}

    public var canContinue: Bool {
        terms && privacy
    }
}

@MainActor
@Observable
public final class ConsentsViewModel {
    public var state = ConsentsScreenState()

    @ObservationIgnored public var onSaved: () -> Void = {}

    /// The Terms and conditions document, opened in the browser.
    public let termsURL: URL
    /// The Privacy policy document, opened in the browser.
    public let privacyURL: URL

    private let repository: OnboardingRepository
    private let policyVersion: String

    public init(repository: OnboardingRepository, configuration: OnboardingConfiguration) {
        self.repository = repository
        self.policyVersion = configuration.policyVersion
        self.termsURL = configuration.termsURL
        self.privacyURL = configuration.privacyURL
    }

    /// The consents as sent to `PUT /me/consents`.
    public var consentInputs: [ConsentInput] {
        [
            ConsentInput(purpose: .terms, granted: state.terms, policyVersion: policyVersion),
            ConsentInput(purpose: .privacy, granted: state.privacy, policyVersion: policyVersion),
            ConsentInput(purpose: .marketing, granted: state.marketing, policyVersion: policyVersion),
            ConsentInput(purpose: .analytics, granted: state.analytics, policyVersion: policyVersion),
            ConsentInput(
                purpose: .aiPhotoProcessing,
                granted: state.aiPhotoProcessing,
                policyVersion: policyVersion
            ),
        ]
    }

    public func submit() async {
        guard state.canContinue, !state.isSubmitting else {
            return
        }
        state.error = nil
        state.isSubmitting = true
        do {
            try await repository.saveConsents(consentInputs)
            state.isSubmitting = false
            onSaved()
        } catch is CancellationError {
            state.isSubmitting = false
        } catch {
            state.isSubmitting = false
            state.error = ScreenError(ErrorMessages.key(for: error))
        }
    }
}
