package ro.profitnet.buildlogic

import org.gradle.api.GradleException
import org.gradle.api.provider.Provider
import org.gradle.api.provider.ProviderFactory

/**
 * Build-time configuration shared by the modules, read from Gradle properties
 * ({@code -Pname=value} or {@code gradle.properties}), with the rules of
 * docs/06-flux-onboarding.md, sections 7.6 and 7.9.
 *
 * <pre>
 * profitnet.apiBaseUrl            https URL of the API, ending in "/"
 * profitnet.certificatePins       comma-separated sha256/&lt;base64&gt; SPKI pins (primary and backup)
 * profitnet.allowUnpinnedRelease  true: skip the release check (CI compile verification only)
 * profitnet.fakeApi               debug builds only: true (default) answers every request with
 *                                 the fake API; false talks to profitnet.apiBaseUrl
 * profitnet.termsUrl              https URL of the Terms and conditions
 * profitnet.privacyUrl            https URL of the Privacy policy
 * profitnet.policyVersion         version of the policy the consents refer to
 * </pre>
 */
final class BuildSettings {

    static final String DEFAULT_API_BASE_URL = 'https://api.profitnet.example/v1/'
    static final String DEFAULT_TERMS_URL = 'https://profitnet.example/legal/terms'
    static final String DEFAULT_PRIVACY_URL = 'https://profitnet.example/legal/privacy'
    static final String DEFAULT_POLICY_VERSION = '2026-11'

    /** A release build needs a primary and a backup pin. */
    static final int MIN_RELEASE_PINS = 2

    /** sha256/ followed by the base64 of a 32-byte digest (43 characters and one "="). */
    private static final String PIN_PATTERN = '^sha256/[A-Za-z0-9+/]{43}=$'
    /** Nothing that could break out of the generated Java string literal. */
    private static final String URL_PATTERN = '^https://[A-Za-z0-9._~:/?#\\[\\]@!$&\'()*+,;=%-]+$'
    private static final String POLICY_VERSION_PATTERN = '^[A-Za-z0-9._-]{1,32}$'

    private BuildSettings() {
    }

    static Provider<String> apiBaseUrl(ProviderFactory providers) {
        return providers.gradleProperty('profitnet.apiBaseUrl').orElse(DEFAULT_API_BASE_URL)
    }

    static Provider<String> certificatePins(ProviderFactory providers) {
        return providers.gradleProperty('profitnet.certificatePins').orElse('')
    }

    static Provider<Boolean> allowUnpinnedRelease(ProviderFactory providers) {
        return providers.gradleProperty('profitnet.allowUnpinnedRelease')
                .map { it.trim().equalsIgnoreCase('true') }
                .orElse(false)
    }

    /** Debug builds only; release builds never contain the fake API. */
    static Provider<Boolean> fakeApi(ProviderFactory providers) {
        return providers.gradleProperty('profitnet.fakeApi')
                .map { value ->
                    String normalized = value.trim().toLowerCase(Locale.ROOT)
                    if (normalized != 'true' && normalized != 'false') {
                        throw new GradleException(
                                "profitnet.fakeApi must be true or false: ${value}")
                    }
                    normalized == 'true'
                }
                .orElse(true)
    }

    static Provider<String> termsUrl(ProviderFactory providers) {
        return providers.gradleProperty('profitnet.termsUrl').orElse(DEFAULT_TERMS_URL)
    }

    static Provider<String> privacyUrl(ProviderFactory providers) {
        return providers.gradleProperty('profitnet.privacyUrl').orElse(DEFAULT_PRIVACY_URL)
    }

    static Provider<String> policyVersion(ProviderFactory providers) {
        return providers.gradleProperty('profitnet.policyVersion').orElse(DEFAULT_POLICY_VERSION)
    }

    /** Applies to every build type: the URL must be https and usable as a Retrofit base URL. */
    static String requireApiBaseUrl(String value) {
        requireHttpsUrl('profitnet.apiBaseUrl', value)
        if (!value.endsWith('/')) {
            throw new GradleException("profitnet.apiBaseUrl must end with '/': ${value}")
        }
        return value
    }

    static String requireHttpsUrl(String property, String value) {
        if (!(value ==~ URL_PATTERN) || host(value) == null) {
            throw new GradleException("${property} must be an https URL: ${value}")
        }
        return value
    }

    static String requirePolicyVersion(String value) {
        if (!(value ==~ POLICY_VERSION_PATTERN)) {
            throw new GradleException("profitnet.policyVersion is not a valid version: ${value}")
        }
        return value
    }

    /** Applies to every build type: whatever pins are given must be well formed. */
    static String requireWellFormedPins(String value) {
        pins(value).each { pin ->
            if (!(pin ==~ PIN_PATTERN)) {
                throw new GradleException('profitnet.certificatePins: each pin must be ' +
                        "'sha256/<base64 of the SHA-256 of the SubjectPublicKeyInfo>', got: ${pin}")
            }
        }
        return pins(value).join(',')
    }

    static List<String> pins(String commaSeparated) {
        return (commaSeparated ?: '').split(',').collect { it.trim() }.findAll { !it.isEmpty() }
    }

    /** Lower-case host of the URL, or null if it has none. */
    static String host(String url) {
        try {
            String host = new URI(url).host
            if (host == null || host.isEmpty()) {
                return null
            }
            host = host.toLowerCase(Locale.ROOT)
            return host.endsWith('.') ? host.substring(0, host.length() - 1) : host
        } catch (URISyntaxException ignored) {
            return null
        }
    }

    /** What stops this configuration from being shipped; empty when it is fit for release. */
    static List<String> releaseProblems(String apiBaseUrl, String certificatePins) {
        List<String> problems = []
        String host = host(apiBaseUrl)
        if (host == null || !apiBaseUrl.startsWith('https://')) {
            problems << "the API URL is not an https URL (${apiBaseUrl})".toString()
        } else if (host == 'example' || host.endsWith('.example')) {
            problems << ("the API host '${host}' is a placeholder; " +
                    'set -Pprofitnet.apiBaseUrl=https://<real host>/v1/').toString()
        }
        int distinctPins = pins(certificatePins).unique(false).size()
        if (distinctPins < MIN_RELEASE_PINS) {
            problems << ("${distinctPins} certificate pin(s) configured, at least " +
                    "${MIN_RELEASE_PINS} are required (primary and backup); set " +
                    '-Pprofitnet.certificatePins=sha256/<pin1>,sha256/<pin2>').toString()
        }
        return problems
    }
}
