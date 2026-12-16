import Core
import Foundation

/// Secure storage for the session. Implemented by the keychain store.
///
/// The token pair and its expiry are one value, so they are always written
/// atomically. Only `SessionManager` reads and writes the store; everything
/// else goes through the manager.
public protocol TokenStore: Sendable {
    func load() throws -> StoredSession?
    func save(_ session: StoredSession) throws
    func clear() throws
}

/// A token store that keeps the session in memory. Used by tests and previews.
public final class InMemoryTokenStore: TokenStore, @unchecked Sendable {
    private let lock = NSLock()
    private var session: StoredSession?

    public init(session: StoredSession? = nil) {
        self.session = session
    }

    /// A store holding `tokens` with an unknown expiry.
    public convenience init(tokens: TokenPair?) {
        if let tokens {
            self.init(session: StoredSession(tokens: tokens))
        } else {
            self.init(session: nil)
        }
    }

    public func load() throws -> StoredSession? {
        lock.lock()
        defer { lock.unlock() }
        return session
    }

    public func save(_ session: StoredSession) throws {
        lock.lock()
        defer { lock.unlock() }
        self.session = session
    }

    public func clear() throws {
        lock.lock()
        defer { lock.unlock() }
        session = nil
    }
}
