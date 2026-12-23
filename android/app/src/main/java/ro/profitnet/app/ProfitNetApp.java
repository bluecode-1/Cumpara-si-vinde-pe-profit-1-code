package ro.profitnet.app;

import android.app.Application;

import javax.inject.Inject;

import dagger.hilt.android.HiltAndroidApp;
import ro.profitnet.app.core.common.diagnostics.CrashReporter;
import ro.profitnet.app.diagnostics.CrashHandler;

/** Application class; the root of the Hilt dependency graph. */
@HiltAndroidApp
public class ProfitNetApp extends Application {

    @Inject
    CrashReporter crashReporter;

    @Inject
    SessionExpiryCleanup sessionExpiryCleanup;

    @Override
    public void onCreate() {
        // Hilt injects the fields in super.onCreate().
        super.onCreate();
        CrashHandler.install(crashReporter);
        sessionExpiryCleanup.start();
    }
}
