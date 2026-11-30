import '../../../core/network/api_client.dart';
import '../../../core/network/api_envelope.dart';
import '../../../shared/models/contract_1_1_0_models.dart';

/// Contract 1.1.0 Admin Repository covering 11 routes:
/// - `admin-guest-visits` (6 routes)
/// - `admin-guests` (5 routes)
/// Security invariant: Admin NEVER receives or displays `BSUAL-0000` pass codes.
class AdminGuestsRepository {
  final ApiClient apiClient;

  const AdminGuestsRepository({required this.apiClient});

  // ===========================================================================
  // admin-guest-visits (6 routes)
  // ===========================================================================

  /// `GET /api/v1/admin/guest-visits`
  Future<ApiEnvelope<AdminGuestVisitsListDto>> listGuestVisits({
    String? status,
    String? q,
    String? date,
    bool? overdue,
    int? limit,
    int? offset,
  }) {
    return apiClient.get<AdminGuestVisitsListDto>(
      '/api/v1/admin/guest-visits',
      queryParameters: {
        if (status != null && status.isNotEmpty) 'status': status,
        if (q != null && q.isNotEmpty) 'q': q,
        if (date != null && date.isNotEmpty) 'date': date,
        if (overdue != null) 'overdue': overdue,
        if (limit != null) 'limit': limit,
        if (offset != null) 'offset': offset,
      },
      parser: AdminGuestVisitsListDto.fromJson,
    );
  }

  /// `GET /api/v1/admin/guest-visits/{visit_id}`
  Future<ApiEnvelope<AdminGuestVisitDto>> getGuestVisit(String visitId) {
    return apiClient.get<AdminGuestVisitDto>(
      '/api/v1/admin/guest-visits/$visitId',
      parser: AdminGuestVisitDto.fromJson,
    );
  }

  /// `POST /api/v1/admin/guest-visits/{visit_id}/approve`
  Future<ApiEnvelope<AdminGuestVisitDto>> approveGuestVisit(String visitId) {
    return apiClient.post<AdminGuestVisitDto>(
      '/api/v1/admin/guest-visits/$visitId/approve',
      body: const <String, dynamic>{},
      parser: AdminGuestVisitDto.fromJson,
    );
  }

  /// `POST /api/v1/admin/guest-visits/{visit_id}/cancel`
  Future<ApiEnvelope<AdminGuestVisitDto>> cancelGuestVisit({
    required String visitId,
    required String reason,
  }) {
    if (reason.trim().isEmpty) {
      return Future.value(
        ApiEnvelope.failure(
          code: ErrorCatalog.validationError,
          message: 'A non-empty reason is required to cancel a guest visit.',
          httpStatus: 422,
        ),
      );
    }
    return apiClient.post<AdminGuestVisitDto>(
      '/api/v1/admin/guest-visits/$visitId/cancel',
      body: {'reason': reason.trim()},
      parser: AdminGuestVisitDto.fromJson,
    );
  }

  /// `POST /api/v1/admin/guest-visits/{visit_id}/regenerate-code`
  Future<ApiEnvelope<AdminGuestVisitDto>> regenerateGuestVisitCode(
    String visitId,
  ) {
    return apiClient.post<AdminGuestVisitDto>(
      '/api/v1/admin/guest-visits/$visitId/regenerate-code',
      body: const <String, dynamic>{},
      parser: AdminGuestVisitDto.fromJson,
    );
  }

  /// `POST /api/v1/admin/guest-visits/{visit_id}/reject`
  /// Enforces mandatory non-empty `reason` before issuing the HTTP call.
  Future<ApiEnvelope<AdminGuestVisitDto>> rejectGuestVisit({
    required String visitId,
    required String reason,
  }) {
    if (reason.trim().isEmpty) {
      return Future.value(
        ApiEnvelope.failure(
          code: ErrorCatalog.validationError,
          message: 'A mandatory non-empty reason is required to reject a guest visit.',
          httpStatus: 422,
        ),
      );
    }
    return apiClient.post<AdminGuestVisitDto>(
      '/api/v1/admin/guest-visits/$visitId/reject',
      body: {'reason': reason.trim()},
      parser: AdminGuestVisitDto.fromJson,
    );
  }

  // ===========================================================================
  // admin-guests (5 routes)
  // ===========================================================================

  /// `GET /api/v1/admin/guests`
  Future<ApiEnvelope<AdminUsersListDto>> listGuests({
    String? status,
    String? q,
    int? limit,
    int? offset,
  }) {
    return apiClient.get<AdminUsersListDto>(
      '/api/v1/admin/guests',
      queryParameters: {
        if (status != null && status.isNotEmpty) 'status': status,
        if (q != null && q.isNotEmpty) 'q': q,
        if (limit != null) 'limit': limit,
        if (offset != null) 'offset': offset,
      },
      parser: AdminUsersListDto.fromJson,
    );
  }

  /// `GET /api/v1/admin/guests/{user_id}`
  Future<ApiEnvelope<AdminUserDto>> getGuest(String userId) {
    return apiClient.get<AdminUserDto>(
      '/api/v1/admin/guests/$userId',
      parser: AdminUserDto.fromJson,
    );
  }

  /// `POST /api/v1/admin/guests/{user_id}/activate`
  Future<ApiEnvelope<AdminUserDto>> activateGuest(String userId) {
    return apiClient.post<AdminUserDto>(
      '/api/v1/admin/guests/$userId/activate',
      body: const <String, dynamic>{},
      parser: AdminUserDto.fromJson,
    );
  }

  /// `POST /api/v1/admin/guests/{user_id}/deactivate`
  Future<ApiEnvelope<AdminUserDto>> deactivateGuest({
    required String userId,
    required String reason,
  }) {
    return apiClient.post<AdminUserDto>(
      '/api/v1/admin/guests/$userId/deactivate',
      body: {'reason': reason.trim()},
      parser: AdminUserDto.fromJson,
    );
  }

  /// `POST /api/v1/admin/guests/{user_id}/suspend`
  Future<ApiEnvelope<AdminUserDto>> suspendGuest({
    required String userId,
    required String reason,
  }) {
    return apiClient.post<AdminUserDto>(
      '/api/v1/admin/guests/$userId/suspend',
      body: {'reason': reason.trim()},
      parser: AdminUserDto.fromJson,
    );
  }
}
