package ro.profitnet.app.feature.onboarding.ui.welcome;

import android.os.Bundle;
import android.view.LayoutInflater;
import android.view.View;
import android.view.ViewGroup;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;
import androidx.core.view.ViewCompat;
import androidx.fragment.app.Fragment;
import androidx.navigation.fragment.NavHostFragment;

import ro.profitnet.app.core.navigation.SafeNavigation;
import ro.profitnet.app.feature.onboarding.R;
import ro.profitnet.app.feature.onboarding.databinding.FragmentWelcomeBinding;

/** Step 1: three statements about the product and the "Start" button. No API call. */
public class WelcomeFragment extends Fragment {

    private FragmentWelcomeBinding binding;

    @Nullable
    @Override
    public View onCreateView(@NonNull LayoutInflater inflater, @Nullable ViewGroup container,
            @Nullable Bundle savedInstanceState) {
        binding = FragmentWelcomeBinding.inflate(inflater, container, false);
        return binding.getRoot();
    }

    @Override
    public void onViewCreated(@NonNull View view, @Nullable Bundle savedInstanceState) {
        ViewCompat.setAccessibilityHeading(binding.title, true);
        // A second tap lands while Phone is already the current destination: ignored.
        binding.startButton.setOnClickListener(v -> SafeNavigation.navigate(
                NavHostFragment.findNavController(this), R.id.welcomeFragment,
                WelcomeFragmentDirections.actionWelcomeToPhone()));
    }

    @Override
    public void onDestroyView() {
        super.onDestroyView();
        binding = null;
    }
}
