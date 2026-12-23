package ro.profitnet.app.core.common.diagnostics;

/**
 * The app's diagnostic log. Declared here so that modules without Android dependencies can log;
 * the Android implementation is bound by the app module.
 *
 * <p><strong>Never pass personal or secret data</strong>: no phone numbers, codes, tokens,
 * names, request or response bodies. Messages are fixed text plus the kind of failure, the
 * operation (HTTP method and path) and the HTTP status. Implementations record only the type of
 * a {@link Throwable}, never its message, because exception messages can quote input.
 */
public interface AppLogger {

    /** Discards everything; for tests and for code built without a logger. */
    AppLogger NONE = new AppLogger() {
        @Override
        public void info(String tag, String message) {
        }

        @Override
        public void warn(String tag, String message) {
        }

        @Override
        public void error(String tag, String message, Throwable error) {
        }
    };

    void info(String tag, String message);

    void warn(String tag, String message);

    /**
     * An unexpected failure. It is also handed to the {@link CrashReporter} as a non-fatal.
     *
     * @param error the cause; may be {@code null}.
     */
    void error(String tag, String message, Throwable error);
}
