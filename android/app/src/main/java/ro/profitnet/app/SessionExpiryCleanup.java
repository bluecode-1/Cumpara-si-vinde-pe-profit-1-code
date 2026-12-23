package ro.profitnet.app;

import javax.inject.Inject;
import javax.inject.Singleton;

import ro.profitnet.app.core.common.diagnostics.AppLogger;
import ro.profitnet.app.core.database.onboarding.OnboardingProgressDao;
import ro.profitnet.app.core.security.SessionManager;

/**
 * Clears the local onboarding progress whenever the server ends the session. Application-scoped
 * and started from {@link ProfitNetApp}, so the cleanup also happens when no activity is alive
 * (e.g. a refresh rejected while the app is in the background); the screens only react to the
 * expiry, they own none of its consequences.
 */
@Singleton
public class SessionExpiryCleanup {

    private static final String TAG = "SessionExpiry";

    private final SessionManager sessionManager;
    private final OnboardingProgressDao progressDao;
    private final AppLogger logger;
    private boolean started;

    @Inject
    public SessionExpiryCleanup(SessionManager sessionManager, OnboardingProgressDao progressDao,
            AppLogger logger) {
        this.sessionManager = sessionManager;
        this.progressDao = progressDao;
        this.logger = logger;
    }

    /** Starts listening; later calls do nothing. */
    public synchronized void start() {
        if (started) {
            return;
        }
        started = true;
        // Called on the thread that detected the expiry (a network thread), never the main one.
        sessionManager.addSessionExpiredListener(this::onSessionExpired);
    }

    void onSessionExpired() {
        try {
            progressDao.clear();
        } catch (RuntimeException e) {
            logger.error(TAG, "The onboarding progress could not be cleared", e);
        }
    }
}
