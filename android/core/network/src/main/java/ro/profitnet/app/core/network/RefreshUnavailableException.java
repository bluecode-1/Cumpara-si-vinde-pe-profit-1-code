package ro.profitnet.app.core.network;

import java.io.IOException;

import ro.profitnet.app.core.common.AppError;

/**
 * The session could not be refreshed for a transient reason (the refresh endpoint answered
 * 5xx or 429, or with something unreadable). The session is kept and the request that needed
 * the refresh fails with {@link #getError()}.
 *
 * <p>It is an {@link IOException} so that it can travel through OkHttp from the
 * {@link TokenAuthenticator} to {@link ApiCaller}.
 */
public final class RefreshUnavailableException extends IOException {

    private static final long serialVersionUID = 1L;

    private final transient AppError error;

    public RefreshUnavailableException(AppError error) {
        super("Token refresh unavailable: status " + error.getHttpStatus());
        this.error = error;
    }

    public AppError getError() {
        return error == null ? AppError.unknown(AppError.NO_HTTP_STATUS) : error;
    }
}
