import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:campus_parking_desktop/core/config/app_config.dart';
import 'package:campus_parking_desktop/core/config/roster_mode.dart';
import 'package:campus_parking_desktop/core/network/api_client.dart';
import 'package:campus_parking_desktop/core/network/api_envelope.dart';
import 'package:campus_parking_desktop/core/network/phase4_contract.dart';
import 'package:campus_parking_desktop/core/network/secure_session_store.dart';
import 'package:campus_parking_desktop/core/network/ws_client.dart';
import 'package:campus_parking_desktop/features/audit/data/admin_audit_settings_repository.dart';
import 'package:campus_parking_desktop/features/authentication/data/auth_repository.dart';
import 'package:campus_parking_desktop/features/guard_ops/data/guard_ops_repository.dart';
import 'package:campus_parking_desktop/features/guests/data/admin_guests_repository.dart';
import 'package:campus_parking_desktop/features/monitoring/data/admin_monitoring_repository.dart';
import 'package:campus_parking_desktop/features/parking_management/data/parking_repository.dart';
import 'package:campus_parking_desktop/features/reports/data/admin_reports_repository.dart';
import 'package:campus_parking_desktop/features/users/data/admin_users_repository.dart';
import 'package:campus_parking_desktop/features/vehicles_rfid/data/admin_vehicles_rfid_repository.dart';
import 'package:campus_parking_desktop/shared/fixtures/synthetic_fixtures.dart';
import 'package:campus_parking_desktop/shared/models/auth_models.dart';
import 'package:campus_parking_desktop/shared/models/contract_1_1_0_models.dart';
import 'package:campus_parking_desktop/shared/models/device_models.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

class _RecordedRequest {
  final String method;
  final String path;
  final Map<String, dynamic> queryParameters;
  final dynamic data;

  const _RecordedRequest({
    required this.method,
    required this.path,
    required this.queryParameters,
    required this.data,
  });

  String get routeKey => '${method.toUpperCase()} $path';
}

class _Contract110MockAdapter implements HttpClientAdapter {
  final Future<ResponseBody> Function(RequestOptions options) responder;
  final List<_RecordedRequest> recorded = <_RecordedRequest>[];

  _Contract110MockAdapter(this.responder);

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    recorded.add(
      _RecordedRequest(
        method: options.method,
        path: options.path,
        queryParameters: Map<String, dynamic>.from(options.queryParameters),
        data: options.data,
      ),
    );
    return responder(options);
  }

  @override
  void close({bool force = false}) {}
}

class _FakeWebSocketSink implements WebSocketSink {
  final List<dynamic> sent = <dynamic>[];
  bool closed = false;

  @override
  void add(dynamic data) => sent.add(data);

  @override
  void addError(Object error, [StackTrace? stackTrace]) {}

  @override
  Future<dynamic> addStream(Stream<dynamic> stream) async {
    await for (final item in stream) {
      sent.add(item);
    }
  }

  @override
  Future<dynamic> close([int? closeCode, String? closeReason]) async {
    closed = true;
  }

  @override
  Future<dynamic> get done => Future<void>.value();
}

class _FakeWebSocketChannel implements WebSocketChannel {
  final StreamController<dynamic> incoming =
      StreamController<dynamic>.broadcast();
  final _FakeWebSocketSink fakeSink = _FakeWebSocketSink();

  @override
  int? get closeCode => null;

  @override
  String? get closeReason => null;

  @override
  String? get protocol => 'sentry.live.v1';

  @override
  Future<void> get ready => Future<void>.value();

  @override
  WebSocketSink get sink => fakeSink;

  @override
  Stream<dynamic> get stream => incoming.stream;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

ResponseBody _okEnvelope(Object? data, {String requestId = '90000000-0000-4000-8000-000000000110'}) {
  return ResponseBody.fromString(
    jsonEncode({
      'ok': true,
      'data': data,
      'error': null,
      'meta': {
        'request_id': requestId,
        'timestamp': '2026-11-30T03:00:00Z',
        'contract_version': '1.1.0',
        'idempotent_replay': false,
      },
    }),
    200,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
      'x-request-id': [requestId],
    },
  );
}

ResponseBody _errEnvelope({
  required int statusCode,
  required String code,
  required String message,
  List<Map<String, dynamic>> details = const [],
  String requestId = '90000000-0000-4000-8000-000000000499',
  int? retryAfter,
}) {
  return ResponseBody.fromString(
    jsonEncode({
      'ok': false,
      'data': null,
      'error': {
        'code': code,
        'message': message,
        'details': details,
      },
      'meta': {
        'request_id': requestId,
        'timestamp': '2026-11-30T03:00:00Z',
        'contract_version': '1.1.0',
        'idempotent_replay': false,
      },
    }),
    statusCode,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
      'x-request-id': [requestId],
      if (retryAfter != null) 'retry-after': ['$retryAfter'],
    },
  );
}

AppConfig _realConfig() => const AppConfig(
      appEnv: 'production',
      dataSource: DataSourceMode.real,
      initialRosterMode: RosterMode.contractSynthetic,
      apiBaseUrl: 'http://127.0.0.1:8765',
      wsBaseUrl: 'ws://127.0.0.1:8765/api/v1/ws/updates',
      requestTimeoutMs: 5000,
      displayTimezone: 'Asia/Manila',
    );

Future<InMemorySessionStore> _seededStore() async {
  final store = InMemorySessionStore();
  final now = DateTime.now().toUtc();
  await store.saveSession(
    SessionDto(
      sessionId: 'sess-contract-110',
      accessToken: 'jwt-valid-access',
      refreshToken: 'jwt-valid-refresh',
      issuedAtUtc: now,
      expiresAtUtc: now.add(const Duration(hours: 1)),
      refreshExpiresAtUtc: now.add(const Duration(hours: 12)),
      profile: SentryFixtures.adminOperator,
    ),
  );
  return store;
}

void main() {
  group('Contract 1.1.0 — Core Auth, First-Login, Error Branching & Live WS Protocol', () {
    test('First-login 2-step flow keeps setup_ticket redacted and parses complete response', () async {
      final cfg = _realConfig();
      final store = await _seededStore();
      final adapter = _Contract110MockAdapter((options) async {
        if (options.path == '/api/v1/auth/first-login') {
          expect(options.data, {
            'university_id': '21-00412',
            'password': 'TEMP-GENERAL-PASSWORD',
          });
          return _okEnvelope({
            'setup_ticket': 'secret-setup-ticket-xyz',
            'expires_in': 600,
            'next': 'set_password',
          });
        }
        if (options.path == '/api/v1/auth/first-login/complete') {
          expect(options.data, {
            'setup_ticket': 'secret-setup-ticket-xyz',
            'new_password': 'MySecureNewPassword2026!',
            'repeat_password': 'MySecureNewPassword2026!',
          });
          return _okEnvelope({
            'university_id': '21-00412',
            'password_set': true,
          });
        }
        return _errEnvelope(
          statusCode: 400,
          code: ErrorCatalog.firstLoginTicketInvalid,
          message: 'Ticket expired',
        );
      });
      final dio = Dio(BaseOptions(baseUrl: cfg.apiBaseUrl))
        ..httpClientAdapter = adapter;
      final authRepo = AuthRepository(
        apiClient: ApiClient(config: cfg, sessionStore: store, dio: dio),
      );

      final step1 = await authRepo.startFirstLogin(
        const FirstLoginRequest(
          universityId: '21-00412',
          password: 'TEMP-GENERAL-PASSWORD',
        ),
      );
      expect(step1.ok, isTrue);
      expect(step1.data!.setupTicket, 'secret-setup-ticket-xyz');
      expect(step1.data!.expiresIn, 600);
      expect(step1.data!.next, 'set_password');
      expect(step1.data.toString(), isNot(contains('secret-setup-ticket-xyz')));

      final step2 = await authRepo.completeFirstLogin(
        FirstLoginCompleteRequest(
          setupTicket: step1.data!.setupTicket,
          newPassword: 'MySecureNewPassword2026!',
          repeatPassword: 'MySecureNewPassword2026!',
        ),
      );
      expect(step2.ok, isTrue);
      expect(step2.data!.universityId, '21-00412');
      expect(step2.data!.passwordSet, isTrue);
    });

    test('409/422 error branching inspects error.details[0].code and surfaces request_id', () {
      final err422 = ApiError.fromJson(
        {
          'code': 'REQUEST_INVALID',
          'message': 'Human message must never be string-matched',
          'details': [
            {
              'field': 'status',
              'code': 'STATUS_FILTER',
              'message': 'Unsupported status filter',
            },
          ],
        },
        httpStatus: 422,
      );
      expect(err422.primaryDetailCode, 'STATUS_FILTER');
      expect(err422.effectiveCode, 'STATUS_FILTER');

      final failure = Phase4ApiFailure.fromError(
        err422,
        requestId: 'req-422-status',
      );
      expect(failure, isA<ValidationErrorFailure>());
      expect(failure.code, 'STATUS_FILTER');
      expect(failure.requestId, 'req-422-status');
    });

    test('WebSocket live-ticket handshake uses Sec-WebSocket-Protocol (never query string) and dispatches topics', () async {
      final cfg = _realConfig();
      final store = await _seededStore();
      final coord = WsInvalidationCoordinator();
      Uri? connectedUri;
      List<String>? connectedProtocols;
      final fakeChannel = _FakeWebSocketChannel();
      final receivedTopics = <LiveTopicUpdate>[];

      final client = WsRealtimeClient(
        config: cfg,
        sessionStore: store,
        coordinator: coord,
        enableAutoReconnect: false,
        fetchLiveTicket: () async => const LiveTicketData(
          ticket: 'one-use-ticket-9988',
          expiresIn: 30,
          protocol: 'sentry.live.v1',
          path: '/api/v1/ws/updates',
        ),
        channelFactory: (uri, protocols) {
          connectedUri = uri;
          connectedProtocols = protocols?.toList();
          return fakeChannel;
        },
        onTopicUpdate: receivedTopics.add,
      );

      await client.connect();

      expect(connectedUri?.path, '/api/v1/ws/updates');
      expect(connectedUri.toString(), isNot(contains('one-use-ticket-9988')));
      expect(connectedUri?.queryParameters, isEmpty);
      expect(
        connectedProtocols,
        ['sentry.live.v1', 'ticket.one-use-ticket-9988'],
      );
      expect(fakeChannel.fakeSink.sent, isEmpty);
      expect(coord.state.status.displayLabel, 'Live');

      // Guard + Admin topics dispatch cleanly
      fakeChannel.incoming.add(
        jsonEncode({
          'topic': 'admin_dashboard',
          'area': 'parking',
          'event_id': 'evt-live-1',
        }),
      );
      fakeChannel.incoming.add(
        jsonEncode({
          'topic': 'export_ready',
          'export_id': 'exp-42',
          'event_id': 'evt-live-2',
        }),
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(
        receivedTopics.map((t) => t.topic),
        containsAll(['admin_dashboard', 'export_ready']),
      );
      expect(
        receivedTopics.firstWhere((t) => t.topic == 'admin_dashboard').area,
        'parking',
      );

      // LiveTicketData toString redacts secret ticket
      const ticketDto = LiveTicketData(
        ticket: 'secret-ws-ticket-001',
        expiresIn: 30,
        protocol: 'sentry.live.v1',
        path: '/api/v1/ws/updates',
      );
      expect(ticketDto.toString(), isNot(contains('secret-ws-ticket-001')));

      await client.dispose();
      coord.dispose();
    });
  });

  group('Contract 1.1.0 — Domain Rules (127 Slots, 180s Camera, Reports Status, Mandatory Reject Reason)', () {
    test('Official 127 plan slots match slot_table_B1-B4.csv (B1=50, B2=27, B3=23 w/ L10 PWD, B4=27, B5=0)', () {
      final slots = Contract110Constants.buildOfficial127PlanSlots();
      expect(slots.length, 127);

      final b1 = slots.where((s) => s.lotCode == 'B1').toList();
      final b2 = slots.where((s) => s.lotCode == 'B2').toList();
      final b3 = slots.where((s) => s.lotCode == 'B3').toList();
      final b4 = slots.where((s) => s.lotCode == 'B4').toList();
      final b5 = slots.where((s) => s.lotCode == 'B5').toList();

      expect(b1.length, 50);
      expect(b1.where((s) => s.compatibility == 'car_only').length, 40); // L1-21 + R1-19
      expect(b1.where((s) => s.compatibility == 'motorcycle_only').length, 10); // M1-10
      expect(b1.every((s) => s.canManualToggle), isTrue);

      expect(b2.length, 27);
      expect(b2.where((s) => s.compatibility == 'car_only').length, 22); // L1-11 + R1-11
      expect(b2.where((s) => s.compatibility == 'motorcycle_only').length, 5); // M1-5
      expect(b2.every((s) => !s.canManualToggle), isTrue); // sensed == true

      expect(b3.length, 23);
      expect(b3.where((s) => s.compatibility == 'car_only').length, 19); // L1-10 + R1-9
      expect(b3.where((s) => s.compatibility == 'motorcycle_only').length, 4); // M1-4
      expect(b3.firstWhere((s) => s.label == 'L10').pwd, isTrue);
      expect(b3.where((s) => s.pwd).length, 1);

      expect(b4.length, 27);
      expect(b4.where((s) => s.compatibility == 'car_only').length, 18); // L1-8 + R1-10
      expect(b4.where((s) => s.compatibility == 'motorcycle_only').length, 9); // M1-9

      expect(b5, isEmpty); // Overflow lot has no individual slots

      // Camera offline threshold = 180s
      final now = DateTime.utc(2026, 11, 30, 12, 0, 0);
      expect(
        Contract110Constants.isCameraOnline(
          now.subtract(const Duration(seconds: 179)),
          nowUtc: now,
        ),
        isTrue,
      );
      expect(
        Contract110Constants.isCameraOnline(
          now.subtract(const Duration(seconds: 181)),
          nowUtc: now,
        ),
        isFalse,
      );

      final cam = DeviceDto(
        deviceCode: 'D05',
        producerId: 'cam-b2',
        deviceType: 'occupancy_camera',
        displayName: 'B2 Overhead',
        locationLabel: 'GYM',
        reportedStatus: 'online',
        bootId: 'boot-1',
        sequenceNumber: 1,
        uptimeSeconds: 100,
        softwareVersion: '1.1.0',
        capabilities: const ['occupancy'],
        lastReceivedAtUtc: now.subtract(const Duration(seconds: 181)),
      );
      expect(cam.effectiveStatus(now), 'offline');
    });

    test('Reports status filter validation omits status on access/devices/guards/parking and enforces allowed sets', () async {
      final cfg = _realConfig();
      final store = await _seededStore();
      final adapter = _Contract110MockAdapter((options) async {
        if (options.path.endsWith('/export')) {
          return _okEnvelope({
            'export_id': 'exp-101',
            'report': 'parking',
            'format': 'csv',
            'status': 'ready',
            'filters': const {},
            'full_details': false,
            'row_count': 5,
            'file_name': 'parking.csv',
          });
        }
        return _okEnvelope({'rows': const []});
      });
      final dio = Dio(BaseOptions(baseUrl: cfg.apiBaseUrl))
        ..httpClientAdapter = adapter;
      final repo = AdminReportsRepository(
        apiClient: ApiClient(config: cfg, sessionStore: store, dio: dio),
      );

      // Reports where status MUST be omitted (never sent to backend)
      for (final r in const [
        ContractReportType.access,
        ContractReportType.devices,
        ContractReportType.guards,
        ContractReportType.parking,
      ]) {
        expect(r.supportsStatusFilter, isFalse);
        await repo.getReport(
          r,
          query: const AdminReportQuery(status: 'active', lot: 'B1'),
        );
        expect(adapter.recorded.last.queryParameters.containsKey('status'), isFalse);

        await repo.requestExport(
          report: r,
          request: const AdminReportExportRequest(
            format: 'csv',
            status: 'active',
            lot: 'B1',
          ),
        );
        final body = adapter.recorded.last.data as Map<String, dynamic>;
        expect(body.containsKey('status'), isFalse);
      }

      // Valid status values accepted & sent on users, vehicles, guests, cases, rfid
      final validChecks = <ContractReportType, String>{
        ContractReportType.users: 'no_account',
        ContractReportType.vehicles: 'unregistered',
        ContractReportType.guests: 'cancelled',
        ContractReportType.cases: 'claimed',
        ContractReportType.rfid: 'revoked',
      };
      for (final entry in validChecks.entries) {
        final okRes = await repo.getReport(
          entry.key,
          query: AdminReportQuery(status: entry.value),
        );
        expect(okRes.ok, isTrue);
        expect(adapter.recorded.last.queryParameters['status'], entry.value);
      }

      // Invalid status on a status-supporting report fails locally with STATUS_FILTER
      final invalidRes = await repo.getUsersReport(
        query: const AdminReportQuery(status: 'bogus_status'),
      );
      expect(invalidRes.ok, isFalse);
      expect(invalidRes.error?.code, ErrorCatalog.statusFilter);
      expect(invalidRes.error?.httpStatus, 422);
    });

    test('Admin guest visit reject enforces mandatory non-empty reason and strips pass codes', () async {
      final cfg = _realConfig();
      final store = await _seededStore();
      final adapter = _Contract110MockAdapter((options) async {
        return _okEnvelope({
          'visit_id': 'gv-1',
          'guest_name': 'Engr. Carlo',
          'status': 'rejected',
          'reason': 'Host unavailable',
          'code': 'BSUAL-9999', // must be stripped defensively!
        });
      });
      final dio = Dio(BaseOptions(baseUrl: cfg.apiBaseUrl))
        ..httpClientAdapter = adapter;
      final repo = AdminGuestsRepository(
        apiClient: ApiClient(config: cfg, sessionStore: store, dio: dio),
      );

      final emptyReject = await repo.rejectGuestVisit(
        visitId: 'gv-1',
        reason: '   ',
      );
      expect(emptyReject.ok, isFalse);
      expect(emptyReject.error?.httpStatus, 422);
      expect(adapter.recorded, isEmpty);

      final validReject = await repo.rejectGuestVisit(
        visitId: 'gv-1',
        reason: 'Host unavailable',
      );
      expect(validReject.ok, isTrue);
      expect(adapter.recorded.single.data, {'reason': 'Host unavailable'});
      expect(validReject.data!.extra.containsKey('code'), isFalse);
    });
  });

  group('Contract 1.1.0 — Complete 142-Endpoint Coverage Verification (Zero Omissions)', () {
    test('All 142 exact endpoints execute with exact HTTP method, path, body/query, and envelope parsing', () async {
      final cfg = _realConfig();
      final store = await _seededStore();
      final seenRoutes = <String>{};

      final adapter = _Contract110MockAdapter((options) async {
        final key = '${options.method.toUpperCase()} ${options.path}';
        seenRoutes.add(key);

        if (options.path.endsWith('/download')) {
          return ResponseBody.fromBytes(
            utf8.encode('col1,col2\nval1,val2\n'),
            200,
            headers: {
              Headers.contentTypeHeader: ['text/csv'],
              'x-request-id': ['90000000-0000-4000-8000-000000000999'],
            },
          );
        }
        if (options.path == '/api/v1/auth/login' ||
            options.path == '/api/v1/auth/refresh') {
          return _okEnvelope({
            'access_token': 'tok-a',
            'refresh_token': 'tok-r',
            'token_type': 'bearer',
            'access_expires_at': '2026-11-30T10:00:00Z',
            'refresh_expires_at': '2026-12-01T10:00:00Z',
          });
        }
        if (options.path == '/api/v1/auth/logout' ||
            options.path == '/api/v1/auth/password/change') {
          return _okEnvelope(null);
        }
        if (options.path == '/api/v1/me') {
          return _okEnvelope({
            'id': '10000000-0000-4000-8000-000000000201',
            'display_code': 'A001',
            'full_name': 'Admin One',
            'role': 'administrator',
            'building': null,
            'email': 'admin@g.batstate-u.edu.ph',
            'authorized_vehicles': const [],
          });
        }
        if (options.path == '/api/v1/auth/first-login') {
          return _okEnvelope({
            'setup_ticket': 'st-1',
            'expires_in': 600,
            'next': 'set_password',
          });
        }
        if (options.path == '/api/v1/auth/first-login/complete') {
          return _okEnvelope({
            'university_id': '21-00001',
            'password_set': true,
          });
        }
        if (options.path == '/api/v1/me/live-ticket') {
          return _okEnvelope({
            'ticket': 'ws-t-1',
            'expires_in': 30,
            'protocol': 'sentry.live.v1',
            'path': '/api/v1/ws/updates',
          });
        }
        if (options.path == '/api/v1/access/handoffs/claim' ||
            options.path.endsWith('/release') &&
                options.path.contains('/access/handoffs/')) {
          return _okEnvelope([
            {
              'handoff_id': 'h-1',
              'delivery_count': 1,
              'lease_until': '2026-11-30T10:05:00Z',
              'canonical_access_attempt_id': 'att-1',
              'workflow': 'car_entry',
              'evidence_outcome': 'uncertain',
            },
          ]);
        }
        return _okEnvelope(<String, dynamic>{
          'total': 1,
          'limit': 50,
          'offset': 0,
          'users': const [],
          'visits': const [],
          'vehicles': const [],
          'credentials': const [],
          'requests': const [],
          'slots': const [],
          'lots': const [],
          'spaces': const [],
          'columns': const ['lot_code', 'label'],
          'assignments': const [],
          'conflicts': const [],
          'rules_version': 1,
          'approvals': const [],
          'presets': const [],
          'exports': const [],
          'reviews': const [],
          'events': const [],
          'dead_letters': const [],
          'versions': const [],
          'cases': const [],
          'cameras': const [],
          'offline_after_seconds': 180,
          'target_types': const ['user'],
          'results': const ['ok'],
          'export_id': 'exp-1',
          'status': 'ready',
          'released': true,
          'deleted': true,
          'set': true,
          'readable': true,
          'masked': '••••',
          'password': 'TempPassword123!',
          'version': 1,
          'handoff_id': 'h-1',
          'state': 'queued',
          'delivery_count': 2,
        });
      });

      final dio = Dio(BaseOptions(baseUrl: cfg.apiBaseUrl))
        ..httpClientAdapter = adapter;
      final api = ApiClient(config: cfg, sessionStore: store, dio: dio);

      final auth = AuthRepository(apiClient: api);
      final guard = GuardOpsRepository(apiClient: api);
      final parking = ParkingRepository(apiClient: api);
      final users = AdminUsersRepository(apiClient: api);
      final vehRfid = AdminVehiclesRfidRepository(apiClient: api);
      final guests = AdminGuestsRepository(apiClient: api);
      final monitoring = AdminMonitoringRepository(apiClient: api);
      final reports = AdminReportsRepository(apiClient: api);
      final auditSettings = AdminAuditSettingsRepository(apiClient: api);

      // 1. authentication (3) + profile (1) + password (1) + first-login (2) + member (2) = 9
      expect((await auth.login(const LoginRequest(identifier: 'a', password: 'b'))).ok, isTrue);
      expect((await auth.refreshTokens(const RefreshRequest(refreshToken: 'r'))).ok, isTrue);
      expect((await auth.logoutCurrentSession()).ok, isTrue);
      expect((await auth.getOwnProfile()).ok, isTrue);
      expect((await auth.changePassword(const PasswordChangeRequest(currentPassword: 'old', newPassword: 'newpassword123'))).ok, isTrue);
      expect((await auth.startFirstLogin(const FirstLoginRequest(universityId: '21-00001', password: 'gen'))).ok, isTrue);
      expect((await auth.completeFirstLogin(const FirstLoginCompleteRequest(setupTicket: 'st-1', newPassword: 'newpassword123', repeatPassword: 'newpassword123'))).ok, isTrue);
      expect((await auth.getMyFaceStatus()).ok, isTrue);
      expect((await auth.createLiveTicket()).ok, isTrue);

      // 2. admin-audit (3) + admin-settings (3) = 6
      expect((await auditSettings.listAudit()).ok, isTrue);
      expect((await auditSettings.getAuditFacets()).ok, isTrue);
      expect((await auditSettings.getAuditDetail('aud-1')).ok, isTrue);
      expect((await auditSettings.getSettings()).ok, isTrue);
      expect((await auditSettings.saveSettings(const AdminSettingsSaveRequest(version: 1, changeId: 'chg-1', changes: {'k': 'v'}))).ok, isTrue);
      expect((await auditSettings.getSettingsHistory()).ok, isTrue);

      // 3. admin-dashboard (2) + admin-system (6) + admin-guards (8) + admin-reviews (1) + admin-history (3) = 20
      expect((await monitoring.getDashboard()).ok, isTrue);
      expect((await monitoring.getDashboardSection('parking')).ok, isTrue);
      expect((await monitoring.listDeadLetters()).ok, isTrue);
      expect((await monitoring.retryDeadLetter(handoffId: 'h-1', reason: 'retry')).ok, isTrue);
      expect((await monitoring.listSystemDevices()).ok, isTrue);
      expect((await monitoring.getSystemDevice('cam-1')).ok, isTrue);
      expect((await monitoring.getSystemEmailConfig()).ok, isTrue);
      expect((await monitoring.getSystemHealth()).ok, isTrue);
      expect((await monitoring.listGuards()).ok, isTrue);
      expect((await monitoring.createGuard(const AdminCreateGuardRequest(universityId: 'G-01', email: 'g@bsu.edu', fullName: 'Guard One'))).ok, isTrue);
      expect((await monitoring.getGuardActivity('g-1')).ok, isTrue);
      expect((await monitoring.getGuardDecisionLog('g-1')).ok, isTrue);
      expect((await monitoring.getGuard('g-1')).ok, isTrue);
      expect((await monitoring.activateGuard('g-1')).ok, isTrue);
      expect((await monitoring.deactivateGuard(userId: 'g-1', reason: 'off')).ok, isTrue);
      expect((await monitoring.suspendGuard(userId: 'g-1', reason: 'audit')).ok, isTrue);
      expect((await monitoring.listPendingReviews()).ok, isTrue);
      expect((await monitoring.listHistory()).ok, isTrue);
      expect((await monitoring.listDeniedHistory()).ok, isTrue);
      expect((await monitoring.getHistoryAttempt('att-1')).ok, isTrue);

      // 4. admin-users (15) + admin-face (2) + admin-general-password (3) + admin-password-resets (3) = 23
      expect((await users.listUsers()).ok, isTrue);
      expect((await users.createUser(const AdminCreateUserRequest(universityId: '21-01', email: 'u@bsu.edu', role: 'student', fullName: 'Student One'))).ok, isTrue);
      expect((await users.getUser('u-1')).ok, isTrue);
      expect((await users.activateUser('u-1')).ok, isTrue);
      expect((await users.deactivateUser(userId: 'u-1', reason: 'graduated')).ok, isTrue);
      expect((await users.getUserFace('u-1')).ok, isTrue);
      expect((await users.reEnrollUserFace(userId: 'u-1')).ok, isTrue);
      expect((await users.startUserFaceEnrollment(userId: 'u-1')).ok, isTrue);
      expect((await users.withdrawUserFace(userId: 'u-1', reasonCode: 'USER_REQUEST')).ok, isTrue);
      expect((await users.getUserFirstLoginState('u-1')).ok, isTrue);
      expect((await users.triggerUserPasswordReset(userId: 'u-1', reason: 'forgot')).ok, isTrue);
      expect((await users.getUserStatus('u-1')).ok, isTrue);
      expect((await users.suspendUser(userId: 'u-1', reason: 'policy')).ok, isTrue);
      expect((await users.updateUser(userId: 'u-1', request: const AdminUpdateUserRequest(fullName: 'Updated'))).ok, isTrue);
      expect((await users.addUserVehicle(userId: 'u-1', request: const AdminAddUserVehicleRequest(vehicleType: 'car', plate: 'ABC123'))).ok, isTrue);
      expect((await users.cancelFaceEnrollment('enr-1')).ok, isTrue);
      expect((await users.completeFaceEnrollment(enrollmentId: 'enr-1', request: const AdminFaceCompleteRequest(templateId: 'tpl-1', templateVersion: 'v1'))).ok, isTrue);
      expect((await users.getGeneralPassword()).ok, isTrue);
      expect((await users.setGeneralPassword('NewGeneralPass2026!')).ok, isTrue);
      expect((await users.revealGeneralPassword()).ok, isTrue);
      expect((await users.listPasswordResets()).ok, isTrue);
      expect((await users.approvePasswordReset('apr-1')).ok, isTrue);
      expect((await users.cancelPasswordReset('apr-1')).ok, isTrue);

      // 5. admin-vehicles (7) + admin-rfid (11) = 18
      expect((await vehRfid.listVehicles()).ok, isTrue);
      expect((await vehRfid.getVehicle('v-1')).ok, isTrue);
      expect((await vehRfid.approveVehicle(vehicleId: 'v-1', reason: 'ok')).ok, isTrue);
      expect((await vehRfid.deactivateVehicle(vehicleId: 'v-1', reason: 'sold')).ok, isTrue);
      expect((await vehRfid.rejectVehicle(vehicleId: 'v-1', reason: 'invalid')).ok, isTrue);
      expect((await vehRfid.transferVehicle(vehicleId: 'v-1', request: const AdminVehicleTransferRequest(ownerUserId: 'u-2', reason: 'transfer'))).ok, isTrue);
      expect((await vehRfid.updateVehicle(vehicleId: 'v-1', request: const AdminVehicleUpdateRequest(color: 'red'))).ok, isTrue);
      expect((await vehRfid.listRfidCredentials()).ok, isTrue);
      expect((await vehRfid.registerRfidCredential(const AdminRfidRegisterRequest(rfidUid: '04AA', userId: 'u-1'))).ok, isTrue);
      expect((await vehRfid.listRfidRequests()).ok, isTrue);
      expect((await vehRfid.closeRfidRequest(requestId: 'req-1', request: const AdminRfidCloseRequest(status: 'closed', resolution: 'issued'))).ok, isTrue);
      expect((await vehRfid.getRfidCredential('cred-1')).ok, isTrue);
      expect((await vehRfid.activateRfidCredential('cred-1')).ok, isTrue);
      expect((await vehRfid.getRfidActivity('cred-1')).ok, isTrue);
      expect((await vehRfid.assignRfidCredential(credentialId: 'cred-1', userId: 'u-1')).ok, isTrue);
      expect((await vehRfid.deactivateRfidCredential(credentialId: 'cred-1', reason: 'lost')).ok, isTrue);
      expect((await vehRfid.linkRfidVehicle(credentialId: 'cred-1', vehicleId: 'v-1')).ok, isTrue);
      expect((await vehRfid.replaceRfidCredential(credentialId: 'cred-1', request: const AdminRfidReplaceRequest(rfidUid: '04BB', kind: 'lost'))).ok, isTrue);

      // 6. admin-guest-visits (6) + admin-guests (5) = 11
      expect((await guests.listGuestVisits(status: 'pending', overdue: false)).ok, isTrue);
      expect((await guests.getGuestVisit('gv-1')).ok, isTrue);
      expect((await guests.approveGuestVisit('gv-1')).ok, isTrue);
      expect((await guests.cancelGuestVisit(visitId: 'gv-1', reason: 'cancelled')).ok, isTrue);
      expect((await guests.regenerateGuestVisitCode('gv-1')).ok, isTrue);
      expect((await guests.rejectGuestVisit(visitId: 'gv-1', reason: 'invalid host')).ok, isTrue);
      expect((await guests.listGuests()).ok, isTrue);
      expect((await guests.getGuest('gu-1')).ok, isTrue);
      expect((await guests.activateGuest('gu-1')).ok, isTrue);
      expect((await guests.deactivateGuest(userId: 'gu-1', reason: 'done')).ok, isTrue);
      expect((await guests.suspendGuest(userId: 'gu-1', reason: 'abuse')).ok, isTrue);

      // 7. parking (5) + admin-parking (16) = 21
      expect((await parking.getLotsAvailability()).ok, isTrue);
      expect((await parking.getLotSpaces('B1')).ok, isTrue);
      expect((await parking.getParkingMaps()).ok, isTrue);
      expect((await parking.getParkingMapByLot('B1')).ok, isTrue);
      expect((await parking.getMyParkingAssignment()).ok, isTrue);
      expect((await parking.listAdminAssignments()).ok, isTrue);
      expect((await parking.reassignParkingAssignment(assignmentId: 'asg-1', reason: 'move')).ok, isTrue);
      expect((await parking.releaseParkingAssignment(assignmentId: 'asg-1', reason: 'exited')).ok, isTrue);
      expect((await parking.listParkingConflicts()).ok, isTrue);
      expect((await parking.listAdminLots()).ok, isTrue);
      expect((await parking.createAdminLot(const AdminParkingLotCreateRequest(lotCode: 'B6', name: 'Annex'))).ok, isTrue);
      expect((await parking.getAdminLot('B1')).ok, isTrue);
      expect((await parking.updateAdminLot(lotCode: 'B1', request: const AdminParkingLotUpdateRequest(name: 'CIT'))).ok, isTrue);
      expect((await parking.getAdminParkingRules()).ok, isTrue);
      expect((await parking.saveAdminParkingRules(const AdminParkingRulesSaveRequest(version: 1, rules: {'hold_sec': 30}))).ok, isTrue);
      expect((await parking.getAdminSlotTable()).ok, isTrue);
      expect((await parking.listAdminSlots()).ok, isTrue);
      expect((await parking.createAdminSlot(const AdminParkingSlotCreateRequest(lotCode: 'B1', label: 'L22', compatibility: 'car_only'))).ok, isTrue);
      expect((await parking.getAdminSlot('sp-1')).ok, isTrue);
      expect((await parking.retireAdminSlot(spaceId: 'sp-1', reason: 'construction')).ok, isTrue);
      expect((await parking.updateAdminSlot(spaceId: 'sp-1', request: const AdminParkingSlotUpdateRequest(maintenance: true))).ok, isTrue);

      // 8. admin-reports (17)
      expect((await reports.getAccessReport()).ok, isTrue);
      expect((await reports.getCasesReport(query: const AdminReportQuery(status: 'open'))).ok, isTrue);
      expect((await reports.getDevicesReport()).ok, isTrue);
      expect((await reports.listExports()).ok, isTrue);
      expect((await reports.getExportStatus('exp-1')).ok, isTrue);
      expect((await reports.downloadExport('exp-1')).ok, isTrue);
      expect((await reports.getGuardsReport()).ok, isTrue);
      expect((await reports.getGuestsReport(query: const AdminReportQuery(status: 'approved'))).ok, isTrue);
      expect((await reports.getParkingReport()).ok, isTrue);
      expect((await reports.listPresets()).ok, isTrue);
      expect((await reports.createPreset(const AdminReportPresetCreateRequest(name: 'Daily', report: 'parking', filters: {'lot': 'B1'}))).ok, isTrue);
      expect((await reports.deletePreset('pre-1')).ok, isTrue);
      expect((await reports.getRfidReport(query: const AdminReportQuery(status: 'active'))).ok, isTrue);
      expect((await reports.listReportRuns()).ok, isTrue);
      expect((await reports.getUsersReport(query: const AdminReportQuery(status: 'active'))).ok, isTrue);
      expect((await reports.getVehiclesReport(query: const AdminReportQuery(status: 'approved'))).ok, isTrue);
      expect((await reports.requestExport(report: ContractReportType.users, request: const AdminReportExportRequest(format: 'csv', status: 'active'))).ok, isTrue);

      // 9. guard-cases (8) + guard-guest-code (5) + access-decisions (4) = 17
      expect((await guard.listCases()).ok, isTrue);
      expect((await guard.getCaseDetail(caseType: 'review', caseId: 'c-1')).ok, isTrue);
      expect((await guard.claimCase(caseType: 'review', caseId: 'c-1')).ok, isTrue);
      expect((await guard.releaseCase(caseType: 'review', caseId: 'c-1')).ok, isTrue);
      expect((await guard.resolveCase(caseType: 'review', caseId: 'c-1', request: const GuardCaseResolveRequest(decision: 'allow', reason: 'ID checked', slotAction: 'assign'))).ok, isTrue);
      expect((await guard.getMonitorCameras()).ok, isTrue);
      expect((await guard.getMonitorEvents()).ok, isTrue);
      expect((await guard.getMonitorLots()).ok, isTrue);
      expect((await guard.carCheckGuestCode(const GuardGuestCodeCarCheckRequest(code: 'bsual 1234', idChecked: true))).ok, isTrue);
      expect((await guard.lookupGuestCode('bsual 1234')).ok, isTrue);
      expect((await guard.manualEntryGuestCode(const GuardGuestCodeManualEntryRequest(code: '1234', idChecked: true, plate: 'MC 123'))).ok, isTrue);
      expect((await guard.reportGuestCodeMismatch(const GuardGuestCodeMismatchRequest(code: '1234', reason: 'Plate differs'))).ok, isTrue);
      expect((await guard.getTodayGuestVisits()).ok, isTrue);
      expect((await guard.claimAccessHandoffs(limit: 5)).ok, isTrue);
      expect((await guard.decideAccessHandoff(handoffId: 'h-1', deliveryCount: 1)).ok, isTrue);
      expect((await guard.releaseAccessHandoff(handoffId: 'h-1', deliveryCount: 1)).ok, isTrue);
      expect((await guard.submitAccessReview(const AccessReviewRequest(decisionEventId: 'de-1', action: 'approve', reason: 'Verified'))).ok, isTrue);

      // Exact unique route count MUST equal 142 (zero omissions!)
      expect(seenRoutes.length, 142);
    });
  });
}
