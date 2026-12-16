package ro.profitnet.app.core.common;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNotEquals;
import static org.junit.Assert.assertTrue;

import java.util.Arrays;
import java.util.Collections;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

import org.junit.Test;

public class AppErrorTest {

    @Test
    public void rateLimitWithoutAValueUsesTheSharedDefault() {
        assertEquals(60, AppError.DEFAULT_RETRY_AFTER_SECONDS);
        assertEquals(60, new AppError(AppError.CODE_RATE_LIMITED, 429).getRetryAfterSeconds());
        // A 429 without a problem code is still a rate limit.
        AppError byStatus = AppError.unknown(429);
        assertTrue(byStatus.isRateLimited());
        assertEquals(60, byStatus.getRetryAfterSeconds());
    }

    @Test
    public void rateLimitKeepsTheServerValue() {
        AppError error = new AppError(AppError.CODE_RATE_LIMITED, 429, 17, null);

        assertEquals(17, error.getRetryAfterSeconds());
        assertNotEquals(new AppError(AppError.CODE_RATE_LIMITED, 429), error);
    }

    @Test
    public void otherErrorsHaveNoWaitingTime() {
        assertFalse(AppError.network().isRateLimited());
        assertEquals(0, AppError.network().getRetryAfterSeconds());
        assertEquals(0, AppError.unknown(503).getRetryAfterSeconds());
        assertEquals(0, new AppError("X", 400, -5, null).getRetryAfterSeconds());
    }

    @Test
    public void fieldErrorsAreCopiedAndReadOnly() {
        Map<String, List<String>> source = new HashMap<>();
        source.put("displayName", Arrays.asList("too long", null));
        source.put("empty", null);
        AppError error = new AppError(AppError.CODE_VALIDATION_FAILED, 400, 0, source);
        source.clear();

        assertTrue(error.hasFieldError("displayName"));
        assertFalse(error.hasFieldError("phone"));
        assertEquals(Collections.singletonList("too long"),
                error.getFieldErrors().get("displayName"));
        assertTrue(error.getFieldErrors().get("empty").isEmpty());
        try {
            error.getFieldErrors().put("x", Collections.emptyList());
            throw new AssertionError("field errors must be read-only");
        } catch (UnsupportedOperationException expected) {
            // expected
        }
    }

    @Test
    public void toStringNeverContainsServerProvidedFieldMessages() {
        AppError error = new AppError(AppError.CODE_VALIDATION_FAILED, 400, 0,
                Collections.singletonMap("displayName",
                        Collections.singletonList("\"Ioana\" is taken")));

        String text = error.toString();

        assertTrue(text.contains("displayName"));
        assertFalse(text.contains("Ioana"));
    }

    @Test
    public void timeoutIsDistinctFromNoNetwork() {
        assertEquals(AppError.CODE_TIMEOUT, AppError.timeout().getCode());
        assertNotEquals(AppError.network(), AppError.timeout());
    }
}
