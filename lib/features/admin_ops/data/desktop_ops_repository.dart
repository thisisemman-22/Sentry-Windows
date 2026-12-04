import '../../../core/network/api_client.dart';
import '../../../core/network/api_envelope.dart';
import '../../../shared/models/auth_models.dart';
import '../../../shared/models/spec_2026_models.dart';

/// Repository interface covering the 2026-11-27 Desktop operational modules:
/// System Health & Dead Letters, User/Password Reset Controls, Vehicles & RFID,
/// Parking Rules, Guests & Gate Pass Verification, Export History, Announcements,
/// Guard Accounts, and Read-Only Backend Settings.
abstract class DesktopOpsRepository {
  Future<ApiEnvelope<SystemHealthDto>> fetchSystemHealth();
  Future<ApiEnvelope<DeadLetterItemDto>> retryDeadLetter(String deadLetterId);

  Future<ApiEnvelope<bool>> resetUserPasswordToGeneral({
    required String targetUserId,
    required String actorUserId,
  });

  Future<ApiEnvelope<GeneralPasswordConfigDto>> fetchGeneralPasswordConfig();
  Future<ApiEnvelope<String>> revealGeneralPassword();
  Future<ApiEnvelope<GeneralPasswordConfigDto>> changeGeneralPassword(
    String newPassword,
  );

  Future<ApiEnvelope<bool>> reviewVehicleRequest({
    required String requestId,
    required bool approve,
    String? rejectionReason,
  });

  Future<ApiEnvelope<List<ParkingRuleDto>>> fetchParkingRules();
  Future<ApiEnvelope<({int version, List<ParkingRuleDto> rules})>>
      fetchParkingRulesVersioned();
  Future<ApiEnvelope<ParkingRuleDto>> updateParkingRule({
    required String ruleKey,
    required String valueText,
    int version = 1,
  });

  Future<ApiEnvelope<List<GuestVisitRequestDto>>> fetchGuestVisitRequests();
  Future<ApiEnvelope<GuestVisitRequestDto>> reviewGuestVisitRequest({
    required String visitRequestId,
    required bool approve,
    String? rejectionReason,
  });

  Future<ApiEnvelope<GuestPassLookupDto>> lookupGuestGatePass({
    required String passCode,
  });
  Future<ApiEnvelope<GuestGateVerificationResultDto>> confirmGuestGatePass({
    required String passCode,
    required String laneId,
    bool idChecked = true,
  });
  Future<ApiEnvelope<GuestGateVerificationResultDto>> verifyGuestGatePass({
    required String passCode,
    required String laneId,
    bool idChecked = true,
  });
  Future<ApiEnvelope<GuestGateVerificationResultDto>> reportGuestCodeMismatch({
    required String passCode,
    required String reason,
  });
  Future<ApiEnvelope<ManualGuestEntryDto>> recordManualGuestEntry(
    ManualGuestEntryDto entry,
  );

  Future<ApiEnvelope<List<AnnouncementDto>>> fetchAnnouncements();
  Future<ApiEnvelope<AnnouncementDto>> saveAnnouncement(AnnouncementDto item);
  Future<ApiEnvelope<bool>> deleteAnnouncement(String announcementId);

  Future<ApiEnvelope<BackendSystemSettingsDto>> fetchBackendSettings();
}

/// Production (`DATA_SOURCE=real`) HTTP repository wired to exact Contract 1.1.0 routes via [ApiClient].
/// Fails closed cleanly without returning mock data.
class RealDesktopOpsRepository implements DesktopOpsRepository {
  final ApiClient apiClient;

  const RealDesktopOpsRepository({required this.apiClient});

  @override
  Future<ApiEnvelope<SystemHealthDto>> fetchSystemHealth() async {
    final healthRes = await apiClient.get<Map<String, dynamic>>(
      '/api/v1/admin/system/health',
      parser: (json) => Map<String, dynamic>.from(json as Map),
    );
    if (!healthRes.ok || healthRes.data == null) {
      return ApiEnvelope<SystemHealthDto>(
        ok: false,
        error: healthRes.error,
        meta: healthRes.meta,
      );
    }
    final dlqRes = await apiClient.get<List<DeadLetterItemDto>>(
      '/api/v1/admin/system/dead-letters',
      parser: (json) {
        final raw = json is Map ? json['dead_letters'] : json;
        if (raw is! List) {
          return const <DeadLetterItemDto>[];
        }
        return raw
            .whereType<Map<String, dynamic>>()
            .map(DeadLetterItemDto.fromJson)
            .toList();
      },
    );
    final merged = Map<String, dynamic>.from(healthRes.data!);
    if (dlqRes.ok && dlqRes.data != null) {
      return ApiEnvelope<SystemHealthDto>(
        ok: true,
        data: SystemHealthDto.fromJson(merged).copyWith(
          deadLetters: dlqRes.data,
        ),
        meta: healthRes.meta,
      );
    }
    return ApiEnvelope<SystemHealthDto>(
      ok: true,
      data: SystemHealthDto.fromJson(merged),
      meta: healthRes.meta,
    );
  }

  @override
  Future<ApiEnvelope<DeadLetterItemDto>> retryDeadLetter(
    String deadLetterId, {
    String reason = 'Administrator manual retry from console',
  }) {
    return apiClient.post<DeadLetterItemDto>(
      '/api/v1/admin/system/dead-letters/$deadLetterId/retry',
      body: {'reason': reason.trim()},
      parser: (json) {
        final m = json as Map<String, dynamic>;
        return DeadLetterItemDto(
          id: m['handoff_id']?.toString() ?? deadLetterId,
          channel: 'handoff',
          recipient: m['handoff_id']?.toString() ?? deadLetterId,
          eventType: 'access_handoff',
          errorMessage: '',
          attempts: (m['delivery_count'] as num?)?.toInt() ?? 1,
          failedAtUtc: DateTime.now().toUtc(),
          status: m['state']?.toString() ?? 'queued',
        );
      },
    );
  }

  @override
  Future<ApiEnvelope<bool>> resetUserPasswordToGeneral({
    required String targetUserId,
    required String actorUserId,
    String reason = 'Administrator password reset to General Password',
  }) {
    return apiClient.post<bool>(
      '/api/v1/admin/users/$targetUserId/password-reset',
      body: {'reason': reason.trim()},
      parser: (_) => true,
    );
  }

  @override
  Future<ApiEnvelope<GeneralPasswordConfigDto>> fetchGeneralPasswordConfig() {
    return apiClient.get<GeneralPasswordConfigDto>(
      '/api/v1/admin/general-password',
      parser: (json) {
        final m = json as Map<String, dynamic>;
        return GeneralPasswordConfigDto(
          maskedValue:
              (m['masked'] ?? m['masked_value'])?.toString() ?? '••••••••••••',
          defaultExpiryHours: (m['expires_after_hours'] as num?)?.toInt() ??
              (m['default_expiry_hours'] as num?)?.toInt() ??
              24,
          updatedAtUtc:
              DateTime.tryParse(m['updated_at']?.toString() ?? '')?.toUtc() ??
                  DateTime.now().toUtc(),
          updatedByUserCode:
              (m['updated_by_user_id'] ?? m['updated_by_user_code'])
                      ?.toString() ??
                  'ADMIN',
        );
      },
    );
  }

  @override
  Future<ApiEnvelope<String>> revealGeneralPassword() {
    return apiClient.post<String>(
      '/api/v1/admin/general-password/reveal',
      body: const <String, dynamic>{},
      parser: (json) {
        final m = json as Map<String, dynamic>;
        return (m['password'] ?? m['general_password'])?.toString() ?? '';
      },
    );
  }

  @override
  Future<ApiEnvelope<GeneralPasswordConfigDto>> changeGeneralPassword(
    String newPassword,
  ) {
    return apiClient.post<GeneralPasswordConfigDto>(
      '/api/v1/admin/general-password',
      body: {'password': newPassword},
      parser: (json) {
        final m = json as Map<String, dynamic>;
        return GeneralPasswordConfigDto(
          maskedValue:
              (m['masked'] ?? m['masked_value'])?.toString() ?? '••••••••••••',
          defaultExpiryHours: (m['expires_after_hours'] as num?)?.toInt() ??
              (m['default_expiry_hours'] as num?)?.toInt() ??
              24,
          updatedAtUtc:
              DateTime.tryParse(m['updated_at']?.toString() ?? '')?.toUtc() ??
                  DateTime.now().toUtc(),
          updatedByUserCode:
              (m['updated_by_user_id'] ?? m['updated_by_user_code'])
                      ?.toString() ??
                  'ADMIN',
        );
      },
    );
  }

  @override
  Future<ApiEnvelope<bool>> reviewVehicleRequest({
    required String requestId,
    required bool approve,
    String? rejectionReason,
  }) {
    if (approve) {
      return apiClient.post<bool>(
        '/api/v1/admin/vehicles/$requestId/approve',
        body: {
          if (rejectionReason != null && rejectionReason.trim().isNotEmpty)
            'reason': rejectionReason.trim(),
        },
        parser: (_) => true,
      );
    }
    return apiClient.post<bool>(
      '/api/v1/admin/vehicles/$requestId/reject',
      body: {'reason': (rejectionReason ?? '').trim()},
      parser: (_) => true,
    );
  }

  @override
  Future<ApiEnvelope<({int version, List<ParkingRuleDto> rules})>>
      fetchParkingRulesVersioned() {
    return apiClient.get<({int version, List<ParkingRuleDto> rules})>(
      '/api/v1/admin/parking/rules',
      parser: (json) {
        if (json is List) {
          return (
            version: 1,
            rules: json
                .whereType<Map<String, dynamic>>()
                .map(ParkingRuleDto.fromJson)
                .toList(),
          );
        }
        final m = json as Map<String, dynamic>;
        final version = (m['version'] as num?)?.toInt() ?? 1;
        final list = (m['items'] ?? m['rules_list']) as List<dynamic>?;
        if (list != null) {
          return (
            version: version,
            rules: list
                .whereType<Map<String, dynamic>>()
                .map(ParkingRuleDto.fromJson)
                .toList(),
          );
        }
        final rulesMap = m['rules'];
        if (rulesMap is Map) {
          final now = DateTime.now().toUtc();
          return (
            version: version,
            rules: rulesMap.entries
                .map(
                  (e) => ParkingRuleDto(
                    ruleKey: e.key.toString(),
                    title: e.key.toString(),
                    description: 'Contract 1.1.0 parking rule',
                    valueText: e.value.toString(),
                    updatedAtUtc: now,
                    updatedByUserCode: 'ADMIN',
                  ),
                )
                .toList(),
          );
        }
        return (version: version, rules: const <ParkingRuleDto>[]);
      },
    );
  }

  @override
  Future<ApiEnvelope<List<ParkingRuleDto>>> fetchParkingRules() async {
    final res = await fetchParkingRulesVersioned();
    return ApiEnvelope<List<ParkingRuleDto>>(
      ok: res.ok,
      data: res.data?.rules,
      error: res.error,
      meta: res.meta,
    );
  }

  @override
  Future<ApiEnvelope<ParkingRuleDto>> updateParkingRule({
    required String ruleKey,
    required String valueText,
    int version = 1,
  }) {
    return apiClient.post<ParkingRuleDto>(
      '/api/v1/admin/parking/rules',
      body: {
        'version': version,
        'rules': {ruleKey: valueText},
      },
      parser: (json) {
        if (json is Map<String, dynamic> && json.containsKey('rule_key')) {
          return ParkingRuleDto.fromJson(json);
        }
        return ParkingRuleDto(
          ruleKey: ruleKey,
          title: ruleKey,
          description: 'Updated parking rule',
          valueText: valueText,
          updatedAtUtc: DateTime.now().toUtc(),
          updatedByUserCode: 'ADMIN',
        );
      },
    );
  }

  @override
  Future<ApiEnvelope<List<GuestVisitRequestDto>>> fetchGuestVisitRequests() {
    return apiClient.get<List<GuestVisitRequestDto>>(
      '/api/v1/admin/guest-visits',
      parser: (json) {
        final list = (json is Map<String, dynamic>
                ? (json['visits'] ?? json['guest_visits'] ?? json['items'])
                : json) as List<dynamic>? ??
            const [];
        return list
            .whereType<Map<String, dynamic>>()
            .map(GuestVisitRequestDto.fromJson)
            .toList();
      },
    );
  }

  @override
  Future<ApiEnvelope<GuestVisitRequestDto>> reviewGuestVisitRequest({
    required String visitRequestId,
    required bool approve,
    String? rejectionReason,
  }) {
    if (approve) {
      return apiClient.post<GuestVisitRequestDto>(
        '/api/v1/admin/guest-visits/$visitRequestId/approve',
        body: const <String, dynamic>{},
        parser: (json) =>
            GuestVisitRequestDto.fromJson(json as Map<String, dynamic>),
      );
    }
    return apiClient.post<GuestVisitRequestDto>(
      '/api/v1/admin/guest-visits/$visitRequestId/reject',
      body: {'reason': (rejectionReason ?? '').trim()},
      parser: (json) =>
          GuestVisitRequestDto.fromJson(json as Map<String, dynamic>),
    );
  }

  @override
  Future<ApiEnvelope<GuestPassLookupDto>> lookupGuestGatePass({
    required String passCode,
  }) {
    return apiClient.post<GuestPassLookupDto>(
      '/api/v1/guard/guest-code/lookup',
      body: {'code': passCode},
      autoIdempotencyKey: false,
      parser: (json) {
        final m = json as Map<String, dynamic>;
        return GuestPassLookupDto.fromJson({
          ...m,
          'pass_code': passCode,
          'vehicle_type': m['vehicle'] is Map
              ? m['vehicle']['vehicle_type']
              : m['vehicle_type'],
          'visit_request_id': m['visit_id'] ?? m['visit_request_id'] ?? '',
          'guest_full_name': m['guest_name'] ?? m['guest_full_name'] ?? '',
          'window_start': m['valid_from'] ?? m['window_start'],
          'window_end': m['valid_until'] ?? m['window_end'],
          'host_name': m['host'] ?? m['host_name'] ?? '',
          'plate_number':
              (m['vehicle'] is Map ? m['vehicle']['plate'] : null) ??
                  m['plate'] ??
                  m['plate_number'] ??
                  '',
        });
      },
    );
  }

  @override
  Future<ApiEnvelope<GuestGateVerificationResultDto>> confirmGuestGatePass({
    required String passCode,
    required String laneId,
    bool idChecked = true,
  }) {
    return apiClient.post<GuestGateVerificationResultDto>(
      '/api/v1/guard/guest-code/car-check',
      body: {
        'code': passCode,
        'id_checked': idChecked,
      },
      parser: (json) {
        final m = json as Map<String, dynamic>;
        return GuestGateVerificationResultDto(
          passCode: passCode,
          verified: true,
          guestFullName: (m['guest_name'] ?? m['guest_full_name'])?.toString(),
          plateNumber: ((m['vehicle'] is Map ? m['vehicle']['plate'] : null) ??
                  m['plate'] ??
                  m['plate_number'])
              ?.toString(),
          hostName: (m['host'] ?? m['host_name'])?.toString(),
          message: m['message']?.toString() ??
              'Confirmed $passCode (${m['guest_name'] ?? 'Guest'}) at $laneId.',
        );
      },
    );
  }

  @override
  Future<ApiEnvelope<GuestGateVerificationResultDto>> verifyGuestGatePass({
    required String passCode,
    required String laneId,
    bool idChecked = true,
  }) =>
      confirmGuestGatePass(
        passCode: passCode,
        laneId: laneId,
        idChecked: idChecked,
      );

  @override
  Future<ApiEnvelope<GuestGateVerificationResultDto>> reportGuestCodeMismatch({
    required String passCode,
    required String reason,
  }) {
    return apiClient.post<GuestGateVerificationResultDto>(
      '/api/v1/guard/guest-code/mismatch',
      body: {
        'code': passCode,
        'reason': reason.trim(),
      },
      parser: (json) {
        final m = json as Map<String, dynamic>;
        return GuestGateVerificationResultDto(
          passCode: passCode,
          verified: false,
          guestFullName: (m['guest_name'] ?? m['guest_full_name'])?.toString(),
          plateNumber: ((m['vehicle'] is Map ? m['vehicle']['plate'] : null) ??
                  m['plate'] ??
                  m['plate_number'])
              ?.toString(),
          hostName: (m['host'] ?? m['host_name'])?.toString(),
          message: m['message']?.toString() ??
              'Mismatch reported for $passCode: ${reason.trim()}',
        );
      },
    );
  }

  @override
  Future<ApiEnvelope<ManualGuestEntryDto>> recordManualGuestEntry(
    ManualGuestEntryDto entry,
  ) {
    return apiClient.post<ManualGuestEntryDto>(
      '/api/v1/guard/guest-code/manual-entry',
      body: {
        'code': entry.passCode ?? '',
        'id_checked': true,
        if (entry.plateOrDescription != null &&
            entry.plateOrDescription!.trim().isNotEmpty)
          'plate': entry.plateOrDescription!.trim(),
      },
      parser: (json) {
        final m = json as Map<String, dynamic>;
        return ManualGuestEntryDto(
          entryId: (m['visit_id'] ?? m['entry_id'] ?? entry.entryId).toString(),
          entryCategory: entry.entryCategory,
          guestFullName: (m['guest_name'] ?? entry.guestFullName).toString(),
          passCode: entry.passCode,
          plateOrDescription:
              (m['plate'] ?? entry.plateOrDescription)?.toString(),
          purposeAndIdCheck: entry.purposeAndIdCheck,
          notes: entry.notes,
          recordedByUserCode: entry.recordedByUserCode,
          recordedAtUtc: DateTime.now().toUtc(),
        );
      },
    );
  }

  /// Contract 1.1.0 contains 0 `/announcements` routes; returns empty list cleanly without HTTP error.
  @override
  Future<ApiEnvelope<List<AnnouncementDto>>> fetchAnnouncements() async {
    return ApiEnvelope.success(const <AnnouncementDto>[]);
  }

  @override
  Future<ApiEnvelope<AnnouncementDto>> saveAnnouncement(
    AnnouncementDto item,
  ) async {
    return ApiEnvelope.failure(
      code: ErrorCatalog.resourceNotFound,
      message: 'Announcements are not part of Contract 1.1.0.',
      httpStatus: 404,
    );
  }

  @override
  Future<ApiEnvelope<bool>> deleteAnnouncement(String announcementId) async {
    return ApiEnvelope.failure(
      code: ErrorCatalog.resourceNotFound,
      message: 'Announcements are not part of Contract 1.1.0.',
      httpStatus: 404,
    );
  }

  @override
  Future<ApiEnvelope<BackendSystemSettingsDto>> fetchBackendSettings() {
    return apiClient.get<BackendSystemSettingsDto>(
      '/api/v1/admin/settings',
      parser: (json) =>
          BackendSystemSettingsDto.fromJson(json as Map<String, dynamic>),
    );
  }
}

/// Offline Developer Test Mode fixtures & simulation data (strictly gated
/// behind `devModeUnlockedProvider`).
class MockDesktopOpsData {
  MockDesktopOpsData._();

  static SystemHealthDto initialHealth(DateTime now) => SystemHealthDto(
        overallStatus: 'degraded',
        schedulerStatus: 'running',
        updatedAtUtc: now.subtract(const Duration(seconds: 12)),
        deadLetters: [
          DeadLetterItemDto(
            id: 'DLQ-101',
            channel: 'email',
            recipient: 'guest.juan@example.test',
            eventType: 'guest_visit_approved',
            errorMessage: 'SMTP gateway timeout after 30s',
            attempts: 2,
            failedAtUtc: now.subtract(const Duration(minutes: 9)),
            status: 'failed',
          ),
          DeadLetterItemDto(
            id: 'DLQ-102',
            channel: 'push',
            recipient: 'U004 (FCM token)',
            eventType: 'guard_review_notice',
            errorMessage: 'Transient upstream 503',
            attempts: 1,
            failedAtUtc: now.subtract(const Duration(minutes: 4)),
            status: 'failed',
          ),
        ],
      );

  static List<VehicleApprovalRequestDto> initialVehicleRequests(DateTime now) =>
      [
        VehicleApprovalRequestDto(
          requestId: 'VR-001',
          userId: '10000000-0000-4000-8000-000000000002',
          userCode: 'U002',
          userFullName: 'Maximus Catacutan',
          userRole: 'student',
          vehicleType: 'car',
          plateNumber: 'NGA 4021',
          status: 'pending',
          submittedAtUtc: now.subtract(const Duration(hours: 2)),
        ),
        VehicleApprovalRequestDto(
          requestId: 'VR-002',
          userId: '10000000-0000-4000-8000-000000000004',
          userCode: 'U004',
          userFullName: 'Leila Navarro',
          userRole: 'faculty',
          vehicleType: 'motorcycle',
          plateNumber: 'MCO 918',
          rfidUid: '0491C2E4',
          status: 'pending',
          submittedAtUtc: now.subtract(const Duration(minutes: 42)),
        ),
      ];

  static List<RfidTagDto> initialRfidTags(DateTime now) => [
        RfidTagDto(
          tagId: 'TAG-01',
          rfidUid: '04D4E5F6',
          status: 'active',
          assignedVehicleCode: 'V004',
          assignedUserCode: 'U004',
          registeredAtUtc: now.subtract(const Duration(days: 14)),
        ),
        RfidTagDto(
          tagId: 'TAG-02',
          rfidUid: '04B1A9C2',
          status: 'active',
          assignedVehicleCode: 'V008',
          assignedUserCode: 'U007',
          registeredAtUtc: now.subtract(const Duration(days: 8)),
        ),
        RfidTagDto(
          tagId: 'TAG-03',
          rfidUid: '04FF102A',
          status: 'unassigned',
          registeredAtUtc: now.subtract(const Duration(days: 2)),
        ),
      ];

  static List<FaceEnrollmentHistoryEntry> initialFaceHistory(DateTime now) => [
        FaceEnrollmentHistoryEntry(
          entryId: 'FE-001',
          userCode: 'U001',
          action: 'enrolled',
          consentVersion: 'RA10173-BSU-2026.1',
          actorUserCode: 'A001',
          occurredAtUtc: now.subtract(const Duration(days: 10)),
        ),
        FaceEnrollmentHistoryEntry(
          entryId: 'FE-002',
          userCode: 'U004',
          action: 're_enrolled',
          consentVersion: 'RA10173-BSU-2026.1',
          actorUserCode: 'A001',
          occurredAtUtc: now.subtract(const Duration(days: 3)),
        ),
      ];

  static List<ParkingRuleDto> initialParkingRules(DateTime now) => [
        ParkingRuleDto(
          ruleKey: 'space_hold_ttl_sec',
          title: 'Pre-passage Space Hold TTL',
          description: 'Duration a bay stays held after Gate 1 ALLOW verdict.',
          valueText: '30 seconds',
          updatedAtUtc: now.subtract(const Duration(days: 5)),
          updatedByUserCode: 'A001',
        ),
        ParkingRuleDto(
          ruleKey: 'decision_ttl_sec',
          title: 'Gate Decision Expiration',
          description: 'Time window before gate attestation expires.',
          valueText: '20 seconds',
          updatedAtUtc: now.subtract(const Duration(days: 5)),
          updatedByUserCode: 'A001',
        ),
        ParkingRuleDto(
          ruleKey: 'single_active_visit',
          title: 'One Active Visit Per Owner',
          description:
              'Blocks simultaneous campus entry for second vehicle of same owner (U007 rule).',
          valueText: 'Enabled (Strict)',
          updatedAtUtc: now.subtract(const Duration(days: 12)),
          updatedByUserCode: 'A001',
        ),
      ];

  static List<GuestVisitRequestDto> initialGuestRequests(DateTime now) {
    final todayStart = DateTime.utc(now.year, now.month, now.day, 1);
    return [
      GuestVisitRequestDto(
        visitRequestId: 'GV-201',
        guestAccountId: 'GA-101',
        guestFullName: 'Engr. Carlo Mendoza',
        guestEmail: 'c.mendoza@industry.example',
        hostName: 'Dean, CEAFA',
        hostDepartment: 'CEAFA',
        purpose: 'ABET Accreditation Panel Visit',
        visitDateUtc: todayStart,
        windowStartUtc: now.subtract(const Duration(hours: 1)),
        windowEndUtc: now.add(const Duration(hours: 4)),
        vehicleType: 'car',
        plateNumber: 'VSA 771',
        status: 'pending',
      ),
      GuestVisitRequestDto(
        visitRequestId: 'GV-202',
        guestAccountId: 'GA-102',
        guestFullName: 'Atty. Patricia Reyes',
        guestEmail: 'p.reyes@legal.example',
        hostName: 'Campus Registrar',
        hostDepartment: 'REGISTRAR',
        purpose: 'Records Compliance Inspection',
        visitDateUtc: todayStart,
        windowStartUtc: now.subtract(const Duration(hours: 5)),
        windowEndUtc: now.subtract(const Duration(hours: 1)),
        vehicleType: 'car',
        plateNumber: 'DAB 509',
        status: 'approved',
        isCurrentlyInside: true, // Overdue guest car still inside past window!
        checkedInAtUtc: now.subtract(const Duration(hours: 4, minutes: 30)),
      ),
      GuestVisitRequestDto(
        visitRequestId: 'GV-203',
        guestAccountId: 'GA-103',
        guestFullName: 'Dr. Tomas Aquino',
        guestEmail: 't.aquino@partner.example',
        hostName: 'CICS Department',
        hostDepartment: 'CICS',
        purpose: 'Capstone Colloquium Judge',
        visitDateUtc: todayStart.add(const Duration(days: 1)),
        windowStartUtc: now.add(const Duration(hours: 12)),
        windowEndUtc: now.add(const Duration(hours: 18)),
        vehicleType: 'car',
        plateNumber: 'NBB 118',
        status: 'approved',
      ),
      GuestVisitRequestDto(
        visitRequestId: 'GV-204',
        guestAccountId: 'GA-104',
        guestFullName: 'Engr. Maria Clara Santos',
        guestEmail: 'mc.santos@industry.example',
        hostName: "CEAFA Dean's Office",
        hostDepartment: 'CEAFA',
        purpose: 'Industry Advisory Review',
        visitDateUtc: todayStart,
        windowStartUtc: now.subtract(const Duration(minutes: 45)),
        windowEndUtc: now.add(const Duration(hours: 3)),
        vehicleType: 'car',
        plateNumber: 'NGA 8821',
        status: 'approved',
      ),
      GuestVisitRequestDto(
        visitRequestId: 'GV-205',
        guestAccountId: 'GA-105',
        guestFullName: 'Engr. Noel Villanueva',
        guestEmail: 'n.villanueva@vendor.example',
        hostName: 'ICT Services',
        hostDepartment: 'ICT',
        purpose: 'Network Rack Audit',
        visitDateUtc: todayStart,
        windowStartUtc: now.subtract(const Duration(hours: 6)),
        windowEndUtc: now.subtract(const Duration(hours: 2, minutes: 15)),
        vehicleType: 'car',
        plateNumber: 'NQZ 314',
        status: 'approved',
        isCurrentlyInside: true,
        checkedInAtUtc: now.subtract(const Duration(hours: 5, minutes: 50)),
      ),
    ];
  }

  static List<GuestAccountDto> initialGuestAccounts(DateTime now) => [
        GuestAccountDto(
          guestAccountId: 'GA-101',
          fullName: 'Engr. Carlo Mendoza',
          email: 'c.mendoza@industry.example',
          phone: '+63 917 555 0141',
          status: 'active',
          createdAtUtc: now.subtract(const Duration(days: 3)),
        ),
        GuestAccountDto(
          guestAccountId: 'GA-102',
          fullName: 'Atty. Patricia Reyes',
          email: 'p.reyes@legal.example',
          phone: '+63 918 555 0192',
          status: 'active',
          createdAtUtc: now.subtract(const Duration(days: 7)),
        ),
      ];

  static List<AnnouncementDto> initialAnnouncements(DateTime now) => [
        AnnouncementDto(
          announcementId: 'ANN-01',
          title: 'Lot B3 CEAFA 1 Gate Calibration Notice',
          body:
              'Automated overhead cameras at Lot B3 are live. Use designated bays L1–L9 and R1–R10; R10 is reserved for PWD.',
          audienceRoles: const ['student', 'faculty', 'staff'],
          pinned: true,
          isActive: true,
          publishedAtUtc: now.subtract(const Duration(hours: 6)),
        ),
      ];

  static List<ProfileDto> initialGuardAccounts() => [
        const ProfileDto(
          userId: '10000000-0000-4000-8000-000000000101',
          userCode: 'G001',
          username: 'guard01@sentry.test',
          fullName: 'Harper Guard (Gate 1 Duty)',
          role: UserRole.guard,
          assignedStation: 'Gate 1 North Command Booth',
          isActive: true,
          email: 'guard01@sentry.test',
        ),
        const ProfileDto(
          userId: '10000000-0000-4000-8000-000000000102',
          userCode: 'G002',
          username: 'guard02@sentry.test',
          fullName: 'Mateo Cruz (Gate 2 South)',
          role: UserRole.guard,
          assignedStation: 'Gate 2 Exit Booth',
          isActive: true,
          email: 'guard02@sentry.test',
        ),
      ];

  static BackendSystemSettingsDto initialBackendSettings() =>
      const BackendSystemSettingsDto(
        accessSessionMinutes: 15,
        refreshSessionHours: 168,
        maxLoginAttempts: 5,
        lockoutMinutes: 15,
        contractVersion: '1.0.0',
        signingKeyStatus: 'RS256 Active (kid: sentry-2026-q4)',
        corsOrigins: [
          'https://sentry.batstate-u.edu.ph',
          'http://127.0.0.1:8000',
        ],
        databaseConnected: true,
        databaseLatencyMs: 6,
        generalPasswordExpiryHours: 24,
      );
}
