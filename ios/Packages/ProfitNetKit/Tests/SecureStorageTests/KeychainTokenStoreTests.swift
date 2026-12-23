import Core
import SecureStorage
import Security
import XCTest

/// Round-trip tests against the real keychain.
///
/// Package tests run without a host app; on some simulator / toolchain
/// combinations such a process has no keychain access
/// (`errSecMissingEntitlement`). In that case the tests are skipped rather
/// than failed; the UI tests exercise the keychain inside the app.
final class KeychainTokenStoreTests: XCTestCase {
    private var store: KeychainTokenStore!

    override func setUpWithError() throws {
        try super.setUpWithError()
        store = KeychainTokenStore(
            service: "ro.profitnet.tests." + UUID().uuidString,
            account: "tokens"
        )
        do {
            try store.clear()
        } catch let error as KeychainError {
            throw XCTSkip("Keychain is not available in this test process (OSStatus \(error.status))")
        }
    }

    override func tearDownWithError() throws {
        try? store?.clear()
        store = nil
        try super.tearDownWithError()
    }

    private func session(_ access: String, _ refresh: String, expiresAt: Date? = nil) -> StoredSession {
        StoredSession(
            tokens: TokenPair(accessToken: access, refreshToken: refresh, expiresInSeconds: 900),
            expiresAt: expiresAt
        )
    }

    private func saveOrSkip(_ session: StoredSession) throws {
        do {
            try store.save(session)
        } catch let error as KeychainError where error.status == errSecMissingEntitlement {
            throw XCTSkip("Keychain is not available in this test process (OSStatus \(error.status))")
        }
    }

    func testLoadReturnsNilWhenEmpty() throws {
        XCTAssertNil(try store.load())
    }

    func testSaveThenLoadRoundTrips() throws {
        let saved = session("a", "r", expiresAt: Date(timeIntervalSince1970: 1_800_000_900))
        try saveOrSkip(saved)
        XCTAssertEqual(try store.load(), saved)
    }

    func testSaveReplacesExistingSession() throws {
        try saveOrSkip(session("a1", "r1"))
        let newer = session("a2", "r2", expiresAt: Date(timeIntervalSince1970: 1_800_000_600))
        try saveOrSkip(newer)
        XCTAssertEqual(try store.load(), newer)
    }

    func testClearRemovesSession() throws {
        try saveOrSkip(session("a", "r"))
        try store.clear()
        XCTAssertNil(try store.load())
    }

    func testClearOnEmptyStoreDoesNotThrow() throws {
        XCTAssertNoThrow(try store.clear())
    }
}
