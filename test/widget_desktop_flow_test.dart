import 'package:campus_parking_desktop/app/app.dart';
import 'package:campus_parking_desktop/app/providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
      'SENTRY Desktop End-to-End Flow: Login -> Overview -> Live Gate Cosine Similarity & Confirm Passage -> Access Logs U007 V007/V008',
      (WidgetTester tester) async {
    // Configure widescreen 1920x1080 Windows Command Center surface
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          devModeUnlockedProvider.overrideWith((ref) => true),
        ],
        child: const SentryDesktopApp(),
      ),
    );
    await tester.pump();

    // 1. Verify SENTRY Login Screen renders
    expect(find.text('Operator sign-in'), findsOneWidget);

    // Sign in as Administrator so Overview, Live Gates & Access Logs are visible.
    await tester.tap(find.byKey(const Key('persona_admin_chip')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('login_submit_button')));
    await tester.pump();

    // 2. Verify Overview Command Dashboard renders with concise Confirmed inside KPI label
    expect(find.text('Parking availability'), findsOneWidget);

    // 3. Navigate to Monitoring -> Live Gates (default subtab 0)
    await tester.tap(find.byKey(const Key('nav_tab_monitoring')));
    await tester.pump();

    // Verify face_similarity_score is displayed strictly as cosine similarity, never as %
    final details = find.text('Vehicle verification details');
    await tester.ensureVisible(details);
    await tester.tap(details);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    final cosineFinder = find.byKey(const Key('face_cosine_similarity_value'));
    expect(cosineFinder, findsOneWidget);
    final cosineText = tester.widget<Text>(cosineFinder).data ?? '';
    expect(cosineText, contains('cosine similarity'));
    expect(cosineText.contains('%'), isFalse);

    // Verify Confirm Vehicle Crossed Gate button is present for allowed attempt
    expect(
      find.byKey(const Key('confirm_vehicle_crossed_button')),
      findsOneWidget,
    );

    // 4. Switch to Entries & Exits (Access Logs, subtab 2) and verify U007's V007 and V008 are separate cards
    await tester.tap(find.byKey(const Key('monitoring_subtab_2')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    await tester.tap(find.byKey(const Key('access_logs_subtab_2')));
    await tester.pump();

    expect(find.byKey(const Key('vehicle_card_V007')), findsOneWidget);
    expect(find.byKey(const Key('vehicle_card_V008')), findsOneWidget);
  });
}
