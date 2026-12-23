import Core
import Foundation
import Networking
import Persistence

/// What the provisional home screen needs.
public protocol HomeRepository: Sendable {
    /// `GET /me`. Throws `AppError`.
    func currentUser() async throws -> Me

    /// Ends the session locally first (so that a refresh still in flight
    /// cannot bring it back), then sends `POST /auth/logout` and deletes the
    /// saved onboarding progress. The local session is deleted even if the
    /// request fails, so this never throws.
    func logout() async
}

public final class DefaultHomeRepository: HomeRepository {
    private let client: APIClient
    private let progressStore: OnboardingProgressStore
    private let logger: AppLogger

    public init(client: APIClient, progressStore: OnboardingProgressStore, logger: AppLogger = .disabled) {
        self.client = client
        self.progressStore = progressStore
        self.logger = logger
    }

    public func currentUser() async throws -> Me {
        do {
            return try await client.send(APIEndpoints.me(), as: Me.self)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw AppError.wrapping(error)
        }
    }

    public func logout() async {
        // Through the session owner: it ends the session (bumping its
        // generation) before the best-effort server call, and the call never
        // goes through refresh-on-401.
        await client.sessionManager.signOut()
        do {
            try await progressStore.clear()
        } catch {
            // A stale row is overwritten at the next sign-in.
            logger.error(.persistence, "progress_clear_failed", error: error)
        }
    }
}
