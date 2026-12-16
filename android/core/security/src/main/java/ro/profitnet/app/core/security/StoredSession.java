package ro.profitnet.app.core.security;

import java.util.Objects;

/**
 * The session as it is persisted: the token pair and the moment the access token expires. The
 * three values are always written and read together. Immutable.
 */
public final class StoredSession {

    /** Value of {@link #getExpiresAtMillis()} when the expiry is not known. */
    public static final long EXPIRY_UNKNOWN = 0L;

    private final String accessToken;
    private final String refreshToken;
    private final long expiresAtMillis;

    public StoredSession(String accessToken, String refreshToken, long expiresAtMillis) {
        this.accessToken = Objects.requireNonNull(accessToken, "accessToken");
        this.refreshToken = Objects.requireNonNull(refreshToken, "refreshToken");
        this.expiresAtMillis = Math.max(EXPIRY_UNKNOWN, expiresAtMillis);
    }

    public String getAccessToken() {
        return accessToken;
    }

    public String getRefreshToken() {
        return refreshToken;
    }

    /** Wall-clock time (epoch milliseconds) at which the access token expires, or 0. */
    public long getExpiresAtMillis() {
        return expiresAtMillis;
    }

    @Override
    public boolean equals(Object o) {
        if (this == o) {
            return true;
        }
        if (!(o instanceof StoredSession)) {
            return false;
        }
        StoredSession other = (StoredSession) o;
        return expiresAtMillis == other.expiresAtMillis
                && accessToken.equals(other.accessToken)
                && refreshToken.equals(other.refreshToken);
    }

    @Override
    public int hashCode() {
        return Objects.hash(accessToken, refreshToken, expiresAtMillis);
    }

    /** Tokens are secrets: never include them in logs. */
    @Override
    public String toString() {
        return "StoredSession{expiresAtMillis=" + expiresAtMillis + '}';
    }
}
