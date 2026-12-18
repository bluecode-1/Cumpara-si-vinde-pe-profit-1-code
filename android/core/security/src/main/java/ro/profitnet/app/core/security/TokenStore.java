package ro.profitnet.app.core.security;

import androidx.annotation.Nullable;

/**
 * Persistent storage for the session. Implementations must be safe to call from any thread,
 * must never write the tokens anywhere in clear text, and must write the token pair and its
 * expiry as one value, so that a crash cannot leave half of a pair behind.
 *
 * <p>Only {@link SessionManager} talks to the store; the rest of the app goes through it.
 */
public interface TokenStore {

    /** @return the stored session, or {@code null} when there is none. */
    @Nullable
    StoredSession load();

    /**
     * Stores the session, replacing any previous one.
     *
     * @return {@code false} if it could not be stored safely. The store then holds no session at
     *         all (neither the previous one nor a copy kept only in memory).
     */
    boolean save(StoredSession session);

    /** Removes the session. */
    void clear();
}
