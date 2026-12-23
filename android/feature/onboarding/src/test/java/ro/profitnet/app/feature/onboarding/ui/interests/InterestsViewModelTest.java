package ro.profitnet.app.feature.onboarding.ui.interests;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

import androidx.arch.core.executor.testing.InstantTaskExecutorRule;
import androidx.lifecycle.SavedStateHandle;

import java.util.Arrays;
import java.util.Collections;
import java.util.LinkedHashSet;
import java.util.List;

import org.junit.Before;
import org.junit.Rule;
import org.junit.Test;

import ro.profitnet.app.core.common.AppError;
import ro.profitnet.app.core.common.AppExecutors;
import ro.profitnet.app.core.common.Result;
import ro.profitnet.app.core.model.Category;
import ro.profitnet.app.feature.onboarding.domain.CompleteOnboardingUseCase;
import ro.profitnet.app.feature.onboarding.domain.GetInterestCategoriesUseCase;

public class InterestsViewModelTest {

    @Rule
    public InstantTaskExecutorRule instantTaskExecutorRule = new InstantTaskExecutorRule();

    private static final List<Category> CATEGORIES = Arrays.asList(
            new Category("c1", null, "haine", "Haine", "clothing", false),
            new Category("c2", null, "carti", "Cărți", "books", false),
            new Category("c3", null, "mobila", "Mobilă", "furniture", false));

    private final GetInterestCategoriesUseCase getCategories =
            mock(GetInterestCategoriesUseCase.class);
    private final CompleteOnboardingUseCase complete = mock(CompleteOnboardingUseCase.class);
    private final AppExecutors executors = new AppExecutors(Runnable::run, Runnable::run);

    @Before
    public void setUp() {
        when(getCategories.execute()).thenReturn(Result.success(CATEGORIES));
    }

    private InterestsViewModel viewModel(SavedStateHandle handle) {
        return new InterestsViewModel(getCategories, complete, executors, handle);
    }

    private static InterestsUiState state(InterestsViewModel viewModel) {
        return viewModel.getState().getValue();
    }

    @Test
    public void categoriesAreLoadedWithNothingSelected() {
        InterestsViewModel viewModel = viewModel(new SavedStateHandle());

        assertEquals(CATEGORIES, state(viewModel).getCategories());
        assertTrue(state(viewModel).getSelectedIds().isEmpty());
        assertFalse(state(viewModel).isBusy());
    }

    @Test
    public void aFailedLoadOffersARetry() {
        when(getCategories.execute()).thenReturn(Result.failure(AppError.network()));
        InterestsViewModel viewModel = viewModel(new SavedStateHandle());
        assertTrue(state(viewModel).isCategoriesFailed());

        when(getCategories.execute()).thenReturn(Result.success(CATEGORIES));
        viewModel.onRetry();

        assertFalse(state(viewModel).isCategoriesFailed());
        assertEquals(CATEGORIES, state(viewModel).getCategories());
    }

    @Test
    public void theSelectionSurvivesProcessDeathAndDropsCategoriesNoLongerOffered() {
        SavedStateHandle handle = new SavedStateHandle();
        InterestsViewModel before = viewModel(handle);
        before.onCategoryToggled("c2", true);
        before.onCategoryToggled("c3", true);

        // After process death the categories are loaded again; "c3" is no longer offered.
        when(getCategories.execute()).thenReturn(Result.success(CATEGORIES.subList(0, 2)));
        InterestsViewModel after = viewModel(handle);

        assertEquals(Collections.singleton("c2"), state(after).getSelectedIds());
    }

    @Test
    public void finishSendsTheSelectionAndFiresTheEvent() {
        when(complete.execute(any())).thenReturn(Result.success(null));
        InterestsViewModel viewModel = viewModel(new SavedStateHandle());
        viewModel.onCategoryToggled("c3", true);
        viewModel.onCategoryToggled("c1", true);
        viewModel.onCategoryToggled("c3", false);
        viewModel.onCategoryToggled("c2", true);

        viewModel.onFinish();

        verify(complete).execute(new LinkedHashSet<>(Arrays.asList("c1", "c2")));
        assertTrue(viewModel.getCompleted().getValue().getContentIfNotHandled());
    }

    @Test
    public void skipCompletesWithoutInterests() {
        when(complete.execute(any())).thenReturn(Result.success(null));
        InterestsViewModel viewModel = viewModel(new SavedStateHandle());
        viewModel.onCategoryToggled("c1", true);

        viewModel.onSkip();

        verify(complete).execute(Collections.emptySet());
    }

    @Test
    public void aFailedCompletionShowsTheErrorAndKeepsTheSelection() {
        when(complete.execute(any())).thenReturn(Result.failure(AppError.timeout()));
        InterestsViewModel viewModel = viewModel(new SavedStateHandle());
        viewModel.onCategoryToggled("c1", true);

        viewModel.onFinish();

        assertFalse(state(viewModel).isSaving());
        assertEquals(Integer.valueOf(ro.profitnet.app.core.designsystem.R.string.error_timeout),
                state(viewModel).getErrorMessage());
        assertEquals(Collections.singleton("c1"), state(viewModel).getSelectedIds());
    }
}
