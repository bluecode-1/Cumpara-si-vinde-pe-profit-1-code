import Core
@testable import OnboardingFeature
import XCTest

@MainActor
final class OnboardingCoordinatorModelTests: XCTestCase {
    private func makeModel(
        repository: FakeOnboardingRepository,
        startStep: OnboardingStep = .welcome,
        prefilledPhone: String? = nil,
        onCompleted: @escaping (Me) -> Void = { _ in }
    ) -> OnboardingCoordinatorModel {
        OnboardingCoordinatorModel(
            repository: repository,
            locationProvider: FakeLocationProvider(outcome: .denied),
            configuration: TestData.configuration,
            startStep: startStep,
            prefilledPhone: prefilledPhone,
            onCompleted: onCompleted
        )
    }

    func testStartsAtWelcomeAndPushesPhone() {
        let model = makeModel(repository: FakeOnboardingRepository())
        XCTAssertEqual(model.root, .welcome)
        XCTAssertTrue(model.path.isEmpty)

        model.start()

        XCTAssertEqual(model.path, [.phone])
    }

    func testNewUserGoesFromPhoneToCodeToConsents() async {
        let repository = FakeOnboardingRepository()
        let model = makeModel(repository: repository)
        model.start()

        model.phoneViewModel.state.input = "0712345678"
        await model.phoneViewModel.submit()
        XCTAssertEqual(model.path, [.phone, .code])
        let codeViewModel = model.codeViewModel
        XCTAssertNotNil(codeViewModel)
        XCTAssertEqual(codeViewModel?.phone, "+40712345678")

        codeViewModel?.state.code = "123456"
        await codeViewModel?.codeChanged()

        // The pre-authentication screens are no longer reachable with "back".
        XCTAssertEqual(model.root, .consents)
        XCTAssertTrue(model.path.isEmpty)
    }

    func testStepsAfterVerificationArePushedInOrder() async {
        let repository = FakeOnboardingRepository()
        repository.updateResult = .success(TestData.namedUser)
        let model = makeModel(repository: repository, startStep: .consents)
        XCTAssertEqual(model.root, .consents)

        model.consentsViewModel.state.terms = true
        model.consentsViewModel.state.privacy = true
        await model.consentsViewModel.submit()
        XCTAssertEqual(model.path, [.name])

        model.nameViewModel.state.name = "Ioana"
        await model.nameViewModel.submit()
        XCTAssertEqual(model.path, [.name, .location])

        await model.locationViewModel.pickCity(HomeCity.all[0])
        XCTAssertEqual(model.path, [.name, .location, .interests])
    }

    func testFinishingInterestsSavesCompletedProgressAndCompletes() async {
        let repository = FakeOnboardingRepository()
        repository.updateResult = .success(TestData.onboardedUser)
        let completed = expectation(description: "onCompleted")
        var completedUser: Me?
        let model = makeModel(repository: repository, startStep: .interests) { me in
            completedUser = me
            completed.fulfill()
        }
        XCTAssertEqual(model.root, .interests)

        await model.interestsViewModel.skip()
        await fulfillment(of: [completed], timeout: 2)

        XCTAssertEqual(completedUser, TestData.onboardedUser)
        XCTAssertEqual(repository.savedProgress.last?.step, .completed)
        XCTAssertEqual(repository.savedProgress.last?.displayName, "Ioana")
    }

    func testAlreadyOnboardedUserCompletesRightAfterVerification() async {
        let repository = FakeOnboardingRepository()
        repository.verifyCodeResult = .success(TestData.onboardedUser)
        let completed = expectation(description: "onCompleted")
        let model = makeModel(repository: repository) { _ in
            completed.fulfill()
        }
        model.start()
        model.phoneViewModel.state.input = "0712345678"
        await model.phoneViewModel.submit()

        model.codeViewModel?.state.code = "123456"
        await model.codeViewModel?.codeChanged()
        await fulfillment(of: [completed], timeout: 2)

        // The consents step is not shown to a returning user.
        XCTAssertNotEqual(model.root, .consents)
    }

    func testResumeMapping() {
        XCTAssertEqual(makeModel(repository: FakeOnboardingRepository(), startStep: .name).root, .name)
        XCTAssertEqual(makeModel(repository: FakeOnboardingRepository(), startStep: .location).root, .location)
        XCTAssertTrue(makeModel(repository: FakeOnboardingRepository(), startStep: .location).path.isEmpty)
        // A code challenge is not resumed: the user re-enters at the phone
        // step with the number filled in, and "back" leads to Welcome
        // (docs/06 §7.5).
        for step in [OnboardingStep.phone, .code] {
            let model = makeModel(
                repository: FakeOnboardingRepository(),
                startStep: step,
                prefilledPhone: "+40712345678"
            )
            XCTAssertEqual(model.root, .welcome)
            XCTAssertEqual(model.path, [.phone])
            XCTAssertEqual(model.phoneViewModel.state.input, "712345678")
        }
    }

    // MARK: - Local phone number (docs/06 §7.5, X-12)

    func testPhoneIsSavedBeforeVerificationAndDroppedAfterwards() async {
        let repository = FakeOnboardingRepository()
        let model = makeModel(repository: repository)
        model.start()
        model.phoneViewModel.state.input = "0712345678"
        await model.phoneViewModel.submit()
        await waitForSaves(repository, count: 2)
        XCTAssertEqual(repository.savedProgress.last?.step, .code)
        XCTAssertEqual(repository.savedProgress.last?.phone, "+40712345678")

        model.codeViewModel?.state.code = "123456"
        await model.codeViewModel?.codeChanged()
        await waitForSaves(repository, count: 3)

        XCTAssertEqual(repository.savedProgress.last?.step, .consents)
        XCTAssertNil(repository.savedProgress.last?.phone)
    }

    func testCompletedProgressHasNoPhone() async {
        let repository = FakeOnboardingRepository()
        repository.verifyCodeResult = .success(TestData.onboardedUser)
        let completed = expectation(description: "onCompleted")
        let model = makeModel(repository: repository) { _ in completed.fulfill() }
        model.start()
        model.phoneViewModel.state.input = "0712345678"
        await model.phoneViewModel.submit()
        model.codeViewModel?.state.code = "123456"
        await model.codeViewModel?.codeChanged()
        await fulfillment(of: [completed], timeout: 2)

        XCTAssertEqual(repository.savedProgress.last?.step, .completed)
        XCTAssertNil(repository.savedProgress.last?.phone)
    }

    // MARK: - Back to Phone during the countdown (docs/06 §7.4, I-3)

    func testSameNumberDuringCountdownReopensTheCodeScreenWithoutARequest() async {
        let repository = FakeOnboardingRepository()
        let model = makeModel(repository: repository)
        model.start()
        model.phoneViewModel.state.input = "0712345678"
        await model.phoneViewModel.submit()
        let codeViewModel = model.codeViewModel
        XCTAssertEqual(model.path, [.phone, .code])

        // "Back" to the phone step, then "Send code" with the same number
        // (typed differently).
        model.path.removeLast()
        model.phoneViewModel.state.input = "+40 712 345 678"
        await model.phoneViewModel.submit()

        XCTAssertEqual(model.path, [.phone, .code])
        XCTAssertEqual(repository.requestedPhones, ["+40712345678"])
        XCTAssertTrue(model.codeViewModel === codeViewModel)
    }

    func testAnotherNumberRequestsANewCode() async {
        let repository = FakeOnboardingRepository()
        let model = makeModel(repository: repository)
        model.start()
        model.phoneViewModel.state.input = "0712345678"
        await model.phoneViewModel.submit()
        let first = model.codeViewModel

        model.path.removeLast()
        model.phoneViewModel.state.input = "0723456789"
        await model.phoneViewModel.submit()

        XCTAssertEqual(repository.requestedPhones, ["+40712345678", "+40723456789"])
        XCTAssertFalse(model.codeViewModel === first)
        XCTAssertEqual(model.codeViewModel?.phone, "+40723456789")
        XCTAssertEqual(model.path, [.phone, .code])
    }

    /// Progress saves run in tasks; waits until `count` of them happened.
    private func waitForSaves(_ repository: FakeOnboardingRepository, count: Int) async {
        for _ in 0..<200 where repository.savedProgress.count < count {
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTAssertGreaterThanOrEqual(repository.savedProgress.count, count)
    }
}
