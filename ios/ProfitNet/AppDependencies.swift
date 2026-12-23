import Core
import FakeAPI
import Foundation
import HomeFeature
import Networking
import OnboardingFeature
import Persistence
import SecureStorage
import SwiftData

/// The composition root: every long-lived object of the app, created once.
@MainActor
struct AppDependencies {
    let logger: AppLogger
    let crashReporter: CrashReporter
    let modelContainer: ModelContainer
    let client: APIClient
    let progressStore: OnboardingProgressStore
    let onboardingConfiguration: OnboardingConfiguration
    let onboardingRepository: OnboardingRepository
    let homeRepository: HomeRepository
    let locationProvider: LocationProviding

    /// The session owner. Everything that sets, clears or refreshes the
    /// tokens goes through it.
    var sessionManager: SessionManager {
        client.sessionManager
    }

    /// - Parameter crashReporter: The error reporting service. The default
    ///   does nothing; plug a real one in here.
    static func live(crashReporter: CrashReporter = NoopCrashReporter()) -> AppDependencies {
        let logger = AppLogger.live(
            subsystem: Bundle.main.bundleIdentifier ?? "ro.profitnet.app",
            crashReporter: crashReporter
        )
        UncaughtExceptionLogging.install(logger: logger)

        let modelContainer = makeModelContainer(logger: logger)
        let tokenStore = KeychainTokenStore(logger: logger)
        let client = APIClient(
            baseURL: AppConfiguration.apiBaseURL,
            session: makeURLSession(),
            tokenStore: tokenStore,
            logger: logger
        )
        let progressStore = OnboardingProgressStore(modelContainer: modelContainer)
        let onboardingConfiguration = OnboardingConfiguration(
            policyVersion: AppConfiguration.policyVersion,
            termsURL: AppConfiguration.termsURL,
            privacyURL: AppConfiguration.privacyURL
        )

        return AppDependencies(
            logger: logger,
            crashReporter: crashReporter,
            modelContainer: modelContainer,
            client: client,
            progressStore: progressStore,
            onboardingConfiguration: onboardingConfiguration,
            onboardingRepository: DefaultOnboardingRepository(
                client: client,
                progressStore: progressStore,
                policyVersion: onboardingConfiguration.policyVersion,
                logger: logger
            ),
            homeRepository: DefaultHomeRepository(
                client: client,
                progressStore: progressStore,
                logger: logger
            ),
            locationProvider: CoreLocationProvider()
        )
    }

    private static func makeModelContainer(logger: AppLogger) -> ModelContainer {
        do {
            return try PersistenceContainer.make()
        } catch {
            // The on-disk store could not be opened. The app still works with
            // an in-memory store; only resuming the flow after a kill is lost.
            logger.error(.persistence, "store_open_failed", error: error)
            do {
                return try PersistenceContainer.make(inMemory: true)
            } catch {
                logger.error(.persistence, "in_memory_store_failed", error: error)
                fatalError("Could not create a ModelContainer")
            }
        }
    }

    private static func makeURLSession() -> URLSession {
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 20
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData

        #if DEBUG
        if AppConfiguration.isFakeAPIEnabled {
            DemoAPI.install(in: configuration)
        }
        #endif

        // Public-key (SPKI) pinning with the pins from the build
        // configuration. An empty set (debug builds) disables pinning; a
        // release build cannot be produced with fewer than two pins (see the
        // "Verify release configuration" build phase in project.yml).
        let delegate = PinningDelegate(pins: AppConfiguration.pins)
        return URLSession(configuration: configuration, delegate: delegate, delegateQueue: nil)
    }
}

/// Build- and launch-time configuration. The values come from Info.plist,
/// which receives them from the build settings in project.yml.
enum AppConfiguration {
    /// `APIBaseURL` (build setting `API_BASE_URL`).
    static var apiBaseURL: URL {
        if let url = url(forInfoKey: "APIBaseURL") {
            return url
        }
        // The literal is a valid URL, so the fallback below cannot fail.
        return URL(string: "https://api.profitnet.example/v1") ?? URL(fileURLWithPath: "/")
    }

    /// `APIPins` (build setting `API_PINS`): `sha256/<base64>` SPKI pins
    /// separated by spaces. Empty = pinning disabled.
    static var pins: Set<String> {
        let text = (Bundle.main.object(forInfoDictionaryKey: "APIPins") as? String) ?? ""
        let entries = text
            .split(whereSeparator: { $0 == " " || $0 == "," })
            .map(String.init)
            .filter { $0.hasPrefix(PinningDelegate.pinPrefix) }
        return Set(entries)
    }

    /// `PolicyVersion` (build setting `POLICY_VERSION`), sent with every consent.
    static var policyVersion: String {
        let value = (Bundle.main.object(forInfoDictionaryKey: "PolicyVersion") as? String) ?? ""
        let trimmed = value.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else {
            // A build without the setting is a configuration error that must
            // not reach users; the build phase in project.yml checks it too.
            fatalError("POLICY_VERSION is not set in the build configuration")
        }
        return trimmed
    }

    /// `LegalTermsURL` (build setting `LEGAL_TERMS_URL`).
    static var termsURL: URL {
        url(forInfoKey: "LegalTermsURL")
            ?? URL(string: "https://profitnet.example/legal/terms")
            ?? URL(fileURLWithPath: "/")
    }

    /// `LegalPrivacyURL` (build setting `LEGAL_PRIVACY_URL`).
    static var privacyURL: URL {
        url(forInfoKey: "LegalPrivacyURL")
            ?? URL(string: "https://profitnet.example/legal/privacy")
            ?? URL(fileURLWithPath: "/")
    }

    /// Demo mode (debug builds only): `-FAKE_API 1` or `FAKE_API=1`.
    static var isFakeAPIEnabled: Bool {
        #if DEBUG
        return DemoAPI.isRequested()
        #else
        return false
        #endif
    }

    /// UI tests (debug builds only): `-RESET_STATE 1` deletes the session
    /// and the saved onboarding progress at launch.
    static var shouldResetState: Bool {
        #if DEBUG
        return ProcessInfo.processInfo.arguments.contains("-RESET_STATE")
        #else
        return false
        #endif
    }

    private static func url(forInfoKey key: String) -> URL? {
        guard let text = Bundle.main.object(forInfoDictionaryKey: key) as? String,
              let url = URL(string: text.trimmingCharacters(in: .whitespaces)),
              url.scheme != nil,
              url.host != nil
        else {
            return nil
        }
        return url
    }
}

/// Logs Objective-C exceptions that nobody caught (the global handler of
/// docs/06 §7.10). Only the exception's name is logged, never its reason or
/// user info, which may contain user data. Swift runtime traps cannot be
/// intercepted in-process; a crash reporter plugged in through
/// `CrashReporter` covers those.
enum UncaughtExceptionLogging {
    /// The logger used by the C handler, which cannot capture context.
    private static var logger: AppLogger?

    static func install(logger: AppLogger) {
        UncaughtExceptionLogging.logger = logger
        NSSetUncaughtExceptionHandler { _ in
            UncaughtExceptionLogging.logger?.error(.app, "uncaught_exception")
        }
    }
}
