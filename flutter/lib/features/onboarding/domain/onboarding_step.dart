import 'package:profitnet/core/session/onboarding_step_key.dart';

/// The onboarding steps that follow phone verification, in order. The
/// session (in `core`) persists the [key] of the current one, so the flow
/// resumes after the app is killed.
enum OnboardingStep {
  consents('consents'),
  name('name'),
  location('location'),
  interests('interests');

  const OnboardingStep(this.key);

  /// Persisted in the local database: never change an existing key.
  final OnboardingStepKey key;

  /// The step [key] stands for. [onboardingNotStarted], and any key this
  /// version does not know (e.g. written by a newer one), start at the
  /// first step.
  static OnboardingStep fromKey(OnboardingStepKey key) {
    for (final OnboardingStep step in values) {
      if (step.key == key) {
        return step;
      }
    }
    return values.first;
  }
}
