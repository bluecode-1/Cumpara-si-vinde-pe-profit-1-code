import 'package:freezed_annotation/freezed_annotation.dart';

part 'auth_tokens.freezed.dart';

/// The token pair that makes up a session.
@freezed
abstract class AuthTokens with _$AuthTokens {
  const factory AuthTokens({
    required String accessToken,
    required String refreshToken,

    /// When the access token stops being valid (UTC), derived from
    /// `expiresInSeconds` at the moment the pair was received. `null` when
    /// unknown (a pair stored by an older build).
    DateTime? accessTokenExpiresAt,
  }) = _AuthTokens;

  /// Builds a pair from a `TokenPair` response received at [receivedAt].
  factory AuthTokens.received({
    required String accessToken,
    required String refreshToken,
    required int expiresInSeconds,
    required DateTime receivedAt,
  }) => AuthTokens(
    accessToken: accessToken,
    refreshToken: refreshToken,
    accessTokenExpiresAt: receivedAt.toUtc().add(
      Duration(seconds: expiresInSeconds),
    ),
  );

  const AuthTokens._();

  /// Whether the access token expires within [margin] of [now] (or already
  /// has). `false` when the expiry is unknown.
  bool expiresWithin(Duration margin, DateTime now) {
    final DateTime? expiresAt = accessTokenExpiresAt;
    return expiresAt != null && !expiresAt.isAfter(now.add(margin));
  }

  // Tokens must never end up in logs or crash reports.
  @override
  String toString() => 'AuthTokens(<redacted>)';
}
