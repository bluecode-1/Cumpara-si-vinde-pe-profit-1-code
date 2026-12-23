package ro.profitnet.app;

import static org.mockito.Mockito.doThrow;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.times;
import static org.mockito.Mockito.verify;

import org.junit.Test;

import ro.profitnet.app.core.common.diagnostics.AppLogger;
import ro.profitnet.app.core.database.onboarding.OnboardingProgressDao;
import ro.profitnet.app.core.security.SessionManager;
import ro.profitnet.app.core.security.TokenStore;

/** The onboarding progress is cleared on expiry by the app, whether or not a screen is alive. */
public class SessionExpiryCleanupTest {

    private final SessionManager sessionManager = new SessionManager(mock(TokenStore.class));
    private final OnboardingProgressDao dao = mock(OnboardingProgressDao.class);
    private final SessionExpiryCleanup cleanup =
            new SessionExpiryCleanup(sessionManager, dao, AppLogger.NONE);

    @Test
    public void anExpiryClearsTheProgressOnce() {
        cleanup.start();
        cleanup.start();

        sessionManager.expire();

        verify(dao, times(1)).clear();
    }

    @Test
    public void aDeliberateSignOutIsNotAnExpiry() {
        cleanup.start();

        sessionManager.clear();

        verify(dao, never()).clear();
    }

    @Test
    public void aDatabaseFailureDoesNotEscapeToTheNetworkThread() {
        doThrow(new IllegalStateException("db")).when(dao).clear();
        cleanup.start();

        sessionManager.expire();

        verify(dao).clear();
    }
}
