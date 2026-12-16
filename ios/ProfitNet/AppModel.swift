import Core
import Foundation
import HomeFeature
import Observation
import OnboardingFeature

/// Decides what the app shows: the onboarding flow or the home screen.
@MainActor
@Observable
final class AppModel {
    enum Phase {
        /// Deciding where to start.
        case loading
        case onboarding(OnboardingCoordinatorModel)
        case home(HomeViewModel)
    }

    private(set) var phase: Phase = .loading

    let dependencies: AppDependencies

    @ObservationIgnored private var hasStarted = false
    @ObservationIgnored private var sessionExpiryTask: Task<Void, Never>?

    private static let hasLaunchedKey = "hasLaunchedBefore"

    init(dependencies: AppDependencies) {
        self.dependencies = dependencies
    }

    /// Called once when the root view appears.
    func start() async {
        guard !hasStarted else {
            return
        }
        hasStarted = true
        observeSessionExpiry()
        await prepareLocalState()

        // Local progress, the session and (when needed) `GET /me` decide
        // where to open; see `StartupRouter` and docs/06 §7.5.
        let router = StartupRouter(
            repository: dependencies.onboardingRepository,
            logger: dependencies.logger
        )
        switch await router.destination() {
        case let .home(displayName):
            showHome(displayName: displayName)
        case let .onboarding(step, phone, displayName):
            showOnboarding(startStep: step, phone: phone, displayName: displayName)
        }
    }

    // MARK: - Phases

    private func showOnboarding(startStep: OnboardingStep, phone: String?, displayName: String?) {
        let model = OnboardingCoordinatorModel(
            repository: dependencies.onboardingRepository,
            locationProvider: dependencies.locationProvider,
            configuration: dependencies.onboardingConfiguration,
            startStep: startStep,
            prefilledPhone: phone,
            displayName: displayName,
            onCompleted: { [weak self] me in
                self?.showHome(displayName: me.displayName)
            }
        )
        phase = .onboarding(model)
    }

    private func showHome(displayName: String) {
        let viewModel = HomeViewModel(
            displayName: displayName,
            repository: dependencies.homeRepository,
            onLoggedOut: { [weak self] in
                self?.showOnboarding(startStep: .welcome, phone: nil, displayName: nil)
            }
        )
        phase = .home(viewModel)
    }

    // MARK: - Session

    /// When the session ends on its own (refresh rejected, or a second 401
    /// after a refresh) the session owner has already deleted the tokens;
    /// the user then returns to Welcome.
    private func observeSessionExpiry() {
        let expirations = dependencies.client.sessionExpired
        sessionExpiryTask = Task { [weak self] in
            for await _ in expirations {
                await self?.sessionExpired()
            }
        }
    }

    private func sessionExpired() async {
        await dependencies.onboardingRepository.clearProgress()
        showOnboarding(startStep: .welcome, phone: nil, displayName: nil)
    }

    private func prepareLocalState() async {
        let defaults = UserDefaults.standard

        // Keychain items survive app deletion. On the first launch after an
        // install, remove any session left behind by a previous install.
        if !defaults.bool(forKey: AppModel.hasLaunchedKey) {
            await dependencies.sessionManager.clear()
            defaults.set(true, forKey: AppModel.hasLaunchedKey)
        }

        if AppConfiguration.shouldResetState {
            await dependencies.sessionManager.clear()
            await dependencies.onboardingRepository.clearProgress()
        }
    }
}
