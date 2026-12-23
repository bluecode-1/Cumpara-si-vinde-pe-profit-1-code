package ro.profitnet.app.feature.onboarding.ui.location;

import android.app.Dialog;
import android.os.Bundle;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;
import androidx.fragment.app.DialogFragment;

import com.google.android.material.dialog.MaterialAlertDialogBuilder;

import java.util.List;

import ro.profitnet.app.feature.onboarding.R;
import ro.profitnet.app.feature.onboarding.domain.model.Cities;
import ro.profitnet.app.feature.onboarding.domain.model.City;

/**
 * The list of cities for picking the home area by hand. A DialogFragment, so that it is
 * recreated after a rotation; the choice goes back to the screen that opened it through the
 * Fragment Result API ({@link #REQUEST_KEY}, the city name under {@link #RESULT_CITY_NAME}).
 */
public class CityPickerDialogFragment extends DialogFragment {

    public static final String TAG = "cityPicker";
    public static final String REQUEST_KEY = "cityPicker";
    public static final String RESULT_CITY_NAME = "cityName";

    @NonNull
    @Override
    public Dialog onCreateDialog(@Nullable Bundle savedInstanceState) {
        List<City> cities = Cities.ALL;
        CharSequence[] names = new CharSequence[cities.size()];
        for (int i = 0; i < names.length; i++) {
            names[i] = cities.get(i).getName();
        }
        return new MaterialAlertDialogBuilder(requireContext())
                .setTitle(R.string.location_pick_city)
                .setItems(names, (dialog, which) -> {
                    Bundle result = new Bundle();
                    result.putString(RESULT_CITY_NAME, cities.get(which).getName());
                    getParentFragmentManager().setFragmentResult(REQUEST_KEY, result);
                })
                .create();
    }
}
