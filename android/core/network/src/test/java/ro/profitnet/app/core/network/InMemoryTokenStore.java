package ro.profitnet.app.core.network;

import ro.profitnet.app.core.security.StoredSession;
import ro.profitnet.app.core.security.TokenStore;

/** Thread-safe in-memory {@link TokenStore} for JVM tests. */
public final class InMemoryTokenStore implements TokenStore {

    private StoredSession session;

    @Override
    public synchronized StoredSession load() {
        return session;
    }

    @Override
    public synchronized void save(StoredSession newSession) {
        session = newSession;
    }

    @Override
    public synchronized void clear() {
        session = null;
    }
}
