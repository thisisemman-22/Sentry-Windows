import 'package:campus_parking_desktop/core/theme/sentry_theme.dart';
import 'package:campus_parking_desktop/features/face_registration/data/face_registration_api.dart';
import 'package:campus_parking_desktop/features/face_registration/data/face_registration_config.dart';
import 'package:campus_parking_desktop/features/face_registration/data/face_registration_models.dart';
import 'package:campus_parking_desktop/features/face_registration/presentation/face_registration_screen.dart';
import 'package:campus_parking_desktop/features/face_registration/state/face_registration_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _HealthyApi extends FaceRegistrationApi {
  _HealthyApi()
      : super(
            config: const FaceRegistrationConfig(
                baseUrl: 'http://fake:8767', apiKey: 'k'));

  @override
  Future<FaceApiResult<FaceHealthData>> health() async =>
      FaceApiResult.success(const FaceHealthData());
}

Widget _host(FaceRegistrationConfig config) => ProviderScope(
      overrides: [
        faceRegistrationConfigProvider.overrideWithValue(config),
        faceRegistrationApiProvider.overrideWith((ref) => _HealthyApi()),
      ],
      child: MaterialApp(
        theme: SentryTheme.light(),
        home: const FaceRegistrationScreen(
          enrollmentId: 'enr-1',
          consentRef: 'consent-1',
          userCode: 'U001',
          operatorRef: 'ict-admin-01',
        ),
      ),
    );

void main() {
  testWidgets('opens on Step 1 with prefilled inputs; no camera disables Start',
      (tester) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(_host(const FaceRegistrationConfig(
        baseUrl: 'http://fake:8767', apiKey: 'k')));
    await tester.pump();
    // Camera enumeration has no plugin in tests; let its 3 s timeout elapse.
    await tester.pump(const Duration(seconds: 4));

    expect(find.text('Live face registration'), findsOneWidget);
    expect(find.text('Face Service: ready'), findsOneWidget);
    expect(find.text('U001'), findsOneWidget);
    expect(find.text('enr-1'), findsOneWidget);
    // No camera plugin in the test host -> "No camera available".
    expect(find.text('No camera available'), findsWidgets);
    final start = tester.widget<ButtonStyleButton>(
        find.byKey(const Key('face_reg_start')));
    expect(start.onPressed, isNull);
    expect(find.text('Technical Details'), findsOneWidget);
    // Synthetic / IP-camera modes must not exist.
    expect(find.textContaining('Synthetic'), findsNothing);
    expect(find.textContaining('IP Camera'), findsNothing);
  });

  testWidgets('missing configuration is reported, never silently ignored',
      (tester) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
        _host(const FaceRegistrationConfig(baseUrl: '', apiKey: '')));
    await tester.pump();

    expect(find.text('Face Service not configured'), findsOneWidget);
    expect(find.text('Face Service: not configured'), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
  });
}
