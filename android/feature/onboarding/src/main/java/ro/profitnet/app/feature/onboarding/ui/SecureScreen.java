package ro.profitnet.app.feature.onboarding.ui;

import android.view.Window;
import android.view.WindowManager;

import androidx.annotation.NonNull;
import androidx.fragment.app.Fragment;
import androidx.lifecycle.DefaultLifecycleObserver;
import androidx.lifecycle.LifecycleOwner;

import ro.profitnet.app.feature.onboarding.R;

/**
 * Keeps the window out of screenshots, screen recordings and the recent-apps preview
 * ({@link WindowManager.LayoutParams#FLAG_SECURE}) for as long as a screen showing the phone
 * number or the SMS code has a view, including while the app is in the background.
 *
 * <p>Two such screens can overlap during a transition (Phone → Code), in either order of
 * creation and destruction, so the window counts the screens holding the flag and clears it
 * only when the last one leaves.
 */
public final class SecureScreen implements DefaultLifecycleObserver {

    private final Window window;

    private SecureScreen(Window window) {
        this.window = window;
    }

    /** Call from {@code onViewCreated} of the fragment. */
    public static void applyTo(Fragment fragment) {
        fragment.getViewLifecycleOwner().getLifecycle()
                .addObserver(new SecureScreen(fragment.requireActivity().getWindow()));
    }

    @Override
    public void onCreate(@NonNull LifecycleOwner owner) {
        int holders = holders() + 1;
        window.getDecorView().setTag(R.id.secure_screen_holders, holders);
        if (holders == 1) {
            window.addFlags(WindowManager.LayoutParams.FLAG_SECURE);
        }
    }

    @Override
    public void onDestroy(@NonNull LifecycleOwner owner) {
        int holders = Math.max(0, holders() - 1);
        window.getDecorView().setTag(R.id.secure_screen_holders, holders);
        if (holders == 0) {
            window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE);
        }
    }

    private int holders() {
        Object tag = window.getDecorView().getTag(R.id.secure_screen_holders);
        return tag instanceof Integer ? (Integer) tag : 0;
    }
}
