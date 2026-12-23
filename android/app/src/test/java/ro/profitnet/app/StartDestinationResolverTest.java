package ro.profitnet.app;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertNull;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyLong;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.verifyNoInteractions;
import static org.mockito.Mockito.when;

import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.TimeUnit;

import org.junit.Test;
import org.mockito.ArgumentCaptor;

import ro.profitnet.app.core.common.AppError;
import ro.profitnet.app.core.common.AppExecutors;
import ro.profitnet.app.core.common.Result;
import ro.profitnet.app.core.common.diagnostics.AppLogger;
import ro.profitnet.app.core.database.onboarding.OnboardingProgressDao;
import ro.profitnet.app.core.database.onboarding.OnboardingProgressEntity;
import ro.profitnet.app.core.model.User;
import ro.profitnet.app.core.security.SessionManager;
import ro.profitnet.app.core.security.StoredSession;
import ro.profitnet.app.core.security.TokenStore;

public class StartDestinationResolverTest {

    private static final long NOW = 1_700_000_000_000L;
    private static final long HOUR = TimeUnit.HOURS.toMillis(1);
    private static final String PHONE = "+40712345678";
    private static final StartDestination CONSENTS =
            StartDestination.resumeOnboarding("profitnet://onboarding/consents");

    private final TokenStore tokenStore = mock(TokenStore.class);
    private final OnboardingProgressDao dao = mock(OnboardingProgressDao.class);
    private final ServerProfileSource server = mock(ServerProfileSource.class);
    private final List<Runnable> neverRun = new ArrayList<>();

    private StartDestinationResolver resolver(AppExecutors executors) {
        return new StartDestinationResolver(new SessionManager(tokenStore, () -> NOW), dao,
                server, executors, () -> NOW, AppLogger.NONE, 50L);
    }

    private StartDestinationResolver resolver() {
        return resolver(new AppExecutors(Runnable::run, Runnable::run));
    }

    private void givenSession() {
        when(tokenStore.load()).thenReturn(new StoredSession("access", "refresh", 0L));
    }

    private void givenProgress(String step, String phone, long updatedAt) {
        when(dao.get()).thenReturn(new OnboardingProgressEntity(0, step, phone, "Ana", updatedAt));
    }

    private void givenStep(String step) {
        givenProgress(step, null, NOW);
    }

    private void givenServerSays(boolean onboardingCompleted) {
        when(server.fetchProfile()).thenReturn(Result.success(User.builder("user-1")
                .displayName("Ioana").onboardingCompleted(onboardingCompleted).build()));
    }

    // ----- no session -----

    @Test
    public void noSessionAndNoProgressStartsAtWelcome() {
        assertEquals(StartDestination.onboarding(), resolver().resolve());
        verifyNoInteractions(server);
    }

    @Test
    public void noSessionWithAPhoneSavedWithin24HoursOpensPhoneWithWelcomeBeneath() {
        givenProgress("CODE", PHONE, NOW - 24 * HOUR);

        StartDestination start = resolver().resolve();

        assertEquals(StartDestination.phone(), start);
        assertEquals("profitnet://onboarding/phone", start.getResumeDeepLink());
        assertEquals(StartDestination.Graph.ONBOARDING, start.getGraph());
        assertEquals(true, start.isWelcomeBeneath());
        verifyNoInteractions(server);
    }

    @Test
    public void noSessionDeletesProgressOlderThan24HoursAndStartsAtWelcome() {
        givenProgress("CODE", PHONE, NOW - 24 * HOUR - 1);

        assertEquals(StartDestination.onboarding(), resolver().resolve());

        verify(dao).deleteUpdatedBefore(NOW - 24 * HOUR);
    }

    @Test
    public void noSessionWithProgressButNoPhoneStartsAtWelcome() {
        givenProgress("COMPLETED", null, NOW);

        assertEquals(StartDestination.onboarding(), resolver().resolve());
    }

    @Test
    public void unreadableDatabaseWithoutSessionStartsAtWelcome() {
        when(dao.get()).thenThrow(new IllegalStateException("db"));

        assertEquals(StartDestination.onboarding(), resolver().resolve());
    }

    // ----- session -----

    @Test
    public void sessionWithCompletedOnboardingOpensHomeWithoutAskingTheServer() {
        givenSession();
        givenStep("COMPLETED");

        assertEquals(StartDestination.home(), resolver().resolve());
        verifyNoInteractions(server);
        verify(dao, never()).deleteUpdatedBefore(anyLong());
    }

    @Test
    public void sessionWithUnfinishedOnboardingResumesAtSavedStep() {
        givenSession();
        givenServerSays(false);
        for (String step : new String[] {"consents", "name", "location", "interests"}) {
            givenStep(step.toUpperCase(java.util.Locale.ROOT));

            assertEquals(StartDestination.resumeOnboarding("profitnet://onboarding/" + step),
                    resolver().resolve());
        }
    }

    @Test
    public void sessionWithoutUsableProgressResumesAtConsents() {
        givenSession();
        givenServerSays(false);

        when(dao.get()).thenReturn(null);
        assertEquals(CONSENTS, resolver().resolve());

        givenStep("CODE");
        assertEquals(CONSENTS, resolver().resolve());

        givenStep("SOMETHING_FROM_A_NEWER_VERSION");
        assertEquals(CONSENTS, resolver().resolve());
    }

    @Test
    public void serverSaysCompletedSavesItLocallyAndOpensHome() {
        givenSession();
        givenStep("INTERESTS");
        givenServerSays(true);

        assertEquals(StartDestination.home(), resolver().resolve());

        ArgumentCaptor<OnboardingProgressEntity> saved =
                ArgumentCaptor.forClass(OnboardingProgressEntity.class);
        verify(dao).upsert(saved.capture());
        assertEquals("COMPLETED", saved.getValue().step);
        assertEquals("Ioana", saved.getValue().displayName);
        assertNull(saved.getValue().phone);
    }

    @Test
    public void serverSaysCompletedWithoutAnyLocalProgress() {
        givenSession();
        when(dao.get()).thenReturn(null);
        givenServerSays(true);

        assertEquals(StartDestination.home(), resolver().resolve());
        verify(dao).upsert(any());
    }

    @Test
    public void serverFailureFallsBackToTheLocalStep() {
        givenSession();
        givenStep("NAME");
        when(server.fetchProfile()).thenReturn(Result.failure(AppError.network()));

        assertEquals(StartDestination.resumeOnboarding("profitnet://onboarding/name"),
                resolver().resolve());
        verify(dao, never()).upsert(any());
    }

    @Test
    public void serverCrashFallsBackToConsents() {
        givenSession();
        when(dao.get()).thenReturn(null);
        when(server.fetchProfile()).thenThrow(new IllegalStateException("boom"));

        assertEquals(CONSENTS, resolver().resolve());
    }

    @Test
    public void serverThatDoesNotAnswerInTimeFallsBackToTheLocalStep() {
        givenSession();
        givenStep("LOCATION");
        givenServerSays(true);

        // The request is never run: the time limit (50 ms here, 5 s in the app) expires.
        StartDestination start =
                resolver(new AppExecutors(neverRun::add, Runnable::run)).resolve();

        assertEquals(StartDestination.resumeOnboarding("profitnet://onboarding/location"), start);
        verify(dao, never()).upsert(any());
    }
}
