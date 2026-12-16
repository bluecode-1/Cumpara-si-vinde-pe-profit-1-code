package ro.profitnet.app.core.common.diagnostics;

/**
 * Hook for a crash-reporting service. No service is integrated yet, so the default binding is
 * {@link #NONE}; an implementation must apply the same privacy rules as {@link AppLogger}.
 */
public interface CrashReporter {

    /** Does nothing. */
    CrashReporter NONE = (error, fatal) -> {
    };

    /**
     * @param fatal {@code true} for an uncaught exception that is about to end the process,
     *              {@code false} for a handled failure worth knowing about.
     */
    void report(Throwable error, boolean fatal);
}
