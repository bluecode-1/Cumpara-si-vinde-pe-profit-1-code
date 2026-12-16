package ro.profitnet.app.feature.onboarding.domain.model;

import java.util.Objects;

/**
 * The legal documents the user consents to and the policy version the consents refer to
 * (docs/06-flux-onboarding.md, sections 3 and 7.6). The values come from the build
 * configuration ({@code -Pprofitnet.termsUrl}, {@code -Pprofitnet.privacyUrl},
 * {@code -Pprofitnet.policyVersion}), not from constants in the code.
 */
public final class LegalDocuments {

    private final String termsUrl;
    private final String privacyUrl;
    private final String policyVersion;

    public LegalDocuments(String termsUrl, String privacyUrl, String policyVersion) {
        this.termsUrl = Objects.requireNonNull(termsUrl, "termsUrl");
        this.privacyUrl = Objects.requireNonNull(privacyUrl, "privacyUrl");
        this.policyVersion = Objects.requireNonNull(policyVersion, "policyVersion");
    }

    /** https URL of the Terms and conditions. */
    public String getTermsUrl() {
        return termsUrl;
    }

    /** https URL of the Privacy policy. */
    public String getPrivacyUrl() {
        return privacyUrl;
    }

    /** Version sent with every consent decision. */
    public String getPolicyVersion() {
        return policyVersion;
    }
}
