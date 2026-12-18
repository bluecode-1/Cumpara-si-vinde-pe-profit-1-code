package ro.profitnet.app.feature.home.ui;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertNull;
import static org.mockito.ArgumentMatchers.anyString;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

import androidx.arch.core.executor.testing.InstantTaskExecutorRule;

import java.util.ArrayList;
import java.util.List;

import org.junit.Rule;
import org.junit.Test;

import ro.profitnet.app.core.common.AppError;
import ro.profitnet.app.core.common.AppExecutors;
import ro.profitnet.app.core.common.Result;
import ro.profitnet.app.core.model.User;
import ro.profitnet.app.feature.home.domain.GetDisplayNameUseCase;
import ro.profitnet.app.feature.home.domain.HomeRepository;
import ro.profitnet.app.feature.home.domain.LogoutUseCase;

public class HomeViewModelTest {

    @Rule
    public InstantTaskExecutorRule instantTaskExecutorRule = new InstantTaskExecutorRule();

    private final HomeRepository repository = mock(HomeRepository.class);
    private final AppExecutors executors = new AppExecutors(Runnable::run, Runnable::run);

    private HomeViewModel createViewModel() {
        return new HomeViewModel(new GetDisplayNameUseCase(repository),
                new LogoutUseCase(repository), executors);
    }

    @Test
    public void theSavedNameIsShownFirstAndTheServerNameReplacesIt() {
        List<Runnable> io = new ArrayList<>();
        when(repository.getCachedDisplayName()).thenReturn("Ioana");
        when(repository.getMe()).thenReturn(
                Result.success(User.builder("id").displayName("Ioana Maria").build()));
        HomeViewModel viewModel = new HomeViewModel(new GetDisplayNameUseCase(repository),
                new LogoutUseCase(repository), new AppExecutors(io::add, Runnable::run));

        io.remove(0).run();
        assertEquals("Ioana", viewModel.getState().getValue().getDisplayName());
        verify(repository, never()).getMe();

        io.remove(0).run();
        assertEquals("Ioana Maria", viewModel.getState().getValue().getDisplayName());
        verify(repository).cacheDisplayName("Ioana Maria");
    }

    @Test
    public void theServerNameIsUsedWhenNoneIsSaved() {
        when(repository.getCachedDisplayName()).thenReturn(null);
        when(repository.getMe()).thenReturn(
                Result.success(User.builder("id").displayName("Andrei").build()));

        assertEquals("Andrei", createViewModel().getState().getValue().getDisplayName());
        verify(repository).cacheDisplayName("Andrei");
    }

    @Test
    public void theSavedNameStaysWhenTheServerCannotBeReached() {
        when(repository.getCachedDisplayName()).thenReturn("Ioana");
        when(repository.getMe()).thenReturn(Result.failure(AppError.network()));

        assertEquals("Ioana", createViewModel().getState().getValue().getDisplayName());
        verify(repository, never()).cacheDisplayName(anyString());
    }

    @Test
    public void anUnchangedServerNameIsNotSavedAgain() {
        when(repository.getCachedDisplayName()).thenReturn("Ioana");
        when(repository.getMe()).thenReturn(
                Result.success(User.builder("id").displayName("Ioana").build()));

        assertEquals("Ioana", createViewModel().getState().getValue().getDisplayName());
        verify(repository, never()).cacheDisplayName(anyString());
    }

    @Test
    public void nameIsEmptyWhenNothingIsAvailable() {
        // The screen then shows the greeting without a name.
        when(repository.getCachedDisplayName()).thenReturn("  ");
        when(repository.getMe()).thenReturn(
                Result.success(User.builder("id").displayName("").build()));

        assertEquals("", createViewModel().getState().getValue().getDisplayName());
    }

    @Test
    public void noResultIsDeliveredAfterTheScreenIsGone() {
        List<Runnable> io = new ArrayList<>();
        when(repository.getCachedDisplayName()).thenReturn("Ioana");
        HomeViewModel viewModel = new HomeViewModel(new GetDisplayNameUseCase(repository),
                new LogoutUseCase(repository), new AppExecutors(io::add, Runnable::run));

        viewModel.onCleared();
        io.remove(0).run();

        assertEquals("", viewModel.getState().getValue().getDisplayName());
        verify(repository, never()).getCachedDisplayName();
    }

    @Test
    public void logoutClearsSessionAndFiresEventOnce() {
        when(repository.getCachedDisplayName()).thenReturn("Ioana");
        when(repository.getMe()).thenReturn(Result.failure(AppError.network()));
        HomeViewModel viewModel = createViewModel();
        assertNull(viewModel.getLoggedOut().getValue());

        viewModel.onLogoutClicked();

        verify(repository).logout();
        assertFalse(viewModel.getState().getValue().isLoggingOut());
        assertNotNull(viewModel.getLoggedOut().getValue().getContentIfNotHandled());
        assertNull(viewModel.getLoggedOut().getValue().getContentIfNotHandled());
    }
}
