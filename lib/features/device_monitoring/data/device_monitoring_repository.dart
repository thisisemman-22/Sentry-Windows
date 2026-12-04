import '../../../core/network/api_client.dart';
import '../../../core/network/api_envelope.dart';
import '../../../shared/models/device_models.dart';

/// Repository adapter for View 7 (`device_monitoring`) supporting:
/// - `GET /api/v1/devices` (D01–D07 registered producers)
class DeviceMonitoringRepository {
  final ApiClient apiClient;

  const DeviceMonitoringRepository({required this.apiClient});

  Future<ApiEnvelope<List<DeviceDto>>> fetchDevicesReal() {
    return apiClient.get<List<DeviceDto>>(
      '/api/v1/admin/system/devices',
      parser: (json) => (json['devices'] as List<dynamic>)
          .whereType<Map<String, dynamic>>()
          .map((d) {
            final hb = d['last_heartbeat'] is Map
                ? Map<String, dynamic>.from(d['last_heartbeat'] as Map)
                : const <String, dynamic>{};
            return DeviceDto.fromJson({
              ...d,
              'device_code': d['producer_id'],
              'device_type': d['device_kind'],
              'display_name': d['producer_id'],
              'location_label': d['lot_code'] ??
                  d['lane_id'] ??
                  d['gate_id'] ??
                  d['direction'] ??
                  d['device_kind'],
              'software_version':
                  hb['firmware_version'] ?? d['firmware_version'] ?? '',
              'last_error_code':
                  hb['last_error_code'] ?? d['last_error_code'],
              'status': hb['status'] ?? (d['online'] == true ? 'online' : 'offline'),
              'last_received_at':
                  hb['occurred_at'] ?? d['last_seen_at'],
            });
          })
          .toList(),
    );
  }
}
