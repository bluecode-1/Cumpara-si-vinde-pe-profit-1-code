package ro.profitnet.app;

import androidx.annotation.Nullable;

import java.util.Locale;
import java.util.concurrent.ExecutionException;
import java.util.concurrent.FutureTask;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.TimeoutException;

import javax.inject.Inject;

import ro.profitnet.app.core.common.AppExecutors;
import ro.profitnet.app.core.common.Clock;
import ro.profitnet.app.core.common.Result;
import ro.profitnet.app.core.common.diagnostics.AppLogger;
import ro.profitnet.app.core.common.navigation.DeepLinks;
import ro.profitnet.app.core.database.onboarding.OnboardingProgressDao;
import ro.profitnet.app.core.database.onboarding.OnboardingProgressEntity;
import ro.profitnet.app.core.model.User;
import ro.profitnet.app.core.security.SessionManager;
import ro.profitnet.app.feature.onboarding.domain.model.OnboardingStep;

/**
 * Start-destination rules (docs/06-flux-onboarding.md, 7.5):
 * <ul>
 *   <li>no session: progress rows older than 24 hours are deleted; if a phone number was saved
 *       less than 24 hours ago the app opens on the phone screen (prefilled, Welcome beneath),
 *       otherwise on Welcome;</li>
 *   <li>session and onboarding completed locally: Home;</li>
 *   <li>session and onboarding not completed locally (or no progress): {@code GET /me}, limited
 *       to 5 seconds. If the server says onboarding is completed, that is saved locally and
 *       Home opens; on any failure, or if it is not completed, onboarding resumes at the saved
 *       step (Consents if there is none).</li>
 * </ul>
 * Blocking (Keystore, database and network access): call it off the main thread.
 */
public class StartDestinationResolver {

    /** How long a phone number entered before the code was verified is kept. */
    static final long PHONE_RESUME_WINDOW_MILLIS = TimeUnit.HOURS.toMillis(24);
    /** Time limit of the start-up {@code GET /me}. */
    static final long RECONCILE_TIMEOUT_MILLIS = 5_000L;

    private static final String TAG = "StartDestination";

    private final SessionManager sessionManager;
    private final OnboardingProgressDao progressDao;
    private final ServerProfileSource serverProfile;
    private final AppExecutors executors;
    private final Clock clock;
    private final AppLogger logger;
    private final long reconcileTimeoutMillis;

    @Inject
    public StartDestinationResolver(SessionManager sessionManager,
            OnboardingProgressDao progressDao, ServerProfileSource serverProfile,
            AppExecutors executors, Clock clock, AppLogger logger) {
        this(sessionManager, progressDao, serverProfile, executors, clock, logger,
                RECONCILE_TIMEOUT_MILLIS);
    }

    /** For tests: a shorter time limit for {@code GET /me}. */
    StartDestinationResolver(SessionManager sessionManager, OnboardingProgressDao progressDao,
            ServerProfileSource serverProfile, AppExecutors executors, Clock clock,
            AppLogger logger, long reconcileTimeoutMillis) {
        this.sessionManager = sessionManager;
        this.progressDao = progressDao;
        this.serverProfile = serverProfile;
        this.executors = executors;
        this.clock = clock;
        this.logger = logger;
        this.reconcileTimeoutMillis = reconcileTimeoutMillis;
    }

    public StartDestination resolve() {
        if (!sessionManager.hasSession()) {
            return withoutSession();
        }
        OnboardingProgressEntity entity = readProgress();
        OnboardingStep step = OnboardingStep.fromName(entity == null ? null : entity.step);
        if (step == OnboardingStep.COMPLETED) {
            return StartDestination.home();
        }
        User user = fetchProfileWithinLimit();
        if (user != null && user.isOnboardingCompleted()) {
            saveCompleted(entity, user);
            return StartDestination.home();
        }
        switch (step) {
            case NAME:
            case LOCATION:
            case INTERESTS:
                return StartDestination.resumeOnboarding(deepLinkFor(step));
            default:
                // Signed in but no later step was saved: the first authenticated step.
                return StartDestination.resumeOnboarding(deepLinkFor(OnboardingStep.CONSENTS));
        }
    }

    private StartDestination withoutSession() {
        long now = clock.nowMillis();
        try {
            int deleted = progressDao.deleteUpdatedBefore(now - PHONE_RESUME_WINDOW_MILLIS);
            if (deleted > 0) {
                logger.info(TAG, "Deleted abandoned onboarding progress");
            }
            OnboardingProgressEntity entity = progressDao.get();
            if (entity != null && entity.phone != null
                    && now - entity.updatedAtMillis <= PHONE_RESUME_WINDOW_MILLIS) {
                return StartDestination.phone();
            }
        } catch (RuntimeException e) {
            logger.error(TAG, "The onboarding progress could not be read", e);
        }
        return StartDestination.onboarding();
    }

    @Nullable
    private OnboardingProgressEntity readProgress() {
        try {
            return progressDao.get();
        } catch (RuntimeException e) {
            logger.error(TAG, "The onboarding progress could not be read", e);
            return null;
        }
    }

    /** The server's view of the user, or {@code null} on any failure or after 5 seconds. */
    @Nullable
    private User fetchProfileWithinLimit() {
        FutureTask<Result<User>> task = new FutureTask<>(serverProfile::fetchProfile);
        executors.io().execute(task);
        try {
            Result<User> result = task.get(reconcileTimeoutMillis, TimeUnit.MILLISECONDS);
            if (result.isFailure()) {
                logger.warn(TAG, "GET /me failed (" + result.getError().getCode()
                        + "); using the local onboarding step");
                return null;
            }
            return result.getValue();
        } catch (TimeoutException e) {
            task.cancel(true);
            logger.warn(TAG, "GET /me took too long; using the local onboarding step");
        } catch (ExecutionException e) {
            logger.error(TAG, "GET /me failed; using the local onboarding step", e.getCause());
        } catch (InterruptedException e) {
            task.cancel(true);
            Thread.currentThread().interrupt();
        }
        return null;
    }

    private void saveCompleted(@Nullable OnboardingProgressEntity entity, User user) {
        String displayName = user.getDisplayName() != null && !user.getDisplayName().isEmpty()
                ? user.getDisplayName()
                : entity == null ? null : entity.displayName;
        try {
            progressDao.upsert(new OnboardingProgressEntity(
                    OnboardingProgressEntity.SINGLE_ROW_ID, OnboardingStep.COMPLETED.name(),
                    null, displayName, clock.nowMillis()));
        } catch (RuntimeException e) {
            logger.error(TAG, "The onboarding progress could not be saved", e);
        }
    }

    private static String deepLinkFor(OnboardingStep step) {
        return DeepLinks.onboardingStep(step.name().toLowerCase(Locale.ROOT));
    }
}
