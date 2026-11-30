import '../../../core/network/api_client.dart';
import '../../../core/network/api_envelope.dart';
import '../../../shared/models/contract_1_1_0_models.dart';

/// Contract 1.1.0 Admin Repository covering 23 routes:
/// - `admin-users` (15 routes)
/// - `admin-face` (2 routes)
/// - `admin-general-password` (3 routes)
/// - `admin-password-resets` (3 routes)
class AdminUsersRepository {
  final ApiClient apiClient;

  const AdminUsersRepository({required this.apiClient});

  // ===========================================================================
  // admin-users (15 routes)
  // ===========================================================================

  /// `GET /api/v1/admin/users` (list with masked emails)
  Future<ApiEnvelope<AdminUsersListDto>> listUsers({
    String? role,
    String? status,
    String? q,
    int? limit,
    int? offset,
  }) {
    return apiClient.get<AdminUsersListDto>(
      '/api/v1/admin/users',
      queryParameters: {
        if (role != null && role.isNotEmpty) 'role': role,
        if (status != null && status.isNotEmpty) 'status': status,
        if (q != null && q.isNotEmpty) 'q': q,
        if (limit != null) 'limit': limit,
        if (offset != null) 'offset': offset,
      },
      parser: AdminUsersListDto.fromJson,
    );
  }

  /// `POST /api/v1/admin/users`
  Future<ApiEnvelope<AdminUserDto>> createUser(
    AdminCreateUserRequest request,
  ) {
    return apiClient.post<AdminUserDto>(
      '/api/v1/admin/users',
      body: request.toJson(),
      parser: AdminUserDto.fromJson,
    );
  }

  /// `GET /api/v1/admin/users/{user_id}` (detail with full email)
  Future<ApiEnvelope<AdminUserDto>> getUser(String userId) {
    return apiClient.get<AdminUserDto>(
      '/api/v1/admin/users/$userId',
      parser: AdminUserDto.fromJson,
    );
  }

  /// `POST /api/v1/admin/users/{user_id}/activate`
  Future<ApiEnvelope<AdminUserDto>> activateUser(String userId) {
    return apiClient.post<AdminUserDto>(
      '/api/v1/admin/users/$userId/activate',
      body: const <String, dynamic>{},
      parser: AdminUserDto.fromJson,
    );
  }

  /// `POST /api/v1/admin/users/{user_id}/deactivate`
  Future<ApiEnvelope<AdminUserDto>> deactivateUser({
    required String userId,
    required String reason,
  }) {
    return apiClient.post<AdminUserDto>(
      '/api/v1/admin/users/$userId/deactivate',
      body: {'reason': reason.trim()},
      parser: AdminUserDto.fromJson,
    );
  }

  /// `GET /api/v1/admin/users/{user_id}/face` (metadata & history only — zero images)
  Future<ApiEnvelope<AdminUserFaceSummaryDto>> getUserFace(String userId) {
    return apiClient.get<AdminUserFaceSummaryDto>(
      '/api/v1/admin/users/$userId/face',
      parser: AdminUserFaceSummaryDto.fromJson,
    );
  }

  /// `POST /api/v1/admin/users/{user_id}/face/re-enroll`
  Future<ApiEnvelope<AdminFaceEnrollmentDto>> reEnrollUserFace({
    required String userId,
    AdminFaceStartRequest request = const AdminFaceStartRequest(),
  }) {
    return apiClient.post<AdminFaceEnrollmentDto>(
      '/api/v1/admin/users/$userId/face/re-enroll',
      body: request.toJson(),
      parser: AdminFaceEnrollmentDto.fromJson,
    );
  }

  /// `POST /api/v1/admin/users/{user_id}/face/start`
  Future<ApiEnvelope<AdminFaceEnrollmentDto>> startUserFaceEnrollment({
    required String userId,
    AdminFaceStartRequest request = const AdminFaceStartRequest(),
  }) {
    return apiClient.post<AdminFaceEnrollmentDto>(
      '/api/v1/admin/users/$userId/face/start',
      body: request.toJson(),
      parser: AdminFaceEnrollmentDto.fromJson,
    );
  }

  /// `POST /api/v1/admin/users/{user_id}/face/withdraw`
  Future<ApiEnvelope<AdminUserFaceSummaryDto>> withdrawUserFace({
    required String userId,
    required String reasonCode,
  }) {
    return apiClient.post<AdminUserFaceSummaryDto>(
      '/api/v1/admin/users/$userId/face/withdraw',
      body: AdminFaceWithdrawRequest(reasonCode: reasonCode).toJson(),
      parser: AdminUserFaceSummaryDto.fromJson,
    );
  }

  /// `GET /api/v1/admin/users/{user_id}/first-login`
  Future<ApiEnvelope<AdminUserFirstLoginDto>> getUserFirstLoginState(
    String userId,
  ) {
    return apiClient.get<AdminUserFirstLoginDto>(
      '/api/v1/admin/users/$userId/first-login',
      parser: AdminUserFirstLoginDto.fromJson,
    );
  }

  /// `POST /api/v1/admin/users/{user_id}/password-reset`
  Future<ApiEnvelope<AdminPasswordResetResultDto>> triggerUserPasswordReset({
    required String userId,
    required String reason,
  }) {
    return apiClient.post<AdminPasswordResetResultDto>(
      '/api/v1/admin/users/$userId/password-reset',
      body: {'reason': reason.trim()},
      parser: AdminPasswordResetResultDto.fromJson,
    );
  }

  /// `GET /api/v1/admin/users/{user_id}/status`
  Future<ApiEnvelope<AdminUserStatusDto>> getUserStatus(String userId) {
    return apiClient.get<AdminUserStatusDto>(
      '/api/v1/admin/users/$userId/status',
      parser: AdminUserStatusDto.fromJson,
    );
  }

  /// `POST /api/v1/admin/users/{user_id}/suspend`
  Future<ApiEnvelope<AdminUserDto>> suspendUser({
    required String userId,
    required String reason,
  }) {
    return apiClient.post<AdminUserDto>(
      '/api/v1/admin/users/$userId/suspend',
      body: {'reason': reason.trim()},
      parser: AdminUserDto.fromJson,
    );
  }

  /// `POST /api/v1/admin/users/{user_id}/update`
  Future<ApiEnvelope<AdminUserDto>> updateUser({
    required String userId,
    required AdminUpdateUserRequest request,
  }) {
    return apiClient.post<AdminUserDto>(
      '/api/v1/admin/users/$userId/update',
      body: request.toJson(),
      parser: AdminUserDto.fromJson,
    );
  }

  /// `POST /api/v1/admin/users/{user_id}/vehicles`
  Future<ApiEnvelope<AdminAddUserVehicleResponse>> addUserVehicle({
    required String userId,
    required AdminAddUserVehicleRequest request,
  }) {
    return apiClient.post<AdminAddUserVehicleResponse>(
      '/api/v1/admin/users/$userId/vehicles',
      body: request.toJson(),
      parser: AdminAddUserVehicleResponse.fromJson,
    );
  }

  // ===========================================================================
  // admin-face (2 routes)
  // ===========================================================================

  /// `POST /api/v1/admin/face/enrollments/{enrollment_id}/cancel`
  Future<ApiEnvelope<AdminFaceEnrollmentDto>> cancelFaceEnrollment(
    String enrollmentId,
  ) {
    return apiClient.post<AdminFaceEnrollmentDto>(
      '/api/v1/admin/face/enrollments/$enrollmentId/cancel',
      body: const <String, dynamic>{},
      parser: AdminFaceEnrollmentDto.fromJson,
    );
  }

  /// `POST /api/v1/admin/face/enrollments/{enrollment_id}/complete`
  Future<ApiEnvelope<AdminFaceEnrollmentDto>> completeFaceEnrollment({
    required String enrollmentId,
    required AdminFaceCompleteRequest request,
  }) {
    return apiClient.post<AdminFaceEnrollmentDto>(
      '/api/v1/admin/face/enrollments/$enrollmentId/complete',
      body: request.toJson(),
      parser: AdminFaceEnrollmentDto.fromJson,
    );
  }

  // ===========================================================================
  // admin-general-password (3 routes)
  // ===========================================================================

  /// `GET /api/v1/admin/general-password`
  Future<ApiEnvelope<AdminGeneralPasswordDto>> getGeneralPassword() {
    return apiClient.get<AdminGeneralPasswordDto>(
      '/api/v1/admin/general-password',
      parser: AdminGeneralPasswordDto.fromJson,
    );
  }

  /// `POST /api/v1/admin/general-password`
  Future<ApiEnvelope<AdminGeneralPasswordDto>> setGeneralPassword(
    String password,
  ) {
    return apiClient.post<AdminGeneralPasswordDto>(
      '/api/v1/admin/general-password',
      body: {'password': password},
      parser: AdminGeneralPasswordDto.fromJson,
    );
  }

  /// `POST /api/v1/admin/general-password/reveal`
  Future<ApiEnvelope<AdminGeneralPasswordRevealDto>> revealGeneralPassword() {
    return apiClient.post<AdminGeneralPasswordRevealDto>(
      '/api/v1/admin/general-password/reveal',
      body: const <String, dynamic>{},
      parser: AdminGeneralPasswordRevealDto.fromJson,
    );
  }

  // ===========================================================================
  // admin-password-resets (3 routes — two-admin approval)
  // ===========================================================================

  /// `GET /api/v1/admin/password-resets`
  Future<ApiEnvelope<AdminPasswordResetListDto>> listPasswordResets() {
    return apiClient.get<AdminPasswordResetListDto>(
      '/api/v1/admin/password-resets',
      parser: AdminPasswordResetListDto.fromJson,
    );
  }

  /// `POST /api/v1/admin/password-resets/{approval_id}/approve`
  Future<ApiEnvelope<AdminPasswordResetResultDto>> approvePasswordReset(
    String approvalId,
  ) {
    return apiClient.post<AdminPasswordResetResultDto>(
      '/api/v1/admin/password-resets/$approvalId/approve',
      body: const <String, dynamic>{},
      parser: AdminPasswordResetResultDto.fromJson,
    );
  }

  /// `POST /api/v1/admin/password-resets/{approval_id}/cancel`
  Future<ApiEnvelope<AdminPasswordResetApprovalDto>> cancelPasswordReset(
    String approvalId,
  ) {
    return apiClient.post<AdminPasswordResetApprovalDto>(
      '/api/v1/admin/password-resets/$approvalId/cancel',
      body: const <String, dynamic>{},
      parser: AdminPasswordResetApprovalDto.fromJson,
    );
  }
}
