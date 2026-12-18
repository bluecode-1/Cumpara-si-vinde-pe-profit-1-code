package ro.profitnet.app.feature.home.data;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNull;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.doThrow;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

import org.junit.Before;
import org.junit.Test;
import org.mockito.ArgumentCaptor;

import retrofit2.Call;
import ro.profitnet.app.core.common.AppError;
import ro.profitnet.app.core.common.Result;
import ro.profitnet.app.core.common.diagnostics.AppLogger;
import ro.profitnet.app.core.database.onboarding.OnboardingProgressDao;
import ro.profitnet.app.core.database.onboarding.OnboardingProgressEntity;
import ro.profitnet.app.core.network.ApiCaller;
import ro.profitnet.app.core.network.api.AuthApi;
import ro.profitnet.app.core.network.api.MeApi;
import ro.profitnet.app.core.security.SessionManager;
import ro.profitnet.app.core.security.StoredSession;
import ro.profitnet.app.core.security.TokenStore;

public class HomeRepositoryImplTest {

    private final AuthApi authApi = mock(AuthApi.class);
    private final ApiCaller apiCaller = mock(ApiCaller.class);
    private final OnboardingProgressDao dao = mock(OnboardingProgressDao.class);
    private StoredSession stored = new StoredSession("a", "r", 0L);
    private final TokenStore tokenStore = new TokenStore() {
        @Override
        public StoredSession load() {
            return stored;
        }

        @Override
        public boolean save(StoredSession session) {
            stored = session;
            return true;
        }

        @Override
        public void clear() {
            stored = null;
        }
    };
    private final SessionManager sessionManager = new SessionManager(tokenStore);
    private final HomeRepositoryImpl repository = new HomeRepositoryImpl(authApi,
            mock(MeApi.class), apiCaller, sessionManager, dao, AppLogger.NONE);

    @Before
    @SuppressWarnings("unchecked")
    public void setUp() {
        when(authApi.logout()).thenReturn(mock(Call.class));
    }

    @Test
    public void logoutRevokesOnTheServerAndClearsEverythingLocally() {
        when(apiCaller.executeEmpty(any())).thenReturn(Result.success(null));

        repository.logout();

        verify(apiCaller).executeEmpty(any());
        assertFalse(sessionManager.hasSession());
        verify(dao).clear();
    }

    @Test
    public void logoutOfflineStillSignsOutOnThisDevice() {
        when(apiCaller.executeEmpty(any())).thenReturn(Result.failure(AppError.network()));

        repository.logout();

        assertFalse(sessionManager.hasSession());
        verify(dao).clear();
    }

    @Test
    public void aDatabaseFailureDoesNotStopTheSignOut() {
        when(apiCaller.executeEmpty(any())).thenReturn(Result.success(null));
        doThrow(new IllegalStateException("db")).when(dao).clear();

        repository.logout();

        assertFalse(sessionManager.hasSession());
    }

    @Test
    public void cachingTheDisplayNameKeepsTheRestOfTheProgress() {
        when(dao.get()).thenReturn(new OnboardingProgressEntity(0, "COMPLETED", null, "Ioana",
                1_000L));

        repository.cacheDisplayName("Ioana Maria");

        ArgumentCaptor<OnboardingProgressEntity> saved =
                ArgumentCaptor.forClass(OnboardingProgressEntity.class);
        verify(dao).upsert(saved.capture());
        assertEquals("COMPLETED", saved.getValue().step);
        assertEquals("Ioana Maria", saved.getValue().displayName);
        assertEquals(1_000L, saved.getValue().updatedAtMillis);
        assertNull(saved.getValue().phone);
    }

    @Test
    public void noNameIsCachedWithoutProgress() {
        repository.cacheDisplayName("Ioana");

        verify(dao, never()).upsert(any());
    }
}
