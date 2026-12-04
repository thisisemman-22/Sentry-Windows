import '../../../core/network/api_client.dart';
import '../../../core/network/api_envelope.dart';
import '../../../shared/models/contract_1_1_0_models.dart';

/// Contract 1.1.0 Admin Repository covering 18 routes:
/// - `admin-vehicles` (7 routes)
/// - `admin-rfid` (11 routes)
class AdminVehiclesRfidRepository {
  final ApiClient apiClient;

  const AdminVehiclesRfidRepository({required this.apiClient});

  // ===========================================================================
  // admin-vehicles (7 routes)
  // ===========================================================================

  /// `GET /api/v1/admin/vehicles`
  Future<ApiEnvelope<AdminVehiclesListDto>> listVehicles({
    String? status,
    String? vehicleType,
    String? ownerUserId,
    String? q,
    int? limit,
    int? offset,
  }) {
    return apiClient.get<AdminVehiclesListDto>(
      '/api/v1/admin/vehicles',
      queryParameters: {
        if (status != null && status.isNotEmpty) 'status': status,
        if (vehicleType != null && vehicleType.isNotEmpty)
          'vehicle_type': vehicleType,
        if (ownerUserId != null && ownerUserId.isNotEmpty)
          'owner_user_id': ownerUserId,
        if (q != null && q.isNotEmpty) 'q': q,
        if (limit != null) 'limit': limit,
        if (offset != null) 'offset': offset,
      },
      parser: AdminVehiclesListDto.fromJson,
    );
  }

  /// `GET /api/v1/admin/vehicles/{vehicle_id}`
  Future<ApiEnvelope<AdminVehicleDto>> getVehicle(String vehicleId) {
    return apiClient.get<AdminVehicleDto>(
      '/api/v1/admin/vehicles/$vehicleId',
      parser: AdminVehicleDto.fromJson,
    );
  }

  /// `POST /api/v1/admin/vehicles/{vehicle_id}/approve`
  Future<ApiEnvelope<AdminVehicleDto>> approveVehicle({
    required String vehicleId,
    String? reason,
  }) {
    return apiClient.post<AdminVehicleDto>(
      '/api/v1/admin/vehicles/$vehicleId/approve',
      body: {
        if (reason != null) 'reason': reason.trim(),
      },
      parser: AdminVehicleDto.fromJson,
    );
  }

  /// `POST /api/v1/admin/vehicles/{vehicle_id}/deactivate`
  Future<ApiEnvelope<AdminVehicleDto>> deactivateVehicle({
    required String vehicleId,
    required String reason,
  }) {
    return apiClient.post<AdminVehicleDto>(
      '/api/v1/admin/vehicles/$vehicleId/deactivate',
      body: {'reason': reason.trim()},
      parser: AdminVehicleDto.fromJson,
    );
  }

  /// `POST /api/v1/admin/vehicles/{vehicle_id}/reject`
  Future<ApiEnvelope<AdminVehicleDto>> rejectVehicle({
    required String vehicleId,
    required String reason,
  }) {
    if (reason.trim().isEmpty) {
      return Future.value(
        ApiEnvelope.failure(
          code: ErrorCatalog.validationError,
          message: 'A non-empty rejection reason is required.',
          httpStatus: 422,
        ),
      );
    }
    return apiClient.post<AdminVehicleDto>(
      '/api/v1/admin/vehicles/$vehicleId/reject',
      body: {'reason': reason.trim()},
      parser: AdminVehicleDto.fromJson,
    );
  }

  /// `POST /api/v1/admin/vehicles/{vehicle_id}/transfer`
  Future<ApiEnvelope<AdminVehicleDto>> transferVehicle({
    required String vehicleId,
    required AdminVehicleTransferRequest request,
  }) {
    return apiClient.post<AdminVehicleDto>(
      '/api/v1/admin/vehicles/$vehicleId/transfer',
      body: request.toJson(),
      parser: AdminVehicleDto.fromJson,
    );
  }

  /// `POST /api/v1/admin/vehicles/{vehicle_id}/update`
  Future<ApiEnvelope<AdminVehicleDto>> updateVehicle({
    required String vehicleId,
    required AdminVehicleUpdateRequest request,
  }) {
    return apiClient.post<AdminVehicleDto>(
      '/api/v1/admin/vehicles/$vehicleId/update',
      body: request.toJson(),
      parser: AdminVehicleDto.fromJson,
    );
  }

  // ===========================================================================
  // admin-rfid (11 routes)
  // ===========================================================================

  /// `GET /api/v1/admin/rfid`
  Future<ApiEnvelope<AdminRfidListDto>> listRfidCredentials({
    String? status,
    String? q,
    int? limit,
    int? offset,
  }) {
    return apiClient.get<AdminRfidListDto>(
      '/api/v1/admin/rfid',
      queryParameters: {
        if (status != null && status.isNotEmpty) 'status': status,
        if (q != null && q.isNotEmpty) 'q': q,
        if (limit != null) 'limit': limit,
        if (offset != null) 'offset': offset,
      },
      parser: AdminRfidListDto.fromJson,
    );
  }

  /// `POST /api/v1/admin/rfid`
  Future<ApiEnvelope<AdminRfidCredentialDto>> registerRfidCredential(
    AdminRfidRegisterRequest request,
  ) {
    return apiClient.post<AdminRfidCredentialDto>(
      '/api/v1/admin/rfid',
      body: request.toJson(),
      parser: AdminRfidCredentialDto.fromJson,
    );
  }

  /// `GET /api/v1/admin/rfid/requests`
  Future<ApiEnvelope<AdminRfidRequestsListDto>> listRfidRequests({
    String? status,
    int? limit,
    int? offset,
  }) {
    return apiClient.get<AdminRfidRequestsListDto>(
      '/api/v1/admin/rfid/requests',
      queryParameters: {
        if (status != null && status.isNotEmpty) 'status': status,
        if (limit != null) 'limit': limit,
        if (offset != null) 'offset': offset,
      },
      parser: AdminRfidRequestsListDto.fromJson,
    );
  }

  /// `POST /api/v1/admin/rfid/requests/{request_id}/close`
  Future<ApiEnvelope<AdminRfidRequestDto>> closeRfidRequest({
    required String requestId,
    required AdminRfidCloseRequest request,
  }) {
    return apiClient.post<AdminRfidRequestDto>(
      '/api/v1/admin/rfid/requests/$requestId/close',
      body: request.toJson(),
      parser: AdminRfidRequestDto.fromJson,
    );
  }

  /// `GET /api/v1/admin/rfid/{credential_id}`
  Future<ApiEnvelope<AdminRfidCredentialDto>> getRfidCredential(
    String credentialId,
  ) {
    return apiClient.get<AdminRfidCredentialDto>(
      '/api/v1/admin/rfid/$credentialId',
      parser: AdminRfidCredentialDto.fromJson,
    );
  }

  /// `POST /api/v1/admin/rfid/{credential_id}/activate`
  Future<ApiEnvelope<AdminRfidCredentialDto>> activateRfidCredential(
    String credentialId,
  ) {
    return apiClient.post<AdminRfidCredentialDto>(
      '/api/v1/admin/rfid/$credentialId/activate',
      body: const <String, dynamic>{},
      parser: AdminRfidCredentialDto.fromJson,
    );
  }

  /// `GET /api/v1/admin/rfid/{credential_id}/activity`
  Future<ApiEnvelope<Map<String, dynamic>>> getRfidActivity(
    String credentialId, {
    int? limit,
    int? offset,
  }) {
    return apiClient.get<Map<String, dynamic>>(
      '/api/v1/admin/rfid/$credentialId/activity',
      queryParameters: {
        if (limit != null) 'limit': limit,
        if (offset != null) 'offset': offset,
      },
      parser: (json) => json is Map
          ? Map<String, dynamic>.from(json)
          : <String, dynamic>{'events': json},
    );
  }

  /// `POST /api/v1/admin/rfid/{credential_id}/assign`
  Future<ApiEnvelope<AdminRfidCredentialDto>> assignRfidCredential({
    required String credentialId,
    required String userId,
  }) {
    return apiClient.post<AdminRfidCredentialDto>(
      '/api/v1/admin/rfid/$credentialId/assign',
      body: {'user_id': userId},
      parser: AdminRfidCredentialDto.fromJson,
    );
  }

  /// `POST /api/v1/admin/rfid/{credential_id}/deactivate`
  Future<ApiEnvelope<AdminRfidCredentialDto>> deactivateRfidCredential({
    required String credentialId,
    required String reason,
  }) {
    return apiClient.post<AdminRfidCredentialDto>(
      '/api/v1/admin/rfid/$credentialId/deactivate',
      body: {'reason': reason.trim()},
      parser: AdminRfidCredentialDto.fromJson,
    );
  }

  /// `POST /api/v1/admin/rfid/{credential_id}/link`
  Future<ApiEnvelope<AdminRfidCredentialDto>> linkRfidVehicle({
    required String credentialId,
    required String? vehicleId,
  }) {
    return apiClient.post<AdminRfidCredentialDto>(
      '/api/v1/admin/rfid/$credentialId/link',
      body: {'vehicle_id': vehicleId},
      parser: AdminRfidCredentialDto.fromJson,
    );
  }

  /// `POST /api/v1/admin/rfid/{credential_id}/replace`
  Future<ApiEnvelope<Map<String, dynamic>>> replaceRfidCredential({
    required String credentialId,
    required AdminRfidReplaceRequest request,
  }) {
    return apiClient.post<Map<String, dynamic>>(
      '/api/v1/admin/rfid/$credentialId/replace',
      body: request.toJson(),
      parser: (json) => Map<String, dynamic>.from(json as Map),
    );
  }
}
