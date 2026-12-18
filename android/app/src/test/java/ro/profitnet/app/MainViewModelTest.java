package ro.profitnet.app;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertNull;
import static org.junit.Assert.assertTrue;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.when;

import androidx.arch.core.executor.testing.InstantTaskExecutorRule;

import java.util.ArrayList;
import java.util.List;

import org.junit.Rule;
import org.junit.Test;

import ro.profitnet.app.core.common.AppExecutors;
import ro.profitnet.app.core.security.SessionManager;
import ro.profitnet.app.core.security.StoredSession;
import ro.profitnet.app.core.security.TokenStore;

public class MainViewModelTest {

    @Rule
    public InstantTaskExecutorRule instantTaskExecutorRule = new InstantTaskExecutorRule();

    private final StartDestinationResolver resolver = mock(StartDestinationResolver.class);
    private final TokenStore tokenStore = mock(TokenStore.class);
    private final SessionManager sessionManager = new SessionManager(tokenStore);
    private final AppExecutors executors = new AppExecutors(Runnable::run, Runnable::run);

    @Test
    public void theStartDestinationIsResolvedOffTheMainThreadAndPublished() {
        List<Runnable> io = new ArrayList<>();
        when(resolver.resolve()).thenReturn(StartDestination.home());
        MainViewModel viewModel = new MainViewModel(resolver, sessionManager,
                new AppExecutors(io::add, Runnable::run));
        assertNull(viewModel.getStartDestination().getValue());

        io.remove(0).run();

        assertEquals(StartDestination.home(), viewModel.getStartDestination().getValue());
    }

    @Test
    public void anExpiryIsSignalledOnce() {
        when(resolver.resolve()).thenReturn(StartDestination.home());
        when(tokenStore.load()).thenReturn(new StoredSession("a", "r", 0L));
        MainViewModel viewModel = new MainViewModel(resolver, sessionManager, executors);

        sessionManager.expire();

        assertTrue(viewModel.getSessionExpired().getValue().getContentIfNotHandled());
        assertNull(viewModel.getSessionExpired().getValue().getContentIfNotHandled());
    }

    @Test
    public void aClearedViewModelNoLongerListens() {
        when(resolver.resolve()).thenReturn(StartDestination.onboarding());
        MainViewModel viewModel = new MainViewModel(resolver, sessionManager, executors);

        viewModel.onCleared();
        sessionManager.expire();

        assertNull(viewModel.getSessionExpired().getValue());
    }
}
