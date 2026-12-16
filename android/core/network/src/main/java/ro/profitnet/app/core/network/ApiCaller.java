package ro.profitnet.app.core.network;

import com.google.gson.JsonParseException;
import com.google.gson.stream.MalformedJsonException;

import java.io.IOException;
import java.io.InterruptedIOException;

import okhttp3.Request;
import okhttp3.ResponseBody;
import retrofit2.Call;
import retrofit2.Response;
import ro.profitnet.app.core.common.AppError;
import ro.profitnet.app.core.common.Result;
import ro.profitnet.app.core.common.diagnostics.AppLogger;

/**
 * Runs a Retrofit call synchronously and converts every outcome to {@link Result}; nothing is
 * thrown. Callers are expected to be on a background executor.
 */
public final class ApiCaller {

    private static final String TAG = "ApiCaller";

    private final ProblemJsonParser problemJsonParser;
    private final AppLogger logger;

    public ApiCaller(ProblemJsonParser problemJsonParser) {
        this(problemJsonParser, AppLogger.NONE);
    }

    public ApiCaller(ProblemJsonParser problemJsonParser, AppLogger logger) {
        this.problemJsonParser = problemJsonParser;
        this.logger = logger;
    }

    /** For endpoints that return a body; a missing body is reported as an error. */
    public <T> Result<T> execute(Call<T> call) {
        return run(call, true);
    }

    /** For endpoints that answer 204 (or whose body is not needed). */
    public Result<Void> executeEmpty(Call<Void> call) {
        return run(call, false);
    }

    private <T> Result<T> run(Call<T> call, boolean bodyRequired) {
        try {
            Response<T> response = call.execute();
            if (!response.isSuccessful()) {
                AppError error = toError(response);
                logger.warn(TAG, operation(call) + " failed: status " + response.code()
                        + ", code " + error.getCode());
                return Result.failure(error);
            }
            T body = response.body();
            if (bodyRequired && body == null) {
                logger.error(TAG, operation(call) + ": empty body, status " + response.code(),
                        null);
                return Result.failure(AppError.unknown(response.code()));
            }
            return Result.success(body);
        } catch (MalformedJsonException | JsonParseException e) {
            // The server answered 2xx with a body that does not match the contract.
            logger.error(TAG, operation(call) + ": the response could not be decoded", e);
            return Result.failure(AppError.unknown(AppError.NO_HTTP_STATUS));
        } catch (RefreshUnavailableException e) {
            // The session could not be refreshed for a transient reason; it was kept.
            return Result.failure(e.getError());
        } catch (InterruptedIOException e) {
            // Connect, read or whole-call timeout (SocketTimeoutException is a subclass).
            logger.warn(TAG, operation(call) + " timed out");
            return Result.failure(AppError.timeout());
        } catch (IOException e) {
            logger.warn(TAG, operation(call) + " failed: no connection ("
                    + e.getClass().getSimpleName() + ")");
            return Result.failure(AppError.network());
        } catch (RuntimeException e) {
            // E.g. a converter failing on a body that is valid JSON of the wrong shape.
            logger.error(TAG, operation(call) + ": unexpected failure", e);
            return Result.failure(AppError.unknown(AppError.NO_HTTP_STATUS));
        }
    }

    private AppError toError(Response<?> response) {
        String body = null;
        try (ResponseBody errorBody = response.errorBody()) {
            if (errorBody != null) {
                body = errorBody.string();
            }
        } catch (IOException ignored) {
            // Fall through with no body: the status alone decides the error.
        }
        return problemJsonParser.parse(response.code(), body,
                response.headers().get("Retry-After"));
    }

    /** HTTP method and path only: no query string, no body, nothing user-provided. */
    private static String operation(Call<?> call) {
        Request request = call.request();
        return request.method() + ' ' + request.url().encodedPath();
    }
}
