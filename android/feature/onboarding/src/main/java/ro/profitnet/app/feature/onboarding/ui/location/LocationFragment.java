package ro.profitnet.app.feature.onboarding.ui.location;

import android.Manifest;
import android.content.pm.PackageManager;
import android.os.Bundle;
import android.view.LayoutInflater;
import android.view.View;
import android.view.ViewGroup;

import androidx.activity.result.ActivityResultLauncher;
import androidx.activity.result.contract.ActivityResultContracts;
import androidx.annotation.NonNull;
import androidx.annotation.Nullable;
import androidx.core.content.ContextCompat;
import androidx.core.view.ViewCompat;
import androidx.fragment.app.Fragment;
import androidx.fragment.app.FragmentManager;
import androidx.lifecycle.ViewModelProvider;
import androidx.navigation.fragment.NavHostFragment;

import dagger.hilt.android.AndroidEntryPoint;
import ro.profitnet.app.core.navigation.SafeNavigation;
import ro.profitnet.app.feature.onboarding.R;
import ro.profitnet.app.feature.onboarding.databinding.FragmentLocationBinding;
import ro.profitnet.app.feature.onboarding.ui.ExternalScreens;

/**
 * Step 6: the home area, from the device location (approximate permission, asked with the
 * explanation on screen) or from a manually picked city. Refusing the permission is not a dead
 * end: a notice points to the city list and, after a permanent refusal, a button opens the
 * app's system settings. "Location unavailable" (services off, no fix in time) has its own
 * notice.
 */
@AndroidEntryPoint
public class LocationFragment extends Fragment {

    private FragmentLocationBinding binding;
    private LocationViewModel viewModel;

    private final ActivityResultLauncher<String> permissionLauncher = registerForActivityResult(
            new ActivityResultContracts.RequestPermission(),
            granted -> {
                boolean isGranted = Boolean.TRUE.equals(granted);
                // After a refusal, no rationale means "don't ask again" (or a policy block):
                // the system dialog will not be shown any more.
                boolean permanentlyDenied = !isGranted
                        && !shouldShowRequestPermissionRationale(
                                Manifest.permission.ACCESS_COARSE_LOCATION);
                viewModel.onPermissionResult(isGranted, permanentlyDenied);
            });

    @Nullable
    @Override
    public View onCreateView(@NonNull LayoutInflater inflater, @Nullable ViewGroup container,
            @Nullable Bundle savedInstanceState) {
        binding = FragmentLocationBinding.inflate(inflater, container, false);
        return binding.getRoot();
    }

    @Override
    public void onViewCreated(@NonNull View view, @Nullable Bundle savedInstanceState) {
        ViewCompat.setAccessibilityHeading(binding.title, true);
        viewModel = new ViewModelProvider(this).get(LocationViewModel.class);

        binding.useMyLocationButton.setOnClickListener(v -> useMyLocation());
        binding.pickCityButton.setOnClickListener(v -> showCityPicker());
        binding.openSettingsButton.setOnClickListener(
                v -> ExternalScreens.openAppSettings(requireContext()));

        getChildFragmentManager().setFragmentResultListener(CityPickerDialogFragment.REQUEST_KEY,
                getViewLifecycleOwner(), (requestKey, result) -> viewModel.onCityPicked(
                        result.getString(CityPickerDialogFragment.RESULT_CITY_NAME)));

        viewModel.getState().observe(getViewLifecycleOwner(), this::render);
        viewModel.getSaved().observe(getViewLifecycleOwner(), event -> {
            if (event.getContentIfNotHandled() != null) {
                SafeNavigation.navigate(NavHostFragment.findNavController(this),
                        R.id.locationFragment,
                        LocationFragmentDirections.actionLocationToInterests());
            }
        });
    }

    private void useMyLocation() {
        if (ContextCompat.checkSelfPermission(requireContext(),
                Manifest.permission.ACCESS_COARSE_LOCATION) == PackageManager.PERMISSION_GRANTED) {
            viewModel.onPermissionResult(true);
        } else {
            permissionLauncher.launch(Manifest.permission.ACCESS_COARSE_LOCATION);
        }
    }

    private void showCityPicker() {
        FragmentManager fragments = getChildFragmentManager();
        if (fragments.findFragmentByTag(CityPickerDialogFragment.TAG) == null) {
            new CityPickerDialogFragment().show(fragments, CityPickerDialogFragment.TAG);
        }
    }

    private void render(LocationUiState state) {
        binding.progress.setVisibility(state.isLoading() ? View.VISIBLE : View.INVISIBLE);
        binding.useMyLocationButton.setEnabled(!state.isLoading());
        binding.pickCityButton.setEnabled(!state.isLoading());
        binding.openSettingsButton.setVisibility(
                state.isOpenSettingsOffered() ? View.VISIBLE : View.GONE);
        if (state.getMessage() == null) {
            binding.message.setVisibility(View.GONE);
        } else {
            // A live region: the notice is announced by screen readers when it appears.
            binding.message.setText(state.getMessage());
            binding.message.setVisibility(View.VISIBLE);
        }
    }

    @Override
    public void onDestroyView() {
        super.onDestroyView();
        binding = null;
    }
}
