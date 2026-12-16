package ro.profitnet.app.core.network;

import androidx.annotation.Nullable;

import com.google.gson.Gson;
import com.google.gson.JsonParseException;

import java.util.List;
import java.util.Map;

import ro.profitnet.app.core.common.AppError;
import ro.profitnet.app.core.network.dto.ProblemDto;

/**
 * Maps an error response to {@link AppError}. The {@code code}, the HTTP status, the field
 * errors and, for a rate limit, the waiting time are kept; the server's {@code title} and
 * {@code detail} are never shown to the user.
 */
public final class ProblemJsonParser {

    private static final int HTTP_UNAUTHORIZED = 401;

    private final Gson gson;

    public ProblemJsonParser(Gson gson) {
        this.gson = gson;
    }

    public AppError parse(int httpStatus, @Nullable String body) {
        return parse(httpStatus, body, null);
    }

    /**
     * @param retryAfterHeader value of the {@code Retry-After} response header, if any.
     */
    public AppError parse(int httpStatus, @Nullable String body,
            @Nullable String retryAfterHeader) {
        ProblemDto problem = null;
        if (body != null && !body.isEmpty()) {
            try {
                problem = gson.fromJson(body, ProblemDto.class);
            } catch (JsonParseException ignored) {
                // Not a problem+json body (e.g. an HTML error page from a proxy).
            }
        }
        String code = problem == null || problem.code == null || problem.code.isEmpty()
                ? null
                : problem.code;
        if (code == null) {
            if (httpStatus == HTTP_UNAUTHORIZED) {
                code = AppError.CODE_UNAUTHORIZED;
            } else if (httpStatus == AppError.HTTP_TOO_MANY_REQUESTS) {
                code = AppError.CODE_RATE_LIMITED;
            } else {
                code = AppError.CODE_UNKNOWN;
            }
        }
        Map<String, List<String>> fieldErrors = problem == null ? null : problem.errors;
        int retryAfterSeconds = 0;
        if (httpStatus == AppError.HTTP_TOO_MANY_REQUESTS
                || AppError.CODE_RATE_LIMITED.equals(code)) {
            retryAfterSeconds = retryAfterSeconds(retryAfterHeader,
                    problem == null ? null : problem.retryAfterSeconds);
        }
        return new AppError(code, httpStatus, retryAfterSeconds, fieldErrors);
    }

    /**
     * The waiting time of a rate-limit response: the {@code Retry-After} header (seconds) if it
     * is usable, otherwise {@code retryAfterSeconds} from the body, otherwise the shared
     * default.
     */
    static int retryAfterSeconds(@Nullable String header, @Nullable Integer bodyValue) {
        Integer fromHeader = parseSeconds(header);
        if (fromHeader != null) {
            return fromHeader;
        }
        if (bodyValue != null && bodyValue > 0) {
            return bodyValue;
        }
        return AppError.DEFAULT_RETRY_AFTER_SECONDS;
    }

    /**
     * @return the header as a positive number of seconds, or {@code null} if it is missing,
     *         zero or not a plain number (the HTTP-date form is not used by this API).
     */
    @Nullable
    private static Integer parseSeconds(@Nullable String header) {
        if (header == null) {
            return null;
        }
        String trimmed = header.trim();
        if (trimmed.isEmpty() || trimmed.length() > 9) {
            return null;
        }
        for (int i = 0; i < trimmed.length(); i++) {
            char c = trimmed.charAt(i);
            if (c < '0' || c > '9') {
                return null;
            }
        }
        int seconds = Integer.parseInt(trimmed);
        return seconds > 0 ? seconds : null;
    }
}
