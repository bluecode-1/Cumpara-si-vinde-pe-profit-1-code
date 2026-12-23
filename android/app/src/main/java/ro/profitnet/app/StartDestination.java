package ro.profitnet.app;

import androidx.annotation.Nullable;

import java.util.Objects;

import ro.profitnet.app.core.common.navigation.DeepLinks;

/** Where the app opens, decided from the stored session and the saved onboarding progress. */
public final class StartDestination {

    private static final String PHONE_STEP = "phone";

    /** The feature graph the app starts in. */
    public enum Graph {
        ONBOARDING,
        HOME
    }

    private final Graph graph;
    @Nullable
    private final String resumeDeepLink;
    private final boolean welcomeBeneath;

    private StartDestination(Graph graph, @Nullable String resumeDeepLink,
            boolean welcomeBeneath) {
        this.graph = graph;
        this.resumeDeepLink = resumeDeepLink;
        this.welcomeBeneath = welcomeBeneath;
    }

    /** No session: the flow starts at the welcome screen. */
    public static StartDestination onboarding() {
        return new StartDestination(Graph.ONBOARDING, null, false);
    }

    /**
     * No session, but a number was entered less than 24 hours ago: the phone screen, prefilled,
     * with the welcome screen beneath it ("back" goes to Welcome).
     */
    public static StartDestination phone() {
        return new StartDestination(Graph.ONBOARDING,
                DeepLinks.onboardingStep(PHONE_STEP), true);
    }

    /** Session with unfinished onboarding: continue at the saved step. */
    public static StartDestination resumeOnboarding(String deepLink) {
        return new StartDestination(Graph.ONBOARDING, Objects.requireNonNull(deepLink), false);
    }

    public static StartDestination home() {
        return new StartDestination(Graph.HOME, null, false);
    }

    /**
     * {@code true}: the resume destination is opened on top of the welcome screen;
     * {@code false}: it replaces the whole back stack.
     */
    public boolean isWelcomeBeneath() {
        return welcomeBeneath;
    }

    public Graph getGraph() {
        return graph;
    }

    /** In-app deep link of the onboarding step to resume, or {@code null}. */
    @Nullable
    public String getResumeDeepLink() {
        return resumeDeepLink;
    }

    @Override
    public boolean equals(Object o) {
        if (this == o) {
            return true;
        }
        if (!(o instanceof StartDestination)) {
            return false;
        }
        StartDestination other = (StartDestination) o;
        return graph == other.graph && welcomeBeneath == other.welcomeBeneath
                && Objects.equals(resumeDeepLink, other.resumeDeepLink);
    }

    @Override
    public int hashCode() {
        return Objects.hash(graph, resumeDeepLink, welcomeBeneath);
    }

    @Override
    public String toString() {
        return "StartDestination{" + graph + ", resume=" + resumeDeepLink
                + (welcomeBeneath ? ", welcome beneath" : "") + '}';
    }
}
