package ro.profitnet.app.feature.onboarding.data;

import android.Manifest;
import android.annotation.SuppressLint;
import android.content.Context;
import android.content.pm.PackageManager;
import android.location.Location;
import android.location.LocationManager;
import android.os.Build;

import androidx.annotation.Nullable;
import androidx.core.content.ContextCompat;
import androidx.core.location.LocationManagerCompat;
import androidx.core.os.CancellationSignal;

import java.util.ArrayList;
import java.util.Arrays;
import java.util.Collections;
import java.util.List;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicReference;

import javax.inject.Inject;

import dagger.hilt.android.qualifiers.ApplicationContext;
import ro.profitnet.app.core.common.AppError;
import ro.profitnet.app.core.common.Result;
import ro.profitnet.app.core.common.diagnostics.AppLogger;
import ro.profitnet.app.core.model.GeoPoint;
import ro.profitnet.app.feature.onboarding.domain.DeviceLocationProvider;
import ro.profitnet.app.feature.onboarding.domain.OnboardingErrors;

/**
 * Location through the platform {@link LocationManager} (no Google Play services dependency).
 * Only the approximate (coarse) permission is used, so the network provider is preferred and
 * the platform already fuzzes the result. A recent last-known fix is used when available;
 * otherwise a single fresh fix is requested with a timeout.
 *
 * <p>Before Android 12 the GPS and passive providers need the precise permission, so with the
 * approximate one only the network provider is asked. Each provider is asked separately: one
 * that refuses (a {@link SecurityException}) does not discard a fix from another.
 */
public final class AndroidDeviceLocationProvider implements DeviceLocationProvider {

    private static final String TAG = "DeviceLocation";
    private static final long FIX_TIMEOUT_SECONDS = 10;
    private static final long MAX_LAST_KNOWN_AGE_MILLIS = TimeUnit.MINUTES.toMillis(30);
    private static final List<String> ALL_PROVIDERS = Collections.unmodifiableList(Arrays.asList(
            LocationManager.NETWORK_PROVIDER,
            LocationManager.GPS_PROVIDER,
            LocationManager.PASSIVE_PROVIDER));
    private static final List<String> COARSE_ONLY_PROVIDERS_BEFORE_S =
            Collections.singletonList(LocationManager.NETWORK_PROVIDER);

    private final Context context;
    private final AppLogger logger;

    @Inject
    public AndroidDeviceLocationProvider(@ApplicationContext Context context, AppLogger logger) {
        this.context = context;
        this.logger = logger;
    }

    @Override
    public Result<GeoPoint> getCurrentLocation() {
        if (!isGranted(Manifest.permission.ACCESS_COARSE_LOCATION)) {
            return unavailable();
        }
        LocationManager manager = ContextCompat.getSystemService(context, LocationManager.class);
        if (manager == null || !LocationManagerCompat.isLocationEnabled(manager)) {
            return unavailable();
        }
        List<String> providers = usableProviders(Build.VERSION.SDK_INT,
                isGranted(Manifest.permission.ACCESS_FINE_LOCATION), manager.getAllProviders());
        Location location = recentLastKnown(manager, providers);
        if (location == null) {
            location = requestFreshFix(manager, providers);
        }
        if (location == null) {
            return unavailable();
        }
        try {
            return Result.success(new GeoPoint(location.getLatitude(), location.getLongitude()));
        } catch (IllegalArgumentException e) {
            // A provider reported an impossible coordinate.
            return unavailable();
        }
    }

    /**
     * The providers this app may ask, in order of preference, among those the device has.
     * Below Android 12 the approximate permission covers the network provider only.
     */
    static List<String> usableProviders(int sdkInt, boolean fineGranted,
            List<String> deviceProviders) {
        List<String> allowed = fineGranted || sdkInt >= Build.VERSION_CODES.S
                ? ALL_PROVIDERS
                : COARSE_ONLY_PROVIDERS_BEFORE_S;
        List<String> usable = new ArrayList<>();
        for (String provider : allowed) {
            if (deviceProviders.contains(provider)) {
                usable.add(provider);
            }
        }
        return usable;
    }

    @Nullable
    @SuppressLint("MissingPermission") // Checked in getCurrentLocation; refusals are caught.
    private Location recentLastKnown(LocationManager manager, List<String> providers) {
        long now = System.currentTimeMillis();
        Location best = null;
        for (String provider : providers) {
            Location candidate;
            try {
                candidate = manager.getLastKnownLocation(provider);
            } catch (SecurityException | IllegalArgumentException e) {
                logger.warn(TAG, "Last known location refused by provider " + provider);
                continue;
            }
            if (candidate == null || now - candidate.getTime() > MAX_LAST_KNOWN_AGE_MILLIS) {
                continue;
            }
            if (best == null || candidate.getTime() > best.getTime()) {
                best = candidate;
            }
        }
        return best;
    }

    /** One fresh fix from the first enabled provider that accepts the request. */
    @Nullable
    private Location requestFreshFix(LocationManager manager, List<String> providers) {
        for (String provider : providers) {
            if (LocationManager.PASSIVE_PROVIDER.equals(provider)) {
                // The passive provider never produces a fix of its own.
                continue;
            }
            try {
                if (!manager.isProviderEnabled(provider)) {
                    continue;
                }
                return awaitFix(manager, provider);
            } catch (SecurityException | IllegalArgumentException e) {
                logger.warn(TAG, "Fresh location refused by provider " + provider);
            }
        }
        return null;
    }

    @Nullable
    @SuppressLint("MissingPermission") // Checked in getCurrentLocation; refusals are caught.
    private Location awaitFix(LocationManager manager, String provider) {
        CountDownLatch done = new CountDownLatch(1);
        AtomicReference<Location> fix = new AtomicReference<>();
        CancellationSignal cancellation = new CancellationSignal();
        LocationManagerCompat.getCurrentLocation(manager, provider, cancellation, Runnable::run,
                location -> {
                    fix.set(location);
                    done.countDown();
                });
        try {
            if (!done.await(FIX_TIMEOUT_SECONDS, TimeUnit.SECONDS)) {
                cancellation.cancel();
            }
        } catch (InterruptedException e) {
            cancellation.cancel();
            Thread.currentThread().interrupt();
        }
        return fix.get();
    }

    private boolean isGranted(String permission) {
        return ContextCompat.checkSelfPermission(context, permission)
                == PackageManager.PERMISSION_GRANTED;
    }

    private static Result<GeoPoint> unavailable() {
        return Result.failure(AppError.local(OnboardingErrors.LOCATION_UNAVAILABLE));
    }
}
