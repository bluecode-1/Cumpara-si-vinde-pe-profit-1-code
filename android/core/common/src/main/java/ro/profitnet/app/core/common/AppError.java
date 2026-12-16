package ro.profitnet.app.core.common;

import java.util.ArrayList;
import java.util.Collections;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Objects;

/**
 * The single error type used across the app. {@code code} is the stable machine-readable code
 * from an {@code application/problem+json} body (or one of the client-side codes below);
 * user-facing text is looked up from string resources by code and never comes from the server.
 *
 * <p>Besides the code and the HTTP status it carries the waiting time of a rate-limit response
 * and the field-level validation errors of the problem body. Immutable.
 */
public final class AppError {

    /** Server code: the SMS code is wrong or expired. */
    public static final String CODE_OTP_INVALID = "OTP_INVALID";
    /** Server code: too many attempts. */
    public static final String CODE_RATE_LIMITED = "RATE_LIMITED";
    /** Server code: the request body was rejected; see {@link #getFieldErrors()}. */
    public static final String CODE_VALIDATION_FAILED = "VALIDATION_FAILED";
    /** Server code: the refresh token was rejected. */
    public static final String CODE_REFRESH_TOKEN_INVALID = "REFRESH_TOKEN_INVALID";
    /** Client code: the request never reached the server (no connectivity). */
    public static final String CODE_NETWORK = "NETWORK";
    /** Client code: the connection or the response took too long. */
    public static final String CODE_TIMEOUT = "TIMEOUT";
    /**
     * The session is gone or was not accepted and the user must sign in again. Sent by the
     * server, and used by the client for a 401 without a problem code.
     */
    public static final String CODE_UNAUTHORIZED = "UNAUTHORIZED";
    /** Client code: the response could not be understood or carried no problem code. */
    public static final String CODE_UNKNOWN = "UNKNOWN";

    /** HTTP status used when no HTTP exchange took place. */
    public static final int NO_HTTP_STATUS = 0;
    /** HTTP status of a rate-limit response. */
    public static final int HTTP_TOO_MANY_REQUESTS = 429;
    /**
     * Waiting time used for a rate-limit response that gives none (neither a
     * {@code Retry-After} header nor {@code retryAfterSeconds} in the body). The same value is
     * used on all platforms.
     */
    public static final int DEFAULT_RETRY_AFTER_SECONDS = 60;

    private final String code;
    private final int httpStatus;
    private final int retryAfterSeconds;
    private final Map<String, List<String>> fieldErrors;

    public AppError(String code, int httpStatus) {
        this(code, httpStatus, 0, null);
    }

    /**
     * @param retryAfterSeconds seconds to wait before trying again; 0 when the error is not a
     *                          rate limit.
     * @param fieldErrors       validation messages by field name; may be {@code null}.
     */
    public AppError(String code, int httpStatus, int retryAfterSeconds,
            Map<String, List<String>> fieldErrors) {
        this.code = Objects.requireNonNull(code, "code");
        this.httpStatus = httpStatus;
        this.retryAfterSeconds = Math.max(0, retryAfterSeconds);
        this.fieldErrors = copyOf(fieldErrors);
    }

    public static AppError network() {
        return new AppError(CODE_NETWORK, NO_HTTP_STATUS);
    }

    public static AppError timeout() {
        return new AppError(CODE_TIMEOUT, NO_HTTP_STATUS);
    }

    public static AppError unknown(int httpStatus) {
        return new AppError(CODE_UNKNOWN, httpStatus);
    }

    public static AppError local(String code) {
        return new AppError(code, NO_HTTP_STATUS);
    }

    public String getCode() {
        return code;
    }

    public int getHttpStatus() {
        return httpStatus;
    }

    public boolean hasCode(String other) {
        return code.equals(other);
    }

    /** Rate limited: by problem code or, when the body carried none, by status 429. */
    public boolean isRateLimited() {
        return CODE_RATE_LIMITED.equals(code) || httpStatus == HTTP_TOO_MANY_REQUESTS;
    }

    /**
     * Seconds to wait before the next attempt. For a rate-limit error this is never 0: the
     * shared default applies when the server gave no value. 0 for every other error.
     */
    public int getRetryAfterSeconds() {
        if (retryAfterSeconds == 0 && isRateLimited()) {
            return DEFAULT_RETRY_AFTER_SECONDS;
        }
        return retryAfterSeconds;
    }

    /** Field-level validation messages from the problem body; empty if there were none. */
    public Map<String, List<String>> getFieldErrors() {
        return fieldErrors;
    }

    public boolean hasFieldError(String field) {
        return fieldErrors.containsKey(field);
    }

    @Override
    public boolean equals(Object o) {
        if (this == o) {
            return true;
        }
        if (!(o instanceof AppError)) {
            return false;
        }
        AppError other = (AppError) o;
        return httpStatus == other.httpStatus
                && getRetryAfterSeconds() == other.getRetryAfterSeconds()
                && code.equals(other.code)
                && fieldErrors.equals(other.fieldErrors);
    }

    @Override
    public int hashCode() {
        return Objects.hash(code, httpStatus, getRetryAfterSeconds(), fieldErrors);
    }

    /** Field error texts come from the server and may echo user input: only names are shown. */
    @Override
    public String toString() {
        return "AppError{code='" + code + "', httpStatus=" + httpStatus
                + (isRateLimited() ? ", retryAfterSeconds=" + getRetryAfterSeconds() : "")
                + (fieldErrors.isEmpty() ? "" : ", fields=" + fieldErrors.keySet())
                + '}';
    }

    private static Map<String, List<String>> copyOf(Map<String, List<String>> source) {
        if (source == null || source.isEmpty()) {
            return Collections.emptyMap();
        }
        Map<String, List<String>> copy = new LinkedHashMap<>();
        for (Map.Entry<String, List<String>> entry : source.entrySet()) {
            if (entry.getKey() == null) {
                continue;
            }
            List<String> messages = new ArrayList<>();
            if (entry.getValue() != null) {
                for (String message : entry.getValue()) {
                    if (message != null) {
                        messages.add(message);
                    }
                }
            }
            copy.put(entry.getKey(), Collections.unmodifiableList(messages));
        }
        return Collections.unmodifiableMap(copy);
    }
}
