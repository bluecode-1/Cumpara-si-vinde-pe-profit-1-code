package ro.profitnet.app.feature.onboarding.data;

import javax.inject.Inject;

import ro.profitnet.app.core.common.Clock;
import ro.profitnet.app.core.common.diagnostics.AppLogger;
import ro.profitnet.app.core.database.onboarding.OnboardingProgressDao;
import ro.profitnet.app.core.database.onboarding.OnboardingProgressEntity;
import ro.profitnet.app.feature.onboarding.domain.OnboardingProgressRepository;
import ro.profitnet.app.feature.onboarding.domain.model.OnboardingProgress;
import ro.profitnet.app.feature.onboarding.domain.model.OnboardingStep;

/**
 * Room-backed progress, so the flow resumes after the process is killed. The progress is a
 * convenience: a database failure is logged and the flow carries on without it.
 */
public final class OnboardingProgressRepositoryImpl implements OnboardingProgressRepository {

    private static final String TAG = "OnboardingProgress";

    private final OnboardingProgressDao dao;
    private final Clock clock;
    private final AppLogger logger;

    @Inject
    public OnboardingProgressRepositoryImpl(OnboardingProgressDao dao, Clock clock,
            AppLogger logger) {
        this.dao = dao;
        this.clock = clock;
        this.logger = logger;
    }

    @Override
    public OnboardingProgress load() {
        OnboardingProgressEntity entity;
        try {
            entity = dao.get();
        } catch (RuntimeException e) {
            logger.error(TAG, "The saved progress could not be read", e);
            return OnboardingProgress.initial();
        }
        if (entity == null) {
            return OnboardingProgress.initial();
        }
        return new OnboardingProgress(OnboardingStep.fromName(entity.step), entity.phone,
                entity.displayName);
    }

    @Override
    public void save(OnboardingProgress progress) {
        try {
            dao.upsert(new OnboardingProgressEntity(
                    OnboardingProgressEntity.SINGLE_ROW_ID,
                    progress.getStep().name(),
                    progress.getPhone(),
                    progress.getDisplayName(),
                    clock.nowMillis()));
        } catch (RuntimeException e) {
            logger.error(TAG, "The progress could not be saved", e);
        }
    }
}
