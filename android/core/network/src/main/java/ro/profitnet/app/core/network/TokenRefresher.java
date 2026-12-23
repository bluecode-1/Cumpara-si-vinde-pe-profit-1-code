package ro.profitnet.app.core.network;

import androidx.annotation.Nullable;

import java.io.IOException;

import okhttp3.ResponseBody;
import ro.profitnet.app.core.common.AppError;
import ro.profitnet.app.core.common.Clock;
import ro.profitnet.app.core.common.diagnostics.AppLogger;
import ro.profitnet.app.core.network.api.AuthApi;
import ro.profitnet.app.core.network.dto.RefreshRequestDto;
import ro.profitnet.app.core.network.dto.TokenPairDto;
import ro.profitnet.app.core.security.SessionManager;

/**
 * Refreshes the token pair ({@code POST /auth/refresh}), one call at a time. Both ways of
 * refreshing go through here and share the same lock: the reaction to a 401
 * ({@link TokenAuthenticator}) and the refresh shortly before expiry ({@link AuthInterceptor}).
 *
 * <p>Outcome rules:
 * <ul>
 *   <li>{@code 400}, {@code 401} or {@code 403}: the server rejected the refresh token. The
 *       session is cleared and listeners are told (the UI goes back to the welcome screen).</li>
 *   <li>Any other failure — 5xx, 429, an unreadable body, a 2xx without usable tokens — is
 *       transient: the session is kept.</li>
 *   <li>A connectivity failure is passed on as the {@link IOException} it is; the session is
 *       kept as well.</li>
 *   <li>New tokens are stored only if the session did not end while the call was in flight
 *       (see {@link SessionManager#replaceTokens}): a sign-out is never undone.</li>
 * </ul>
 *
 * <p>The {@link AuthApi} given here must be backed by a client <em>without</em> the
 * authenticator and the auth interceptor, otherwise a failing refresh would recurse.
 */
public final class TokenRefresher {

    /** Refresh before a request if the access token expires sooner than this. */
    public static final long EXPIRY_MARGIN_MILLIS = 60_000L;

    /** What a refresh attempt led to. */
    public enum Status {
        /** The session has a valid access token: freshly issued, or issued a moment ago. */
        REFRESHED,
        /** There is no session (signed out, or it ended while the refresh was in flight). */
        NO_SESSION,
        /** The server rejected the refresh token; the session was cleared. */
        REJECTED,
        /** The refresh failed for a reason that says nothing about the session; it is kept. */
        TRANSIENT_FAILURE
    }

    /** Result of {@link #refreshAfterUnauthorized} and {@link #refreshIfExpiring}. */
    public static final class Outcome {

        private final Status status;
        @Nullable
        private final String accessToken;
        @Nullable
        private final AppError error;

        private Outcome(Status status, @Nullable String accessToken, @Nullable AppError error) {
            this.status = status;
            this.accessToken = accessToken;
            this.error = error;
        }

        public Status getStatus() {
            return status;
        }

        /** The access token to use; only for {@link Status#REFRESHED}. */
        @Nullable
        public String getAccessToken() {
            return accessToken;
        }

        /** Why the refresh failed; only for {@link Status#TRANSIENT_FAILURE}. */
        @Nullable
        public AppError getError() {
            return error;
        }
    }

    private static final String TAG = "TokenRefresher";

    private final SessionManager sessionManager;
    private final AuthApi refreshApi;
    private final ProblemJsonParser problemJsonParser;
    private final Clock clock;
    private final AppLogger logger;
    /** Single flight: only one refresh call is in progress at any time. */
    private final Object refreshLock = new Object();

    public TokenRefresher(SessionManager sessionManager, AuthApi refreshApi,
            ProblemJsonParser problemJsonParser, Clock clock, AppLogger logger) {
        this.sessionManager = sessionManager;
        this.refreshApi = refreshApi;
        this.problemJsonParser = problemJsonParser;
        this.clock = clock;
        this.logger = logger;
    }

    /** @return whether the current access token is known to expire within the margin. */
    public boolean isExpiring() {
        return sessionManager.snapshot().expiresWithin(EXPIRY_MARGIN_MILLIS, clock.nowMillis());
    }

    /**
     * A request sent with {@code rejectedAccessToken} was answered 401. Refreshes, unless
     * another request already did so while this one waited for the lock.
     *
     * @throws IOException if the refresh call failed for connectivity reasons.
     */
    public Outcome refreshAfterUnauthorized(String rejectedAccessToken) throws IOException {
        synchronized (refreshLock) {
            SessionManager.Snapshot snapshot = sessionManager.snapshot();
            if (!snapshot.hasSession()) {
                return new Outcome(Status.NO_SESSION, null, null);
            }
            String current = snapshot.getAccessToken();
            if (current != null && !current.equals(rejectedAccessToken)) {
                // Another request refreshed the session while this one was waiting.
                return new Outcome(Status.REFRESHED, current, null);
            }
            return refresh(snapshot);
        }
    }

    /**
     * Refreshes ahead of a request if the access token is about to expire. Does nothing (and
     * reports {@link Status#REFRESHED} with the current token) if another request refreshed
     * while this one waited for the lock.
     *
     * @throws IOException if the refresh call failed for connectivity reasons.
     */
    public Outcome refreshIfExpiring() throws IOException {
        synchronized (refreshLock) {
            SessionManager.Snapshot snapshot = sessionManager.snapshot();
            if (!snapshot.hasSession()) {
                return new Outcome(Status.NO_SESSION, null, null);
            }
            if (!snapshot.expiresWithin(EXPIRY_MARGIN_MILLIS, clock.nowMillis())) {
                return new Outcome(Status.REFRESHED, snapshot.getAccessToken(), null);
            }
            return refresh(snapshot);
        }
    }

    /** Must be called with {@link #refreshLock} held. */
    private Outcome refresh(SessionManager.Snapshot snapshot) throws IOException {
        retrofit2.Response<TokenPairDto> response;
        try {
            response = refreshApi.refresh(new RefreshRequestDto(snapshot.getRefreshToken()))
                    .execute();
        } catch (IOException e) {
            if (isUndecodableBody(e)) {
                logger.error(TAG, "Refresh: the response could not be decoded; session kept", e);
                return transientFailure(AppError.unknown(AppError.NO_HTTP_STATUS));
            }
            logger.warn(TAG, "Refresh failed: no connection (" + e.getClass().getSimpleName()
                    + "); session kept");
            throw e;
        } catch (RuntimeException e) {
            // Gson reports a body of the wrong shape with an unchecked exception.
            logger.error(TAG, "Refresh: the response could not be decoded; session kept", e);
            return transientFailure(AppError.unknown(AppError.NO_HTTP_STATUS));
        }

        int status = response.code();
        if (!response.isSuccessful()) {
            if (isRejection(status)) {
                boolean ended = sessionManager.expire(snapshot);
                logger.warn(TAG, "Refresh rejected: status " + status
                        + (ended ? "; session cleared" : "; session had already ended"));
                return new Outcome(Status.REJECTED, null, null);
            }
            logger.warn(TAG, "Refresh failed: status " + status + "; session kept");
            return transientFailure(toError(response));
        }

        TokenPairDto tokens = response.body();
        if (tokens == null || isBlank(tokens.accessToken) || isBlank(tokens.refreshToken)) {
            logger.error(TAG, "Refresh: status " + status + " without tokens; session kept",
                    null);
            return transientFailure(AppError.unknown(status));
        }
        long expiresInSeconds = tokens.expiresInSeconds == null ? 0 : tokens.expiresInSeconds;
        if (!sessionManager.replaceTokens(snapshot, tokens.accessToken, tokens.refreshToken,
                expiresInSeconds)) {
            // Signed out while the call was in flight (the new tokens are dropped), or the new
            // tokens could not be stored (the session ended; the store logged why).
            logger.info(TAG, "Refresh succeeded but its result was not kept; no session");
            return new Outcome(Status.NO_SESSION, null, null);
        }
        logger.info(TAG, "Refresh succeeded");
        return new Outcome(Status.REFRESHED, tokens.accessToken, null);
    }

    private static Outcome transientFailure(AppError error) {
        return new Outcome(Status.TRANSIENT_FAILURE, null, error);
    }

    /** The only statuses that mean "this refresh token is no longer accepted". */
    private static boolean isRejection(int status) {
        return status == 400 || status == 401 || status == 403;
    }

    private AppError toError(retrofit2.Response<?> response) {
        String body = null;
        try (ResponseBody errorBody = response.errorBody()) {
            if (errorBody != null) {
                body = errorBody.string();
            }
        } catch (IOException ignored) {
            // The status alone decides the error.
        }
        return problemJsonParser.parse(response.code(), body,
                response.headers().get("Retry-After"));
    }

    /** Gson's stream errors are IOExceptions, but they are about content, not connectivity. */
    private static boolean isUndecodableBody(IOException e) {
        return e instanceof com.google.gson.stream.MalformedJsonException;
    }

    private static boolean isBlank(@Nullable String value) {
        return value == null || value.trim().isEmpty();
    }
}
