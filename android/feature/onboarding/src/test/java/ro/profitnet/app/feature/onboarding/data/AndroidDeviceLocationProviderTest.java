package ro.profitnet.app.feature.onboarding.data;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertTrue;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.Mockito.doAnswer;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.verifyNoInteractions;
import static org.mockito.Mockito.when;
import static org.robolectric.Shadows.shadowOf;

import android.Manifest;
import android.app.Application;
import android.content.Context;
import android.content.ContextWrapper;
import android.location.Location;
import android.location.LocationManager;
import android.os.CancellationSignal;

import androidx.test.core.app.ApplicationProvider;

import java.util.Arrays;
import java.util.Collections;
import java.util.List;
import java.util.concurrent.Executor;
import java.util.function.Consumer;

import org.junit.Before;
import org.junit.Test;
import org.junit.runner.RunWith;
import org.robolectric.RobolectricTestRunner;

import ro.profitnet.app.core.common.Result;
import ro.profitnet.app.core.common.diagnostics.AppLogger;
import ro.profitnet.app.core.model.GeoPoint;
import ro.profitnet.app.feature.onboarding.domain.OnboardingErrors;

@RunWith(RobolectricTestRunner.class)
public class AndroidDeviceLocationProviderTest {

    private static final List<String> ALL = Arrays.asList(LocationManager.NETWORK_PROVIDER,
            LocationManager.GPS_PROVIDER, LocationManager.PASSIVE_PROVIDER);

    private final LocationManager manager = mock(LocationManager.class);
    private Application application;
    private AndroidDeviceLocationProvider provider;

    @Before
    public void setUp() {
        application = ApplicationProvider.getApplicationContext();
        Context context = new ContextWrapper(application) {
            @Override
            public Object getSystemService(String name) {
                return Context.LOCATION_SERVICE.equals(name)
                        ? manager : super.getSystemService(name);
            }
        };
        provider = new AndroidDeviceLocationProvider(context, AppLogger.NONE);
        when(manager.isLocationEnabled()).thenReturn(true);
        when(manager.getAllProviders()).thenReturn(ALL);
    }

    private void grantApproximateLocation() {
        shadowOf(application).grantPermissions(Manifest.permission.ACCESS_COARSE_LOCATION);
    }

    private static Location fix(String providerName, double lat, double lng, long ageMillis) {
        Location location = new Location(providerName);
        location.setLatitude(lat);
        location.setLongitude(lng);
        location.setTime(System.currentTimeMillis() - ageMillis);
        return location;
    }

    @Test
    public void withoutPermissionTheLocationIsUnavailable() {
        Result<GeoPoint> result = provider.getCurrentLocation();

        assertTrue(result.getError().hasCode(OnboardingErrors.LOCATION_UNAVAILABLE));
        verifyNoInteractions(manager);
    }

    @Test
    public void locationServicesOffMeansUnavailable() {
        grantApproximateLocation();
        when(manager.isLocationEnabled()).thenReturn(false);

        assertTrue(provider.getCurrentLocation().getError()
                .hasCode(OnboardingErrors.LOCATION_UNAVAILABLE));
    }

    @Test
    public void aProviderThatRefusesDoesNotDiscardAnotherProvidersFix() {
        grantApproximateLocation();
        when(manager.getLastKnownLocation(LocationManager.NETWORK_PROVIDER))
                .thenReturn(fix(LocationManager.NETWORK_PROVIDER, 46.77, 23.6, 60_000L));
        when(manager.getLastKnownLocation(LocationManager.GPS_PROVIDER))
                .thenThrow(new SecurityException("needs ACCESS_FINE_LOCATION"));
        when(manager.getLastKnownLocation(LocationManager.PASSIVE_PROVIDER))
                .thenThrow(new SecurityException("needs ACCESS_FINE_LOCATION"));

        Result<GeoPoint> result = provider.getCurrentLocation();

        assertEquals(new GeoPoint(46.77, 23.6), result.getValue());
    }

    @Test
    @SuppressWarnings("unchecked")
    public void withoutARecentFixAFreshOneIsRequestedFromTheFirstProviderThatAccepts() {
        grantApproximateLocation();
        when(manager.getLastKnownLocation(LocationManager.NETWORK_PROVIDER))
                .thenReturn(fix(LocationManager.NETWORK_PROVIDER, 1, 1, 3_600_000L));
        when(manager.isProviderEnabled(LocationManager.NETWORK_PROVIDER))
                .thenThrow(new SecurityException("refused"));
        when(manager.isProviderEnabled(LocationManager.GPS_PROVIDER)).thenReturn(true);
        doAnswer(invocation -> {
            ((Consumer<Location>) invocation.getArgument(3))
                    .accept(fix(LocationManager.GPS_PROVIDER, 44.43, 26.1, 0L));
            return null;
        }).when(manager).getCurrentLocation(eq(LocationManager.GPS_PROVIDER),
                any(CancellationSignal.class), any(Executor.class), any(Consumer.class));

        Result<GeoPoint> result = provider.getCurrentLocation();

        assertEquals(new GeoPoint(44.43, 26.1), result.getValue());
    }

    @Test
    public void noFixFromAnyProviderMeansUnavailable() {
        grantApproximateLocation();

        assertTrue(provider.getCurrentLocation().getError()
                .hasCode(OnboardingErrors.LOCATION_UNAVAILABLE));
    }

    // ----- which providers may be asked -----

    @Test
    public void beforeAndroid12TheApproximatePermissionCoversTheNetworkProviderOnly() {
        assertEquals(Collections.singletonList(LocationManager.NETWORK_PROVIDER),
                AndroidDeviceLocationProvider.usableProviders(30, false, ALL));
    }

    @Test
    public void fromAndroid12OrWithThePrecisePermissionAllProvidersAreAsked() {
        assertEquals(ALL, AndroidDeviceLocationProvider.usableProviders(31, false, ALL));
        assertEquals(ALL, AndroidDeviceLocationProvider.usableProviders(30, true, ALL));
    }

    @Test
    public void providersTheDeviceDoesNotHaveAreSkipped() {
        assertEquals(Collections.singletonList(LocationManager.GPS_PROVIDER),
                AndroidDeviceLocationProvider.usableProviders(31, false,
                        Collections.singletonList(LocationManager.GPS_PROVIDER)));
    }
}
