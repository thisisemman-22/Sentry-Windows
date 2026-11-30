import '../../../core/network/api_client.dart';
import '../../../core/network/api_envelope.dart';
import '../../../shared/models/contract_1_1_0_models.dart';
import '../../../shared/models/spec_2026_models.dart';

/// Contract 1.1.0 Repository covering:
/// - `guard-cases` (8 routes): list, detail, claim, release, resolve, monitor cameras/events/lots
/// - `guard-guest-code` (5 routes): lookup, car-check, manual-entry, mismatch, guest-visits/today
/// - `access-decisions` (4 routes): handoffs claim/decide/release, access reviews
class GuardOpsRepository {
  final ApiClient apiClient;

  const GuardOpsRepository({required this.apiClient});

  // ===========================================================================
  // guard-cases (8 routes)
  // ===========================================================================

  /// `GET /api/v1/guard/cases`
  Future<ApiEnvelope<GuardCasesListDto>> listCases({
    String? status,
    int? limit,
    int? offset,
  }) {
    return apiClient.get<GuardCasesListDto>(
      '/api/v1/guard/cases',
      queryParameters: {
        if (status != null && status.isNotEmpty) 'status': status,
        if (limit != null) 'limit': limit,
        if (offset != null) 'offset': offset,
      },
      parser: GuardCasesListDto.fromJson,
    );
  }

  /// `GET /api/v1/guard/cases/{case_type}/{case_id}`
  Future<ApiEnvelope<Map<String, dynamic>>> getCaseDetail({
    required String caseType,
    required String caseId,
  }) {
    return apiClient.get<Map<String, dynamic>>(
      '/api/v1/guard/cases/$caseType/$caseId',
      parser: (json) => Map<String, dynamic>.from(json as Map),
    );
  }

  /// `POST /api/v1/guard/cases/{case_type}/{case_id}/claim` (Guard only)
  Future<ApiEnvelope<GuardCaseClaimDto>> claimCase({
    required String caseType,
    required String caseId,
  }) {
    return apiClient.post<GuardCaseClaimDto>(
      '/api/v1/guard/cases/$caseType/$caseId/claim',
      body: const <String, dynamic>{},
      parser: GuardCaseClaimDto.fromJson,
    );
  }

  /// `POST /api/v1/guard/cases/{case_type}/{case_id}/release` (Guard only)
  Future<ApiEnvelope<GuardCaseReleaseDto>> releaseCase({
    required String caseType,
    required String caseId,
  }) {
    return apiClient.post<GuardCaseReleaseDto>(
      '/api/v1/guard/cases/$caseType/$caseId/release',
      body: const <String, dynamic>{},
      parser: GuardCaseReleaseDto.fromJson,
    );
  }

  /// `POST /api/v1/guard/cases/{case_type}/{case_id}/resolve` (Guard only)
  Future<ApiEnvelope<GuardCaseResolveDto>> resolveCase({
    required String caseType,
    required String caseId,
    required GuardCaseResolveRequest request,
  }) {
    if (request.reason.trim().isEmpty) {
      return Future.value(
        ApiEnvelope.failure(
          code: ErrorCatalog.validationError,
          message: 'A non-empty reason is required to resolve a guard case.',
          httpStatus: 422,
        ),
      );
    }
    return apiClient.post<GuardCaseResolveDto>(
      '/api/v1/guard/cases/$caseType/$caseId/resolve',
      body: request.toJson(),
      parser: GuardCaseResolveDto.fromJson,
    );
  }

  /// `GET /api/v1/guard/monitor/cameras`
  Future<ApiEnvelope<GuardMonitorCamerasDto>> getMonitorCameras() {
    return apiClient.get<GuardMonitorCamerasDto>(
      '/api/v1/guard/monitor/cameras',
      parser: GuardMonitorCamerasDto.fromJson,
    );
  }

  /// `GET /api/v1/guard/monitor/events`
  Future<ApiEnvelope<GuardMonitorEventsDto>> getMonitorEvents({
    int? limit,
    int? offset,
  }) {
    return apiClient.get<GuardMonitorEventsDto>(
      '/api/v1/guard/monitor/events',
      queryParameters: {
        if (limit != null) 'limit': limit,
        if (offset != null) 'offset': offset,
      },
      parser: GuardMonitorEventsDto.fromJson,
    );
  }

  /// `GET /api/v1/guard/monitor/lots`
  Future<ApiEnvelope<Map<String, dynamic>>> getMonitorLots() {
    return apiClient.get<Map<String, dynamic>>(
      '/api/v1/guard/monitor/lots',
      parser: (json) => json is Map
          ? Map<String, dynamic>.from(json)
          : <String, dynamic>{'lots': json},
    );
  }

  // ===========================================================================
  // guard-guest-code (5 routes)
  // ===========================================================================

  /// `POST /api/v1/guard/guest-code/lookup`
  Future<ApiEnvelope<GuardGuestCodeResultDto>> lookupGuestCode(String rawCode) {
    final normalized = normalizeGuestPassCode(rawCode) ?? rawCode.trim();
    return apiClient.post<GuardGuestCodeResultDto>(
      '/api/v1/guard/guest-code/lookup',
      body: GuardGuestCodeLookupRequest(code: normalized).toJson(),
      autoIdempotencyKey: false,
      parser: GuardGuestCodeResultDto.fromJson,
    );
  }

  /// `POST /api/v1/guard/guest-code/car-check`
  Future<ApiEnvelope<GuardGuestCodeResultDto>> carCheckGuestCode(
    GuardGuestCodeCarCheckRequest request,
  ) {
    final normalized = normalizeGuestPassCode(request.code) ?? request.code.trim();
    return apiClient.post<GuardGuestCodeResultDto>(
      '/api/v1/guard/guest-code/car-check',
      body: GuardGuestCodeCarCheckRequest(
        code: normalized,
        idChecked: request.idChecked,
      ).toJson(),
      parser: GuardGuestCodeResultDto.fromJson,
    );
  }

  /// `POST /api/v1/guard/guest-code/manual-entry`
  Future<ApiEnvelope<GuardGuestCodeResultDto>> manualEntryGuestCode(
    GuardGuestCodeManualEntryRequest request,
  ) {
    final normalized = normalizeGuestPassCode(request.code) ?? request.code.trim();
    return apiClient.post<GuardGuestCodeResultDto>(
      '/api/v1/guard/guest-code/manual-entry',
      body: GuardGuestCodeManualEntryRequest(
        code: normalized,
        idChecked: request.idChecked,
        plate: request.plate,
      ).toJson(),
      parser: GuardGuestCodeResultDto.fromJson,
    );
  }

  /// `POST /api/v1/guard/guest-code/mismatch`
  Future<ApiEnvelope<GuardGuestCodeResultDto>> reportGuestCodeMismatch(
    GuardGuestCodeMismatchRequest request,
  ) {
    if (request.reason.trim().isEmpty) {
      return Future.value(
        ApiEnvelope.failure(
          code: ErrorCatalog.validationError,
          message: 'A non-empty reason is required to report a guest code mismatch.',
          httpStatus: 422,
        ),
      );
    }
    final normalized = normalizeGuestPassCode(request.code) ?? request.code.trim();
    return apiClient.post<GuardGuestCodeResultDto>(
      '/api/v1/guard/guest-code/mismatch',
      body: GuardGuestCodeMismatchRequest(
        code: normalized,
        reason: request.reason.trim(),
      ).toJson(),
      parser: GuardGuestCodeResultDto.fromJson,
    );
  }

  /// `GET /api/v1/guard/guest-visits/today`
  Future<ApiEnvelope<List<GuardGuestCodeResultDto>>> getTodayGuestVisits({
    bool? overdue,
  }) {
    return apiClient.get<List<GuardGuestCodeResultDto>>(
      '/api/v1/guard/guest-visits/today',
      queryParameters: {
        if (overdue != null) 'overdue': overdue,
      },
      parser: (json) {
        final rawList = json is List
            ? json
            : (json is Map
                ? (json['visits'] ?? json['guest_visits'] ?? json['items'])
                : const []);
        if (rawList is! List) return const <GuardGuestCodeResultDto>[];
        return rawList.map(GuardGuestCodeResultDto.fromJson).toList();
      },
    );
  }

  // ===========================================================================
  // access-decisions (4 routes)
  // ===========================================================================

  /// `POST /api/v1/access/handoffs/claim` (Admin only)
  Future<ApiEnvelope<List<AccessHandoffItemDto>>> claimAccessHandoffs({
    int? limit,
  }) {
    return apiClient.post<List<AccessHandoffItemDto>>(
      '/api/v1/access/handoffs/claim',
      body: {
        if (limit != null) 'limit': limit,
      },
      parser: (json) => (json as List<dynamic>)
          .map(AccessHandoffItemDto.fromJson)
          .toList(),
    );
  }

  /// `POST /api/v1/access/handoffs/{handoff_id}/decide` (Admin only)
  Future<ApiEnvelope<AccessHandoffDecisionDto>> decideAccessHandoff({
    required String handoffId,
    required int deliveryCount,
  }) {
    return apiClient.post<AccessHandoffDecisionDto>(
      '/api/v1/access/handoffs/$handoffId/decide',
      body: {'delivery_count': deliveryCount},
      parser: AccessHandoffDecisionDto.fromJson,
    );
  }

  /// `POST /api/v1/access/handoffs/{handoff_id}/release` (Admin only)
  Future<ApiEnvelope<List<AccessHandoffItemDto>>> releaseAccessHandoff({
    required String handoffId,
    required int deliveryCount,
  }) {
    return apiClient.post<List<AccessHandoffItemDto>>(
      '/api/v1/access/handoffs/$handoffId/release',
      body: {'delivery_count': deliveryCount},
      parser: (json) => (json as List<dynamic>)
          .map(AccessHandoffItemDto.fromJson)
          .toList(),
    );
  }

  /// `POST /api/v1/access/reviews` (Guard only)
  Future<ApiEnvelope<AccessReviewResultDto>> submitAccessReview(
    AccessReviewRequest request,
  ) {
    if (request.reason.trim().isEmpty) {
      return Future.value(
        ApiEnvelope.failure(
          code: ErrorCatalog.validationError,
          message: 'A non-empty reason is required to submit an access review.',
          httpStatus: 422,
        ),
      );
    }
    return apiClient.post<AccessReviewResultDto>(
      '/api/v1/access/reviews',
      body: request.toJson(),
      parser: AccessReviewResultDto.fromJson,
    );
  }
}
