/// Identifies the onboarding step a signed-in user has to resume at.
///
/// The steps and their order belong to the onboarding feature
/// (`features/onboarding/domain/onboarding_step.dart`); core only stores the
/// key and hands it back (F-16), so adding or reordering a step never
/// touches core. Keys are persisted: never rename one.
typedef OnboardingStepKey = String;

/// Onboarding is not completed and no step has been recorded yet (just
/// signed in, or the progress was lost). The onboarding feature resumes
/// such a session at its first step, as it does for any key it does not
/// know.
const OnboardingStepKey onboardingNotStarted = 'start';
