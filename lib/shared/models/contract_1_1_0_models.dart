import 'parking_models.dart';

/// Contract 1.1.0 shared constants & official 127-slot `slot_table_B1-B4.csv` plan.
class Contract110Constants {
  Contract110Constants._();

  static const String contractVersion = '1.1.0';
  static const String defaultLocalBaseUrl = 'http://127.0.0.1:8765';
  static const String defaultWsPath = '/api/v1/ws/updates';
  static const int cameraHeartbeatIntervalSeconds = 60;
  static const int cameraOfflineAfterSeconds = 180;
  static const int officialPlanSlotCount = 127;

  /// Builds the exact 127 official plan slots (`B1–B4`) from `slot_table_B1-B4.csv`:
  /// - `B1` (CET): 50 slots (`L1–L21` car, `R1–R19` car, `M1–M10` moto)
  /// - `B2` (STEER Hub): 27 slots (`L1–L11` car, `R1–R11` car, `M1–M5` car parallel)
  /// - `B3` (Sparta Gym): 23 slots (`L1–L9` car, `L10` car `pwd=yes`, `R1–R9` car, `M1–M4` car parallel)
  /// - `B4` (Albert Einstein): 27 slots (`L1–L8` car, `R1–R10` car, `M1–M9` moto)
  /// - `B5` (Overflow): 0 individual slots.
  static List<AdminParkingSlotDto> buildOfficial127PlanSlots() {
    final slots = <AdminParkingSlotDto>[];
    var seq = 1;

    void addRange({
      required String lotCode,
      required String prefix,
      required int count,
      required String compatibility,
      required bool sensed,
      int? pwdIndex,
    }) {
      for (var i = 1; i <= count; i++) {
        final label = '$prefix$i';
        final code = '$lotCode-$label';
        slots.add(
          AdminParkingSlotDto(
            spaceId: '41000000-0000-4000-8000-${(seq++).toString().padLeft(12, '0')}',
            spaceCode: code,
            label: label,
            lotCode: lotCode,
            compatibility: compatibility,
            state: 'available',
            category: 'formal',
            sensed: sensed,
            pwd: pwdIndex != null && i == pwdIndex,
            active: true,
            maintenance: false,
          ),
        );
      }
    }

    // B1 (CET): 50 slots (L1-L21 car, R1-R19 car, M1-M10 moto)
    addRange(lotCode: 'B1', prefix: 'L', count: 21, compatibility: 'car_only', sensed: false);
    addRange(lotCode: 'B1', prefix: 'R', count: 19, compatibility: 'car_only', sensed: false);
    addRange(lotCode: 'B1', prefix: 'M', count: 10, compatibility: 'motorcycle_only', sensed: false);

    // B2 (STEER Hub): 27 slots (L1-L11 car, R1-R11 car, M1-M5 car parallel)
    addRange(lotCode: 'B2', prefix: 'L', count: 11, compatibility: 'car_only', sensed: true);
    addRange(lotCode: 'B2', prefix: 'R', count: 11, compatibility: 'car_only', sensed: true);
    addRange(lotCode: 'B2', prefix: 'M', count: 5, compatibility: 'car_only', sensed: true);

    // B3 (Sparta Gym): 23 slots (L1-L9 car, L10 car pwd=yes, R1-R9 car, M1-M4 car parallel)
    addRange(lotCode: 'B3', prefix: 'L', count: 10, compatibility: 'car_only', sensed: true, pwdIndex: 10);
    addRange(lotCode: 'B3', prefix: 'R', count: 9, compatibility: 'car_only', sensed: true);
    addRange(lotCode: 'B3', prefix: 'M', count: 4, compatibility: 'car_only', sensed: true);

    // B4 (Albert Einstein): 27 slots (L1-L8 car, R1-R10 car, M1-M9 moto)
    addRange(lotCode: 'B4', prefix: 'L', count: 8, compatibility: 'car_only', sensed: true);
    addRange(lotCode: 'B4', prefix: 'R', count: 10, compatibility: 'car_only', sensed: true);
    addRange(lotCode: 'B4', prefix: 'M', count: 9, compatibility: 'motorcycle_only', sensed: true);

    return slots;
  }

  /// Evaluates camera online status using Contract 1.1.0 180-second offline threshold.
  static bool isCameraOnline(
    DateTime? lastHeartbeatUtc, {
    DateTime? nowUtc,
    int offlineAfterSeconds = cameraOfflineAfterSeconds,
  }) {
    if (lastHeartbeatUtc == null) return false;
    final check = (nowUtc ?? DateTime.now()).toUtc();
    return check.difference(lastHeartbeatUtc.toUtc()).inSeconds <=
        offlineAfterSeconds;
  }
}

Map<String, dynamic> _asMap(Object? raw) {
  if (raw is Map<String, dynamic>) return raw;
  if (raw is Map) {
    return raw.map((k, v) => MapEntry(k.toString(), v));
  }
  return const <String, dynamic>{};
}

List<Map<String, dynamic>> _asMapList(Object? raw) {
  if (raw is! List) return const <Map<String, dynamic>>[];
  return raw.map(_asMap).toList();
}

List<String> _asStringList(Object? raw) {
  if (raw is! List) return const <String>[];
  return raw.map((e) => e.toString()).toList();
}

DateTime? _parseUtc(Object? raw) {
  if (raw == null) return null;
  return DateTime.tryParse(raw.toString())?.toUtc();
}

// =============================================================================
// 1. ADMIN AUDIT (`admin-audit`, 3 routes)
// =============================================================================

class AdminAuditFacetsDto {
  final List<String> targetTypes;
  final List<String> results;

  const AdminAuditFacetsDto({
    required this.targetTypes,
    required this.results,
  });

  factory AdminAuditFacetsDto.fromJson(Object? raw) {
    final m = _asMap(raw);
    return AdminAuditFacetsDto(
      targetTypes: _asStringList(m['target_types']),
      results: _asStringList(m['results']),
    );
  }
}

class AdminAuditDetailDto {
  final String auditId;
  final DateTime? createdAtUtc;
  final String? actorUserId;
  final String? actor;
  final String? actorRole;
  final String action;
  final String targetType;
  final String targetId;
  final String? result;
  final Map<String, dynamic> extra;

  const AdminAuditDetailDto({
    required this.auditId,
    this.createdAtUtc,
    this.actorUserId,
    this.actor,
    this.actorRole,
    required this.action,
    required this.targetType,
    required this.targetId,
    this.result,
    this.extra = const {},
  });

  factory AdminAuditDetailDto.fromJson(Object? raw) {
    final m = _asMap(raw);
    return AdminAuditDetailDto(
      auditId: m['audit_id']?.toString() ?? '',
      createdAtUtc: _parseUtc(m['created_at']),
      actorUserId: m['actor_user_id']?.toString(),
      actor: m['actor']?.toString(),
      actorRole: m['actor_role']?.toString(),
      action: m['action']?.toString() ?? '',
      targetType: m['target_type']?.toString() ?? '',
      targetId: m['target_id']?.toString() ?? '',
      result: m['result']?.toString(),
      extra: Map<String, dynamic>.from(m),
    );
  }
}

class AdminAuditListDto {
  final int total;
  final int limit;
  final int offset;
  final List<AdminAuditDetailDto> items;
  final Map<String, dynamic> raw;

  const AdminAuditListDto({
    required this.total,
    required this.limit,
    required this.offset,
    required this.items,
    this.raw = const {},
  });

  factory AdminAuditListDto.fromJson(Object? raw) {
    final m = _asMap(raw);
    final rawList = m['items'] ?? m['entries'] ?? m['audits'] ?? m['events'];
    final items = _asMapList(rawList).map(AdminAuditDetailDto.fromJson).toList();
    return AdminAuditListDto(
      total: (m['total'] as num?)?.toInt() ?? items.length,
      limit: (m['limit'] as num?)?.toInt() ?? 50,
      offset: (m['offset'] as num?)?.toInt() ?? 0,
      items: items,
      raw: Map<String, dynamic>.from(m),
    );
  }
}

// =============================================================================
// 2. ADMIN DASHBOARD (`admin-dashboard`, 2 routes)
// =============================================================================

class AdminDashboardPayloadDto {
  final Map<String, dynamic> data;

  const AdminDashboardPayloadDto({required this.data});

  factory AdminDashboardPayloadDto.fromJson(Object? raw) {
    return AdminDashboardPayloadDto(data: Map<String, dynamic>.from(_asMap(raw)));
  }
}

// =============================================================================
// 3. ADMIN FACE (`admin-face` 2 routes + `admin-users` face 4 routes)
// =============================================================================

/// Metadata-only face enrollment session DTO (Contract 1.1.0: NEVER exposes images).
class AdminFaceEnrollmentDto {
  final String enrollmentId;
  final String state;
  final String? device;
  final String? consentReference;
  final String? consentVersion;
  final DateTime? consentedAtUtc;
  final DateTime? startedAtUtc;
  final DateTime? expiresAtUtc;
  final String? templateId;
  final String? templateVersion;
  final Map<String, dynamic> extra;

  const AdminFaceEnrollmentDto({
    required this.enrollmentId,
    required this.state,
    this.device,
    this.consentReference,
    this.consentVersion,
    this.consentedAtUtc,
    this.startedAtUtc,
    this.expiresAtUtc,
    this.templateId,
    this.templateVersion,
    this.extra = const {},
  });

  factory AdminFaceEnrollmentDto.fromJson(Object? raw) {
    final m = _asMap(raw);
    return AdminFaceEnrollmentDto(
      enrollmentId: m['enrollment_id']?.toString() ?? '',
      state: m['state']?.toString() ?? 'pending',
      device: m['device']?.toString(),
      consentReference: m['consent_reference']?.toString(),
      consentVersion: m['consent_version']?.toString(),
      consentedAtUtc: _parseUtc(m['consented_at']),
      startedAtUtc: _parseUtc(m['started_at']),
      expiresAtUtc: _parseUtc(m['expires_at']),
      templateId: m['template_id']?.toString(),
      templateVersion: m['template_version']?.toString(),
      extra: Map<String, dynamic>.from(m),
    );
  }
}

/// Metadata-only user face status & history (`GET /api/v1/admin/users/{user_id}/face`).
class AdminUserFaceSummaryDto {
  final String userId;
  final String role;
  final bool roleAllowed;
  final String? mode;
  final String status;
  final bool inProgress;
  final DateTime? sinceUtc;
  final List<Map<String, dynamic>> history;

  const AdminUserFaceSummaryDto({
    required this.userId,
    required this.role,
    required this.roleAllowed,
    this.mode,
    required this.status,
    required this.inProgress,
    this.sinceUtc,
    this.history = const [],
  });

  factory AdminUserFaceSummaryDto.fromJson(Object? raw) {
    final m = _asMap(raw);
    return AdminUserFaceSummaryDto(
      userId: m['user_id']?.toString() ?? '',
      role: m['role']?.toString() ?? '',
      roleAllowed: m['role_allowed'] == true,
      mode: m['mode']?.toString(),
      status: m['status']?.toString() ?? 'not_enrolled',
      inProgress: m['in_progress'] == true,
      sinceUtc: _parseUtc(m['since']),
      history: _asMapList(m['history']),
    );
  }
}

class AdminFaceStartRequest {
  final String? consentReference;
  final String? consentVersion;
  final String? device;

  const AdminFaceStartRequest({
    this.consentReference,
    this.consentVersion,
    this.device,
  });

  Map<String, dynamic> toJson() => {
        if (consentReference != null) 'consent_reference': consentReference,
        if (consentVersion != null) 'consent_version': consentVersion,
        if (device != null) 'device': device,
      };
}

class AdminFaceCompleteRequest {
  final String templateId;
  final String templateVersion;

  const AdminFaceCompleteRequest({
    required this.templateId,
    required this.templateVersion,
  });

  Map<String, dynamic> toJson() => {
        'template_id': templateId,
        'template_version': templateVersion,
      };
}

class AdminFaceWithdrawRequest {
  final String reasonCode;

  const AdminFaceWithdrawRequest({required this.reasonCode});

  Map<String, dynamic> toJson() => {'reason_code': reasonCode};
}

// =============================================================================
// 4. ADMIN GENERAL PASSWORD (`admin-general-password`, 3 routes)
// =============================================================================

class AdminGeneralPasswordDto {
  final bool isSet;
  final bool readable;
  final String masked;
  final int version;
  final DateTime? updatedAtUtc;
  final String? updatedByUserId;
  final int expiresAfterHours;
  final int locksAfterWrongTries;

  const AdminGeneralPasswordDto({
    required this.isSet,
    required this.readable,
    required this.masked,
    required this.version,
    this.updatedAtUtc,
    this.updatedByUserId,
    required this.expiresAfterHours,
    required this.locksAfterWrongTries,
  });

  factory AdminGeneralPasswordDto.fromJson(Object? raw) {
    final m = _asMap(raw);
    return AdminGeneralPasswordDto(
      isSet: m['set'] == true,
      readable: m['readable'] == true,
      masked: m['masked']?.toString() ?? '••••••••••••',
      version: (m['version'] as num?)?.toInt() ?? 1,
      updatedAtUtc: _parseUtc(m['updated_at']),
      updatedByUserId: m['updated_by_user_id']?.toString(),
      expiresAfterHours: (m['expires_after_hours'] as num?)?.toInt() ?? 24,
      locksAfterWrongTries: (m['locks_after_wrong_tries'] as num?)?.toInt() ?? 5,
    );
  }
}

class AdminGeneralPasswordRevealDto {
  final String password;
  final int version;

  const AdminGeneralPasswordRevealDto({
    required this.password,
    required this.version,
  });

  factory AdminGeneralPasswordRevealDto.fromJson(Object? raw) {
    final m = _asMap(raw);
    return AdminGeneralPasswordRevealDto(
      password: m['password']?.toString() ?? '',
      version: (m['version'] as num?)?.toInt() ?? 1,
    );
  }

  @override
  String toString() =>
      'AdminGeneralPasswordRevealDto(password: [REDACTED], version: $version)';
}

// =============================================================================
// 5. ADMIN PASSWORD RESETS (`admin-password-resets`, 3 routes)
// =============================================================================

class AdminPasswordResetApprovalDto {
  final bool approvalRequired;
  final String approvalId;
  final String targetUserId;
  final String requestedByUserId;
  final String status;
  final String reason;
  final DateTime? createdAtUtc;
  final DateTime? expiresAtUtc;

  const AdminPasswordResetApprovalDto({
    this.approvalRequired = true,
    required this.approvalId,
    required this.targetUserId,
    required this.requestedByUserId,
    required this.status,
    required this.reason,
    this.createdAtUtc,
    this.expiresAtUtc,
  });

  factory AdminPasswordResetApprovalDto.fromJson(Object? raw) {
    final m = _asMap(raw);
    return AdminPasswordResetApprovalDto(
      approvalRequired: m['approval_required'] != false,
      approvalId: m['approval_id']?.toString() ?? '',
      targetUserId: m['target_user_id']?.toString() ?? '',
      requestedByUserId: m['requested_by_user_id']?.toString() ?? '',
      status: m['status']?.toString() ?? 'pending',
      reason: m['reason']?.toString() ?? '',
      createdAtUtc: _parseUtc(m['created_at']),
      expiresAtUtc: _parseUtc(m['expires_at']),
    );
  }
}

class AdminPasswordResetListDto {
  final List<AdminPasswordResetApprovalDto> approvals;

  const AdminPasswordResetListDto({required this.approvals});

  factory AdminPasswordResetListDto.fromJson(Object? raw) {
    final m = _asMap(raw);
    return AdminPasswordResetListDto(
      approvals: _asMapList(m['approvals'])
          .map(AdminPasswordResetApprovalDto.fromJson)
          .toList(),
    );
  }
}

class AdminPasswordResetResultDto {
  final String userId;
  final String status;
  final int sessionsRevoked;
  final Map<String, dynamic> firstLogin;
  final String? approvalId;

  const AdminPasswordResetResultDto({
    required this.userId,
    required this.status,
    required this.sessionsRevoked,
    this.firstLogin = const {},
    this.approvalId,
  });

  factory AdminPasswordResetResultDto.fromJson(Object? raw) {
    final m = _asMap(raw);
    return AdminPasswordResetResultDto(
      userId: m['user_id']?.toString() ?? '',
      status: m['status']?.toString() ?? '',
      sessionsRevoked: (m['sessions_revoked'] as num?)?.toInt() ?? 0,
      firstLogin: _asMap(m['first_login']),
      approvalId: m['approval_id']?.toString(),
    );
  }
}

// =============================================================================
// 6. ADMIN USERS (`admin-users` 15), GUARDS (`admin-guards` 8), GUESTS (`admin-guests` 5)
// =============================================================================

class AdminUserDto {
  final String userId;
  final String universityId;
  final String fullName;
  final String role;
  final String? email;
  final bool emailVerified;
  final String? buildingId;
  final String? displayCode;
  final String? status;
  final String? statusReason;
  final Map<String, dynamic> extra;

  const AdminUserDto({
    required this.userId,
    required this.universityId,
    required this.fullName,
    required this.role,
    this.email,
    this.emailVerified = false,
    this.buildingId,
    this.displayCode,
    this.status,
    this.statusReason,
    this.extra = const {},
  });

  factory AdminUserDto.fromJson(Object? raw) {
    final m = _asMap(raw);
    return AdminUserDto(
      userId: m['user_id']?.toString() ?? '',
      universityId: m['university_id']?.toString() ?? '',
      fullName: m['full_name']?.toString() ?? '',
      role: m['role']?.toString() ?? '',
      email: m['email']?.toString(),
      emailVerified: m['email_verified'] == true,
      buildingId: m['building_id']?.toString(),
      displayCode: m['display_code']?.toString(),
      status: m['status']?.toString(),
      statusReason: m['status_reason']?.toString(),
      extra: Map<String, dynamic>.from(m),
    );
  }
}

class AdminUsersListDto {
  final int total;
  final int limit;
  final int offset;
  final List<AdminUserDto> users;

  const AdminUsersListDto({
    required this.total,
    required this.limit,
    required this.offset,
    required this.users,
  });

  factory AdminUsersListDto.fromJson(Object? raw) {
    final m = _asMap(raw);
    final users = _asMapList(m['users']).map(AdminUserDto.fromJson).toList();
    return AdminUsersListDto(
      total: (m['total'] as num?)?.toInt() ?? users.length,
      limit: (m['limit'] as num?)?.toInt() ?? 50,
      offset: (m['offset'] as num?)?.toInt() ?? 0,
      users: users,
    );
  }
}

class AdminCreateUserRequest {
  final String universityId;
  final String email;
  final String role;
  final String fullName;
  final String? buildingId;
  final Map<String, dynamic>? faceEnrollment;
  final Map<String, dynamic>? vehicle;

  const AdminCreateUserRequest({
    required this.universityId,
    required this.email,
    required this.role,
    required this.fullName,
    this.buildingId,
    this.faceEnrollment,
    this.vehicle,
  });

  Map<String, dynamic> toJson() => {
        'university_id': universityId,
        'email': email,
        'role': role,
        'full_name': fullName,
        if (buildingId != null) 'building_id': buildingId,
        if (faceEnrollment != null) 'face_enrollment': faceEnrollment,
        if (vehicle != null) 'vehicle': vehicle,
      };
}

class AdminCreateGuardRequest {
  final String universityId;
  final String email;
  final String fullName;
  final String? buildingId;
  final Map<String, dynamic>? faceEnrollment;

  const AdminCreateGuardRequest({
    required this.universityId,
    required this.email,
    required this.fullName,
    this.buildingId,
    this.faceEnrollment,
  });

  Map<String, dynamic> toJson() => {
        'university_id': universityId,
        'email': email,
        'full_name': fullName,
        if (buildingId != null) 'building_id': buildingId,
        if (faceEnrollment != null) 'face_enrollment': faceEnrollment,
      };
}

class AdminUpdateUserRequest {
  final String? fullName;
  final String? email;
  final String? buildingId;

  const AdminUpdateUserRequest({
    this.fullName,
    this.email,
    this.buildingId,
  });

  Map<String, dynamic> toJson() => {
        if (fullName != null) 'full_name': fullName,
        if (email != null) 'email': email,
        if (buildingId != null) 'building_id': buildingId,
      };
}

class AdminAddUserVehicleRequest {
  final String vehicleType;
  final String? plate;
  final String? rfidUid;
  final String? tagRef;

  const AdminAddUserVehicleRequest({
    required this.vehicleType,
    this.plate,
    this.rfidUid,
    this.tagRef,
  });

  Map<String, dynamic> toJson() => {
        'vehicle_type': vehicleType,
        if (plate != null) 'plate': plate,
        if (rfidUid != null) 'rfid_uid': rfidUid,
        if (tagRef != null) 'tag_ref': tagRef,
      };
}

class AdminAddUserVehicleResponse {
  final String vehicleId;
  final String vehicleType;
  final String? plate;
  final String status;
  final Map<String, dynamic>? rfid;

  const AdminAddUserVehicleResponse({
    required this.vehicleId,
    required this.vehicleType,
    this.plate,
    required this.status,
    this.rfid,
  });

  factory AdminAddUserVehicleResponse.fromJson(Object? raw) {
    final m = _asMap(raw);
    return AdminAddUserVehicleResponse(
      vehicleId: m['vehicle_id']?.toString() ?? '',
      vehicleType: m['vehicle_type']?.toString() ?? 'car',
      plate: m['plate']?.toString(),
      status: m['status']?.toString() ?? 'approved',
      rfid: m['rfid'] is Map ? _asMap(m['rfid']) : null,
    );
  }
}

class AdminUserFirstLoginDto {
  final Map<String, dynamic> firstLogin;

  const AdminUserFirstLoginDto({required this.firstLogin});

  factory AdminUserFirstLoginDto.fromJson(Object? raw) {
    final m = _asMap(raw);
    return AdminUserFirstLoginDto(
      firstLogin: m['first_login'] is Map ? _asMap(m['first_login']) : m,
    );
  }
}

class AdminUserStatusDto {
  final String userId;
  final String universityId;
  final String role;
  final String status;
  final String? statusReason;
  final String? email;
  final bool emailVerified;
  final DateTime? passwordSetAtUtc;

  const AdminUserStatusDto({
    required this.userId,
    required this.universityId,
    required this.role,
    required this.status,
    this.statusReason,
    this.email,
    this.emailVerified = false,
    this.passwordSetAtUtc,
  });

  factory AdminUserStatusDto.fromJson(Object? raw) {
    final m = _asMap(raw);
    return AdminUserStatusDto(
      userId: m['user_id']?.toString() ?? '',
      universityId: m['university_id']?.toString() ?? '',
      role: m['role']?.toString() ?? '',
      status: m['status']?.toString() ?? '',
      statusReason: m['status_reason']?.toString(),
      email: m['email']?.toString(),
      emailVerified: m['email_verified'] == true,
      passwordSetAtUtc: _parseUtc(m['password_set_at']),
    );
  }
}

// =============================================================================
// 7. ADMIN GUEST VISITS (`admin-guest-visits`, 6 routes)
// =============================================================================

/// Contract 1.1.0 Admin Guest Visit DTO.
/// Security invariant: NEVER parses or exposes any `BSUAL-0000` pass code.
class AdminGuestVisitDto {
  final String visitId;
  final String? guestUserId;
  final String guestName;
  final String? guestEmail;
  final String? visitDate;
  final DateTime? arrivalAtUtc;
  final DateTime? departureAtUtc;
  final DateTime? validFromUtc;
  final DateTime? validUntilUtc;
  final String? host;
  final String? purpose;
  final String? vehicleType;
  final String? plate;
  final String status;
  final bool overdue;
  final String? reason;
  final Map<String, dynamic> extra;

  const AdminGuestVisitDto({
    required this.visitId,
    this.guestUserId,
    required this.guestName,
    this.guestEmail,
    this.visitDate,
    this.arrivalAtUtc,
    this.departureAtUtc,
    this.validFromUtc,
    this.validUntilUtc,
    this.host,
    this.purpose,
    this.vehicleType,
    this.plate,
    required this.status,
    this.overdue = false,
    this.reason,
    this.extra = const {},
  });

  factory AdminGuestVisitDto.fromJson(Object? raw) {
    final m = Map<String, dynamic>.from(_asMap(raw));
    // Strip any accidental pass code fields defensively so Admin UI never sees them.
    m.remove('code');
    m.remove('pass_code');
    m.remove('guest_code');
    return AdminGuestVisitDto(
      visitId: (m['visit_id'] ?? m['visit_request_id'] ?? '').toString(),
      guestUserId: (m['guest_user_id'] ?? m['guest_account_id'])?.toString(),
      guestName: (m['guest_name'] ?? m['guest_full_name'] ?? '').toString(),
      guestEmail: m['guest_email']?.toString(),
      visitDate: m['visit_date']?.toString(),
      arrivalAtUtc: _parseUtc(m['arrival_at']),
      departureAtUtc: _parseUtc(m['departure_at']),
      validFromUtc: _parseUtc(m['valid_from'] ?? m['window_start']),
      validUntilUtc: _parseUtc(m['valid_until'] ?? m['window_end']),
      host: (m['host'] ?? m['host_name'])?.toString(),
      purpose: m['purpose']?.toString(),
      vehicleType: m['vehicle_type']?.toString(),
      plate: (m['plate'] ?? m['plate_number'])?.toString(),
      status: m['status']?.toString() ?? 'pending',
      overdue: m['overdue'] == true,
      reason: (m['reason'] ?? m['rejection_reason'])?.toString(),
      extra: m,
    );
  }
}

class AdminGuestVisitsListDto {
  final int total;
  final int limit;
  final int offset;
  final List<AdminGuestVisitDto> visits;

  const AdminGuestVisitsListDto({
    required this.total,
    required this.limit,
    required this.offset,
    required this.visits,
  });

  factory AdminGuestVisitsListDto.fromJson(Object? raw) {
    final m = _asMap(raw);
    final rawList = m['visits'] ?? m['items'] ?? m['guest_visits'];
    final visits = _asMapList(rawList).map(AdminGuestVisitDto.fromJson).toList();
    return AdminGuestVisitsListDto(
      total: (m['total'] as num?)?.toInt() ?? visits.length,
      limit: (m['limit'] as num?)?.toInt() ?? 50,
      offset: (m['offset'] as num?)?.toInt() ?? 0,
      visits: visits,
    );
  }
}

// =============================================================================
// 8. ADMIN VEHICLES (`admin-vehicles`, 7 routes)
// =============================================================================

class AdminVehicleDto {
  final String vehicleId;
  final String displayCode;
  final String vehicleType;
  final String? plate;
  final String status;
  final bool countsAtGate;
  final String? make;
  final String? model;
  final String? color;
  final String? ownerUserId;
  final String? ownerName;
  final Map<String, dynamic> extra;

  const AdminVehicleDto({
    required this.vehicleId,
    required this.displayCode,
    required this.vehicleType,
    this.plate,
    required this.status,
    required this.countsAtGate,
    this.make,
    this.model,
    this.color,
    this.ownerUserId,
    this.ownerName,
    this.extra = const {},
  });

  factory AdminVehicleDto.fromJson(Object? raw) {
    final m = _asMap(raw);
    return AdminVehicleDto(
      vehicleId: m['vehicle_id']?.toString() ?? '',
      displayCode: m['display_code']?.toString() ?? '',
      vehicleType: m['vehicle_type']?.toString() ?? 'car',
      plate: m['plate']?.toString(),
      status: m['status']?.toString() ?? 'pending',
      countsAtGate: m['counts_at_gate'] == true,
      make: m['make']?.toString(),
      model: m['model']?.toString(),
      color: m['color']?.toString(),
      ownerUserId: m['owner_user_id']?.toString(),
      ownerName: m['owner_name']?.toString(),
      extra: Map<String, dynamic>.from(m),
    );
  }
}

class AdminVehiclesListDto {
  final int total;
  final int limit;
  final int offset;
  final List<AdminVehicleDto> vehicles;

  const AdminVehiclesListDto({
    required this.total,
    required this.limit,
    required this.offset,
    required this.vehicles,
  });

  factory AdminVehiclesListDto.fromJson(Object? raw) {
    final m = _asMap(raw);
    final rawList = m['vehicles'] ?? m['items'];
    final vehicles = _asMapList(rawList).map(AdminVehicleDto.fromJson).toList();
    return AdminVehiclesListDto(
      total: (m['total'] as num?)?.toInt() ?? vehicles.length,
      limit: (m['limit'] as num?)?.toInt() ?? 50,
      offset: (m['offset'] as num?)?.toInt() ?? 0,
      vehicles: vehicles,
    );
  }
}

class AdminVehicleUpdateRequest {
  final String? vehicleType;
  final String? plate;
  final String? make;
  final String? model;
  final String? color;

  const AdminVehicleUpdateRequest({
    this.vehicleType,
    this.plate,
    this.make,
    this.model,
    this.color,
  });

  Map<String, dynamic> toJson() => {
        if (vehicleType != null) 'vehicle_type': vehicleType,
        if (plate != null) 'plate': plate,
        if (make != null) 'make': make,
        if (model != null) 'model': model,
        if (color != null) 'color': color,
      };
}

class AdminVehicleTransferRequest {
  final String ownerUserId;
  final String reason;

  const AdminVehicleTransferRequest({
    required this.ownerUserId,
    required this.reason,
  });

  Map<String, dynamic> toJson() => {
        'owner_user_id': ownerUserId,
        'reason': reason,
      };
}

// =============================================================================
// 9. ADMIN RFID (`admin-rfid`, 11 routes)
// =============================================================================

class AdminRfidCredentialDto {
  final String credentialId;
  final String status;
  final bool countsAtGate;
  final String rfidUid;
  final String? vehicleId;
  final String? vehiclePlate;
  final String? vehicleDisplayCode;
  final String? lossKind;
  final String? replacedById;
  final String? userId;
  final String? holderName;
  final String? universityId;
  final String? tagRef;
  final Map<String, dynamic> extra;

  const AdminRfidCredentialDto({
    required this.credentialId,
    required this.status,
    required this.countsAtGate,
    required this.rfidUid,
    this.vehicleId,
    this.vehiclePlate,
    this.vehicleDisplayCode,
    this.lossKind,
    this.replacedById,
    this.userId,
    this.holderName,
    this.universityId,
    this.tagRef,
    this.extra = const {},
  });

  factory AdminRfidCredentialDto.fromJson(Object? raw) {
    final m = _asMap(raw);
    return AdminRfidCredentialDto(
      credentialId: m['credential_id']?.toString() ?? '',
      status: m['status']?.toString() ?? 'inactive',
      countsAtGate: m['counts_at_gate'] == true,
      rfidUid: m['rfid_uid']?.toString() ?? '',
      vehicleId: m['vehicle_id']?.toString(),
      vehiclePlate: m['vehicle_plate']?.toString(),
      vehicleDisplayCode: m['vehicle_display_code']?.toString(),
      lossKind: m['loss_kind']?.toString(),
      replacedById: m['replaced_by_id']?.toString(),
      userId: m['user_id']?.toString(),
      holderName: m['holder_name']?.toString(),
      universityId: m['university_id']?.toString(),
      tagRef: m['tag_ref']?.toString(),
      extra: Map<String, dynamic>.from(m),
    );
  }
}

class AdminRfidListDto {
  final int total;
  final int limit;
  final int offset;
  final List<AdminRfidCredentialDto> credentials;

  const AdminRfidListDto({
    required this.total,
    required this.limit,
    required this.offset,
    required this.credentials,
  });

  factory AdminRfidListDto.fromJson(Object? raw) {
    final m = _asMap(raw);
    final rawList = m['credentials'] ?? m['rfid'] ?? m['items'];
    final creds =
        _asMapList(rawList).map(AdminRfidCredentialDto.fromJson).toList();
    return AdminRfidListDto(
      total: (m['total'] as num?)?.toInt() ?? creds.length,
      limit: (m['limit'] as num?)?.toInt() ?? 50,
      offset: (m['offset'] as num?)?.toInt() ?? 0,
      credentials: creds,
    );
  }
}

class AdminRfidRegisterRequest {
  final String rfidUid;
  final String userId;
  final String? vehicleId;
  final String? tagRef;

  const AdminRfidRegisterRequest({
    required this.rfidUid,
    required this.userId,
    this.vehicleId,
    this.tagRef,
  });

  Map<String, dynamic> toJson() => {
        'rfid_uid': rfidUid,
        'user_id': userId,
        if (vehicleId != null) 'vehicle_id': vehicleId,
        if (tagRef != null) 'tag_ref': tagRef,
      };
}

class AdminRfidReplaceRequest {
  final String rfidUid;
  final String kind;
  final String? tagRef;

  const AdminRfidReplaceRequest({
    required this.rfidUid,
    required this.kind,
    this.tagRef,
  });

  Map<String, dynamic> toJson() => {
        'rfid_uid': rfidUid,
        'kind': kind,
        if (tagRef != null) 'tag_ref': tagRef,
      };
}

class AdminRfidRequestDto {
  final String requestId;
  final String kind;
  final String status;
  final String userId;
  final String? universityId;
  final String? rfidCredentialId;
  final String? vehicleId;
  final String? note;
  final String? resolution;

  const AdminRfidRequestDto({
    required this.requestId,
    required this.kind,
    required this.status,
    required this.userId,
    this.universityId,
    this.rfidCredentialId,
    this.vehicleId,
    this.note,
    this.resolution,
  });

  factory AdminRfidRequestDto.fromJson(Object? raw) {
    final m = _asMap(raw);
    return AdminRfidRequestDto(
      requestId: m['request_id']?.toString() ?? '',
      kind: m['kind']?.toString() ?? '',
      status: m['status']?.toString() ?? 'open',
      userId: m['user_id']?.toString() ?? '',
      universityId: m['university_id']?.toString(),
      rfidCredentialId: m['rfid_credential_id']?.toString(),
      vehicleId: m['vehicle_id']?.toString(),
      note: m['note']?.toString(),
      resolution: m['resolution']?.toString(),
    );
  }
}

class AdminRfidRequestsListDto {
  final int total;
  final int limit;
  final int offset;
  final List<AdminRfidRequestDto> requests;

  const AdminRfidRequestsListDto({
    required this.total,
    required this.limit,
    required this.offset,
    required this.requests,
  });

  factory AdminRfidRequestsListDto.fromJson(Object? raw) {
    final m = _asMap(raw);
    final list =
        _asMapList(m['requests']).map(AdminRfidRequestDto.fromJson).toList();
    return AdminRfidRequestsListDto(
      total: (m['total'] as num?)?.toInt() ?? list.length,
      limit: (m['limit'] as num?)?.toInt() ?? 50,
      offset: (m['offset'] as num?)?.toInt() ?? 0,
      requests: list,
    );
  }
}

class AdminRfidCloseRequest {
  final String status;
  final String resolution;

  const AdminRfidCloseRequest({
    required this.status,
    required this.resolution,
  });

  Map<String, dynamic> toJson() => {
        'status': status,
        'resolution': resolution,
      };
}

// =============================================================================
// 10. ADMIN PARKING (`admin-parking` 16) + PARKING (`parking` 5)
// =============================================================================

class AdminParkingSlotDto {
  final String spaceId;
  final String spaceCode;
  final String label;
  final String lotCode;
  final String compatibility;
  final String state;
  final String category;
  final bool sensed;
  final bool pwd;
  final bool active;
  final bool maintenance;
  final Map<String, dynamic> extra;

  const AdminParkingSlotDto({
    required this.spaceId,
    required this.spaceCode,
    required this.label,
    required this.lotCode,
    required this.compatibility,
    required this.state,
    required this.category,
    required this.sensed,
    this.pwd = false,
    this.active = true,
    this.maintenance = false,
    this.extra = const {},
  });

  /// Camera-sensed slots (`sensed == true`) cannot be manually toggled.
  bool get canManualToggle => !sensed;

  /// Offline/unknown or maintenance/inactive slots are NEVER allocatable.
  bool get isAllocatable =>
      active && !maintenance && state == 'available';

  factory AdminParkingSlotDto.fromJson(Object? raw) {
    final m = _asMap(raw);
    return AdminParkingSlotDto(
      spaceId: m['space_id']?.toString() ?? '',
      spaceCode: m['space_code']?.toString() ?? '',
      label: (m['label'] ?? m['slot_label'] ?? '').toString(),
      lotCode: m['lot_code']?.toString() ?? '',
      compatibility: m['compatibility']?.toString() ?? 'car_only',
      state: (m['state'] ?? m['physical_status'] ?? 'unknown').toString(),
      category: (m['category'] ?? m['slot_category'] ?? 'formal').toString(),
      sensed: m['sensed'] == true,
      pwd: m['pwd'] == true || m['pwd'] == 'yes' || m['is_accessible_pwd'] == true,
      active: m['active'] != false && m['is_active'] != false,
      maintenance: m['maintenance'] == true,
      extra: Map<String, dynamic>.from(m),
    );
  }

  SpaceDto toSpaceDto() => SpaceDto(
        spaceId: spaceId,
        spaceCode: spaceCode,
        lotCode: lotCode,
        slotLabel: label,
        slotCategory: SpaceSlotCategory.fromWire(category),
        isAccessiblePwd: pwd,
        compatibility: compatibility,
        physicalStatus: state == 'unknown' ? 'unknown' : state,
        allocationStatus: 'unassigned',
        isBayActive: active && !maintenance,
      );
}

class AdminParkingLotDto {
  final String lotCode;
  final String name;
  final String kind;
  final String status;
  final bool enabled;
  final int? capacity;
  final bool sensed;
  final List<AdminParkingSlotDto> slots;
  final Map<String, dynamic> extra;

  const AdminParkingLotDto({
    required this.lotCode,
    required this.name,
    required this.kind,
    required this.status,
    required this.enabled,
    this.capacity,
    required this.sensed,
    this.slots = const [],
    this.extra = const {},
  });

  factory AdminParkingLotDto.fromJson(Object? raw) {
    final m = _asMap(raw);
    return AdminParkingLotDto(
      lotCode: m['lot_code']?.toString() ?? '',
      name: m['name']?.toString() ?? '',
      kind: m['kind']?.toString() ?? 'standard',
      status: m['status']?.toString() ?? 'active',
      enabled: m['enabled'] != false,
      capacity: (m['capacity'] as num?)?.toInt(),
      sensed: m['sensed'] == true,
      slots: _asMapList(m['slots']).map(AdminParkingSlotDto.fromJson).toList(),
      extra: Map<String, dynamic>.from(m),
    );
  }
}

class AdminParkingLotsListDto {
  final List<AdminParkingLotDto> lots;

  const AdminParkingLotsListDto({required this.lots});

  factory AdminParkingLotsListDto.fromJson(Object? raw) {
    final m = _asMap(raw);
    final rawList = m['lots'] ?? (raw is List ? raw : const []);
    return AdminParkingLotsListDto(
      lots: _asMapList(rawList).map(AdminParkingLotDto.fromJson).toList(),
    );
  }
}

class AdminParkingLotCreateRequest {
  final String lotCode;
  final String name;
  final String? kind;
  final String? status;
  final int? capacity;

  const AdminParkingLotCreateRequest({
    required this.lotCode,
    required this.name,
    this.kind,
    this.status,
    this.capacity,
  });

  Map<String, dynamic> toJson() => {
        'lot_code': lotCode,
        'name': name,
        if (kind != null) 'kind': kind,
        if (status != null) 'status': status,
        if (capacity != null) 'capacity': capacity,
      };
}

class AdminParkingLotUpdateRequest {
  final String? name;
  final String? status;
  final String? kind;
  final int? capacity;

  const AdminParkingLotUpdateRequest({
    this.name,
    this.status,
    this.kind,
    this.capacity,
  });

  Map<String, dynamic> toJson() => {
        if (name != null) 'name': name,
        if (status != null) 'status': status,
        if (kind != null) 'kind': kind,
        if (capacity != null) 'capacity': capacity,
      };
}

class AdminParkingSlotsListDto {
  final int total;
  final int limit;
  final int offset;
  final List<AdminParkingSlotDto> slots;

  const AdminParkingSlotsListDto({
    required this.total,
    required this.limit,
    required this.offset,
    required this.slots,
  });

  factory AdminParkingSlotsListDto.fromJson(Object? raw) {
    final m = _asMap(raw);
    final list =
        _asMapList(m['slots']).map(AdminParkingSlotDto.fromJson).toList();
    return AdminParkingSlotsListDto(
      total: (m['total'] as num?)?.toInt() ?? list.length,
      limit: (m['limit'] as num?)?.toInt() ?? 50,
      offset: (m['offset'] as num?)?.toInt() ?? 0,
      slots: list,
    );
  }
}

class AdminParkingSlotCreateRequest {
  final String lotCode;
  final String label;
  final String compatibility;
  final String? category;

  const AdminParkingSlotCreateRequest({
    required this.lotCode,
    required this.label,
    required this.compatibility,
    this.category,
  });

  Map<String, dynamic> toJson() => {
        'lot_code': lotCode,
        'label': label,
        'compatibility': compatibility,
        if (category != null) 'category': category,
      };
}

class AdminParkingSlotUpdateRequest {
  final String? compatibility;
  final String? category;
  final bool? active;
  final bool? maintenance;

  const AdminParkingSlotUpdateRequest({
    this.compatibility,
    this.category,
    this.active,
    this.maintenance,
  });

  Map<String, dynamic> toJson() => {
        if (compatibility != null) 'compatibility': compatibility,
        if (category != null) 'category': category,
        if (active != null) 'active': active,
        if (maintenance != null) 'maintenance': maintenance,
      };
}

class AdminSlotTableDto {
  final List<String> columns;
  final List<Map<String, dynamic>> slots;

  const AdminSlotTableDto({
    required this.columns,
    required this.slots,
  });

  factory AdminSlotTableDto.fromJson(Object? raw) {
    final m = _asMap(raw);
    return AdminSlotTableDto(
      columns: _asStringList(m['columns']),
      slots: _asMapList(m['slots']),
    );
  }
}

class AdminParkingAssignmentsListDto {
  final int total;
  final int limit;
  final int offset;
  final List<Map<String, dynamic>> assignments;

  const AdminParkingAssignmentsListDto({
    required this.total,
    required this.limit,
    required this.offset,
    required this.assignments,
  });

  factory AdminParkingAssignmentsListDto.fromJson(Object? raw) {
    final m = _asMap(raw);
    final items = _asMapList(m['assignments']);
    return AdminParkingAssignmentsListDto(
      total: (m['total'] as num?)?.toInt() ?? items.length,
      limit: (m['limit'] as num?)?.toInt() ?? 50,
      offset: (m['offset'] as num?)?.toInt() ?? 0,
      assignments: items,
    );
  }
}

class AdminParkingAssignmentMutationDto {
  final Map<String, dynamic>? released;
  final Map<String, dynamic>? newAssignment;

  const AdminParkingAssignmentMutationDto({
    this.released,
    this.newAssignment,
  });

  factory AdminParkingAssignmentMutationDto.fromJson(Object? raw) {
    final m = _asMap(raw);
    return AdminParkingAssignmentMutationDto(
      released: m['released'] is Map ? _asMap(m['released']) : null,
      newAssignment:
          m['new_assignment'] is Map ? _asMap(m['new_assignment']) : null,
    );
  }
}

class AdminParkingConflictsDto {
  final List<Map<String, dynamic>> conflicts;
  final int rulesVersion;

  const AdminParkingConflictsDto({
    required this.conflicts,
    required this.rulesVersion,
  });

  factory AdminParkingConflictsDto.fromJson(Object? raw) {
    final m = _asMap(raw);
    return AdminParkingConflictsDto(
      conflicts: _asMapList(m['conflicts']),
      rulesVersion: (m['rules_version'] as num?)?.toInt() ?? 1,
    );
  }
}

class AdminParkingRulesSaveRequest {
  final int version;
  final Map<String, dynamic> rules;

  const AdminParkingRulesSaveRequest({
    required this.version,
    required this.rules,
  });

  Map<String, dynamic> toJson() => {
        'version': version,
        'rules': rules,
      };
}

class ParkingLotSpacesDto {
  final String lotCode;
  final List<SpaceDto> spaces;

  const ParkingLotSpacesDto({
    required this.lotCode,
    required this.spaces,
  });

  factory ParkingLotSpacesDto.fromJson(Object? raw) {
    final m = _asMap(raw);
    return ParkingLotSpacesDto(
      lotCode: m['lot_code']?.toString() ?? '',
      spaces: _asMapList(m['spaces']).map(SpaceDto.fromJson).toList(),
    );
  }
}

class ParkingMapsListDto {
  final List<Map<String, dynamic>> lots;

  const ParkingMapsListDto({required this.lots});

  factory ParkingMapsListDto.fromJson(Object? raw) {
    final m = _asMap(raw);
    return ParkingMapsListDto(lots: _asMapList(m['lots']));
  }
}

class MyParkingAssignmentDto {
  final Map<String, dynamic>? assignment;

  const MyParkingAssignmentDto({this.assignment});

  factory MyParkingAssignmentDto.fromJson(Object? raw) {
    final m = _asMap(raw);
    return MyParkingAssignmentDto(
      assignment: m['assignment'] is Map ? _asMap(m['assignment']) : null,
    );
  }
}

// =============================================================================
// 11. ADMIN REPORTS (`admin-reports`, 17 routes)
// =============================================================================

/// All 9 official Contract 1.1.0 report endpoints with exact `status` filter rules.
enum ContractReportType {
  access('access', 'Access', {}),
  cases('cases', 'Review Cases', {'open', 'claimed', 'resolved', 'expired'}),
  devices('devices', 'Devices', {}),
  guards('guards', 'Guards', {}),
  guests('guests', 'Guests', {'pending', 'approved', 'rejected', 'cancelled', 'expired'}),
  parking('parking', 'Parking', {}),
  rfid('rfid', 'RFID', {'active', 'inactive', 'revoked'}),
  users('users', 'Users', {'active', 'pending', 'suspended', 'deactivated', 'no_account'}),
  vehicles('vehicles', 'Vehicles', {'pending', 'approved', 'rejected', 'deactivated', 'unregistered'});

  final String wireValue;
  final String label;
  final Set<String> allowedStatuses;

  const ContractReportType(this.wireValue, this.label, this.allowedStatuses);

  /// `access`, `devices`, `guards`, and `parking` MUST NOT send `status` (backend returns `422 STATUS_FILTER`).
  bool get supportsStatusFilter => allowedStatuses.isNotEmpty;

  bool isValidStatus(String? status) {
    if (status == null || status.trim().isEmpty || status.toLowerCase() == 'all') {
      return true;
    }
    if (!supportsStatusFilter) return false;
    return allowedStatuses.contains(status.trim().toLowerCase());
  }

  /// Sanitizes a status value for wire transmission: returns `null` when unsupported or `"All"`.
  String? sanitizeStatusForWire(String? rawStatus) {
    if (!supportsStatusFilter) return null;
    final clean = rawStatus?.trim().toLowerCase();
    if (clean == null || clean.isEmpty || clean == 'all') return null;
    if (!allowedStatuses.contains(clean)) {
      throw ArgumentError(
        'Invalid status "$rawStatus" for report "$wireValue". Allowed: ${allowedStatuses.join(', ')}',
      );
    }
    return clean;
  }

  static ContractReportType fromWire(String value) {
    final norm = value.trim().toLowerCase();
    for (final r in values) {
      if (r.wireValue == norm) return r;
    }
    throw ArgumentError('Unknown Contract 1.1.0 report type "$value".');
  }
}

class AdminReportQuery {
  final String? from;
  final String? to;
  final String? group;
  final String? lot;
  final String? role;
  final String? vehicleType;
  final bool? excludeTestData;
  final bool? fullDetails;
  final String? status;
  final int? limit;
  final int? offset;

  const AdminReportQuery({
    this.from,
    this.to,
    this.group,
    this.lot,
    this.role,
    this.vehicleType,
    this.excludeTestData,
    this.fullDetails,
    this.status,
    this.limit,
    this.offset,
  });

  Map<String, dynamic> toQueryParameters(ContractReportType report) {
    final sanitizedStatus = report.sanitizeStatusForWire(status);
    return <String, dynamic>{
      if (from != null && from!.isNotEmpty) 'from': from,
      if (to != null && to!.isNotEmpty) 'to': to,
      if (group != null && group!.isNotEmpty) 'group': group,
      if (lot != null && lot!.isNotEmpty && lot != 'All') 'lot': lot,
      if (role != null && role!.isNotEmpty && role != 'All') 'role': role,
      if (vehicleType != null && vehicleType!.isNotEmpty)
        'vehicle_type': vehicleType,
      if (excludeTestData != null) 'exclude_test_data': excludeTestData,
      if (fullDetails != null) 'full_details': fullDetails,
      if (sanitizedStatus != null) 'status': sanitizedStatus,
      if (limit != null) 'limit': limit,
      if (offset != null) 'offset': offset,
    };
  }
}

class AdminReportExportRequest {
  final String format; // 'csv' | 'pdf' | 'json'
  final String? from;
  final String? to;
  final String? group;
  final String? lot;
  final String? role;
  final String? vehicleType;
  final bool? excludeTestData;
  final bool? fullDetails;
  final String? reason;
  final String? status;

  const AdminReportExportRequest({
    required this.format,
    this.from,
    this.to,
    this.group,
    this.lot,
    this.role,
    this.vehicleType,
    this.excludeTestData,
    this.fullDetails,
    this.reason,
    this.status,
  });

  /// Serializes exact Contract 1.1.0 export request body, automatically omitting
  /// `status` on reports where `status` is forbidden (`access`, `devices`, `guards`, `parking`).
  Map<String, dynamic> toJsonForReport(ContractReportType report) {
    final sanitizedStatus = report.sanitizeStatusForWire(status);
    return <String, dynamic>{
      'format': format,
      if (from != null) 'from': from,
      if (to != null) 'to': to,
      if (group != null) 'group': group,
      if (lot != null && lot != 'All') 'lot': lot,
      if (role != null && role != 'All') 'role': role,
      if (vehicleType != null) 'vehicle_type': vehicleType,
      if (excludeTestData != null) 'exclude_test_data': excludeTestData,
      if (fullDetails != null) 'full_details': fullDetails,
      if (reason != null) 'reason': reason,
      if (sanitizedStatus != null) 'status': sanitizedStatus,
    };
  }
}

class AdminReportExportJobDto {
  final String exportId;
  final String report;
  final String format;
  final String status; // 'queued' | 'running' | 'ready' | 'failed'
  final Map<String, dynamic> filters;
  final bool fullDetails;
  final int? rowCount;
  final String? fileName;
  final Map<String, dynamic> extra;

  const AdminReportExportJobDto({
    required this.exportId,
    required this.report,
    required this.format,
    required this.status,
    this.filters = const {},
    this.fullDetails = false,
    this.rowCount,
    this.fileName,
    this.extra = const {},
  });

  bool get isReady => status.toLowerCase() == 'ready';
  bool get isFailed => status.toLowerCase() == 'failed';

  factory AdminReportExportJobDto.fromJson(Object? raw) {
    final m = _asMap(raw);
    return AdminReportExportJobDto(
      exportId: m['export_id']?.toString() ?? '',
      report: m['report']?.toString() ?? '',
      format: m['format']?.toString() ?? 'csv',
      status: m['status']?.toString() ?? 'queued',
      filters: _asMap(m['filters']),
      fullDetails: m['full_details'] == true,
      rowCount: (m['row_count'] as num?)?.toInt(),
      fileName: m['file_name']?.toString(),
      extra: Map<String, dynamic>.from(m),
    );
  }
}

class AdminReportPresetDto {
  final String presetId;
  final String name;
  final String report;
  final Map<String, dynamic> filters;
  final DateTime? createdAtUtc;
  final DateTime? updatedAtUtc;

  const AdminReportPresetDto({
    required this.presetId,
    required this.name,
    required this.report,
    required this.filters,
    this.createdAtUtc,
    this.updatedAtUtc,
  });

  factory AdminReportPresetDto.fromJson(Object? raw) {
    final m = _asMap(raw);
    return AdminReportPresetDto(
      presetId: m['preset_id']?.toString() ?? '',
      name: m['name']?.toString() ?? '',
      report: m['report']?.toString() ?? '',
      filters: _asMap(m['filters']),
      createdAtUtc: _parseUtc(m['created_at']),
      updatedAtUtc: _parseUtc(m['updated_at']),
    );
  }
}

class AdminReportPresetCreateRequest {
  final String name;
  final String report;
  final Map<String, dynamic> filters;

  const AdminReportPresetCreateRequest({
    required this.name,
    required this.report,
    required this.filters,
  });

  Map<String, dynamic> toJson() => {
        'name': name,
        'report': report,
        'filters': filters,
      };
}

class AdminReportPresetDeleteDto {
  final String presetId;
  final bool deleted;

  const AdminReportPresetDeleteDto({
    required this.presetId,
    required this.deleted,
  });

  factory AdminReportPresetDeleteDto.fromJson(Object? raw) {
    final m = _asMap(raw);
    return AdminReportPresetDeleteDto(
      presetId: m['preset_id']?.toString() ?? '',
      deleted: m['deleted'] == true,
    );
  }
}

// =============================================================================
// 12. ADMIN REVIEWS (`admin-reviews` 1) & ADMIN HISTORY (`admin-history` 3)
// =============================================================================

class AdminPendingReviewsListDto {
  final int total;
  final int limit;
  final int offset;
  final List<Map<String, dynamic>> reviews;

  const AdminPendingReviewsListDto({
    required this.total,
    required this.limit,
    required this.offset,
    required this.reviews,
  });

  factory AdminPendingReviewsListDto.fromJson(Object? raw) {
    final m = _asMap(raw);
    final items = _asMapList(m['reviews']);
    return AdminPendingReviewsListDto(
      total: (m['total'] as num?)?.toInt() ?? items.length,
      limit: (m['limit'] as num?)?.toInt() ?? 50,
      offset: (m['offset'] as num?)?.toInt() ?? 0,
      reviews: items,
    );
  }
}

class AdminHistoryAttemptDto {
  final String attemptId;
  final DateTime? occurredAtUtc;
  final String direction;
  final String? vehicleType;
  final String? plate;
  final String? vehicleId;
  final String? gateId;
  final String? laneId;
  final Map<String, dynamic> extra;

  const AdminHistoryAttemptDto({
    required this.attemptId,
    this.occurredAtUtc,
    required this.direction,
    this.vehicleType,
    this.plate,
    this.vehicleId,
    this.gateId,
    this.laneId,
    this.extra = const {},
  });

  factory AdminHistoryAttemptDto.fromJson(Object? raw) {
    final m = _asMap(raw);
    return AdminHistoryAttemptDto(
      attemptId: m['attempt_id']?.toString() ?? '',
      occurredAtUtc: _parseUtc(m['occurred_at']),
      direction: m['direction']?.toString() ?? 'entry',
      vehicleType: m['vehicle_type']?.toString(),
      plate: m['plate']?.toString(),
      vehicleId: m['vehicle_id']?.toString(),
      gateId: m['gate_id']?.toString(),
      laneId: m['lane_id']?.toString(),
      extra: Map<String, dynamic>.from(m),
    );
  }
}

class AdminDeniedHistoryListDto {
  final int total;
  final int limit;
  final int offset;
  final List<AdminHistoryAttemptDto> events;

  const AdminDeniedHistoryListDto({
    required this.total,
    required this.limit,
    required this.offset,
    required this.events,
  });

  factory AdminDeniedHistoryListDto.fromJson(Object? raw) {
    final m = _asMap(raw);
    final list =
        _asMapList(m['events']).map(AdminHistoryAttemptDto.fromJson).toList();
    return AdminDeniedHistoryListDto(
      total: (m['total'] as num?)?.toInt() ?? list.length,
      limit: (m['limit'] as num?)?.toInt() ?? 50,
      offset: (m['offset'] as num?)?.toInt() ?? 0,
      events: list,
    );
  }
}

// =============================================================================
// 13. ADMIN SYSTEM (`admin-system`, 6 routes) & SETTINGS (`admin-settings`, 3 routes)
// =============================================================================

class AdminDeadLetterListDto {
  final int total;
  final int limit;
  final int offset;
  final List<Map<String, dynamic>> deadLetters;

  const AdminDeadLetterListDto({
    required this.total,
    required this.limit,
    required this.offset,
    required this.deadLetters,
  });

  factory AdminDeadLetterListDto.fromJson(Object? raw) {
    final m = _asMap(raw);
    final list = _asMapList(m['dead_letters']);
    return AdminDeadLetterListDto(
      total: (m['total'] as num?)?.toInt() ?? list.length,
      limit: (m['limit'] as num?)?.toInt() ?? 50,
      offset: (m['offset'] as num?)?.toInt() ?? 0,
      deadLetters: list,
    );
  }
}

class AdminDeadLetterRetryDto {
  final String handoffId;
  final String state;
  final int deliveryCount;

  const AdminDeadLetterRetryDto({
    required this.handoffId,
    required this.state,
    required this.deliveryCount,
  });

  factory AdminDeadLetterRetryDto.fromJson(Object? raw) {
    final m = _asMap(raw);
    return AdminDeadLetterRetryDto(
      handoffId: m['handoff_id']?.toString() ?? '',
      state: m['state']?.toString() ?? '',
      deliveryCount: (m['delivery_count'] as num?)?.toInt() ?? 0,
    );
  }
}

class AdminSystemDeviceDto {
  final String producerId;
  final String deviceKind;
  final String? gateId;
  final String? laneId;
  final String? direction;
  final String? lotCode;
  final bool active;
  final bool online;
  final Map<String, dynamic> extra;

  const AdminSystemDeviceDto({
    required this.producerId,
    required this.deviceKind,
    this.gateId,
    this.laneId,
    this.direction,
    this.lotCode,
    required this.active,
    required this.online,
    this.extra = const {},
  });

  factory AdminSystemDeviceDto.fromJson(Object? raw) {
    final m = _asMap(raw);
    return AdminSystemDeviceDto(
      producerId: m['producer_id']?.toString() ?? '',
      deviceKind: m['device_kind']?.toString() ?? '',
      gateId: m['gate_id']?.toString(),
      laneId: m['lane_id']?.toString(),
      direction: m['direction']?.toString(),
      lotCode: m['lot_code']?.toString(),
      active: m['active'] != false,
      online: m['online'] == true,
      extra: Map<String, dynamic>.from(m),
    );
  }
}

class AdminSystemEmailConfigDto {
  final String provider;
  final String fromEmail;
  final List<String> allowedRecipients;
  final String? note;

  const AdminSystemEmailConfigDto({
    required this.provider,
    required this.fromEmail,
    required this.allowedRecipients,
    this.note,
  });

  factory AdminSystemEmailConfigDto.fromJson(Object? raw) {
    final m = _asMap(raw);
    return AdminSystemEmailConfigDto(
      provider: m['provider']?.toString() ?? '',
      fromEmail: m['from_email']?.toString() ?? '',
      allowedRecipients: _asStringList(m['allowed_recipients']),
      note: m['note']?.toString(),
    );
  }
}

class AdminSettingsSaveRequest {
  final int version;
  final String changeId;
  final Map<String, dynamic> changes;

  const AdminSettingsSaveRequest({
    required this.version,
    required this.changeId,
    required this.changes,
  });

  Map<String, dynamic> toJson() => {
        'version': version,
        'change_id': changeId,
        'changes': changes,
      };
}

class AdminSettingsHistoryDto {
  final List<Map<String, dynamic>> versions;

  const AdminSettingsHistoryDto({required this.versions});

  factory AdminSettingsHistoryDto.fromJson(Object? raw) {
    final m = _asMap(raw);
    return AdminSettingsHistoryDto(versions: _asMapList(m['versions']));
  }
}

// =============================================================================
// 14. GUARD CASES (`guard-cases`, 8 routes) & GUEST CODE (`guard-guest-code`, 5 routes)
// =============================================================================

class GuardCasesListDto {
  final int total;
  final int limit;
  final int offset;
  final List<Map<String, dynamic>> cases;

  const GuardCasesListDto({
    required this.total,
    required this.limit,
    required this.offset,
    required this.cases,
  });

  factory GuardCasesListDto.fromJson(Object? raw) {
    final m = _asMap(raw);
    final items = _asMapList(m['cases']);
    return GuardCasesListDto(
      total: (m['total'] as num?)?.toInt() ?? items.length,
      limit: (m['limit'] as num?)?.toInt() ?? 50,
      offset: (m['offset'] as num?)?.toInt() ?? 0,
      cases: items,
    );
  }
}

class GuardCaseClaimDto {
  final String caseType;
  final String caseId;
  final String claimId;
  final DateTime? claimedAtUtc;
  final DateTime? claimExpiresAtUtc;

  const GuardCaseClaimDto({
    required this.caseType,
    required this.caseId,
    required this.claimId,
    this.claimedAtUtc,
    this.claimExpiresAtUtc,
  });

  factory GuardCaseClaimDto.fromJson(Object? raw) {
    final m = _asMap(raw);
    return GuardCaseClaimDto(
      caseType: m['case_type']?.toString() ?? '',
      caseId: m['case_id']?.toString() ?? '',
      claimId: m['claim_id']?.toString() ?? '',
      claimedAtUtc: _parseUtc(m['claimed_at']),
      claimExpiresAtUtc: _parseUtc(m['claim_expires_at']),
    );
  }
}

class GuardCaseReleaseDto {
  final String caseType;
  final String caseId;
  final bool released;

  const GuardCaseReleaseDto({
    required this.caseType,
    required this.caseId,
    required this.released,
  });

  factory GuardCaseReleaseDto.fromJson(Object? raw) {
    final m = _asMap(raw);
    return GuardCaseReleaseDto(
      caseType: m['case_type']?.toString() ?? '',
      caseId: m['case_id']?.toString() ?? '',
      released: m['released'] == true,
    );
  }
}

class GuardCaseResolveRequest {
  final String decision;
  final String reason;
  final String? slotAction;

  const GuardCaseResolveRequest({
    required this.decision,
    required this.reason,
    this.slotAction,
  });

  Map<String, dynamic> toJson() => {
        'decision': decision,
        'reason': reason,
        if (slotAction != null) 'slot_action': slotAction,
      };
}

class GuardCaseResolveDto {
  final String caseType;
  final String caseId;
  final String decision;
  final String? reviewId;
  final String? decisionEventId;
  final String? direction;
  final String? gate;

  const GuardCaseResolveDto({
    required this.caseType,
    required this.caseId,
    required this.decision,
    this.reviewId,
    this.decisionEventId,
    this.direction,
    this.gate,
  });

  factory GuardCaseResolveDto.fromJson(Object? raw) {
    final m = _asMap(raw);
    return GuardCaseResolveDto(
      caseType: m['case_type']?.toString() ?? '',
      caseId: m['case_id']?.toString() ?? '',
      decision: m['decision']?.toString() ?? '',
      reviewId: m['review_id']?.toString(),
      decisionEventId: m['decision_event_id']?.toString(),
      direction: m['direction']?.toString(),
      gate: m['gate']?.toString(),
    );
  }
}

class GuardMonitorCamerasDto {
  final int offlineAfterSeconds;
  final List<Map<String, dynamic>> cameras;

  const GuardMonitorCamerasDto({
    required this.offlineAfterSeconds,
    required this.cameras,
  });

  factory GuardMonitorCamerasDto.fromJson(Object? raw) {
    final m = _asMap(raw);
    return GuardMonitorCamerasDto(
      offlineAfterSeconds: (m['offline_after_seconds'] as num?)?.toInt() ??
          Contract110Constants.cameraOfflineAfterSeconds,
      cameras: _asMapList(m['cameras']),
    );
  }
}

class GuardMonitorEventsDto {
  final List<Map<String, dynamic>> events;

  const GuardMonitorEventsDto({required this.events});

  factory GuardMonitorEventsDto.fromJson(Object? raw) {
    final m = _asMap(raw);
    return GuardMonitorEventsDto(events: _asMapList(m['events']));
  }
}

class GuardGuestCodeResultDto {
  final String visitId;
  final String guestName;
  final String? visitDate;
  final DateTime? arrivalAtUtc;
  final DateTime? departureAtUtc;
  final DateTime? validFromUtc;
  final DateTime? validUntilUtc;
  final String? host;
  final String? vehicleType;
  final String? plate;
  final String? status;
  final bool overdue;
  final Map<String, dynamic> extra;

  const GuardGuestCodeResultDto({
    required this.visitId,
    required this.guestName,
    this.visitDate,
    this.arrivalAtUtc,
    this.departureAtUtc,
    this.validFromUtc,
    this.validUntilUtc,
    this.host,
    this.vehicleType,
    this.plate,
    this.status,
    this.overdue = false,
    this.extra = const {},
  });

  factory GuardGuestCodeResultDto.fromJson(Object? raw) {
    final m = _asMap(raw);
    return GuardGuestCodeResultDto(
      visitId: m['visit_id']?.toString() ?? '',
      guestName: m['guest_name']?.toString() ?? '',
      visitDate: m['visit_date']?.toString(),
      arrivalAtUtc: _parseUtc(m['arrival_at']),
      departureAtUtc: _parseUtc(m['departure_at']),
      validFromUtc: _parseUtc(m['valid_from']),
      validUntilUtc: _parseUtc(m['valid_until']),
      host: m['host']?.toString(),
      vehicleType: (m['vehicle_type'] ?? _asMap(m['vehicle'])['vehicle_type'])
          ?.toString(),
      plate: (m['plate'] ?? _asMap(m['vehicle'])['plate'])?.toString(),
      status: m['status']?.toString(),
      overdue: m['overdue'] == true,
      extra: Map<String, dynamic>.from(m),
    );
  }
}

class GuardGuestCodeLookupRequest {
  final String code;

  const GuardGuestCodeLookupRequest({required this.code});

  Map<String, dynamic> toJson() => {'code': code};
}

class GuardGuestCodeCarCheckRequest {
  final String code;
  final bool idChecked;

  const GuardGuestCodeCarCheckRequest({
    required this.code,
    required this.idChecked,
  });

  Map<String, dynamic> toJson() => {
        'code': code,
        'id_checked': idChecked,
      };
}

class GuardGuestCodeManualEntryRequest {
  final String code;
  final bool idChecked;
  final String? plate;

  const GuardGuestCodeManualEntryRequest({
    required this.code,
    required this.idChecked,
    this.plate,
  });

  Map<String, dynamic> toJson() => {
        'code': code,
        'id_checked': idChecked,
        if (plate != null && plate!.trim().isNotEmpty) 'plate': plate!.trim(),
      };
}

class GuardGuestCodeMismatchRequest {
  final String code;
  final String reason;

  const GuardGuestCodeMismatchRequest({
    required this.code,
    required this.reason,
  });

  Map<String, dynamic> toJson() => {
        'code': code,
        'reason': reason,
      };
}

// =============================================================================
// 15. ACCESS DECISIONS (`access-decisions`, 4 routes)
// =============================================================================

class AccessHandoffItemDto {
  final String handoffId;
  final int deliveryCount;
  final DateTime? leaseUntilUtc;
  final String canonicalAccessAttemptId;
  final String workflow;
  final String evidenceOutcome;

  const AccessHandoffItemDto({
    required this.handoffId,
    required this.deliveryCount,
    this.leaseUntilUtc,
    required this.canonicalAccessAttemptId,
    required this.workflow,
    required this.evidenceOutcome,
  });

  factory AccessHandoffItemDto.fromJson(Object? raw) {
    final m = _asMap(raw);
    return AccessHandoffItemDto(
      handoffId: m['handoff_id']?.toString() ?? '',
      deliveryCount: (m['delivery_count'] as num?)?.toInt() ?? 0,
      leaseUntilUtc: _parseUtc(m['lease_until']),
      canonicalAccessAttemptId:
          m['canonical_access_attempt_id']?.toString() ?? '',
      workflow: m['workflow']?.toString() ?? '',
      evidenceOutcome: m['evidence_outcome']?.toString() ?? '',
    );
  }
}

class AccessHandoffDecisionDto {
  final String decisionId;
  final String decisionEventId;
  final String handoffId;
  final String canonicalAccessAttemptId;
  final String outcome;
  final String reasonCode;
  final String? policyRevision;
  final bool acknowledged;

  const AccessHandoffDecisionDto({
    required this.decisionId,
    required this.decisionEventId,
    required this.handoffId,
    required this.canonicalAccessAttemptId,
    required this.outcome,
    required this.reasonCode,
    this.policyRevision,
    required this.acknowledged,
  });

  factory AccessHandoffDecisionDto.fromJson(Object? raw) {
    final m = _asMap(raw);
    return AccessHandoffDecisionDto(
      decisionId: m['decision_id']?.toString() ?? '',
      decisionEventId: m['decision_event_id']?.toString() ?? '',
      handoffId: m['handoff_id']?.toString() ?? '',
      canonicalAccessAttemptId:
          m['canonical_access_attempt_id']?.toString() ?? '',
      outcome: m['outcome']?.toString() ?? '',
      reasonCode: m['reason_code']?.toString() ?? '',
      policyRevision: m['policy_revision']?.toString(),
      acknowledged: m['acknowledged'] == true,
    );
  }
}

class AccessReviewRequest {
  final String decisionEventId;
  final String action;
  final String reason;

  const AccessReviewRequest({
    required this.decisionEventId,
    required this.action,
    required this.reason,
  });

  Map<String, dynamic> toJson() => {
        'decision_event_id': decisionEventId,
        'action': action,
        'reason': reason,
      };
}

class AccessReviewResultDto {
  final String reviewId;
  final String decisionEventId;
  final String outcome;

  const AccessReviewResultDto({
    required this.reviewId,
    required this.decisionEventId,
    required this.outcome,
  });

  factory AccessReviewResultDto.fromJson(Object? raw) {
    final m = _asMap(raw);
    return AccessReviewResultDto(
      reviewId: m['review_id']?.toString() ?? '',
      decisionEventId: m['decision_event_id']?.toString() ?? '',
      outcome: m['outcome']?.toString() ?? '',
    );
  }
}
