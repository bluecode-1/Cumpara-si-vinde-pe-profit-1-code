package ro.profitnet.app.core.network;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertTrue;

import com.google.gson.Gson;

import java.util.Arrays;
import java.util.Collections;

import org.junit.Test;

import ro.profitnet.app.core.common.AppError;

public class ProblemJsonParserTest {

    private static final String RATE_LIMITED_WITH_BODY_VALUE =
            "{\"status\":429,\"code\":\"RATE_LIMITED\",\"retryAfterSeconds\":42}";
    private static final String RATE_LIMITED_WITHOUT_VALUE =
            "{\"status\":429,\"code\":\"RATE_LIMITED\"}";

    private final ProblemJsonParser parser = new ProblemJsonParser(new Gson());

    @Test
    public void retryAfterHeaderWins() {
        assertEquals(17, parser.parse(429, RATE_LIMITED_WITH_BODY_VALUE, "17")
                .getRetryAfterSeconds());
        assertEquals(17, parser.parse(429, RATE_LIMITED_WITH_BODY_VALUE, " 17 ")
                .getRetryAfterSeconds());
    }

    @Test
    public void bodyValueIsUsedWithoutAUsableHeader() {
        assertEquals(42, parser.parse(429, RATE_LIMITED_WITH_BODY_VALUE, null)
                .getRetryAfterSeconds());
        // The HTTP-date form, garbage, zero and negative numbers are not usable.
        for (String header : Arrays.asList("Wed, 21 Oct 2026 07:28:00 GMT", "soon", "0", "-5",
                "", "9999999999")) {
            assertEquals(header, 42, parser.parse(429, RATE_LIMITED_WITH_BODY_VALUE, header)
                    .getRetryAfterSeconds());
        }
    }

    @Test
    public void sixtySecondsWhenNeitherGivesAValue() {
        assertEquals(60, parser.parse(429, RATE_LIMITED_WITHOUT_VALUE, null)
                .getRetryAfterSeconds());
        assertEquals(60, parser.parse(429, "{\"code\":\"RATE_LIMITED\",\"retryAfterSeconds\":0}",
                "soon").getRetryAfterSeconds());
        // No body at all: still a rate limit, by status.
        AppError bare = parser.parse(429, "", null);
        assertEquals(AppError.CODE_RATE_LIMITED, bare.getCode());
        assertEquals(60, bare.getRetryAfterSeconds());
    }

    @Test
    public void retryAfterIsIgnoredForOtherErrors() {
        assertEquals(0, parser.parse(503, "", "120").getRetryAfterSeconds());
    }

    @Test
    public void codeStatusAndFieldErrorsAreKept() {
        AppError error = parser.parse(400, "{\"status\":400,\"code\":\"VALIDATION_FAILED\","
                + "\"detail\":\"secret detail\",\"errors\":{\"displayName\":[\"too long\"]}}");

        assertEquals(AppError.CODE_VALIDATION_FAILED, error.getCode());
        assertEquals(400, error.getHttpStatus());
        assertTrue(error.hasFieldError("displayName"));
        assertEquals(Collections.singletonList("too long"),
                error.getFieldErrors().get("displayName"));
    }

    @Test
    public void statusDecidesWhenThereIsNoProblemCode() {
        assertEquals(new AppError(AppError.CODE_UNAUTHORIZED, 401), parser.parse(401, null));
        assertEquals(new AppError(AppError.CODE_UNKNOWN, 502),
                parser.parse(502, "<html>Bad gateway</html>"));
    }
}
