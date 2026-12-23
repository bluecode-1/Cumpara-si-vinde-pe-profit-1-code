package ro.profitnet.app.core.navigation;

import android.net.Uri;

import androidx.annotation.IdRes;
import androidx.navigation.NavController;
import androidx.navigation.NavDeepLinkRequest;
import androidx.navigation.NavDestination;
import androidx.navigation.NavDirections;
import androidx.navigation.NavGraph;
import androidx.navigation.NavOptions;

/**
 * Navigation that tolerates repeated triggers. A second tap on a button, or a one-shot event
 * delivered while the screen is already being replaced, would otherwise ask the NavController
 * for an action the current destination no longer has, which throws.
 */
public final class SafeNavigation {

    private SafeNavigation() {
    }

    /**
     * Follows {@code directions} only while the current destination is {@code fromDestinationId}.
     *
     * @return {@code true} if the navigation was performed.
     */
    public static boolean navigate(NavController navController, @IdRes int fromDestinationId,
            NavDirections directions) {
        if (!isCurrent(navController, fromDestinationId)) {
            return false;
        }
        navController.navigate(directions);
        return true;
    }

    /**
     * Opens an in-app deep link (see {@code DeepLinks}) and removes everything else from the back
     * stack, as when the session starts or ends. Does nothing before a graph is set.
     *
     * @return {@code true} if the navigation was performed.
     */
    public static boolean navigateClearingBackStack(NavController navController,
            String deepLink) {
        NavGraph graph = navController.getCurrentDestination() == null
                ? null : navController.getGraph();
        if (graph == null) {
            return false;
        }
        NavOptions options = new NavOptions.Builder()
                .setPopUpTo(graph.getId(), true)
                .build();
        navController.navigate(
                NavDeepLinkRequest.Builder.fromUri(Uri.parse(deepLink)).build(), options);
        return true;
    }

    private static boolean isCurrent(NavController navController, @IdRes int destinationId) {
        NavDestination current = navController.getCurrentDestination();
        return current != null && current.getId() == destinationId;
    }
}
