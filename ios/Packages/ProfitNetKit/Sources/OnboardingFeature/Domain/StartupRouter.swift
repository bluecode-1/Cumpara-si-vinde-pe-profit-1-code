import Core
import Foundation

/// Where the app opens at launch.
public enum StartDestination: Equatable, Sendable {
    /// The onboarding flow at `step`. `.welcome` and `.completed` open
    /// Welcome; `.phone` opens the phone step on top of Welcome with
    /// `phone` (E.164) filled in.
    case onboarding(step: OnboardingStep, phone: String?, displayName: String?)
    /// The home screen.
    case home(displayName: String)

    static let welcome = StartDestination.onboarding(step: .welcome, phone: nil, displayName: nil)
}

/// Decides the start destination from the local progress, the session and,
/// when needed, the server (docs/06-flux-onboarding.md §7.5).
///
/// - No session: a phone number saved at most 24 hours ago opens Phone with
///   the number filled in; otherwise Welcome. Session-less progress older
///   than 24 hours is deleted.
/// - Session and local step "completed": Home.
/// - Session and any other (or no) local step: `GET /me` with a 5 second
///   limit. `onboardingCompleted` saves "completed" locally and opens Home.
///   Otherwise, and on any failure, the local step is used (`Consents` if
///   there is no usable one).
public struct StartupRouter: Sendable {
    /// The time limit of the `GET /me` reconciliation.
    public static let reconciliationTimeout: TimeInterval = 5

    private let repository: OnboardingRepository
    private let timeout: TimeInterval
    private let now: @Sendable () -> Date
    private let logger: AppLogger

    public init(
        repository: OnboardingRepository,
        timeout: TimeInterval = StartupRouter.reconciliationTimeout,
        logger: AppLogger = .disabled,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.repository = repository
        self.timeout = timeout
        self.logger = logger
        self.now = now
    }

    public func destination() async -> StartDestination {
        let progress = await repository.loadProgress()
        guard await repository.hasSession() else {
            return await destinationWithoutSession(progress: progress)
        }

        if let progress, progress.step == .completed {
            return .home(displayName: progress.displayName ?? "")
        }

        var localStep = OnboardingStep.consents
        if let progress, progress.step.requiresSession {
            localStep = progress.step
        }

        if var progress, progress.phone != nil {
            // The code was verified (there is a session): the number is no
            // longer needed locally.
            progress.phone = nil
            await repository.saveProgress(progress)
        }

        let repository = self.repository
        do {
            let me = try await Deadline.run(seconds: timeout) {
                try await repository.currentUser()
            }
            if me.onboardingCompleted {
                await repository.saveProgress(
                    OnboardingProgress(step: .completed, phone: nil, displayName: me.displayName)
                )
                return .home(displayName: me.displayName)
            }
            var displayName = progress?.displayName
            if displayName == nil, !me.displayName.isEmpty {
                displayName = me.displayName
            }
            return .onboarding(step: localStep, phone: nil, displayName: displayName)
        } catch {
            logger.info(.app, "startup_reconciliation_failed")
            // A rejected refresh ends the session while `GET /me` runs.
            guard await repository.hasSession() else {
                return .welcome
            }
            return .onboarding(step: localStep, phone: nil, displayName: progress?.displayName)
        }
    }

    private func destinationWithoutSession(progress: OnboardingProgress?) async -> StartDestination {
        guard let progress else {
            return .welcome
        }
        if progress.isExpired(at: now()) {
            await repository.clearProgress()
            return .welcome
        }
        if let phone = progress.phone, !phone.isEmpty {
            return .onboarding(step: .phone, phone: phone, displayName: nil)
        }
        return .welcome
    }
}
