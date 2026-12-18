package ro.profitnet.app;

import androidx.lifecycle.LiveData;
import androidx.lifecycle.MutableLiveData;
import androidx.lifecycle.ViewModel;

import javax.inject.Inject;

import dagger.hilt.android.lifecycle.HiltViewModel;
import ro.profitnet.app.core.common.AppExecutors;
import ro.profitnet.app.core.common.BackgroundTasks;
import ro.profitnet.app.core.common.Event;
import ro.profitnet.app.core.security.SessionManager;

/**
 * Activity-level state: the start destination (resolved once, off the main thread) and the
 * "session expired" signal raised when the server rejects the refresh token.
 */
@HiltViewModel
public class MainViewModel extends ViewModel {

    private final SessionManager sessionManager;
    private final BackgroundTasks tasks;
    private final MutableLiveData<StartDestination> startDestination = new MutableLiveData<>();
    private final MutableLiveData<Event<Boolean>> sessionExpired = new MutableLiveData<>();
    private final SessionManager.SessionExpiredListener expiredListener;

    @Inject
    public MainViewModel(StartDestinationResolver resolver, SessionManager sessionManager,
            AppExecutors executors) {
        this.sessionManager = sessionManager;
        this.tasks = new BackgroundTasks(executors);
        // Called on a network thread, right after the tokens were cleared. Clearing the local
        // progress is not this screen's job: SessionExpiryCleanup does it, activity or not.
        this.expiredListener = () -> executors.main().execute(
                () -> sessionExpired.setValue(new Event<>(Boolean.TRUE)));
        sessionManager.addSessionExpiredListener(expiredListener);

        tasks.run(resolver::resolve, startDestination::setValue);
    }

    public LiveData<StartDestination> getStartDestination() {
        return startDestination;
    }

    /**
     * Fired once per expiry: the UI must return to the welcome screen. The event stays pending
     * until the activity has a graph to navigate in.
     */
    public LiveData<Event<Boolean>> getSessionExpired() {
        return sessionExpired;
    }

    @Override
    protected void onCleared() {
        sessionManager.removeSessionExpiredListener(expiredListener);
        tasks.cancel();
    }
}
