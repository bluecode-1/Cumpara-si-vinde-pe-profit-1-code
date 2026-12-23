import Core
import Foundation
import Networking
import Security

/// A failure reported by the Security framework.
public struct KeychainError: Error, Equatable, Sendable, CustomNSError {
    public let status: OSStatus

    public init(status: OSStatus) {
        self.status = status
    }

    // The `OSStatus` is what diagnostics log (`KeychainError.<status>`).
    public static var errorDomain: String { "KeychainError" }
    public var errorCode: Int { Int(status) }
}

/// Stores the session (token pair and expiry) as one generic-password
/// keychain item, so the pair is always written atomically.
///
/// The item is accessible after the first unlock and never leaves this
/// device (`kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`), so it is not
/// included in backups or iCloud Keychain.
///
/// `load()` distinguishes three outcomes: a stored session, no item (`nil`)
/// and a keychain failure (throws `KeychainError`). Callers must not treat a
/// failure as "signed out".
public final class KeychainTokenStore: TokenStore, @unchecked Sendable {
    private let service: String
    private let account: String
    private let logger: AppLogger

    public init(
        service: String = "ro.profitnet.app.session",
        account: String = "tokens",
        logger: AppLogger = .disabled
    ) {
        self.service = service
        self.account = account
        self.logger = logger
    }

    public func load() throws -> StoredSession? {
        var query = baseQuery()
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecItemNotFound {
            return nil
        }
        guard status == errSecSuccess else {
            throw KeychainError(status: status)
        }
        guard let data = item as? Data else {
            return nil
        }
        // An item that cannot be decoded (for example after a format change)
        // is treated as "no session"; the next sign-in overwrites it.
        do {
            return try JSONDecoder().decode(StoredSession.self, from: data)
        } catch {
            logger.error(.storage, "stored_session_undecodable", error: error)
            return nil
        }
    }

    public func save(_ session: StoredSession) throws {
        let data = try JSONEncoder().encode(session)

        let attributesToUpdate: [String: Any] = [
            kSecValueData as String: data,
        ]
        let updateStatus = SecItemUpdate(
            baseQuery() as CFDictionary,
            attributesToUpdate as CFDictionary
        )
        if updateStatus == errSecSuccess {
            return
        }
        guard updateStatus == errSecItemNotFound else {
            throw KeychainError(status: updateStatus)
        }

        var attributes = baseQuery()
        attributes[kSecValueData as String] = data
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let addStatus = SecItemAdd(attributes as CFDictionary, nil)
        guard addStatus == errSecSuccess else {
            throw KeychainError(status: addStatus)
        }
    }

    public func clear() throws {
        let status = SecItemDelete(baseQuery() as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw KeychainError(status: status)
        }
    }

    private func baseQuery() -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }
}
