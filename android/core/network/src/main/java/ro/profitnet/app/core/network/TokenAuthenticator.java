package ro.profitnet.app.core.network;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import java.io.IOException;

import okhttp3.Authenticator;
import okhttp3.Request;
import okhttp3.Response;
import okhttp3.Route;
import ro.profitnet.app.core.common.AppError;
import ro.profitnet.app.core.common.diagnostics.AppLogger;
import ro.profitnet.app.core.security.SessionManager;

/**
 * Handles 401 responses: refreshes the token pair once, serialized across concurrent requests
 * (single flight, see {@link TokenRefresher}), then repeats the failed request once with the
 * new access token.
 *
 * <ul>
 *   <li>If another request already refreshed while this one waited, the new token is reused
 *       without a second refresh call.</li>
 *   <li>If the server rejects the refresh token (400, 401 or 403), the session is cleared and
 *       listeners are told (the UI goes back to the welcome screen).</li>
 *   <li>If the refresh fails for any other reason (5xx, 429, unreadable response), the session
 *       is kept and the request fails with a {@link RefreshUnavailableException} carrying the
 *       matching error.</li>
 *   <li>If the refresh call fails for connectivity reasons, the {@link IOException} is passed
 *       on and the session is kept: being offline must not sign the user out.</li>
 *   <li>If the repeated request is rejected with 401 again, the session is cleared: a token
 *       the server has just issued and does not accept cannot be recovered from.</li>
 * </ul>
 */
public final class TokenAuthenticator implements Authenticator {

    private static final String TAG = "TokenAuthenticator";
    private static final int HTTP_UNAUTHORIZED = 401;

    private final SessionManager sessionManager;
    private final TokenRefresher tokenRefresher;
    private final AppLogger logger;

    public TokenAuthenticator(SessionManager sessionManager, TokenRefresher tokenRefresher,
            AppLogger logger) {
        this.sessionManager = sessionManager;
        this.tokenRefresher = tokenRefresher;
        this.logger = logger;
    }

    @Nullable
    @Override
    public Request authenticate(@Nullable Route route, @NonNull Response response)
            throws IOException {
        Request failedRequest = response.request();
        String failedHeader = failedRequest.header(AuthInterceptor.AUTHORIZATION);
        if (failedHeader == null || !failedHeader.startsWith(AuthInterceptor.BEARER_PREFIX)) {
            // A public endpoint answered 401: there is nothing to refresh.
            return null;
        }
        String failedToken = failedHeader.substring(AuthInterceptor.BEARER_PREFIX.length());
        if (attemptCount(response) > 1) {
            // The request was already repeated once with a fresh token and was rejected again.
            if (sessionManager.expireIfAccessToken(failedToken)) {
                logger.warn(TAG, failedRequest.method() + ' ' + failedRequest.url().encodedPath()
                        + ": 401 again after a refresh; session cleared");
            }
            return null;
        }

        TokenRefresher.Outcome outcome = tokenRefresher.refreshAfterUnauthorized(failedToken);
        switch (outcome.getStatus()) {
            case REFRESHED:
                return failedRequest.newBuilder()
                        .header(AuthInterceptor.AUTHORIZATION,
                                AuthInterceptor.BEARER_PREFIX + outcome.getAccessToken())
                        .build();
            case TRANSIENT_FAILURE:
                AppError error = outcome.getError();
                throw new RefreshUnavailableException(
                        error == null ? AppError.unknown(AppError.NO_HTTP_STATUS) : error);
            default:
                // No session any more (rejected refresh or sign-out): the 401 stands.
                return null;
        }
    }

    /** Number of 401 responses received for this call so far, including the current one. */
    private static int attemptCount(Response response) {
        int count = 1;
        Response prior = response.priorResponse();
        while (prior != null) {
            if (prior.code() == HTTP_UNAUTHORIZED) {
                count++;
            }
            prior = prior.priorResponse();
        }
        return count;
    }
}
