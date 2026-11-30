import '../../../core/network/api_client.dart';
import '../../../core/network/api_envelope.dart';
import '../../../shared/models/contract_1_1_0_models.dart';

/// Contract 1.1.0 Admin Repository covering 20 routes:
/// - `admin-dashboard` (2 routes)
/// - `admin-system` (6 routes)
/// - `admin-guards` (8 routes)
/// - `admin-reviews` (1 route — read-only for Admin)
/// - `admin-history` (3 routes)
class AdminMonitoringRepository {
  final ApiClient apiClient;

  const AdminMonitoringRepository({required this.apiClient});

  // ===========================================================================
  // admin-dashboard (2 routes)
  // ===========================================================================

  /// `GET /api/v1/admin/dashboard`
  Future<ApiEnvelope<AdminDashboardPayloadDto>> getDashboard() {
    return apiClient.get<AdminDashboardPayloadDto>(
      '/api/v1/admin/dashboard',
      parser: AdminDashboardPayloadDto.fromJson,
    );
  }

  /// `GET /api/v1/admin/dashboard/{section}`
  Future<ApiEnvelope<AdminDashboardPayloadDto>> getDashboardSection(
    String section,
  ) {
    return apiClient.get<AdminDashboardPayloadDto>(
      '/api/v1/admin/dashboard/$section',
      parser: AdminDashboardPayloadDto.fromJson,
    );
  }

  // ===========================================================================
  // admin-system (6 routes)
  // ===========================================================================

  /// `GET /api/v1/admin/system/dead-letters`
  Future<ApiEnvelope<AdminDeadLetterListDto>> listDeadLetters({
    int? limit,
    int? offset,
  }) {
    return apiClient.get<AdminDeadLetterListDto>(
      '/api/v1/admin/system/dead-letters',
      queryParameters: {
        if (limit != null) 'limit': limit,
        if (offset != null) 'offset': offset,
      },
      parser: AdminDeadLetterListDto.fromJson,
    );
  }

  /// `POST /api/v1/admin/system/dead-letters/{handoff_id}/retry`
  Future<ApiEnvelope<AdminDeadLetterRetryDto>> retryDeadLetter({
    required String handoffId,
    required String reason,
  }) {
    return apiClient.post<AdminDeadLetterRetryDto>(
      '/api/v1/admin/system/dead-letters/$handoffId/retry',
      body: {'reason': reason.trim()},
      parser: AdminDeadLetterRetryDto.fromJson,
    );
  }

  /// `GET /api/v1/admin/system/devices`
  Future<ApiEnvelope<List<AdminSystemDeviceDto>>> listSystemDevices() {
    return apiClient.get<List<AdminSystemDeviceDto>>(
      '/api/v1/admin/system/devices',
      parser: (json) {
        final rawList = json is List
            ? json
            : (json is Map ? (json['devices'] ?? json['items']) : const []);
        if (rawList is! List) return const <AdminSystemDeviceDto>[];
        return rawList.map(AdminSystemDeviceDto.fromJson).toList();
      },
    );
  }

  /// `GET /api/v1/admin/system/devices/{producer_id}`
  Future<ApiEnvelope<AdminSystemDeviceDto>> getSystemDevice(String producerId) {
    return apiClient.get<AdminSystemDeviceDto>(
      '/api/v1/admin/system/devices/$producerId',
      parser: AdminSystemDeviceDto.fromJson,
    );
  }

  /// `GET /api/v1/admin/system/email`
  Future<ApiEnvelope<AdminSystemEmailConfigDto>> getSystemEmailConfig() {
    return apiClient.get<AdminSystemEmailConfigDto>(
      '/api/v1/admin/system/email',
      parser: AdminSystemEmailConfigDto.fromJson,
    );
  }

  /// `GET /api/v1/admin/system/health`
  Future<ApiEnvelope<Map<String, dynamic>>> getSystemHealth() {
    return apiClient.get<Map<String, dynamic>>(
      '/api/v1/admin/system/health',
      parser: (json) => Map<String, dynamic>.from(json as Map),
    );
  }

  // ===========================================================================
  // admin-guards (8 routes)
  // ===========================================================================

  /// `GET /api/v1/admin/guards`
  Future<ApiEnvelope<AdminUsersListDto>> listGuards({
    String? status,
    String? q,
    int? limit,
    int? offset,
  }) {
    return apiClient.get<AdminUsersListDto>(
      '/api/v1/admin/guards',
      queryParameters: {
        if (status != null && status.isNotEmpty) 'status': status,
        if (q != null && q.isNotEmpty) 'q': q,
        if (limit != null) 'limit': limit,
        if (offset != null) 'offset': offset,
      },
      parser: AdminUsersListDto.fromJson,
    );
  }

  /// `POST /api/v1/admin/guards`
  Future<ApiEnvelope<AdminUserDto>> createGuard(
    AdminCreateGuardRequest request,
  ) {
    return apiClient.post<AdminUserDto>(
      '/api/v1/admin/guards',
      body: request.toJson(),
      parser: AdminUserDto.fromJson,
    );
  }

  /// `GET /api/v1/admin/guards/{guard_id}/activity`
  Future<ApiEnvelope<Map<String, dynamic>>> getGuardActivity(
    String guardId, {
    int? limit,
    int? offset,
  }) {
    return apiClient.get<Map<String, dynamic>>(
      '/api/v1/admin/guards/$guardId/activity',
      queryParameters: {
        if (limit != null) 'limit': limit,
        if (offset != null) 'offset': offset,
      },
      parser: (json) => json is Map
          ? Map<String, dynamic>.from(json)
          : <String, dynamic>{'events': json},
    );
  }

  /// `GET /api/v1/admin/guards/{guard_id}/decision-log`
  Future<ApiEnvelope<Map<String, dynamic>>> getGuardDecisionLog(
    String guardId, {
    int? limit,
    int? offset,
  }) {
    return apiClient.get<Map<String, dynamic>>(
      '/api/v1/admin/guards/$guardId/decision-log',
      queryParameters: {
        if (limit != null) 'limit': limit,
        if (offset != null) 'offset': offset,
      },
      parser: (json) => json is Map
          ? Map<String, dynamic>.from(json)
          : <String, dynamic>{'decisions': json},
    );
  }

  /// `GET /api/v1/admin/guards/{user_id}`
  Future<ApiEnvelope<AdminUserDto>> getGuard(String userId) {
    return apiClient.get<AdminUserDto>(
      '/api/v1/admin/guards/$userId',
      parser: AdminUserDto.fromJson,
    );
  }

  /// `POST /api/v1/admin/guards/{user_id}/activate`
  Future<ApiEnvelope<AdminUserDto>> activateGuard(String userId) {
    return apiClient.post<AdminUserDto>(
      '/api/v1/admin/guards/$userId/activate',
      body: const <String, dynamic>{},
      parser: AdminUserDto.fromJson,
    );
  }

  /// `POST /api/v1/admin/guards/{user_id}/deactivate`
  Future<ApiEnvelope<AdminUserDto>> deactivateGuard({
    required String userId,
    required String reason,
  }) {
    return apiClient.post<AdminUserDto>(
      '/api/v1/admin/guards/$userId/deactivate',
      body: {'reason': reason.trim()},
      parser: AdminUserDto.fromJson,
    );
  }

  /// `POST /api/v1/admin/guards/{user_id}/suspend`
  Future<ApiEnvelope<AdminUserDto>> suspendGuard({
    required String userId,
    required String reason,
  }) {
    return apiClient.post<AdminUserDto>(
      '/api/v1/admin/guards/$userId/suspend',
      body: {'reason': reason.trim()},
      parser: AdminUserDto.fromJson,
    );
  }

  // ===========================================================================
  // admin-reviews (1 route — read-only for Admin)
  // ===========================================================================

  /// `GET /api/v1/admin/reviews/pending`
  Future<ApiEnvelope<AdminPendingReviewsListDto>> listPendingReviews({
    int? limit,
    int? offset,
  }) {
    return apiClient.get<AdminPendingReviewsListDto>(
      '/api/v1/admin/reviews/pending',
      queryParameters: {
        if (limit != null) 'limit': limit,
        if (offset != null) 'offset': offset,
      },
      parser: AdminPendingReviewsListDto.fromJson,
    );
  }

  // ===========================================================================
  // admin-history (3 routes)
  // ===========================================================================

  /// `GET /api/v1/admin/history`
  Future<ApiEnvelope<Map<String, dynamic>>> listHistory({
    String? direction,
    String? q,
    int? limit,
    int? offset,
  }) {
    return apiClient.get<Map<String, dynamic>>(
      '/api/v1/admin/history',
      queryParameters: {
        if (direction != null && direction.isNotEmpty) 'direction': direction,
        if (q != null && q.isNotEmpty) 'q': q,
        if (limit != null) 'limit': limit,
        if (offset != null) 'offset': offset,
      },
      parser: (json) => json is Map
          ? Map<String, dynamic>.from(json)
          : <String, dynamic>{'events': json},
    );
  }

  /// `GET /api/v1/admin/history/denied`
  Future<ApiEnvelope<AdminDeniedHistoryListDto>> listDeniedHistory({
    int? limit,
    int? offset,
  }) {
    return apiClient.get<AdminDeniedHistoryListDto>(
      '/api/v1/admin/history/denied',
      queryParameters: {
        if (limit != null) 'limit': limit,
        if (offset != null) 'offset': offset,
      },
      parser: AdminDeniedHistoryListDto.fromJson,
    );
  }

  /// `GET /api/v1/admin/history/{attempt_id}`
  Future<ApiEnvelope<AdminHistoryAttemptDto>> getHistoryAttempt(
    String attemptId,
  ) {
    return apiClient.get<AdminHistoryAttemptDto>(
      '/api/v1/admin/history/$attemptId',
      parser: AdminHistoryAttemptDto.fromJson,
    );
  }
}
