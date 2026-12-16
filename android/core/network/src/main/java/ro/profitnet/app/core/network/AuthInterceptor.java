package ro.profitnet.app.core.network;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import java.io.IOException;

import okhttp3.Interceptor;
import okhttp3.Request;
import okhttp3.Response;
import ro.profitnet.app.core.security.SessionManager;

/**
 * Attaches the access token to every authenticated request. Public endpoints are marked on the
 * Retrofit interface with {@link #NO_AUTH_HEADER_LINE}; the marker is stripped before the
 * request leaves the device and no token is sent to them.
 *
 * <p>If the access token is about to expire (see {@link TokenRefresher#EXPIRY_MARGIN_MILLIS})
 * it is refreshed first, through the same single-flight mechanism the 401 handling uses, so the
 * request does not have to fail once to get a new token. If that early refresh fails for a
 * transient reason the request is sent with the current token anyway.
 */
public final class AuthInterceptor implements Interceptor {

    public static final String NO_AUTH_HEADER = "X-ProfitNet-No-Auth";
    /** Value for Retrofit's {@code @Headers}. */
    public static final String NO_AUTH_HEADER_LINE = NO_AUTH_HEADER + ": true";

    static final String AUTHORIZATION = "Authorization";
    static final String BEARER_PREFIX = "Bearer ";

    private final SessionManager sessionManager;
    @Nullable
    private final TokenRefresher tokenRefresher;

    /** Without early refresh: the token is attached as it is. */
    public AuthInterceptor(SessionManager sessionManager) {
        this(sessionManager, null);
    }

    public AuthInterceptor(SessionManager sessionManager,
            @Nullable TokenRefresher tokenRefresher) {
        this.sessionManager = sessionManager;
        this.tokenRefresher = tokenRefresher;
    }

    @NonNull
    @Override
    public Response intercept(@NonNull Chain chain) throws IOException {
        Request request = chain.request();
        if (request.header(NO_AUTH_HEADER) != null) {
            return chain.proceed(request.newBuilder().removeHeader(NO_AUTH_HEADER).build());
        }
        refreshIfExpiring();
        String accessToken = sessionManager.getAccessToken();
        if (accessToken == null) {
            return chain.proceed(request);
        }
        return chain.proceed(request.newBuilder()
                .header(AUTHORIZATION, BEARER_PREFIX + accessToken)
                .build());
    }

    private void refreshIfExpiring() {
        if (tokenRefresher == null || !tokenRefresher.isExpiring()) {
            return;
        }
        try {
            // Whatever the outcome, the request goes out with the token the session holds
            // afterwards (none, if the refresh token was rejected).
            tokenRefresher.refreshIfExpiring();
        } catch (IOException ignored) {
            // No connection for the refresh: try the request itself with the current token.
        }
    }
}
