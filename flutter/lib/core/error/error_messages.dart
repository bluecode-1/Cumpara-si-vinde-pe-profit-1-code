import 'package:profitnet/core/error/app_error.dart';
import 'package:profitnet/l10n/app_localizations.dart';

/// Resolves the text shown for an [AppError] (spec 7.8). The text always
/// comes from the app resources, never from the server.
///
/// Known codes are looked at first, then the HTTP status.
String messageForError(AppLocalizations l10n, AppError error) {
  switch (error.code) {
    case AppErrorCode.otpInvalid:
      return l10n.errorOtpInvalid;
    case AppErrorCode.rateLimited:
      return l10n.errorRateLimited;
    case AppErrorCode.validationFailed:
      return l10n.errorValidation;
    case AppErrorCode.unauthorized ||
        AppErrorCode.refreshTokenInvalid ||
        AppErrorCode.sessionExpired:
      return l10n.errorSessionExpired;
    case AppErrorCode.timeout:
      return l10n.errorTimeout;
    case AppErrorCode.network:
      return l10n.errorNetwork;
  }
  final int? status = error.status;
  return switch (status) {
    429 => l10n.errorRateLimited,
    400 || 422 => l10n.errorValidation,
    401 => l10n.errorSessionExpired,
    final int s when s >= 500 => l10n.errorServer,
    _ => l10n.errorGeneric,
  };
}
