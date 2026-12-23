import 'dart:async';

import 'package:clock/clock.dart';
import 'package:profitnet/core/database/drift_pending_phone_store.dart';
import 'package:profitnet/core/database/drift_session_progress_store.dart';
import 'package:profitnet/core/diagnostics/app_logger.dart';
import 'package:profitnet/core/security/auth_tokens.dart';
import 'package:profitnet/core/security/session_tokens.dart';
import 'package:profitnet/core/session/onboarding_step_key.dart';
import 'package:profitnet/core/session/pending_phone_store.dart';
import 'package:profitnet/core/session/resume_phone.dart';
import 'package:profitnet/core/session/server_profile.dart';
import 'package:profitnet/core/session/session_progress_store.dart';
import 'package:profitnet/core/session/session_state.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'session_controller.g.dart';

/// Owns the session state: whether somebody is signed in (tokens, through
/// [SessionTokens]) plus the locally persisted onboarding progress. Every
/// change is written through before the state is published, so a process
/// death never loses a completed step.
@Riverpod(keepAlive: true)
class SessionController extends _$SessionController {
  /// How long start-up waits for `GET /me` before using the local step.
  static const Duration reconciliationTimeout = Duration(seconds: 5);

  /// How long a phone number entered without completing sign-in is kept.
  static const Duration savedPhoneLifetime = Duration(hours: 24);

  @override
  SessionState build() => const SessionState.signedOut();

  SessionTokens get _tokens => ref.read(sessionTokensProvider);

  SessionProgressStore get _progress => ref.read(sessionProgressStoreProvider);

  PendingPhoneStore get _pendingPhone => ref.read(pendingPhoneStoreProvider);

  AppLogger get _logger => ref.read(appLoggerProvider);

  /// Loads the persisted session. Called once before the first frame and
  /// **never throws**: whatever goes wrong with the secure storage, the
  /// database or the network, the app still starts (signed out in the
  /// worst case).
  ///
  ///  * Without a session, a phone number saved no more than 24 hours ago
  ///    is offered through [resumePhoneProvider]; an older one is deleted.
  ///  * With a session whose local step is not "completed" (or is missing,
  ///    e.g. the app died between saving the tokens and saving the
  ///    progress), the server is asked through [fetchServerProfile]
  ///    (spec 7.5): if it says onboarding is done, that is recorded and Home
  ///    opens. On any failure, or without a fetcher, the local step is
  ///    used ([onboardingNotStarted], i.e. the first step, if there is none).
  Future<void> restore({ServerProfileFetcher? fetchServerProfile}) async {
    try {
      final AuthTokens? tokens = await _tokens.read();
      if (tokens == null) {
        // Also drops progress left behind without a session.
        await signOut();
        ref.read(resumePhoneProvider.notifier).set(await _readSavedPhone());
        return;
      }
      // The code was verified; a leftover number has no purpose any more.
      await _forgetPhone();
      final SessionProgress progress =
          await _readProgress() ??
          const SessionProgress(
            displayName: '',
            pendingStep: onboardingNotStarted,
          );
      state = SessionState.signedIn(
        displayName: progress.displayName,
        pendingStep: progress.pendingStep,
      );
      if (progress.pendingStep != null && fetchServerProfile != null) {
        await _reconcile(fetchServerProfile);
      }
    } on Object catch (error, stackTrace) {
      // Unreadable secure storage: start from a clean slate.
      _logger.error(
        'session_restore_failed',
        error: error,
        stackTrace: stackTrace,
      );
      await signOut();
    }
  }

  /// Remembers [phone] (E.164) for at most 24 hours, so that an app closed
  /// before the code was entered reopens on the Phone step. Never throws:
  /// failing to remember is not worth interrupting the sign-in.
  Future<void> rememberPhone(String phone) async {
    try {
      await _pendingPhone.save(phone, clock.now());
    } on Object catch (error, stackTrace) {
      _logger.error(
        'pending_phone_save_failed',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  /// Starts a session right after the phone number has been verified, and
  /// deletes the locally saved phone number.
  Future<void> signIn({
    required AuthTokens tokens,
    required String displayName,
    required bool onboardingCompleted,
  }) async {
    await _tokens.save(tokens);
    await _forgetPhone();
    await _publish(
      SessionProgress(
        displayName: displayName,
        pendingStep: onboardingCompleted ? null : onboardingNotStarted,
      ),
    );
  }

  /// Records that the flow moved on to [step] (a key defined by the
  /// onboarding feature).
  Future<void> advanceTo(OnboardingStepKey step, {String? displayName}) =>
      _update(pendingStep: step, displayName: displayName);

  Future<void> completeOnboarding({String? displayName}) =>
      _update(pendingStep: null, displayName: displayName);

  /// Clears the local session. Also invoked when the refresh token is
  /// rejected; the router then redirects to Welcome.
  ///
  /// Never throws, and the state always ends up signed out: a storage that
  /// cannot be wiped is logged, not allowed to keep the user "signed in".
  /// The tokens are invalidated in memory first (see [SessionTokens.clear]),
  /// so a refresh in flight cannot restore them.
  Future<void> signOut() async {
    try {
      await _tokens.clear();
    } on Object catch (error, stackTrace) {
      _logger.error(
        'secure_storage_clear_failed',
        error: error,
        stackTrace: stackTrace,
      );
    }
    try {
      await _progress.clear();
    } on Object catch (error, stackTrace) {
      _logger.error(
        'progress_clear_failed',
        error: error,
        stackTrace: stackTrace,
      );
    }
    state = const SessionState.signedOut();
  }

  /// The saved phone number if it is recent enough; an expired one is
  /// deleted. `null` on any storage failure.
  Future<String?> _readSavedPhone() async {
    try {
      final SavedPhone? saved = await _pendingPhone.read();
      if (saved == null) {
        return null;
      }
      final Duration age = clock.now().difference(saved.savedAt);
      if (age.isNegative || age > savedPhoneLifetime) {
        await _pendingPhone.clear();
        return null;
      }
      return saved.phone;
    } on Object catch (error, stackTrace) {
      _logger.error(
        'pending_phone_read_failed',
        error: error,
        stackTrace: stackTrace,
      );
      return null;
    }
  }

  Future<void> _forgetPhone() async {
    ref.read(resumePhoneProvider.notifier).set(null);
    try {
      await _pendingPhone.clear();
    } on Object catch (error, stackTrace) {
      _logger.error(
        'pending_phone_clear_failed',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  /// A database that cannot be read must not cost the user the session:
  /// the progress is then treated as missing and re-derived.
  Future<SessionProgress?> _readProgress() async {
    try {
      return await _progress.read();
    } on Object catch (error, stackTrace) {
      _logger.error(
        'progress_read_failed',
        error: error,
        stackTrace: stackTrace,
      );
      return null;
    }
  }

  Future<void> _reconcile(ServerProfileFetcher fetchServerProfile) async {
    try {
      final ServerProfile profile = await fetchServerProfile().timeout(
        reconciliationTimeout,
      );
      // The session may have ended meanwhile (refresh token rejected).
      if (!profile.onboardingCompleted || state is! SignedIn) {
        return;
      }
      await completeOnboarding(displayName: profile.displayName);
      _logger.info('session_reconciled', operation: 'GET /me');
    } on Object catch (error) {
      // Offline, slow, 5xx, storage...: the local step stands.
      _logger.warning(
        'session_reconciliation_failed',
        operation: 'GET /me',
        error: error,
      );
    }
  }

  Future<void> _update({
    required OnboardingStepKey? pendingStep,
    String? displayName,
  }) async {
    final SessionState current = state;
    if (current is! SignedIn) {
      return;
    }
    await _publish(
      SessionProgress(
        displayName: displayName ?? current.displayName,
        pendingStep: pendingStep,
      ),
    );
  }

  Future<void> _publish(SessionProgress progress) async {
    await _progress.write(progress);
    state = SessionState.signedIn(
      displayName: progress.displayName,
      pendingStep: progress.pendingStep,
    );
  }
}
