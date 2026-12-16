package ro.profitnet.app.core.designsystem;

import androidx.annotation.StringRes;

import ro.profitnet.app.core.common.AppError;

/**
 * Maps an {@link AppError} to the text shown to the user (docs/06-flux-onboarding.md, 7.8). The
 * text always comes from the app's string resources, chosen by the error code and, when the
 * code is not one of the known ones, by the HTTP status; server-provided text is never
 * displayed.
 */
public final class ErrorMessages {

    private static final int HTTP_BAD_REQUEST = 400;
    private static final int HTTP_UNAUTHORIZED = 401;
    private static final int HTTP_UNPROCESSABLE = 422;
    private static final int HTTP_SERVER_ERROR = 500;

    private ErrorMessages() {
    }

    @StringRes
    public static int forError(AppError error) {
        switch (error.getCode()) {
            case AppError.CODE_OTP_INVALID:
                return R.string.error_otp_invalid;
            case AppError.CODE_RATE_LIMITED:
                return R.string.error_rate_limited;
            case AppError.CODE_VALIDATION_FAILED:
                return R.string.error_validation;
            case AppError.CODE_UNAUTHORIZED:
            case AppError.CODE_REFRESH_TOKEN_INVALID:
                return R.string.error_session_expired;
            case AppError.CODE_TIMEOUT:
                return R.string.error_timeout;
            case AppError.CODE_NETWORK:
                return R.string.error_network;
            default:
                return forStatus(error.getHttpStatus());
        }
    }

    /** For a code the app does not know (or none): the status decides. */
    @StringRes
    private static int forStatus(int status) {
        if (status == AppError.HTTP_TOO_MANY_REQUESTS) {
            return R.string.error_rate_limited;
        }
        if (status == HTTP_BAD_REQUEST || status == HTTP_UNPROCESSABLE) {
            return R.string.error_validation;
        }
        if (status == HTTP_UNAUTHORIZED) {
            return R.string.error_session_expired;
        }
        if (status >= HTTP_SERVER_ERROR) {
            return R.string.error_server;
        }
        return R.string.error_generic;
    }
}
