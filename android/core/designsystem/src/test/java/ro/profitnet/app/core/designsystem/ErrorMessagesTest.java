package ro.profitnet.app.core.designsystem;

import static org.junit.Assert.assertEquals;

import org.junit.Test;

import ro.profitnet.app.core.common.AppError;

/** The table of docs/06-flux-onboarding.md, section 7.8. */
public class ErrorMessagesTest {

    @Test
    public void otpInvalid() {
        assertEquals(R.string.error_otp_invalid,
                ErrorMessages.forError(new AppError(AppError.CODE_OTP_INVALID, 422)));
    }

    @Test
    public void rateLimitedByCodeOrStatus() {
        assertEquals(R.string.error_rate_limited,
                ErrorMessages.forError(new AppError(AppError.CODE_RATE_LIMITED, 429)));
        assertEquals(R.string.error_rate_limited,
                ErrorMessages.forError(new AppError("SOMETHING_ELSE", 429)));
    }

    @Test
    public void validationByCodeOrByStatus400And422WithoutAKnownCode() {
        assertEquals(R.string.error_validation,
                ErrorMessages.forError(new AppError(AppError.CODE_VALIDATION_FAILED, 400)));
        assertEquals(R.string.error_validation, ErrorMessages.forError(AppError.unknown(400)));
        assertEquals(R.string.error_validation, ErrorMessages.forError(AppError.unknown(422)));
        assertEquals(R.string.error_validation,
                ErrorMessages.forError(new AppError("SOME_NEW_SERVER_CODE", 422)));
    }

    @Test
    public void sessionExpiredByCodeOrStatus() {
        assertEquals(R.string.error_session_expired,
                ErrorMessages.forError(new AppError(AppError.CODE_UNAUTHORIZED, 401)));
        assertEquals(R.string.error_session_expired,
                ErrorMessages.forError(new AppError(AppError.CODE_REFRESH_TOKEN_INVALID, 401)));
        assertEquals(R.string.error_session_expired,
                ErrorMessages.forError(AppError.unknown(401)));
    }

    @Test
    public void serverErrorsFrom500Up() {
        assertEquals(R.string.error_server, ErrorMessages.forError(AppError.unknown(500)));
        assertEquals(R.string.error_server, ErrorMessages.forError(AppError.unknown(503)));
        assertEquals(R.string.error_server,
                ErrorMessages.forError(new AppError("INTERNAL", 502)));
    }

    @Test
    public void timeoutAndNoNetworkAreDistinct() {
        assertEquals(R.string.error_timeout, ErrorMessages.forError(AppError.timeout()));
        assertEquals(R.string.error_network, ErrorMessages.forError(AppError.network()));
    }

    @Test
    public void everythingElseIsGeneric() {
        assertEquals(R.string.error_generic,
                ErrorMessages.forError(new AppError("SOME_NEW_SERVER_CODE", 409)));
        assertEquals(R.string.error_generic, ErrorMessages.forError(AppError.unknown(404)));
        assertEquals(R.string.error_generic,
                ErrorMessages.forError(AppError.unknown(AppError.NO_HTTP_STATUS)));
        assertEquals(R.string.error_generic,
                ErrorMessages.forError(AppError.local("LOCAL_SOMETHING")));
    }
}
