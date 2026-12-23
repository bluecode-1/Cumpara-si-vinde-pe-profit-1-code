package ro.profitnet.app.feature.onboarding.ui;

import android.content.ActivityNotFoundException;
import android.content.Context;
import android.content.Intent;
import android.net.Uri;
import android.provider.Settings;

/** Opens screens outside the app: a web page in the browser, the app's system settings. */
public final class ExternalScreens {

    private ExternalScreens() {
    }

    /** @return {@code false} if nothing on the device can show the page. */
    public static boolean openInBrowser(Context context, String url) {
        return start(context, new Intent(Intent.ACTION_VIEW, Uri.parse(url))
                .addCategory(Intent.CATEGORY_BROWSABLE));
    }

    /** The system page of this app, where a permanently denied permission can be granted. */
    public static boolean openAppSettings(Context context) {
        return start(context, new Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                Uri.fromParts("package", context.getPackageName(), null)));
    }

    private static boolean start(Context context, Intent intent) {
        try {
            context.startActivity(intent);
            return true;
        } catch (ActivityNotFoundException e) {
            return false;
        }
    }
}
