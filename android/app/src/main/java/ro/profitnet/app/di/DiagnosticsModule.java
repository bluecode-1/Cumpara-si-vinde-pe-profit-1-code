package ro.profitnet.app.di;

import javax.inject.Singleton;

import dagger.Module;
import dagger.Provides;
import dagger.hilt.InstallIn;
import dagger.hilt.components.SingletonComponent;
import ro.profitnet.app.core.common.Clock;
import ro.profitnet.app.core.common.diagnostics.AppLogger;
import ro.profitnet.app.core.common.diagnostics.CrashReporter;
import ro.profitnet.app.diagnostics.AndroidAppLogger;

/**
 * Logging, crash reporting and the clock. No crash-reporting service is integrated yet, so the
 * reporter does nothing; replace {@link #provideCrashReporter()} to add one.
 */
@Module
@InstallIn(SingletonComponent.class)
public final class DiagnosticsModule {

    private DiagnosticsModule() {
    }

    @Provides
    @Singleton
    static CrashReporter provideCrashReporter() {
        return CrashReporter.NONE;
    }

    @Provides
    @Singleton
    static AppLogger provideAppLogger(CrashReporter crashReporter) {
        return new AndroidAppLogger(crashReporter);
    }

    @Provides
    static Clock provideClock() {
        return Clock.SYSTEM;
    }
}
