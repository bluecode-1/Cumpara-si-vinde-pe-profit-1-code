import Core
import Foundation
import Networking
import Persistence

/// `OnboardingRepository` backed by the API client, its session owner
/// (`SessionManager`) and the SwiftData progress store.
public final class DefaultOnboardingRepository: OnboardingRepository {
    private let client: APIClient
    private let progressStore: OnboardingProgressStore
    private let policyVersion: String
    private let logger: AppLogger

    /// - Parameter policyVersion: Sent with the `LOCATION` consent; comes from
    ///   the build configuration.
    public init(
        client: APIClient,
        progressStore: OnboardingProgressStore,
        policyVersion: String,
        logger: AppLogger = .disabled
    ) {
        self.client = client
        self.progressStore = progressStore
        self.policyVersion = policyVersion
        self.logger = logger
    }

    public func requestCode(phone: String) async throws -> OTPChallenge {
        try await mapped {
            try await self.client.send(APIEndpoints.requestOTP(phone: phone), as: OTPChallenge.self)
        }
    }

    public func verifyCode(challengeId: String, code: String) async throws -> Me {
        try await mapped {
            let session = try await self.client.send(
                APIEndpoints.verifyOTP(challengeId: challengeId, code: code),
                as: AuthSession.self
            )
            // The session owner stores the tokens; it also makes sure a
            // refresh of an earlier session cannot overwrite them.
            try await self.client.sessionManager.establish(session.tokens)
            return session.user
        }
    }

    public func saveConsents(_ consents: [ConsentInput]) async throws {
        try await mapped {
            try await self.client.sendExpectingNoContent(APIEndpoints.setConsents(consents))
        }
    }

    public func updateDisplayName(_ name: String) async throws -> Me {
        try await mapped {
            try await self.client.send(
                APIEndpoints.updateMe(MeUpdate(displayName: name)),
                as: Me.self
            )
        }
    }

    public func updateHomeLocation(
        _ location: GeoPoint,
        grantedLocationPermission: Bool
    ) async throws -> Me {
        try await mapped {
            let me = try await self.client.send(
                APIEndpoints.updateMe(MeUpdate(homeLocation: location)),
                as: Me.self
            )
            if grantedLocationPermission {
                let consent = ConsentInput(
                    purpose: .location,
                    granted: true,
                    policyVersion: self.policyVersion
                )
                try await self.client.sendExpectingNoContent(APIEndpoints.setConsents([consent]))
            }
            return me
        }
    }

    public func topLevelCategories() async throws -> [CatalogCategory] {
        try await mapped {
            let all = try await self.client.send(APIEndpoints.categories(), as: [CatalogCategory].self)
            return all.filter { $0.isTopLevel }
        }
    }

    public func completeOnboarding(interestCategoryIds: [String]) async throws -> Me {
        try await mapped {
            let update = MeUpdate(
                interestCategoryIds: interestCategoryIds.isEmpty ? nil : interestCategoryIds,
                onboardingCompleted: true
            )
            return try await self.client.send(APIEndpoints.updateMe(update), as: Me.self)
        }
    }

    public func currentUser() async throws -> Me {
        try await mapped {
            try await self.client.send(APIEndpoints.me(), as: Me.self)
        }
    }

    public func loadProgress() async -> OnboardingProgress? {
        do {
            return try await progressStore.load()
        } catch {
            logger.error(.persistence, "progress_load_failed", error: error)
            return nil
        }
    }

    public func saveProgress(_ progress: OnboardingProgress) async {
        do {
            try await progressStore.save(progress)
        } catch {
            // Losing the saved step only means the flow restarts later.
            logger.error(.persistence, "progress_save_failed", error: error)
        }
    }

    public func clearProgress() async {
        do {
            try await progressStore.clear()
        } catch {
            logger.error(.persistence, "progress_clear_failed", error: error)
        }
    }

    public func hasSession() async -> Bool {
        await client.sessionManager.hasSession()
    }

    /// Runs `operation` and converts any non-`AppError` failure (keychain,
    /// encoding) into `AppError.unknown`. Cancellation is passed through.
    private func mapped<Value>(_ operation: () async throws -> Value) async throws -> Value {
        do {
            return try await operation()
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw AppError.wrapping(error)
        }
    }
}
