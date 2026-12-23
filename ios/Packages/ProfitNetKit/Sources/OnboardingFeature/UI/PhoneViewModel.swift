import Core
import DesignSystem
import Foundation
import Observation

public struct PhoneScreenState: Equatable, Sendable {
    /// The national part typed by the user (the `+40` prefix is fixed).
    public var input: String = ""
    public var isSubmitting: Bool = false
    /// Seconds until "Send code" is enabled again after a 429; 0 when it is
    /// enabled.
    public var secondsUntilRetry: Int = 0
    public var error: ScreenError?

    public init() {}

    public var canSubmit: Bool {
        !isSubmitting && secondsUntilRetry == 0
    }
}

@MainActor
@Observable
public final class PhoneViewModel {
    public var state = PhoneScreenState()

    /// Called with the E.164 number and the challenge after the code was sent.
    @ObservationIgnored public var onCodeRequested: (String, OTPChallenge) -> Void = { _, _ in }

    /// Asked before a code is requested. Returns `true` when a code screen
    /// for this E.164 number is still valid and was reopened instead, in
    /// which case no request is sent (docs/06-flux-onboarding.md §7.4).
    @ObservationIgnored public var reopenExistingCode: (String) -> Bool = { _ in false }

    private let repository: OnboardingRepository
    private let now: () -> Date
    @ObservationIgnored private var retryDeadline: Date?

    public init(
        repository: OnboardingRepository,
        prefilledPhone: String? = nil,
        now: @escaping () -> Date = { Date() }
    ) {
        self.repository = repository
        self.now = now
        if let prefilledPhone {
            // Show the national part only; the prefix is displayed separately.
            if prefilledPhone.hasPrefix(PhoneNumberNormalizer.countryPrefix) {
                state.input = String(prefilledPhone.dropFirst(PhoneNumberNormalizer.countryPrefix.count))
            } else {
                state.input = prefilledPhone
            }
        }
    }

    public func submit() async {
        tick()
        guard state.canSubmit else {
            return
        }
        // Invalid numbers show the validation error without a server call.
        guard let phone = PhoneNumberNormalizer.normalize(state.input) else {
            state.error = ScreenError(.phoneErrorInvalid)
            return
        }
        if reopenExistingCode(phone) {
            state.error = nil
            return
        }

        state.error = nil
        state.isSubmitting = true
        do {
            let challenge = try await repository.requestCode(phone: phone)
            state.isSubmitting = false
            onCodeRequested(phone, challenge)
        } catch is CancellationError {
            state.isSubmitting = false
        } catch {
            state.isSubmitting = false
            let appError = AppError.wrapping(error)
            if appError.isRateLimited {
                // "Send code" stays disabled until the wait is over.
                startRetryCountdown(seconds: appError.effectiveRetryAfterSeconds)
            }
            state.error = ScreenError(ErrorMessages.key(for: appError))
        }
    }

    /// Updates the 429 countdown from the clock. Called once per second by
    /// the view while a countdown runs.
    public func tick() {
        var seconds = 0
        if let retryDeadline {
            let remaining = retryDeadline.timeIntervalSince(now())
            seconds = max(0, Int(remaining.rounded(.up)))
            if seconds == 0 {
                self.retryDeadline = nil
            }
        }
        // Assign only on change, so an idle screen is not redrawn every second.
        if state.secondsUntilRetry != seconds {
            state.secondsUntilRetry = seconds
        }
    }

    private func startRetryCountdown(seconds: Int) {
        let clamped = max(0, seconds)
        retryDeadline = now().addingTimeInterval(TimeInterval(clamped))
        state.secondsUntilRetry = clamped
    }
}
