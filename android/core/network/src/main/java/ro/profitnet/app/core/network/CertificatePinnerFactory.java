package ro.profitnet.app.core.network;

import androidx.annotation.Nullable;

import okhttp3.CertificatePinner;
import okhttp3.HttpUrl;

/**
 * Builds the OkHttp {@link CertificatePinner} from configuration.
 *
 * <p>Pins come from {@code BuildConfig.CERTIFICATE_PINS}: a comma-separated list of
 * {@code sha256/<base64 of the SHA-256 of the SubjectPublicKeyInfo>} values for the API host,
 * the format shared by the three clients (docs/06-flux-onboarding.md, 7.9). While the list is
 * empty — the production domain does not exist yet — pinning is disabled and the platform's
 * default trust evaluation applies; that is only possible in debug builds, because a release
 * artifact needs at least two pins (primary and backup, checked by
 * {@code :app:verifyReleaseConfig}).
 */
public final class CertificatePinnerFactory {

    private CertificatePinnerFactory() {
    }

    public static CertificatePinner create(String baseUrl, @Nullable String commaSeparatedPins) {
        if (commaSeparatedPins == null || commaSeparatedPins.trim().isEmpty()) {
            return CertificatePinner.DEFAULT;
        }
        HttpUrl url = HttpUrl.parse(baseUrl);
        if (url == null) {
            throw new IllegalArgumentException("Invalid API base URL: " + baseUrl);
        }
        CertificatePinner.Builder builder = new CertificatePinner.Builder();
        for (String pin : commaSeparatedPins.split(",")) {
            String trimmed = pin.trim();
            if (!trimmed.isEmpty()) {
                builder.add(url.host(), trimmed);
            }
        }
        return builder.build();
    }
}
