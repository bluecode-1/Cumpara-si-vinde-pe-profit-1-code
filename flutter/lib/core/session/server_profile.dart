/// What the server knows about the signed-in user that matters for start-up
/// routing (`GET /me`).
final class ServerProfile {
  const ServerProfile({
    required this.displayName,
    required this.onboardingCompleted,
  });

  final String displayName;
  final bool onboardingCompleted;
}

/// Loads the [ServerProfile] of the current session. Throws on any failure.
typedef ServerProfileFetcher = Future<ServerProfile> Function();
