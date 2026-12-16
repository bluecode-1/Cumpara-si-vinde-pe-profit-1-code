import 'package:flutter/widgets.dart';
import 'package:profitnet/l10n/app_localizations.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'app_language.g.dart';

/// Returns the language code the app is currently shown in.
typedef LanguageResolver = String Function();

/// Which of the supported languages the app uses: the first device language
/// that is supported, Romanian otherwise.
abstract final class AppLanguage {
  static const Locale fallback = Locale('ro');

  static Locale resolve(List<Locale>? preferred, Iterable<Locale> supported) {
    for (final Locale locale in preferred ?? const <Locale>[]) {
      for (final Locale candidate in supported) {
        if (candidate.languageCode == locale.languageCode) {
          return candidate;
        }
      }
    }
    return fallback;
  }

  /// The language code (`ro` or `en`) for the device's current settings;
  /// the same choice `MaterialApp` makes through [resolve].
  static String current() => resolve(
    WidgetsBinding.instance.platformDispatcher.locales,
    AppLocalizations.supportedLocales,
  ).languageCode;
}

/// Evaluated for every request (`Accept-Language`), so a language change in
/// the system settings is picked up without a restart.
@Riverpod(keepAlive: true)
LanguageResolver appLanguage(Ref ref) => AppLanguage.current;
