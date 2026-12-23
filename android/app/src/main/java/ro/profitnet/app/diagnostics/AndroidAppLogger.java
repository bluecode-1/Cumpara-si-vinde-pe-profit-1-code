package ro.profitnet.app.diagnostics;

import android.util.Log;

import androidx.annotation.Nullable;

import ro.profitnet.app.core.common.diagnostics.AppLogger;
import ro.profitnet.app.core.common.diagnostics.CrashReporter;

/**
 * {@link AppLogger} on {@link Log}. Callers pass fixed text only (see {@link AppLogger}); a
 * {@link Throwable} is reduced to its class name, because exception messages can quote input
 * such as a phone number or a response body. Errors are also handed to the
 * {@link CrashReporter} as non-fatals.
 */
public final class AndroidAppLogger implements AppLogger {

    private static final String TAG_PREFIX = "ProfitNet/";
    /** android.util.Log rejects longer tags on old API levels. */
    private static final int MAX_TAG_LENGTH = 23;

    private final CrashReporter crashReporter;

    public AndroidAppLogger(CrashReporter crashReporter) {
        this.crashReporter = crashReporter;
    }

    @Override
    public void info(String tag, String message) {
        Log.i(tag(tag), message);
    }

    @Override
    public void warn(String tag, String message) {
        Log.w(tag(tag), message);
    }

    @Override
    public void error(String tag, String message, @Nullable Throwable error) {
        Log.e(tag(tag), error == null ? message : message + " (" + typeOf(error) + ')');
        if (error != null) {
            crashReporter.report(error, false);
        }
    }

    /** The exception type and the types of its causes, never their messages. */
    static String typeOf(Throwable error) {
        StringBuilder types = new StringBuilder(error.getClass().getName());
        Throwable cause = error.getCause();
        int depth = 0;
        while (cause != null && cause != error && depth < 5) {
            types.append(" <- ").append(cause.getClass().getName());
            cause = cause.getCause();
            depth++;
        }
        return types.toString();
    }

    private static String tag(String tag) {
        String full = TAG_PREFIX + tag;
        return full.length() <= MAX_TAG_LENGTH ? full : full.substring(0, MAX_TAG_LENGTH);
    }
}
