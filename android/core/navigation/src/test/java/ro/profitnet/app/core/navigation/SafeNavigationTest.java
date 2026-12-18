package ro.profitnet.app.core.navigation;

import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

import androidx.navigation.NavController;
import androidx.navigation.NavDestination;
import androidx.navigation.NavDirections;

import org.junit.Test;

public class SafeNavigationTest {

    private static final int WELCOME = 1;
    private static final int PHONE = 2;

    private final NavController navController = mock(NavController.class);
    private final NavDirections toPhone = mock(NavDirections.class);

    private void currentDestinationIs(int id) {
        NavDestination destination = mock(NavDestination.class);
        when(destination.getId()).thenReturn(id);
        when(navController.getCurrentDestination()).thenReturn(destination);
    }

    @Test
    public void navigatesFromTheExpectedDestination() {
        currentDestinationIs(WELCOME);

        assertTrue(SafeNavigation.navigate(navController, WELCOME, toPhone));

        verify(navController).navigate(toPhone);
    }

    @Test
    public void aSecondTapAfterTheFirstNavigationIsIgnored() {
        currentDestinationIs(PHONE);

        assertFalse(SafeNavigation.navigate(navController, WELCOME, toPhone));

        verify(navController, never()).navigate(any(NavDirections.class));
    }

    @Test
    public void nothingHappensBeforeAGraphIsSet() {
        assertFalse(SafeNavigation.navigate(navController, WELCOME, toPhone));
        assertFalse(SafeNavigation.navigateClearingBackStack(navController, "profitnet://home"));

        verify(navController, never()).navigate(any(NavDirections.class));
    }
}
