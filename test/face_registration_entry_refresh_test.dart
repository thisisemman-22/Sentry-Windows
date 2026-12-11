import 'package:campus_parking_desktop/app/providers.dart';
import 'package:campus_parking_desktop/core/config/app_config.dart';
import 'package:campus_parking_desktop/core/network/api_client.dart';
import 'package:campus_parking_desktop/core/network/api_envelope.dart';
import 'package:campus_parking_desktop/core/network/secure_session_store.dart';
import 'package:campus_parking_desktop/core/theme/sentry_theme.dart';
import 'package:campus_parking_desktop/features/face_registration/data/face_registration_api.dart';
import 'package:campus_parking_desktop/features/face_registration/data/face_registration_config.dart';
import 'package:campus_parking_desktop/features/face_registration/data/face_registration_models.dart';
import 'package:campus_parking_desktop/features/face_registration/presentation/face_registration_screen.dart';
import 'package:campus_parking_desktop/features/face_registration/state/face_registration_controller.dart';
import 'package:campus_parking_desktop/features/users/data/admin_users_repository.dart';
import 'package:campus_parking_desktop/features/users/presentation/live_face_enrollment.dart';
import 'package:campus_parking_desktop/shared/models/contract_1_1_0_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

const _user = AdminUserDto(
  userId: 'u1',
  universityId: '21-00001',
  fullName: 'Test Holder',
  role: 'student',
  displayCode: 'U001',
);

/// Backend fake: enrollment is "not enrolled" until the Face Service has
/// completed it (flip [completedByFaceService]).
class _FakeUsersRepo extends AdminUsersRepository {
  _FakeUsersRepo()
      : super(
          apiClient: ApiClient(
            config: AppConfig.fromEnvironment(),
            sessionStore: InMemorySessionStore(),
          ),
        );

  int statusReads = 0;
  bool completedByFaceService = false;

  @override
  Future<ApiEnvelope<AdminUsersListDto>> listUsers({
    String? role,
    String? status,
    String? q,
    int? limit,
    int? offset,
  }) async =>
      ApiEnvelope.success(const AdminUsersListDto(
          total: 1, limit: 50, offset: 0, users: [_user]));

  @override
  Future<ApiEnvelope<AdminUserFaceSummaryDto>> getUserFace(
      String userId) async {
    statusReads++;
    return ApiEnvelope.success(AdminUserFaceSummaryDto(
      userId: userId,
      role: 'student',
      roleAllowed: true,
      status: completedByFaceService ? 'enrolled' : 'not_enrolled',
      inProgress: false,
    ));
  }

  @override
  Future<ApiEnvelope<AdminFaceEnrollmentDto>> startUserFaceEnrollment({
    required String userId,
    AdminFaceStartRequest request = const AdminFaceStartRequest(),
  }) async =>
      ApiEnvelope.success(const AdminFaceEnrollmentDto(
        enrollmentId: 'enr-1',
        state: 'started',
        consentReference: 'consent-1',
      ));
}

class _HealthyFaceApi extends FaceRegistrationApi {
  _HealthyFaceApi()
      : super(
            config: const FaceRegistrationConfig(
                baseUrl: 'http://fake:8767', apiKey: 'k'));

  @override
  Future<FaceApiResult<FaceHealthData>> health() async =>
      FaceApiResult.success(const FaceHealthData());
}

void main() {
  testWidgets(
      'returning from live registration refreshes the enrollment card '
      '(no stale Cancel/Complete)', (tester) async {
    tester.view.physicalSize = const Size(1600, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    // Futures resolve after the frame that started them; pump a few frames.
    // (pumpAndSettle would spin on indeterminate progress indicators.)
    Future<void> settle() async {
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    final repo = _FakeUsersRepo();
    await tester.pumpWidget(ProviderScope(
      overrides: [
        adminUsersRepositoryProvider.overrideWithValue(repo),
        faceRegistrationConfigProvider.overrideWithValue(
            const FaceRegistrationConfig(
                baseUrl: 'http://fake:8767', apiKey: 'k')),
        faceRegistrationApiProvider.overrideWith((ref) => _HealthyFaceApi()),
      ],
      child: MaterialApp(
        theme: SentryTheme.light(),
        home: const Scaffold(
          body: SingleChildScrollView(child: LiveFaceEnrollment()),
        ),
      ),
    ));
    await settle();

    // Select the account and start a Backend enrollment from the card.
    await tester.tap(find.text('Test Holder'));
    await settle();
    await tester.tap(find.byType(CheckboxListTile));
    await settle();
    await tester.tap(find.widgetWithText(FilledButton, 'Start'));
    await settle();

    final openButton = find.byKey(const Key('open_live_face_registration'));
    expect(openButton, findsOneWidget);
    expect(find.widgetWithText(OutlinedButton, 'Cancel'), findsOneWidget);
    final readsBeforeOpen = repo.statusReads;

    // Open the live registration screen; it receives the Backend values.
    await tester.tap(openButton);
    await settle();
    expect(find.byType(FaceRegistrationScreen), findsOneWidget);
    expect(find.text('enr-1'), findsOneWidget);
    expect(find.text('consent-1'), findsOneWidget);

    // Meanwhile the Face Service completes the enrollment on the Backend.
    repo.completedByFaceService = true;

    // Let camera enumeration time out (no plugin in tests), then close.
    await tester.pump(const Duration(seconds: 4));
    await tester.tap(find.byKey(const Key('face_reg_close')));
    await settle();

    expect(find.byType(FaceRegistrationScreen), findsNothing);
    expect(repo.statusReads, greaterThan(readsBeforeOpen),
        reason: 'status must be re-read after the route returns');
    expect(openButton, findsNothing);
    expect(find.widgetWithText(OutlinedButton, 'Cancel'), findsNothing);
    expect(find.widgetWithText(FilledButton, 'Complete'), findsNothing);
    expect(find.text('enrolled'), findsOneWidget);
  });
}
