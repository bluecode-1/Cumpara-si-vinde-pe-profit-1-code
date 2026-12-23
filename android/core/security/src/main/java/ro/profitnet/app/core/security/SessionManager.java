package ro.profitnet.app.core.security;

import androidx.annotation.Nullable;

import java.util.concurrent.CopyOnWriteArraySet;

import ro.profitnet.app.core.common.Clock;

/**
 * The single owner of the local session. Saving, clearing and replacing the tokens all happen
 * here, under one lock, together with a <em>generation</em> counter that is increased every
 * time the session ends (sign-out or expiry).
 *
 * <p>A token refresh takes a {@link Snapshot} before it calls the server and hands it back with
 * the result: the result is applied only if the generation is still the same. A refresh that
 * was in flight while the user signed out can therefore never bring the session back, and a
 * rejection that belongs to an old session can never end a newer one.
 */
public final class SessionManager {

    /** Notified when the session is dropped because the server no longer accepts it. */
    public interface SessionExpiredListener {
        /** Called on the thread that detected the expiry (usually a network thread). */
        void onSessionExpired();
    }

    /** The session at one moment, with the generation it belongs to. Immutable. */
    public static final class Snapshot {

        private final long generation;
        @Nullable
        private final StoredSession session;

        private Snapshot(long generation, @Nullable StoredSession session) {
            this.generation = generation;
            this.session = session;
        }

        public boolean hasSession() {
            return session != null;
        }

        @Nullable
        public String getAccessToken() {
            return session == null ? null : session.getAccessToken();
        }

        @Nullable
        public String getRefreshToken() {
            return session == null ? null : session.getRefreshToken();
        }

        /**
         * @return {@code true} if the access token is known to expire within
         *         {@code marginMillis} of {@code nowMillis} (or already has). {@code false}
         *         when there is no session or its expiry is unknown.
         */
        public boolean expiresWithin(long marginMillis, long nowMillis) {
            return session != null
                    && session.getExpiresAtMillis() != StoredSession.EXPIRY_UNKNOWN
                    && session.getExpiresAtMillis() - nowMillis < marginMillis;
        }
    }

    private static final long MILLIS_PER_SECOND = 1000L;

    private final TokenStore tokenStore;
    private final Clock clock;
    private final CopyOnWriteArraySet<SessionExpiredListener> listeners =
            new CopyOnWriteArraySet<>();

    private final Object lock = new Object();
    // Guarded by "lock".
    private long generation;

    public SessionManager(TokenStore tokenStore) {
        this(tokenStore, Clock.SYSTEM);
    }

    public SessionManager(TokenStore tokenStore, Clock clock) {
        this.tokenStore = tokenStore;
        this.clock = clock;
    }

    public boolean hasSession() {
        return snapshot().hasSession();
    }

    @Nullable
    public String getAccessToken() {
        return snapshot().getAccessToken();
    }

    @Nullable
    public String getRefreshToken() {
        return snapshot().getRefreshToken();
    }

    /** The current session and its generation, read atomically. */
    public Snapshot snapshot() {
        synchronized (lock) {
            return new Snapshot(generation, tokenStore.load());
        }
    }

    /**
     * Starts a session (sign-in).
     *
     * @param expiresInSeconds lifetime of the access token as reported by the server; 0 or less
     *                         when unknown.
     * @return {@code false} if the session could not be stored; there is no session then.
     */
    public boolean saveTokens(String accessToken, String refreshToken, long expiresInSeconds) {
        synchronized (lock) {
            if (tokenStore.save(newSession(accessToken, refreshToken, expiresInSeconds))) {
                return true;
            }
            // Nothing is stored any more: whatever session there was has ended.
            generation++;
            return false;
        }
    }

    /**
     * Stores the result of a token refresh, unless the session ended since {@code startedFrom}
     * was taken.
     *
     * @return {@code true} if the tokens were stored; {@code false} if they were discarded
     *         because the user signed out (or the session expired) in the meantime, or if they
     *         could not be stored, which ends the session (expiry listeners are told).
     */
    public boolean replaceTokens(Snapshot startedFrom, String accessToken, String refreshToken,
            long expiresInSeconds) {
        synchronized (lock) {
            if (startedFrom.generation != generation) {
                return false;
            }
            if (tokenStore.save(newSession(accessToken, refreshToken, expiresInSeconds))) {
                return true;
            }
            // The rotated tokens could not be stored and the old ones are no longer valid:
            // the session is over, as if the server had rejected it.
            generation++;
        }
        notifyExpired();
        return false;
    }

    /** Deliberate sign-out: clears the tokens without notifying expiry listeners. */
    public void clear() {
        synchronized (lock) {
            generation++;
            tokenStore.clear();
        }
    }

    /** The server no longer accepts the session: clear the tokens and tell the UI. */
    public void expire() {
        synchronized (lock) {
            generation++;
            tokenStore.clear();
        }
        notifyExpired();
    }

    /**
     * Like {@link #expire()}, but only if the session is still the one {@code rejected} was
     * taken from. Used when the server rejects a refresh token.
     *
     * @return {@code true} if the session was ended by this call.
     */
    public boolean expire(Snapshot rejected) {
        synchronized (lock) {
            if (rejected.generation != generation) {
                return false;
            }
            generation++;
            tokenStore.clear();
        }
        notifyExpired();
        return true;
    }

    /**
     * Like {@link #expire()}, but only if {@code rejectedAccessToken} is still the current
     * access token. Used when a request is rejected again right after a successful refresh.
     *
     * @return {@code true} if the session was ended by this call.
     */
    public boolean expireIfAccessToken(String rejectedAccessToken) {
        synchronized (lock) {
            StoredSession current = tokenStore.load();
            if (current == null || !current.getAccessToken().equals(rejectedAccessToken)) {
                return false;
            }
            generation++;
            tokenStore.clear();
        }
        notifyExpired();
        return true;
    }

    public void addSessionExpiredListener(SessionExpiredListener listener) {
        listeners.add(listener);
    }

    public void removeSessionExpiredListener(SessionExpiredListener listener) {
        listeners.remove(listener);
    }

    private StoredSession newSession(String accessToken, String refreshToken,
            long expiresInSeconds) {
        long expiresAtMillis = expiresInSeconds > 0
                ? clock.nowMillis() + expiresInSeconds * MILLIS_PER_SECOND
                : StoredSession.EXPIRY_UNKNOWN;
        return new StoredSession(accessToken, refreshToken, expiresAtMillis);
    }

    /** Outside the lock: listeners may call back into this class or do slow work. */
    private void notifyExpired() {
        for (SessionExpiredListener listener : listeners) {
            listener.onSessionExpired();
        }
    }
}
