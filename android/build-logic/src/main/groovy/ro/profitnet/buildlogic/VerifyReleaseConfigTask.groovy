package ro.profitnet.buildlogic

import org.gradle.api.DefaultTask
import org.gradle.api.GradleException
import org.gradle.api.provider.Property
import org.gradle.api.tasks.Input
import org.gradle.api.tasks.TaskAction
import org.gradle.work.DisableCachingByDefault

/**
 * Stops a release artifact from being built with the placeholder API host or without
 * certificate pins (docs/06-flux-onboarding.md, section 7.9).
 *
 * <p>{@code -Pprofitnet.allowUnpinnedRelease=true} turns the failure into a warning. It exists
 * only so that CI can check that the release variant compiles and shrinks; an artifact built
 * that way must never be distributed.
 */
@DisableCachingByDefault(because = 'A check without outputs')
abstract class VerifyReleaseConfigTask extends DefaultTask {

    @Input
    abstract Property<String> getApiBaseUrl()

    @Input
    abstract Property<String> getCertificatePins()

    @Input
    abstract Property<Boolean> getAllowUnpinnedRelease()

    @TaskAction
    void verify() {
        List<String> problems =
                BuildSettings.releaseProblems(apiBaseUrl.get(), certificatePins.get())
        if (problems.isEmpty()) {
            return
        }
        String summary = 'ProfitNet release configuration is not fit for distribution:\n' +
                problems.collect { "  - ${it}" }.join('\n')
        if (allowUnpinnedRelease.get()) {
            logger.warn("WARNING: ${summary}\n" +
                    'Continuing because profitnet.allowUnpinnedRelease=true. ' +
                    'Do NOT distribute this build.')
            return
        }
        throw new GradleException("${summary}\n" +
                'To only verify that the release variant builds (CI), pass ' +
                '-Pprofitnet.allowUnpinnedRelease=true.')
    }
}
