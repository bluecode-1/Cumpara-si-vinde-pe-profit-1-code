import Core
@testable import OnboardingFeature
import XCTest

/// Start-up routing: resume on the phone step without a session and
/// reconciliation with `GET /me` with one (docs/06-flux-onboarding.md §7.5).
final class StartupRouterTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func makeRouter(_ repository: FakeOnboardingRepository, timeout: TimeInterval = 5) -> StartupRouter {
        let now = self.now
        return StartupRouter(repository: repository, timeout: timeout, now: { now })
    }

    private func progress(
        _ step: OnboardingStep,
        phone: String? = nil,
        displayName: String? = nil,
        ageInHours: Double = 1
    ) -> OnboardingProgress {
        OnboardingProgress(
            step: step,
            phone: phone,
            displayName: displayName,
            updatedAt: now.addingTimeInterval(-ageInHours * 3600)
        )
    }

    // MARK: - Without a session

    func testNothingSavedOpensWelcome() async {
        let destination = await makeRouter(FakeOnboardingRepository()).destination()
        XCTAssertEqual(destination, .onboarding(step: .welcome, phone: nil, displayName: nil))
    }

    func testRecentPhoneOpensThePhoneStepPrefilled() async {
        for step in [OnboardingStep.phone, .code] {
            let repository = FakeOnboardingRepository()
            repository.storedProgress = progress(step, phone: "+40712345678", ageInHours: 23)

            let destination = await makeRouter(repository).destination()

            XCTAssertEqual(destination, .onboarding(step: .phone, phone: "+40712345678", displayName: nil))
            XCTAssertEqual(repository.currentUserCount, 0)
            XCTAssertEqual(repository.clearProgressCount, 0)
        }
    }

    func testPhoneOlderThan24HoursIsDeletedAndOpensWelcome() async {
        let repository = FakeOnboardingRepository()
        repository.storedProgress = progress(.code, phone: "+40712345678", ageInHours: 25)

        let destination = await makeRouter(repository).destination()

        XCTAssertEqual(destination, .onboarding(step: .welcome, phone: nil, displayName: nil))
        XCTAssertEqual(repository.clearProgressCount, 1)
        XCTAssertNil(repository.storedProgress)
    }

    func testRecentProgressWithoutPhoneOpensWelcome() async {
        let repository = FakeOnboardingRepository()
        repository.storedProgress = progress(.name, displayName: "Ioana")

        let destination = await makeRouter(repository).destination()

        XCTAssertEqual(destination, .onboarding(step: .welcome, phone: nil, displayName: nil))
        XCTAssertEqual(repository.currentUserCount, 0)
    }

    // MARK: - With a session

    func testCompletedLocallyOpensHomeWithoutAsking() async {
        let repository = FakeOnboardingRepository()
        repository.sessionExists = true
        repository.storedProgress = progress(.completed, displayName: "Ioana")

        let destination = await makeRouter(repository).destination()

        XCTAssertEqual(destination, .home(displayName: "Ioana"))
        XCTAssertEqual(repository.currentUserCount, 0)
    }

    func testServerSaysCompletedSavesItAndOpensHome() async {
        let repository = FakeOnboardingRepository()
        repository.sessionExists = true
        repository.storedProgress = progress(.location, displayName: "Ioana")
        repository.currentUserResult = .success(TestData.onboardedUser)

        let destination = await makeRouter(repository).destination()

        XCTAssertEqual(destination, .home(displayName: "Ioana"))
        XCTAssertEqual(repository.storedProgress?.step, .completed)
        XCTAssertNil(repository.storedProgress?.phone)
    }

    func testMissingProgressIsReconciledWithTheServer() async {
        // The app died between storing the tokens and saving the step.
        let repository = FakeOnboardingRepository()
        repository.sessionExists = true
        repository.currentUserResult = .success(TestData.onboardedUser)

        let destination = await makeRouter(repository).destination()

        XCTAssertEqual(destination, .home(displayName: "Ioana"))
        XCTAssertEqual(repository.currentUserCount, 1)
    }

    func testServerSaysNotCompletedResumesTheLocalStep() async {
        let repository = FakeOnboardingRepository()
        repository.sessionExists = true
        repository.storedProgress = progress(.location, displayName: "Ioana")
        repository.currentUserResult = .success(TestData.namedUser)

        let destination = await makeRouter(repository).destination()

        XCTAssertEqual(destination, .onboarding(step: .location, phone: nil, displayName: "Ioana"))
    }

    func testFailureUsesTheLocalStep() async {
        let repository = FakeOnboardingRepository()
        repository.sessionExists = true
        repository.storedProgress = progress(.interests, displayName: "Ioana")
        repository.currentUserResult = .failure(.network)

        let destination = await makeRouter(repository).destination()

        XCTAssertEqual(destination, .onboarding(step: .interests, phone: nil, displayName: "Ioana"))
    }

    func testFailureWithoutUsableLocalStepOpensConsents() async {
        let repository = FakeOnboardingRepository()
        repository.sessionExists = true
        repository.storedProgress = progress(.code, phone: "+40712345678")
        repository.currentUserResult = .failure(AppError(code: "UNKNOWN", status: 503))

        let destination = await makeRouter(repository).destination()

        XCTAssertEqual(destination, .onboarding(step: .consents, phone: nil, displayName: nil))
        // With a session the phone number is no longer kept locally.
        XCTAssertNil(repository.storedProgress?.phone)
    }

    func testSlowServerTimesOutAndUsesTheLocalStep() async {
        let repository = FakeOnboardingRepository()
        repository.sessionExists = true
        repository.storedProgress = progress(.name)
        repository.currentUserResult = .success(TestData.onboardedUser)
        repository.currentUserDelay = 2

        let start = Date()
        let destination = await makeRouter(repository, timeout: 0.2).destination()

        XCTAssertEqual(destination, .onboarding(step: .name, phone: nil, displayName: nil))
        XCTAssertLessThan(Date().timeIntervalSince(start), 1.5)
    }

    func testSessionEndedDuringReconciliationOpensWelcome() async {
        let repository = FakeOnboardingRepository()
        repository.sessionExists = true
        repository.storedProgress = progress(.name)
        repository.currentUserResult = .failure(.unauthorized)
        // The refresh behind `GET /me` is rejected and deletes the session.
        repository.currentUserEndsSession = true

        let destination = await makeRouter(repository).destination()

        XCTAssertEqual(destination, .onboarding(step: .welcome, phone: nil, displayName: nil))
    }
}
