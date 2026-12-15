import '../../../core/network/api_client.dart';
import '../../../core/network/api_envelope.dart';
import '../../../shared/models/contract_1_1_0_models.dart';
import '../../settings/models/service_settings_models.dart';

/// Contract 1.1.0 Admin Repository covering 6 routes:
/// - `admin-audit` (3 routes): list, facets, detail
/// - `admin-settings` (3 routes): read, save, history
class AdminAuditSettingsRepository {
  final ApiClient apiClient;

  const AdminAuditSettingsRepository({required this.apiClient});

  // ===========================================================================
  // admin-audit (3 routes)
  // ===========================================================================

  /// `GET /api/v1/admin/audit`
  Future<ApiEnvelope<AdminAuditListDto>> listAudit({
    String? targetType,
    String? result,
    String? actorRole,
    String? q,
    int? limit,
    int? offset,
  }) {
    return apiClient.get<AdminAuditListDto>(
      '/api/v1/admin/audit',
      queryParameters: {
        if (targetType != null && targetType.isNotEmpty)
          'target_type': targetType,
        if (result != null && result.isNotEmpty) 'result': result,
        if (actorRole != null && actorRole.isNotEmpty) 'actor_role': actorRole,
        if (q != null && q.isNotEmpty) 'q': q,
        if (limit != null) 'limit': limit,
        if (offset != null) 'offset': offset,
      },
      parser: AdminAuditListDto.fromJson,
    );
  }

  /// `GET /api/v1/admin/audit/facets`
  Future<ApiEnvelope<AdminAuditFacetsDto>> getAuditFacets() {
    return apiClient.get<AdminAuditFacetsDto>(
      '/api/v1/admin/audit/facets',
      parser: AdminAuditFacetsDto.fromJson,
    );
  }

  /// `GET /api/v1/admin/audit/{audit_id}`
  Future<ApiEnvelope<AdminAuditDetailDto>> getAuditDetail(String auditId) {
    return apiClient.get<AdminAuditDetailDto>(
      '/api/v1/admin/audit/$auditId',
      parser: AdminAuditDetailDto.fromJson,
    );
  }

  // ===========================================================================
  // admin-settings (3 routes)
  // ===========================================================================

  /// `GET /api/v1/admin/settings`
  Future<ApiEnvelope<Map<String, dynamic>>> getSettings() {
    return apiClient.get<Map<String, dynamic>>(
      '/api/v1/admin/settings',
      parser: (json) => Map<String, dynamic>.from(json as Map),
    );
  }

  /// `POST /api/v1/admin/settings`
  Future<ApiEnvelope<Map<String, dynamic>>> saveSettings(
    AdminSettingsSaveRequest request,
  ) {
    return apiClient.post<Map<String, dynamic>>(
      '/api/v1/admin/settings',
      body: request.toJson(),
      parser: (json) => Map<String, dynamic>.from(json as Map),
    );
  }

  /// `GET /api/v1/admin/settings/history`
  Future<ApiEnvelope<AdminSettingsHistoryDto>> getSettingsHistory() {
    return apiClient.get<AdminSettingsHistoryDto>(
      '/api/v1/admin/settings/history',
      parser: AdminSettingsHistoryDto.fromJson,
    );
  }

  // ===========================================================================
  // Contract 1.2.1 Service Settings (`alpr`, `face`, `occupancy`)
  // ===========================================================================

  /// `GET /api/v1/admin/settings` parsed into Contract 1.2.1 snapshot.
  Future<ApiEnvelope<ServiceSettingsSnapshot>> getServiceSettings() {
    return apiClient.get<ServiceSettingsSnapshot>(
      '/api/v1/admin/settings',
      parser: (json) => ServiceSettingsSnapshot.fromJson(
        Map<String, dynamic>.from(json as Map),
      ),
    );
  }

  /// `GET /api/v1/admin/settings/{group}` (`alpr` | `face` | `occupancy`).
  Future<ApiEnvelope<ServiceSettingsSnapshot>> getServiceSettingsGroup(
    String group,
  ) {
    return apiClient.get<ServiceSettingsSnapshot>(
      '/api/v1/admin/settings/$group',
      parser: (json) => ServiceSettingsSnapshot.fromJson(
        Map<String, dynamic>.from(json as Map),
      ),
    );
  }

  /// `PATCH /api/v1/admin/settings` with `expected_version` and `change_id`.
  Future<ApiEnvelope<ServiceSettingsSnapshot>> patchServiceSettings({
    required Map<String, dynamic> values,
    int? expectedVersion,
    String? changeId,
  }) {
    return apiClient.patch<ServiceSettingsSnapshot>(
      '/api/v1/admin/settings',
      body: {
        'values': values,
        if (expectedVersion != null) 'expected_version': expectedVersion,
        if (changeId != null && changeId.isNotEmpty) 'change_id': changeId,
      },
      parser: (json) => ServiceSettingsSnapshot.fromJson(
        Map<String, dynamic>.from(json as Map),
      ),
    );
  }

  /// `POST /api/v1/admin/settings/reset` for `keys` or `group`.
  Future<ApiEnvelope<ServiceSettingsSnapshot>> resetServiceSettings({
    List<String>? keys,
    String? group,
    int? expectedVersion,
    String? changeId,
  }) {
    return apiClient.post<ServiceSettingsSnapshot>(
      '/api/v1/admin/settings/reset',
      body: {
        if (keys != null) 'keys': keys,
        if (group != null) 'group': group,
        if (expectedVersion != null) 'expected_version': expectedVersion,
        if (changeId != null && changeId.isNotEmpty) 'change_id': changeId,
      },
      parser: (json) => ServiceSettingsSnapshot.fromJson(
        Map<String, dynamic>.from(json as Map),
      ),
    );
  }
}
