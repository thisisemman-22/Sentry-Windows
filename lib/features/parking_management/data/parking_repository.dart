import 'dart:typed_data';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_envelope.dart';
import '../../../shared/models/contract_1_1_0_models.dart';
import '../../../shared/models/parking_models.dart';

/// Repository adapter for View 5 (`parking_management`) covering all 21 Contract 1.1.0 routes:
/// - `parking` (5 routes): availability, lot spaces, maps, map by lot, my assignment
/// - `admin-parking` (16 routes): assignments (list/reassign/release), conflicts,
///   lots (list/create/read/update), rules (read/save), slot-table, slots (list/create/read/retire/update)
/// Plus legacy compatibility adapters (`fetchParkingAvailabilityReal`, `fetchBuildingPrioritiesReal`).
class ParkingRepository {
  final ApiClient apiClient;

  const ParkingRepository({required this.apiClient});

  // ===========================================================================
  // parking (5 Contract 1.1.0 routes)
  // ===========================================================================

  /// `GET /api/v1/parking/lots/availability`
  Future<ApiEnvelope<Map<String, dynamic>>> getLotsAvailability({
    String? lotCode,
    String? compatibility,
  }) {
    return apiClient.get<Map<String, dynamic>>(
      '/api/v1/parking/lots/availability',
      queryParameters: {
        if (lotCode != null) 'lot_code': lotCode,
        if (compatibility != null) 'compatibility': compatibility,
      },
      parser: (json) => json is Map
          ? Map<String, dynamic>.from(json)
          : <String, dynamic>{'lots': json},
    );
  }

  /// `GET /api/v1/parking/lots/{lot_code}/spaces`
  Future<ApiEnvelope<ParkingLotSpacesDto>> getLotSpaces(String lotCode) {
    return apiClient.get<ParkingLotSpacesDto>(
      '/api/v1/parking/lots/$lotCode/spaces',
      parser: ParkingLotSpacesDto.fromJson,
    );
  }

  /// `GET /api/v1/parking/maps`
  Future<ApiEnvelope<ParkingMapsListDto>> getParkingMaps() {
    return apiClient.get<ParkingMapsListDto>(
      '/api/v1/parking/maps',
      parser: ParkingMapsListDto.fromJson,
    );
  }

  /// `GET /api/v1/parking/maps/{lot_code}`
  Future<ApiEnvelope<Map<String, dynamic>>> getParkingMapByLot(String lotCode) {
    return apiClient.get<Map<String, dynamic>>(
      '/api/v1/parking/maps/$lotCode',
      parser: (json) => Map<String, dynamic>.from(json as Map),
    );
  }

  /// `GET /api/v1/parking/me/assignment`
  Future<ApiEnvelope<MyParkingAssignmentDto>> getMyParkingAssignment() {
    return apiClient.get<MyParkingAssignmentDto>(
      '/api/v1/parking/me/assignment',
      parser: MyParkingAssignmentDto.fromJson,
    );
  }

  // ===========================================================================
  // admin-parking (16 Contract 1.1.0 routes)
  // ===========================================================================

  /// `GET /api/v1/admin/parking/assignments`
  Future<ApiEnvelope<AdminParkingAssignmentsListDto>> listAdminAssignments({
    String? lotCode,
    String? status,
    int? limit,
    int? offset,
  }) {
    return apiClient.get<AdminParkingAssignmentsListDto>(
      '/api/v1/admin/parking/assignments',
      queryParameters: {
        if (lotCode != null) 'lot_code': lotCode,
        if (status != null) 'status': status,
        if (limit != null) 'limit': limit,
        if (offset != null) 'offset': offset,
      },
      parser: AdminParkingAssignmentsListDto.fromJson,
    );
  }

  /// `POST /api/v1/admin/parking/assignments/{assignment_id}/reassign`
  Future<ApiEnvelope<AdminParkingAssignmentMutationDto>>
      reassignParkingAssignment({
    required String assignmentId,
    required String reason,
  }) {
    return apiClient.post<AdminParkingAssignmentMutationDto>(
      '/api/v1/admin/parking/assignments/$assignmentId/reassign',
      body: {'reason': reason.trim()},
      parser: AdminParkingAssignmentMutationDto.fromJson,
    );
  }

  /// `POST /api/v1/admin/parking/assignments/{assignment_id}/release`
  Future<ApiEnvelope<AdminParkingAssignmentMutationDto>>
      releaseParkingAssignment({
    required String assignmentId,
    required String reason,
  }) {
    return apiClient.post<AdminParkingAssignmentMutationDto>(
      '/api/v1/admin/parking/assignments/$assignmentId/release',
      body: {'reason': reason.trim()},
      parser: AdminParkingAssignmentMutationDto.fromJson,
    );
  }

  /// `GET /api/v1/admin/parking/conflicts`
  Future<ApiEnvelope<AdminParkingConflictsDto>> listParkingConflicts() {
    return apiClient.get<AdminParkingConflictsDto>(
      '/api/v1/admin/parking/conflicts',
      parser: AdminParkingConflictsDto.fromJson,
    );
  }

  /// `GET /api/v1/admin/parking/lots`
  Future<ApiEnvelope<AdminParkingLotsListDto>> listAdminLots() {
    return apiClient.get<AdminParkingLotsListDto>(
      '/api/v1/admin/parking/lots',
      parser: AdminParkingLotsListDto.fromJson,
    );
  }

  /// `POST /api/v1/admin/parking/lots`
  Future<ApiEnvelope<AdminParkingLotDto>> createAdminLot(
    AdminParkingLotCreateRequest request,
  ) {
    return apiClient.post<AdminParkingLotDto>(
      '/api/v1/admin/parking/lots',
      body: request.toJson(),
      parser: AdminParkingLotDto.fromJson,
    );
  }

  /// `GET /api/v1/admin/parking/lots/{lot_code}`
  Future<ApiEnvelope<AdminParkingLotDto>> getAdminLot(String lotCode) {
    return apiClient.get<AdminParkingLotDto>(
      '/api/v1/admin/parking/lots/$lotCode',
      parser: AdminParkingLotDto.fromJson,
    );
  }

  /// `POST /api/v1/admin/parking/lots/{lot_code}/update`
  Future<ApiEnvelope<AdminParkingLotDto>> updateAdminLot({
    required String lotCode,
    required AdminParkingLotUpdateRequest request,
  }) {
    return apiClient.post<AdminParkingLotDto>(
      '/api/v1/admin/parking/lots/$lotCode/update',
      body: request.toJson(),
      parser: AdminParkingLotDto.fromJson,
    );
  }

  /// `GET /api/v1/admin/parking/rules`
  Future<ApiEnvelope<Map<String, dynamic>>> getAdminParkingRules() {
    return apiClient.get<Map<String, dynamic>>(
      '/api/v1/admin/parking/rules',
      parser: (json) => Map<String, dynamic>.from(json as Map),
    );
  }

  /// `POST /api/v1/admin/parking/rules`
  Future<ApiEnvelope<Map<String, dynamic>>> saveAdminParkingRules(
    AdminParkingRulesSaveRequest request,
  ) {
    return apiClient.post<Map<String, dynamic>>(
      '/api/v1/admin/parking/rules',
      body: request.toJson(),
      parser: (json) => Map<String, dynamic>.from(json as Map),
    );
  }

  /// `GET /api/v1/admin/parking/slot-table` (`format=json`)
  Future<ApiEnvelope<AdminSlotTableDto>> getAdminSlotTable({
    String? lotCode,
  }) {
    return apiClient.get<AdminSlotTableDto>(
      '/api/v1/admin/parking/slot-table',
      queryParameters: {
        'format': 'json',
        if (lotCode != null) 'lot_code': lotCode,
      },
      parser: AdminSlotTableDto.fromJson,
    );
  }

  /// `GET /api/v1/admin/parking/slot-table?format=csv`
  Future<ApiEnvelope<Uint8List>> downloadAdminSlotTableCsv({
    String? lotCode,
  }) {
    return apiClient.getBytes(
      '/api/v1/admin/parking/slot-table',
      queryParameters: {
        'format': 'csv',
        if (lotCode != null) 'lot_code': lotCode,
      },
    );
  }

  /// `GET /api/v1/admin/parking/slots`
  Future<ApiEnvelope<AdminParkingSlotsListDto>> listAdminSlots({
    String? lotCode,
    int? limit,
    int? offset,
  }) {
    return apiClient.get<AdminParkingSlotsListDto>(
      '/api/v1/admin/parking/slots',
      queryParameters: {
        if (lotCode != null) 'lot_code': lotCode,
        if (limit != null) 'limit': limit,
        if (offset != null) 'offset': offset,
      },
      parser: AdminParkingSlotsListDto.fromJson,
    );
  }

  /// `POST /api/v1/admin/parking/slots`
  Future<ApiEnvelope<AdminParkingSlotDto>> createAdminSlot(
    AdminParkingSlotCreateRequest request,
  ) {
    return apiClient.post<AdminParkingSlotDto>(
      '/api/v1/admin/parking/slots',
      body: request.toJson(),
      parser: AdminParkingSlotDto.fromJson,
    );
  }

  /// `GET /api/v1/admin/parking/slots/{space_id}`
  Future<ApiEnvelope<AdminParkingSlotDto>> getAdminSlot(String spaceId) {
    return apiClient.get<AdminParkingSlotDto>(
      '/api/v1/admin/parking/slots/$spaceId',
      parser: AdminParkingSlotDto.fromJson,
    );
  }

  /// `POST /api/v1/admin/parking/slots/{space_id}/retire`
  Future<ApiEnvelope<AdminParkingSlotDto>> retireAdminSlot({
    required String spaceId,
    required String reason,
  }) {
    return apiClient.post<AdminParkingSlotDto>(
      '/api/v1/admin/parking/slots/$spaceId/retire',
      body: {'reason': reason.trim()},
      parser: AdminParkingSlotDto.fromJson,
    );
  }

  /// `POST /api/v1/admin/parking/slots/{space_id}/update`
  Future<ApiEnvelope<AdminParkingSlotDto>> updateAdminSlot({
    required String spaceId,
    required AdminParkingSlotUpdateRequest request,
  }) {
    return apiClient.post<AdminParkingSlotDto>(
      '/api/v1/admin/parking/slots/$spaceId/update',
      body: request.toJson(),
      parser: AdminParkingSlotDto.fromJson,
    );
  }

  // ===========================================================================
  // Legacy compatibility helpers used by existing simulator/views
  // ===========================================================================

  Future<ApiEnvelope<List<SpaceDto>>> fetchParkingAvailabilityReal(
      {String? lotCode, String? compatibility}) async {
    final spaces = <SpaceDto>[];
    var offset = 0;
    while (true) {
      final result =
          await listAdminSlots(lotCode: lotCode, offset: offset, limit: 100);
      final page = result.data;
      if (!result.ok || page == null) {
        return ApiEnvelope(ok: false, error: result.error, meta: result.meta);
      }
      for (final slot in page.slots) {
        final bay = slot.toSpaceDto();
        if (compatibility == null || bay.compatibility == compatibility) {
          spaces.add(bay.copyWith(
              isStale: slot.extra['is_stale'] == true ||
                  (slot.sensed && slot.extra['camera_online'] == false),
              allocationStatus: slot.extra['allocation_status']?.toString() ??
                  (slot.state == 'held' ? 'held' : bay.allocationStatus)));
        }
      }
      offset += page.slots.length;
      if (offset >= page.total) {
        return ApiEnvelope(ok: true, data: spaces, meta: result.meta);
      }
      if (page.slots.isEmpty) {
        return ApiEnvelope.failure(
            code: 'INCOMPLETE_PAGE',
            message: 'The parking service returned an incomplete page.');
      }
    }
  }

  Future<ApiEnvelope<List<BuildingPriorityRow>>> fetchBuildingPrioritiesReal() {
    return apiClient.get<List<BuildingPriorityRow>>(
      '/api/v1/building-parking-priorities',
      parser: (json) => (json as List<dynamic>)
          .whereType<Map<String, dynamic>>()
          .map(BuildingPriorityRow.fromJson)
          .toList(),
    );
  }
}
