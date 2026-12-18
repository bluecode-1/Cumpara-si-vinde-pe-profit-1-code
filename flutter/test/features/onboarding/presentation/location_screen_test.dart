import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:profitnet/core/location/location_service.dart';
import 'package:profitnet/core/model/geo_point.dart';
import 'package:profitnet/features/onboarding/domain/onboarding_models.dart';
import 'package:profitnet/features/onboarding/domain/onboarding_step.dart';
import 'package:profitnet/features/onboarding/presentation/location_screen.dart';

import '../../../support/controller_harness.dart';
import '../../../support/test_app.dart';

/// F-10: the progress indicator appears on the button that was pressed, and
/// both buttons are disabled while a request runs.
void main() {
  late Harness harness;

  setUpAll(() {
    registerFallbackValue(const GeoPoint(lat: 0, lng: 0));
    registerFallbackValue(const <ConsentDecision>[]);
  });

  setUp(() {
    harness = Harness(
      location: const LocationFound(GeoPoint(lat: 44.43, lng: 26.1)),
    );
  });

  Finder inside(Type button) => find.descendant(
    of: find.byType(button),
    matching: find.byType(CircularProgressIndicator),
  );

  testWidgets('"Use my location" shows the indicator on itself only', (
    WidgetTester tester,
  ) async {
    // Created inside the test's zone, so that pumping delivers its result.
    final Completer<void> saving = Completer<void>();
    when(() => harness.repository.saveConsents(any()))
        .thenAnswer((_) => saving.future);
    await harness.signInAt(OnboardingStep.location);
    await pumpScreen(
      tester,
      const LocationScreen(),
      container: harness.container,
      surfaceSize: const Size(400, 900),
    );
    expect(find.byType(CircularProgressIndicator), findsNothing);

    await tester.tap(find.text(ro.locationUseMine));
    await tester.pump();

    expect(inside(FilledButton), findsOneWidget);
    expect(inside(OutlinedButton), findsNothing);
    expect(
      tester.widget<OutlinedButton>(find.byType(OutlinedButton)).onPressed,
      isNull,
    );

    // Lets the pending request fail so the test ends cleanly.
    saving.completeError(StateError('stop'));
    await tester.pump();
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });
}
