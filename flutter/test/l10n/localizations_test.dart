import 'package:flutter_test/flutter_test.dart';
import 'package:profitnet/features/onboarding/domain/onboarding_models.dart';
import 'package:profitnet/features/onboarding/presentation/consents_screen.dart';
import 'package:profitnet/l10n/app_localizations.dart';
import 'package:profitnet/l10n/app_localizations_en.dart';
import 'package:profitnet/l10n/app_localizations_ro.dart';

/// F-13: plural forms and labels that used to be missing.
void main() {
  test('the resend countdown uses the Romanian plural forms', () {
    final AppLocalizations ro = AppLocalizationsRo();
    expect(ro.codeResendIn(1), 'Poți retrimite codul într-o secundă');
    // "few": 2-19 (and 0, 101-119...).
    expect(ro.codeResendIn(2), 'Poți retrimite codul în 2 secunde');
    expect(ro.codeResendIn(19), 'Poți retrimite codul în 19 secunde');
    // "other": 20 and more, with "de".
    expect(ro.codeResendIn(20), 'Poți retrimite codul în 20 de secunde');
    expect(ro.codeResendIn(60), 'Poți retrimite codul în 60 de secunde');
  });

  test('the resend countdown uses the English plural forms', () {
    final AppLocalizations en = AppLocalizationsEn();
    expect(en.codeResendIn(1), 'You can resend the code in 1 second');
    expect(en.codeResendIn(30), 'You can resend the code in 30 seconds');
  });

  test('every consent purpose has a label in every language', () {
    for (final AppLocalizations l10n in <AppLocalizations>[
      AppLocalizationsRo(),
      AppLocalizationsEn(),
    ]) {
      for (final ConsentPurpose purpose in ConsentPurpose.values) {
        expect(
          ConsentsScreen.labelOf(l10n, purpose),
          isNotEmpty,
          reason: '${l10n.localeName} $purpose',
        );
      }
    }
  });
}
