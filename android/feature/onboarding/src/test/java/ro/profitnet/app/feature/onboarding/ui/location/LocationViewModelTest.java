package ro.profitnet.app.feature.onboarding.ui.location;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNull;
import static org.junit.Assert.assertTrue;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.verifyNoInteractions;
import static org.mockito.Mockito.when;

import androidx.arch.core.executor.testing.InstantTaskExecutorRule;

import java.util.ArrayList;
import java.util.List;

import org.junit.Rule;
import org.junit.Test;

import ro.profitnet.app.core.common.AppError;
import ro.profitnet.app.core.common.AppExecutors;
import ro.profitnet.app.core.common.Result;
import ro.profitnet.app.feature.onboarding.R;
import ro.profitnet.app.feature.onboarding.domain.OnboardingErrors;
import ro.profitnet.app.feature.onboarding.domain.SaveHomeLocationUseCase;
import ro.profitnet.app.feature.onboarding.domain.model.Cities;

/** Spec 7.7: "unavailable" and "denied" are different states; permanent denial offers settings. */
public class LocationViewModelTest {

    @Rule
    public InstantTaskExecutorRule instantTaskExecutorRule = new InstantTaskExecutorRule();

    private final SaveHomeLocationUseCase saveHomeLocation = mock(SaveHomeLocationUseCase.class);
    private final LocationViewModel viewModel = new LocationViewModel(saveHomeLocation,
            new AppExecutors(Runnable::run, Runnable::run));

    @Test
    public void deniedOnceShowsDeniedWithoutSettings() {
        viewModel.onPermissionResult(false, false);

        LocationUiState state = viewModel.getState().getValue();
        assertEquals(Integer.valueOf(R.string.location_denied), state.getMessage());
        assertFalse(state.isOpenSettingsOffered());
        verifyNoInteractions(saveHomeLocation);
    }

    @Test
    public void permanentlyDeniedOffersTheAppSettings() {
        viewModel.onPermissionResult(false, true);

        LocationUiState state = viewModel.getState().getValue();
        assertEquals(Integer.valueOf(R.string.location_denied), state.getMessage());
        assertTrue(state.isOpenSettingsOffered());
    }

    @Test
    public void unavailableLocationIsItsOwnState() {
        when(saveHomeLocation.fromDeviceLocation()).thenReturn(
                Result.failure(AppError.local(OnboardingErrors.LOCATION_UNAVAILABLE)));

        viewModel.onPermissionResult(true);

        LocationUiState state = viewModel.getState().getValue();
        assertEquals(Integer.valueOf(R.string.location_unavailable), state.getMessage());
        assertFalse(state.isOpenSettingsOffered());
        assertFalse(state.isLoading());
    }

    @Test
    public void grantingAfterwardsSavesAndHidesTheSettingsButton() {
        when(saveHomeLocation.fromDeviceLocation()).thenReturn(Result.success(null));
        viewModel.onPermissionResult(false, true);

        viewModel.onPermissionResult(true);

        assertEquals(LocationUiState.initial(), viewModel.getState().getValue());
        assertTrue(viewModel.getSaved().getValue().getContentIfNotHandled());
    }

    @Test
    public void theDeviceLocationIsReadOnTheLocationExecutorAndACityOnTheIoExecutor() {
        List<Runnable> io = new ArrayList<>();
        List<Runnable> location = new ArrayList<>();
        when(saveHomeLocation.fromDeviceLocation()).thenReturn(Result.success(null));
        when(saveHomeLocation.fromCity(any())).thenReturn(Result.success(null));
        LocationViewModel viewModel = new LocationViewModel(saveHomeLocation,
                new AppExecutors(io::add, Runnable::run, location::add));

        viewModel.onPermissionResult(true);
        assertEquals(1, location.size());
        assertTrue(io.isEmpty());
        location.remove(0).run();

        viewModel.onCityPicked("Cluj-Napoca");
        assertEquals(1, io.size());
        assertTrue(location.isEmpty());
    }

    @Test
    public void aPickedCityIsSaved() {
        when(saveHomeLocation.fromCity(any())).thenReturn(Result.success(null));

        viewModel.onCityPicked("Cluj-Napoca");

        verify(saveHomeLocation).fromCity(Cities.ALL.stream()
                .filter(city -> city.getName().equals("Cluj-Napoca")).findFirst().get());
        assertTrue(viewModel.getSaved().getValue().getContentIfNotHandled());
    }

    @Test
    public void anUnknownCityNameIsIgnored() {
        viewModel.onCityPicked("Atlantis");

        verifyNoInteractions(saveHomeLocation);
        assertEquals(LocationUiState.initial(), viewModel.getState().getValue());
    }

    @Test
    public void aFixArrivingAfterTheScreenIsGoneIsIgnored() {
        List<Runnable> location = new ArrayList<>();
        when(saveHomeLocation.fromDeviceLocation()).thenReturn(Result.success(null));
        LocationViewModel viewModel = new LocationViewModel(saveHomeLocation,
                new AppExecutors(Runnable::run, Runnable::run, location::add));
        viewModel.onPermissionResult(true);

        viewModel.onCleared();
        location.remove(0).run();

        assertNull(viewModel.getSaved().getValue());
    }
}
