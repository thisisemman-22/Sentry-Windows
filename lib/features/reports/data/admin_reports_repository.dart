import 'dart:typed_data';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_envelope.dart';
import '../../../shared/models/contract_1_1_0_models.dart';

/// Contract 1.1.0 Admin Repository covering all 17 `admin-reports` routes:
/// - 9 report queries (`access`, `cases`, `devices`, `guards`, `guests`, `parking`, `rfid`, `users`, `vehicles`)
/// - Presets (`GET /presets`, `POST /presets`, `POST /presets/{preset_id}/delete`)
/// - Async Exports (`POST /{report}/export`, `GET /exports`, `GET /exports/{export_id}`, `GET /exports/{export_id}/download`)
/// - Runs history (`GET /runs`)
///
/// Strictly enforces Contract 1.1.0 `status` filter rules (never sends `status` on
/// `access`, `devices`, `guards`, or `parking`, which would trigger `422 STATUS_FILTER`).
class AdminReportsRepository {
  final ApiClient apiClient;

  const AdminReportsRepository({required this.apiClient});

  // ===========================================================================
  // 9 Report Data Endpoints
  // ===========================================================================

  /// `GET /api/v1/admin/reports/access` (`status` filter omitted)
  Future<ApiEnvelope<Map<String, dynamic>>> getAccessReport({
    AdminReportQuery query = const AdminReportQuery(),
  }) =>
      _fetchReport(ContractReportType.access, query);

  /// `GET /api/v1/admin/reports/cases` (`status`: `open|claimed|resolved|expired`)
  Future<ApiEnvelope<Map<String, dynamic>>> getCasesReport({
    AdminReportQuery query = const AdminReportQuery(),
  }) =>
      _fetchReport(ContractReportType.cases, query);

  /// `GET /api/v1/admin/reports/devices` (`status` filter omitted)
  Future<ApiEnvelope<Map<String, dynamic>>> getDevicesReport({
    AdminReportQuery query = const AdminReportQuery(),
  }) =>
      _fetchReport(ContractReportType.devices, query);

  /// `GET /api/v1/admin/reports/guards` (`status` filter omitted)
  Future<ApiEnvelope<Map<String, dynamic>>> getGuardsReport({
    AdminReportQuery query = const AdminReportQuery(),
  }) =>
      _fetchReport(ContractReportType.guards, query);

  /// `GET /api/v1/admin/reports/guests` (`status`: `pending|approved|rejected|cancelled|expired`)
  Future<ApiEnvelope<Map<String, dynamic>>> getGuestsReport({
    AdminReportQuery query = const AdminReportQuery(),
  }) =>
      _fetchReport(ContractReportType.guests, query);

  /// `GET /api/v1/admin/reports/parking` (`status` filter omitted)
  Future<ApiEnvelope<Map<String, dynamic>>> getParkingReport({
    AdminReportQuery query = const AdminReportQuery(),
  }) =>
      _fetchReport(ContractReportType.parking, query);

  /// `GET /api/v1/admin/reports/rfid` (`status`: `active|inactive|revoked`)
  Future<ApiEnvelope<Map<String, dynamic>>> getRfidReport({
    AdminReportQuery query = const AdminReportQuery(),
  }) =>
      _fetchReport(ContractReportType.rfid, query);

  /// `GET /api/v1/admin/reports/users` (`status`: `active|pending|suspended|deactivated|no_account`)
  Future<ApiEnvelope<Map<String, dynamic>>> getUsersReport({
    AdminReportQuery query = const AdminReportQuery(),
  }) =>
      _fetchReport(ContractReportType.users, query);

  /// `GET /api/v1/admin/reports/vehicles` (`status`: `pending|approved|rejected|deactivated|unregistered`)
  Future<ApiEnvelope<Map<String, dynamic>>> getVehiclesReport({
    AdminReportQuery query = const AdminReportQuery(),
  }) =>
      _fetchReport(ContractReportType.vehicles, query);

  /// Generic typed helper for dispatching any of the 9 Contract 1.1.0 report endpoints.
  Future<ApiEnvelope<Map<String, dynamic>>> getReport(
    ContractReportType report, {
    AdminReportQuery query = const AdminReportQuery(),
  }) {
    switch (report) {
      case ContractReportType.access:
        return getAccessReport(query: query);
      case ContractReportType.cases:
        return getCasesReport(query: query);
      case ContractReportType.devices:
        return getDevicesReport(query: query);
      case ContractReportType.guards:
        return getGuardsReport(query: query);
      case ContractReportType.guests:
        return getGuestsReport(query: query);
      case ContractReportType.parking:
        return getParkingReport(query: query);
      case ContractReportType.rfid:
        return getRfidReport(query: query);
      case ContractReportType.users:
        return getUsersReport(query: query);
      case ContractReportType.vehicles:
        return getVehiclesReport(query: query);
    }
  }

  Future<ApiEnvelope<Map<String, dynamic>>> _fetchReport(
    ContractReportType report,
    AdminReportQuery query,
  ) {
    final Map<String, dynamic> params;
    try {
      params = query.toQueryParameters(report);
    } on ArgumentError catch (e) {
      return Future.value(
        ApiEnvelope.failure(
          code: ErrorCatalog.statusFilter,
          message: e.message?.toString() ?? 'Invalid status filter.',
          httpStatus: 422,
        ),
      );
    }
    return apiClient.get<Map<String, dynamic>>(
      '/api/v1/admin/reports/${report.wireValue}',
      queryParameters: params,
      parser: (json) => json is Map
          ? Map<String, dynamic>.from(json)
          : <String, dynamic>{'rows': json},
    );
  }

  // ===========================================================================
  // Saved Presets (3 routes)
  // ===========================================================================

  /// `GET /api/v1/admin/reports/presets`
  Future<ApiEnvelope<List<AdminReportPresetDto>>> listPresets() {
    return apiClient.get<List<AdminReportPresetDto>>(
      '/api/v1/admin/reports/presets',
      parser: (json) {
        final rawList = json is Map ? json['presets'] : json;
        if (rawList is! List) return const <AdminReportPresetDto>[];
        return rawList.map(AdminReportPresetDto.fromJson).toList();
      },
    );
  }

  /// `POST /api/v1/admin/reports/presets`
  Future<ApiEnvelope<AdminReportPresetDto>> createPreset(
    AdminReportPresetCreateRequest request,
  ) {
    return apiClient.post<AdminReportPresetDto>(
      '/api/v1/admin/reports/presets',
      body: request.toJson(),
      parser: AdminReportPresetDto.fromJson,
    );
  }

  /// `POST /api/v1/admin/reports/presets/{preset_id}/delete`
  Future<ApiEnvelope<AdminReportPresetDeleteDto>> deletePreset(
    String presetId,
  ) {
    return apiClient.post<AdminReportPresetDeleteDto>(
      '/api/v1/admin/reports/presets/$presetId/delete',
      body: const <String, dynamic>{},
      parser: AdminReportPresetDeleteDto.fromJson,
    );
  }

  // ===========================================================================
  // Async Exports & Runs History (5 routes)
  // ===========================================================================

  /// `GET /api/v1/admin/reports/exports`
  Future<ApiEnvelope<List<AdminReportExportJobDto>>> listExports({
    int? limit,
    int? offset,
  }) {
    return apiClient.get<List<AdminReportExportJobDto>>(
      '/api/v1/admin/reports/exports',
      queryParameters: {
        if (limit != null) 'limit': limit,
        if (offset != null) 'offset': offset,
      },
      parser: (json) {
        final rawList = json is Map
            ? (json['exports'] ?? json['items'])
            : (json is List ? json : const []);
        if (rawList is! List) return const <AdminReportExportJobDto>[];
        return rawList.map(AdminReportExportJobDto.fromJson).toList();
      },
    );
  }

  /// `GET /api/v1/admin/reports/exports/{export_id}`
  Future<ApiEnvelope<AdminReportExportJobDto>> getExportStatus(
    String exportId,
  ) {
    return apiClient.get<AdminReportExportJobDto>(
      '/api/v1/admin/reports/exports/$exportId',
      parser: AdminReportExportJobDto.fromJson,
    );
  }

  /// `GET /api/v1/admin/reports/exports/{export_id}/download`
  Future<ApiEnvelope<Uint8List>> downloadExport(String exportId) {
    return apiClient.getBytes(
      '/api/v1/admin/reports/exports/$exportId/download',
    );
  }

  /// `GET /api/v1/admin/reports/runs`
  Future<ApiEnvelope<Map<String, dynamic>>> listReportRuns({
    int? limit,
    int? offset,
  }) {
    return apiClient.get<Map<String, dynamic>>(
      '/api/v1/admin/reports/runs',
      queryParameters: {
        if (limit != null) 'limit': limit,
        if (offset != null) 'offset': offset,
      },
      parser: (json) => json is Map
          ? Map<String, dynamic>.from(json)
          : <String, dynamic>{'runs': json},
    );
  }

  /// `POST /api/v1/admin/reports/{report}/export`
  Future<ApiEnvelope<AdminReportExportJobDto>> requestExport({
    required ContractReportType report,
    required AdminReportExportRequest request,
  }) {
    final Map<String, dynamic> body;
    try {
      body = request.toJsonForReport(report);
    } on ArgumentError catch (e) {
      return Future.value(
        ApiEnvelope.failure(
          code: ErrorCatalog.statusFilter,
          message: e.message?.toString() ?? 'Invalid status filter.',
          httpStatus: 422,
        ),
      );
    }
    return apiClient.post<AdminReportExportJobDto>(
      '/api/v1/admin/reports/${report.wireValue}/export',
      body: body,
      parser: AdminReportExportJobDto.fromJson,
    );
  }

  /// Polls `GET /api/v1/admin/reports/exports/{export_id}` until `status == ready`
  /// (or failed / maxAttempts reached) and downloads the binary payload.
  Future<ApiEnvelope<({AdminReportExportJobDto job, Uint8List bytes})>>
      pollAndDownloadExport(
    String exportId, {
    int maxAttempts = 20,
    Duration pollInterval = const Duration(milliseconds: 500),
  }) async {
    AdminReportExportJobDto? lastJob;
    for (var i = 0; i < maxAttempts; i++) {
      final statusRes = await getExportStatus(exportId);
      if (!statusRes.ok || statusRes.data == null) {
        return ApiEnvelope<({AdminReportExportJobDto job, Uint8List bytes})>(
          ok: false,
          error: statusRes.error,
          meta: statusRes.meta,
        );
      }
      lastJob = statusRes.data!;
      if (lastJob.isReady) {
        final dl = await downloadExport(exportId);
        if (!dl.ok || dl.data == null) {
          return ApiEnvelope<({AdminReportExportJobDto job, Uint8List bytes})>(
            ok: false,
            error: dl.error,
            meta: dl.meta,
          );
        }
        return ApiEnvelope.success(
          (job: lastJob, bytes: dl.data!),
          requestId: dl.meta.requestId,
        );
      }
      if (lastJob.isFailed) {
        return ApiEnvelope.failure(
          code: ErrorCatalog.internalError,
          message: 'Report export $exportId failed on the backend.',
          httpStatus: 500,
          requestId: statusRes.meta.requestId,
        );
      }
      if (i + 1 < maxAttempts) {
        await Future<void>.delayed(pollInterval);
      }
    }
    return ApiEnvelope.failure(
      code: ErrorCatalog.serviceUnavailable,
      message: 'Timed out waiting for export $exportId (status: ${lastJob?.status ?? 'unknown'}).',
      httpStatus: 503,
    );
  }
}
