package ro.profitnet.app.diagnostics;

import androidx.annotation.Nullable;

import ro.profitnet.app.core.common.diagnostics.CrashReporter;

/**
 * Global handler for uncaught exceptions: hands the exception to the {@link CrashReporter} as a
 * fatal and then to the handler that was installed before (the platform's, which ends the
 * process), so the app still crashes the normal way.
 */
public final class CrashHandler implements Thread.UncaughtExceptionHandler {

    private final CrashReporter crashReporter;
    @Nullable
    private final Thread.UncaughtExceptionHandler previous;

    CrashHandler(CrashReporter crashReporter, @Nullable Thread.UncaughtExceptionHandler previous) {
        this.crashReporter = crashReporter;
        this.previous = previous;
    }

    /** Installs the handler in front of the current default handler. */
    public static CrashHandler install(CrashReporter crashReporter) {
        CrashHandler handler =
                new CrashHandler(crashReporter, Thread.getDefaultUncaughtExceptionHandler());
        Thread.setDefaultUncaughtExceptionHandler(handler);
        return handler;
    }

    @Override
    public void uncaughtException(Thread thread, Throwable error) {
        try {
            crashReporter.report(error, true);
        } catch (RuntimeException ignored) {
            // A failing reporter must not hide the original crash.
        } finally {
            if (previous != null) {
                previous.uncaughtException(thread, error);
            }
        }
    }
}
