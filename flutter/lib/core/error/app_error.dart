/// Stable error codes the client reacts to. Server codes come from the `code`
/// member of `application/problem+json`; the last four are client-side.
abstract final class AppErrorCode {
  static const String otpInvalid = 'OTP_INVALID';
  static const String rateLimited = 'RATE_LIMITED';
  static const String validationFailed = 'VALIDATION_FAILED';
  static const String unauthorized = 'UNAUTHORIZED';
  static const String refreshTokenInvalid = 'REFRESH_TOKEN_INVALID';

  /// No connectivity or a DNS failure: the request never left the device.
  static const String network = 'NETWORK';

  /// The connection was made but took too long (connect, send or receive).
  static const String timeout = 'TIMEOUT';

  /// The session could not be refreshed and has been cleared.
  static const String sessionExpired = 'SESSION_EXPIRED';

  /// Anything that does not carry a recognisable problem document.
  static const String unknown = 'UNKNOWN';
}

/// The single error type surfaced to the domain and presentation layers.
///
/// User-facing text is looked up from the app resources by [code] and
/// [status]; the server-provided `detail` is deliberately not carried along.
final class AppError implements Exception {
  const AppError({
    required this.code,
    this.status,
    this.retryAfterSeconds,
    this.fieldErrors = const <String, List<String>>{},
  });

  const AppError.network()
    : code = AppErrorCode.network,
      status = null,
      retryAfterSeconds = null,
      fieldErrors = const <String, List<String>>{};

  const AppError.timeout()
    : code = AppErrorCode.timeout,
      status = null,
      retryAfterSeconds = null,
      fieldErrors = const <String, List<String>>{};

  const AppError.sessionExpired()
    : code = AppErrorCode.sessionExpired,
      status = 401,
      retryAfterSeconds = null,
      fieldErrors = const <String, List<String>>{};

  const AppError.unknown({this.status})
    : code = AppErrorCode.unknown,
      retryAfterSeconds = null,
      fieldErrors = const <String, List<String>>{};

  /// Wait applied after a rate-limited response that names no delay; the
  /// same value on all three platforms.
  static const int defaultRetryAfterSeconds = 60;

  /// Machine-readable code, e.g. `OTP_INVALID`.
  final String code;

  /// HTTP status, when the error originates from a response.
  final int? status;

  /// How long the server asks the client to wait: the `Retry-After` header
  /// (seconds) or, failing that, `retryAfterSeconds` of the problem body.
  /// Always set for rate-limited errors ([defaultRetryAfterSeconds] when the
  /// response names no delay).
  final int? retryAfterSeconds;

  /// Per-field validation messages (`errors` of the problem body), keyed by
  /// field name. The messages are diagnostics, not display text.
  final Map<String, List<String>> fieldErrors;

  bool get isNetwork => code == AppErrorCode.network;

  bool get isRateLimited => code == AppErrorCode.rateLimited || status == 429;

  /// Seconds to wait before trying again after this error.
  int get retryAfterOrDefault => retryAfterSeconds ?? defaultRetryAfterSeconds;

  /// Whether the server reported a problem with [field].
  bool hasFieldError(String field) => fieldErrors.containsKey(field);

  /// [fieldErrors] does not take part in equality: two errors with the same
  /// code, status and delay are the same error to the UI.
  @override
  bool operator ==(Object other) =>
      other is AppError &&
      other.code == code &&
      other.status == status &&
      other.retryAfterSeconds == retryAfterSeconds;

  @override
  int get hashCode => Object.hash(code, status, retryAfterSeconds);

  // Field error messages may quote user input, so only the field names are
  // printed.
  @override
  String toString() =>
      'AppError(code: $code, status: $status'
      '${retryAfterSeconds == null ? '' : ', retryAfterSeconds: $retryAfterSeconds'}'
      '${fieldErrors.isEmpty ? '' : ', fields: ${fieldErrors.keys.join(',')}'})';
}
