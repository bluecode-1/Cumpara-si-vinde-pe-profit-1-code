package ro.profitnet.app.feature.onboarding.ui.interests;

import androidx.annotation.NonNull;
import androidx.lifecycle.LiveData;
import androidx.lifecycle.MutableLiveData;
import androidx.lifecycle.SavedStateHandle;
import androidx.lifecycle.ViewModel;

import java.util.ArrayList;
import java.util.Collection;
import java.util.Collections;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Set;

import javax.inject.Inject;

import dagger.hilt.android.lifecycle.HiltViewModel;
import ro.profitnet.app.core.common.AppExecutors;
import ro.profitnet.app.core.common.BackgroundTasks;
import ro.profitnet.app.core.common.Event;
import ro.profitnet.app.core.common.Result;
import ro.profitnet.app.core.designsystem.ErrorMessages;
import ro.profitnet.app.core.model.Category;
import ro.profitnet.app.feature.onboarding.domain.CompleteOnboardingUseCase;
import ro.profitnet.app.feature.onboarding.domain.GetInterestCategoriesUseCase;

/**
 * The interests screen. The selected category ids are kept in the {@link SavedStateHandle}, so
 * they survive process death; once the categories are (re)loaded, ids that are no longer
 * offered are dropped.
 */
@HiltViewModel
public class InterestsViewModel extends ViewModel {

    /** Saved state: the selected category ids, in selection order. */
    static final String KEY_SELECTED_IDS = "selectedCategoryIds";

    private final GetInterestCategoriesUseCase getCategories;
    private final CompleteOnboardingUseCase completeOnboarding;
    private final SavedStateHandle savedStateHandle;
    private final BackgroundTasks tasks;

    private final MutableLiveData<InterestsUiState> state =
            new MutableLiveData<>(InterestsUiState.loading());
    private final MutableLiveData<Event<Boolean>> completed = new MutableLiveData<>();

    @Inject
    public InterestsViewModel(GetInterestCategoriesUseCase getCategories,
            CompleteOnboardingUseCase completeOnboarding, AppExecutors executors,
            SavedStateHandle savedStateHandle) {
        this.getCategories = getCategories;
        this.completeOnboarding = completeOnboarding;
        this.savedStateHandle = savedStateHandle;
        this.tasks = new BackgroundTasks(executors);
        loadCategories();
    }

    public LiveData<InterestsUiState> getState() {
        return state;
    }

    /** Fired once when onboarding was completed. */
    public LiveData<Event<Boolean>> getCompleted() {
        return completed;
    }

    public void onRetry() {
        InterestsUiState current = current();
        if (current.isCategoriesFailed() && !current.isBusy()) {
            loadCategories();
        }
    }

    public void onCategoryToggled(String categoryId, boolean selected) {
        InterestsUiState current = current();
        if (current.getSelectedIds().contains(categoryId) == selected) {
            return;
        }
        Set<String> ids = new LinkedHashSet<>(current.getSelectedIds());
        if (selected) {
            ids.add(categoryId);
        } else {
            ids.remove(categoryId);
        }
        savedStateHandle.set(KEY_SELECTED_IDS, new ArrayList<>(ids));
        state.setValue(current.withSelectedIds(ids));
    }

    /** "Done": saves the selection and completes onboarding. */
    public void onFinish() {
        complete(current().getSelectedIds());
    }

    /** "Skip": completes onboarding without interests. */
    public void onSkip() {
        complete(Collections.emptySet());
    }

    private void complete(Collection<String> interestIds) {
        InterestsUiState current = current();
        if (current.isSaving()) {
            return;
        }
        state.setValue(current.withSaving(true, null));
        tasks.run(() -> completeOnboarding.execute(interestIds), result -> {
            if (result.isSuccess()) {
                state.setValue(current().withSaving(false, null));
                completed.setValue(new Event<>(Boolean.TRUE));
            } else {
                state.setValue(current().withSaving(false,
                        ErrorMessages.forError(result.getError())));
            }
        });
    }

    private void loadCategories() {
        state.setValue(InterestsUiState.loading());
        tasks.run(getCategories::execute, this::onCategories);
    }

    private void onCategories(Result<List<Category>> result) {
        if (result.isFailure()) {
            state.setValue(new InterestsUiState(false, true, Collections.emptyList(),
                    Collections.emptySet(), false, ErrorMessages.forError(result.getError())));
            return;
        }
        List<Category> categories = result.getValue();
        Set<String> offered = new LinkedHashSet<>();
        for (Category category : categories) {
            offered.add(category.getId());
        }
        Set<String> selected = new LinkedHashSet<>(savedSelection());
        selected.retainAll(offered);
        state.setValue(new InterestsUiState(false, false, categories, selected, false, null));
    }

    private List<String> savedSelection() {
        List<String> saved = savedStateHandle.get(KEY_SELECTED_IDS);
        return saved == null ? Collections.emptyList() : saved;
    }

    @NonNull
    private InterestsUiState current() {
        InterestsUiState value = state.getValue();
        return value == null ? InterestsUiState.loading() : value;
    }

    @Override
    protected void onCleared() {
        tasks.cancel();
    }
}
