package ro.profitnet.app.core.network;

import androidx.annotation.NonNull;

import java.io.IOException;
import java.util.UUID;

import okhttp3.Interceptor;
import okhttp3.Request;
import okhttp3.Response;

/**
 * Adds an {@code Idempotency-Key} header (a fresh UUID) to every {@code POST}, {@code PUT} and
 * {@code PATCH} request.
 *
 * <p>It is an <em>application</em> interceptor, so it runs once per logical call: the repeat
 * that OkHttp makes after a 401 and a token refresh is built from the same request and carries
 * the same key, which lets the server recognise it as the same operation. A request that
 * already has a key (set by the caller to repeat an earlier call) is left alone.
 */
public final class IdempotencyKeyInterceptor implements Interceptor {

    public static final String HEADER = "Idempotency-Key";

    @NonNull
    @Override
    public Response intercept(@NonNull Chain chain) throws IOException {
        Request request = chain.request();
        if (!isMutating(request.method()) || request.header(HEADER) != null) {
            return chain.proceed(request);
        }
        return chain.proceed(request.newBuilder()
                .header(HEADER, UUID.randomUUID().toString())
                .build());
    }

    private static boolean isMutating(String method) {
        return "POST".equals(method) || "PUT".equals(method) || "PATCH".equals(method);
    }
}
