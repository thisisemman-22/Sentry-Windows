import 'dart:math';

/// Bounds metadata for a Contract 1.2.1 admin service setting.
class ServiceSettingBounds {
  final num? min;
  final num? max;
  final num? step;
  final bool nullable;
  final int? maxLength;
  final List<String> schemes;

  const ServiceSettingBounds({
    this.min,
    this.max,
    this.step,
    this.nullable = false,
    this.maxLength,
    this.schemes = const [],
  });

  factory ServiceSettingBounds.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const ServiceSettingBounds();
    return ServiceSettingBounds(
      min: json['min'] as num?,
      max: json['max'] as num?,
      step: json['step'] as num?,
      nullable: json['nullable'] == true,
      maxLength: (json['max_length'] as num?)?.toInt(),
      schemes: (json['schemes'] as List?)
              ?.map((e) => e.toString())
              .toList(growable: false) ??
          const [],
    );
  }
}

/// Single setting item returned by `GET /api/v1/admin/settings` or `/{group}`.
class ServiceSettingItem {
  final String key;
  final String group;
  final String type; // 'int' | 'float' | 'bool' | 'string'
  final dynamic defaultValue;
  final ServiceSettingBounds bounds;
  final String apply; // 'live' | 'restart'
  final bool isSecret;
  final String description;
  final String? rule;
  final dynamic value;
  final bool isSet;
  final bool isDefault;

  const ServiceSettingItem({
    required this.key,
    required this.group,
    required this.type,
    required this.defaultValue,
    this.bounds = const ServiceSettingBounds(),
    required this.apply,
    this.isSecret = false,
    required this.description,
    this.rule,
    required this.value,
    this.isSet = false,
    this.isDefault = true,
  });

  bool get requiresRestart => apply == 'restart';
  bool get isLive => apply == 'live';

  factory ServiceSettingItem.fromJson(Map<String, dynamic> json) {
    return ServiceSettingItem(
      key: json['key']?.toString() ?? '',
      group: json['group']?.toString() ?? '',
      type: json['type']?.toString() ?? 'string',
      defaultValue: json['default'],
      bounds: ServiceSettingBounds.fromJson(
        json['bounds'] is Map
            ? Map<String, dynamic>.from(json['bounds'] as Map)
            : null,
      ),
      apply: json['apply']?.toString() ?? 'restart',
      isSecret: json['is_secret'] == true,
      description: json['description']?.toString() ?? '',
      rule: json['rule']?.toString(),
      value: json['value'],
      isSet: json['is_set'] == true,
      isDefault: json['is_default'] != false,
    );
  }

  ServiceSettingItem copyWith({
    dynamic value,
    bool? isSet,
    bool? isDefault,
  }) {
    return ServiceSettingItem(
      key: key,
      group: group,
      type: type,
      defaultValue: defaultValue,
      bounds: bounds,
      apply: apply,
      isSecret: isSecret,
      description: description,
      rule: rule,
      value: value,
      isSet: isSet ?? this.isSet,
      isDefault: isDefault ?? this.isDefault,
    );
  }
}

/// Snapshot of Contract 1.2.1 `groups` (`alpr`, `face`, `occupancy`) plus
/// optimistic-concurrency `version`, `etag`, and PATCH/reset metadata.
class ServiceSettingsSnapshot {
  final int version;
  final String? etag;
  final Map<String, List<ServiceSettingItem>> groups;
  final List<String> changedKeys;
  final List<String> restartRequiredKeys;
  final bool idempotentReplay;

  const ServiceSettingsSnapshot({
    required this.version,
    this.etag,
    required this.groups,
    this.changedKeys = const [],
    this.restartRequiredKeys = const [],
    this.idempotentReplay = false,
  });

  List<ServiceSettingItem> itemsFor(String group) =>
      groups[group] ?? const <ServiceSettingItem>[];

  ServiceSettingItem? findByKey(String key) {
    for (final list in groups.values) {
      for (final item in list) {
        if (item.key == key) return item;
      }
    }
    return null;
  }

  factory ServiceSettingsSnapshot.fromJson(
    Map<String, dynamic> json, {
    bool idempotentReplay = false,
  }) {
    final rawGroups = json['groups'];
    final parsedGroups = <String, List<ServiceSettingItem>>{};
    if (rawGroups is Map) {
      for (final entry in rawGroups.entries) {
        final groupKey = entry.key.toString();
        final list = entry.value;
        if (list is List) {
          parsedGroups[groupKey] = [
            for (final raw in list)
              if (raw is Map)
                ServiceSettingItem.fromJson(Map<String, dynamic>.from(raw)),
          ];
        }
      }
    }
    return ServiceSettingsSnapshot(
      version: (json['saved_version'] as num?)?.toInt() ??
          (json['version'] as num?)?.toInt() ??
          0,
      etag: json['etag']?.toString(),
      groups: parsedGroups,
      changedKeys: (json['changed_keys'] as List?)
              ?.map((e) => e.toString())
              .toList(growable: false) ??
          const [],
      restartRequiredKeys: (json['restart_required_keys'] as List?)
              ?.map((e) => e.toString())
              .toList(growable: false) ??
          const [],
      idempotentReplay: idempotentReplay,
    );
  }

  ServiceSettingsSnapshot copyWith({
    int? version,
    String? etag,
    Map<String, List<ServiceSettingItem>>? groups,
    List<String>? changedKeys,
    List<String>? restartRequiredKeys,
    bool? idempotentReplay,
  }) {
    return ServiceSettingsSnapshot(
      version: version ?? this.version,
      etag: etag ?? this.etag,
      groups: groups ?? this.groups,
      changedKeys: changedKeys ?? this.changedKeys,
      restartRequiredKeys: restartRequiredKeys ?? this.restartRequiredKeys,
      idempotentReplay: idempotentReplay ?? this.idempotentReplay,
    );
  }
}

/// Validates a pending PATCH map against Contract 1.2.1 bounds, RTSP masking
/// rules, and cross-field rules before sending to the backend.
/// Returns a `(code, message)` pair on error, or `null` when valid.
({String code, String message})? validateServiceSettingsPatch(
  Map<String, dynamic> pendingValues,
  ServiceSettingsSnapshot current,
) {
  dynamic effective(String key) {
    if (pendingValues.containsKey(key)) return pendingValues[key];
    return current.findByKey(key)?.value;
  }

  for (final entry in pendingValues.entries) {
    final item = current.findByKey(entry.key);
    if (item == null) {
      return (
        code: 'SETTING_UNKNOWN',
        message: 'Unknown setting key: ${entry.key}',
      );
    }
    final val = entry.value;
    if (val == null) {
      if (!item.bounds.nullable) {
        return (
          code: 'SETTING_OUT_OF_BOUNDS',
          message: '${item.key} cannot be null.',
        );
      }
      continue;
    }

    if (item.isSecret) {
      final str = val.toString();
      if (str.contains('***')) {
        return (
          code: 'SETTING_MASKED_VALUE',
          message:
              'Masked RTSP value cannot be submitted for ${item.key}. Enter a new stream URL or clear it.',
        );
      }
      if (str.isNotEmpty) {
        if (item.bounds.maxLength != null &&
            str.length > item.bounds.maxLength!) {
          return (
            code: 'SETTING_OUT_OF_BOUNDS',
            message:
                '${item.key} exceeds ${item.bounds.maxLength} characters.',
          );
        }
        final uri = Uri.tryParse(str);
        if (uri == null ||
            !item.bounds.schemes.contains(uri.scheme.toLowerCase()) ||
            uri.host.isEmpty) {
          return (
            code: 'SETTING_OUT_OF_BOUNDS',
            message:
                '${item.key} must be a valid ${item.bounds.schemes.join('/')} URL with a host.',
          );
        }
      }
    } else if (item.type == 'int' || item.type == 'float') {
      if (val is! num) {
        return (
          code: 'SETTING_OUT_OF_BOUNDS',
          message: '${item.key} must be a number.',
        );
      }
      if (item.type == 'int' && val is double && val != val.roundToDouble()) {
        return (
          code: 'SETTING_OUT_OF_BOUNDS',
          message: '${item.key} must be a whole integer.',
        );
      }
      final minVal = item.bounds.min;
      final maxVal = item.bounds.max;
      if (minVal != null && val < minVal - 1e-9) {
        return (
          code: 'SETTING_OUT_OF_BOUNDS',
          message: '${item.key} must be >= $minVal.',
        );
      }
      if (maxVal != null && val > maxVal + 1e-9) {
        return (
          code: 'SETTING_OUT_OF_BOUNDS',
          message: '${item.key} must be <= $maxVal.',
        );
      }
    }
  }

  final accept = effective('face.policy.accept_threshold');
  final reject = effective('face.policy.reject_threshold');
  if (accept is num && reject is num && accept <= reject) {
    return (
      code: 'FACE_ACCEPT_NOT_ABOVE_REJECT',
      message:
          'Match accept threshold ($accept) must be greater than reject threshold ($reject).',
    );
  }

  final expMin = effective('face.quality.exposure_mean_min');
  final expMax = effective('face.quality.exposure_mean_max');
  if (expMin is num && expMax is num && expMin >= expMax) {
    return (
      code: 'FACE_EXPOSURE_RANGE_INVALID',
      message:
          'Lighting minimum ($expMin) must be less than lighting maximum ($expMax).',
    );
  }

  final consistent = effective('face.policy.min_consistent_frames');
  final budget = effective('face.policy.frame_budget');
  if (consistent is num && budget is num && consistent > budget) {
    return (
      code: 'FACE_CONSISTENT_FRAMES_OVER_BUDGET',
      message:
          'Consistent frames required ($consistent) cannot exceed gate frame budget ($budget).',
    );
  }

  final minSamples = effective('face.registration.min_samples_per_pose_bin');
  final maxSamples = effective('face.registration.max_samples_per_pose_bin');
  if (minSamples is num && maxSamples is num && minSamples > maxSamples) {
    return (
      code: 'FACE_POSE_SAMPLES_RANGE_INVALID',
      message:
          'Registration min samples per angle ($minSamples) cannot exceed max samples ($maxSamples).',
    );
  }

  return null;
}

/// Masks an RTSP URL using the same scheme+host rule as Contract 1.2.1.
String maskRtspUrl(String clearUrl) {
  final trimmed = clearUrl.trim();
  if (trimmed.isEmpty) return '';
  final uri = Uri.tryParse(trimmed);
  if (uri == null || uri.host.isEmpty) return trimmed;
  final hasCreds = uri.userInfo.isNotEmpty;
  return hasCreds
      ? '${uri.scheme}://***@${uri.host}'
      : '${uri.scheme}://${uri.host}';
}

/// Generates a lightweight v4-style UUID for `change_id` idempotency keys.
String generateSettingsChangeId() {
  final rng = Random.secure();
  String hex(int count) => List.generate(
        count,
        (_) => rng.nextInt(16).toRadixString(16),
      ).join();
  final variant = (8 + rng.nextInt(4)).toRadixString(16);
  return '${hex(8)}-${hex(4)}-4${hex(3)}-$variant${hex(3)}-${hex(12)}';
}

/// Full Contract 1.2.1 default catalog for Demo mode and offline inspection.
ServiceSettingsSnapshot defaultServiceSettingsSnapshot() {
  ServiceSettingItem numItem({
    required String key,
    required String group,
    required String type,
    required num? defaultValue,
    required num min,
    required num max,
    num? step,
    bool nullable = false,
    String apply = 'restart',
    required String description,
    String? rule,
  }) {
    return ServiceSettingItem(
      key: key,
      group: group,
      type: type,
      defaultValue: defaultValue,
      bounds: ServiceSettingBounds(
        min: min,
        max: max,
        step: step,
        nullable: nullable,
      ),
      apply: apply,
      description: description,
      rule: rule,
      value: defaultValue,
      isSet: false,
      isDefault: true,
    );
  }

  ServiceSettingItem boolItem({
    required String key,
    required String group,
    bool defaultValue = false,
    String apply = 'live',
    required String description,
  }) {
    return ServiceSettingItem(
      key: key,
      group: group,
      type: 'bool',
      defaultValue: defaultValue,
      apply: apply,
      description: description,
      value: defaultValue,
      isSet: false,
      isDefault: true,
    );
  }

  ServiceSettingItem rtspItem(String cameraId) {
    return ServiceSettingItem(
      key: 'occupancy.rtsp_url.$cameraId',
      group: 'occupancy',
      type: 'string',
      defaultValue: '',
      bounds: const ServiceSettingBounds(
        maxLength: 512,
        schemes: ['rtsp', 'rtsps', 'http', 'https'],
      ),
      apply: 'live',
      isSecret: true,
      description:
          'Stream URL for $cameraId (stored encrypted; write-only masked in UI).',
      value: null,
      isSet: false,
      isDefault: true,
    );
  }

  const cameraIds = [
    'cam-area-b1-01',
    'cam-area-b1-02',
    'cam-area-b1-03',
    'cam-area-b1-04',
    'cam-area-b2-01',
    'cam-area-b2-02',
    'cam-area-b3-01',
    'cam-area-b3-02',
    'cam-area-b4-01',
    'cam-area-b4-02',
  ];

  return ServiceSettingsSnapshot(
    version: 0,
    etag: '"s0-demo"',
    groups: {
      'alpr': [
        numItem(
          key: 'alpr.detection.conf_threshold',
          group: 'alpr',
          type: 'float',
          defaultValue: 0.25,
          min: 0.05,
          max: 0.95,
          step: 0.01,
          description: 'Plate detection confidence cutoff.',
        ),
        numItem(
          key: 'alpr.detection.ocr_conf_threshold',
          group: 'alpr',
          type: 'float',
          defaultValue: 0.48,
          min: 0.05,
          max: 0.95,
          step: 0.01,
          description: 'OCR character recognition confidence cutoff.',
        ),
        numItem(
          key: 'alpr.detection.min_reads',
          group: 'alpr',
          type: 'int',
          defaultValue: 3,
          min: 1,
          max: 10,
          step: 1,
          description:
              'Weighted plate confirmation score required before emitting.',
        ),
        numItem(
          key: 'alpr.detection.cooldown_sec',
          group: 'alpr',
          type: 'int',
          defaultValue: 90,
          min: 0,
          max: 300,
          step: 1,
          description: 'Duplicate plate suppression cooldown (seconds).',
        ),
        numItem(
          key: 'alpr.api.timeout_sec',
          group: 'alpr',
          type: 'int',
          defaultValue: 5,
          min: 1,
          max: 10,
          step: 1,
          description: 'Backend observation request timeout (seconds).',
        ),
        numItem(
          key: 'alpr.heartbeat_interval_s',
          group: 'alpr',
          type: 'int',
          defaultValue: 60,
          min: 15,
          max: 90,
          step: 1,
          description: 'Device heartbeat interval (kept < 180 s offline limit).',
        ),
      ],
      'face': [
        numItem(
          key: 'face.policy.accept_threshold',
          group: 'face',
          type: 'float',
          defaultValue: 0.65,
          min: 0.40,
          max: 0.85,
          step: 0.01,
          description: 'L2-normalized 512-D cosine similarity cutoff for MATCH.',
          rule: 'Must be greater than face.policy.reject_threshold.',
        ),
        numItem(
          key: 'face.policy.reject_threshold',
          group: 'face',
          type: 'float',
          defaultValue: 0.45,
          min: 0.20,
          max: 0.65,
          step: 0.01,
          description: 'Cosine similarity cutoff below which probe is NO_MATCH.',
          rule: 'Must be less than face.policy.accept_threshold.',
        ),
        numItem(
          key: 'face.policy.runner_up_margin',
          group: 'face',
          type: 'float',
          defaultValue: 0.08,
          min: 0.02,
          max: 0.25,
          step: 0.01,
          description: 'Minimum top1 - top2 cosine similarity gap.',
        ),
        numItem(
          key: 'face.detection.score_threshold',
          group: 'face',
          type: 'float',
          defaultValue: 0.50,
          min: 0.30,
          max: 0.85,
          step: 0.05,
          description: 'Minimum YOLOv11-face bounding-box confidence score.',
        ),
        numItem(
          key: 'face.quality.min_face_px',
          group: 'face',
          type: 'int',
          defaultValue: 60,
          min: 40,
          max: 160,
          step: 1,
          description: 'Minimum smaller side of detected face box (px).',
        ),
        numItem(
          key: 'face.quality.blur_min_laplacian_var',
          group: 'face',
          type: 'float',
          defaultValue: 30.0,
          min: 10.0,
          max: 100.0,
          step: 1.0,
          description: 'Minimum Laplacian variance on 112x112 face crop.',
        ),
        numItem(
          key: 'face.quality.exposure_mean_min',
          group: 'face',
          type: 'int',
          defaultValue: 45,
          min: 20,
          max: 90,
          step: 1,
          description: 'Minimum mean brightness (0-255) before rejecting dark frames.',
          rule: 'Must be less than face.quality.exposure_mean_max.',
        ),
        numItem(
          key: 'face.quality.exposure_mean_max',
          group: 'face',
          type: 'int',
          defaultValue: 215,
          min: 180,
          max: 245,
          step: 1,
          description: 'Maximum mean brightness (0-255) before rejecting glare.',
          rule: 'Must be greater than face.quality.exposure_mean_min.',
        ),
        numItem(
          key: 'face.quality.max_roll_deg',
          group: 'face',
          type: 'int',
          defaultValue: 40,
          min: 15,
          max: 45,
          step: 1,
          description: 'Maximum head roll angle (degrees) allowed.',
        ),
        numItem(
          key: 'face.policy.frame_budget',
          group: 'face',
          type: 'int',
          defaultValue: 5,
          min: 1,
          max: 15,
          step: 1,
          description: 'Maximum frames evaluated per entry attempt.',
        ),
        numItem(
          key: 'face.policy.min_consistent_frames',
          group: 'face',
          type: 'int',
          defaultValue: 2,
          min: 1,
          max: 5,
          step: 1,
          description: 'Minimum agreeing frames required before emitting MATCH.',
          rule: 'Must not exceed face.policy.frame_budget.',
        ),
        numItem(
          key: 'face.registration.min_samples_per_pose_bin',
          group: 'face',
          type: 'int',
          defaultValue: 5,
          min: 1,
          max: 10,
          step: 1,
          description: 'Minimum samples captured per pose bin (7 angles).',
          rule: 'Must not exceed face.registration.max_samples_per_pose_bin.',
        ),
        numItem(
          key: 'face.registration.max_samples_per_pose_bin',
          group: 'face',
          type: 'int',
          defaultValue: 10,
          min: 2,
          max: 15,
          step: 1,
          description: 'Maximum samples captured per pose bin (7 angles).',
          rule: 'Must be >= face.registration.min_samples_per_pose_bin.',
        ),
        numItem(
          key: 'face.registration.session_timeout_seconds',
          group: 'face',
          type: 'float',
          defaultValue: 120.0,
          min: 60.0,
          max: 300.0,
          step: 5.0,
          description: 'Registration session auto-expiry timeout (seconds).',
        ),
        numItem(
          key: 'face.heartbeat_interval_s',
          group: 'face',
          type: 'int',
          defaultValue: 60,
          min: 15,
          max: 90,
          step: 1,
          description: 'Device heartbeat interval (kept < 180 s offline limit).',
        ),
      ],
      'occupancy': [
        numItem(
          key: 'occupancy.occupancy_threshold',
          group: 'occupancy',
          type: 'float',
          defaultValue: 0.50,
          min: 0.35,
          max: 0.70,
          step: 0.01,
          apply: 'live',
          description: 'Global fused P(occupied) threshold across lots.',
        ),
        for (final lot in const ['B1', 'B2', 'B3', 'B4'])
          numItem(
            key: 'occupancy.occupancy_threshold.$lot',
            group: 'occupancy',
            type: 'float',
            defaultValue: null,
            min: 0.35,
            max: 0.70,
            step: 0.01,
            nullable: true,
            apply: 'live',
            description:
                'Occupied-slot threshold override for lot $lot (null uses global).',
          ),
        numItem(
          key: 'occupancy.yolo_full_thresh',
          group: 'occupancy',
          type: 'float',
          defaultValue: 0.24,
          min: 0.15,
          max: 0.50,
          step: 0.01,
          apply: 'live',
          description: 'Primary YOLOX-L full-frame confidence threshold.',
        ),
        numItem(
          key: 'occupancy.yolo_zoom_thresh',
          group: 'occupancy',
          type: 'float',
          defaultValue: 0.16,
          min: 0.10,
          max: 0.40,
          step: 0.01,
          apply: 'live',
          description: 'Secondary zoom-crop confidence threshold.',
        ),
        numItem(
          key: 'occupancy.smoothing_consecutive_frames',
          group: 'occupancy',
          type: 'int',
          defaultValue: 2,
          min: 1,
          max: 5,
          step: 1,
          apply: 'live',
          description: 'Consecutive frames required before emitting a state flip.',
        ),
        numItem(
          key: 'occupancy.freshness_threshold_s',
          group: 'occupancy',
          type: 'float',
          defaultValue: 30.0,
          min: 10.0,
          max: 120.0,
          step: 1.0,
          apply: 'live',
          description: 'Camera feed staleness threshold (seconds).',
        ),
        numItem(
          key: 'occupancy.occlusion_ttl_s',
          group: 'occupancy',
          type: 'float',
          defaultValue: 60.0,
          min: 15.0,
          max: 180.0,
          step: 1.0,
          apply: 'live',
          description: 'Max hold time for transient occlusion (seconds).',
        ),
        for (final lot in const ['B1', 'B2', 'B3', 'B4'])
          boolItem(
            key: 'occupancy.lot_cutover_enabled.$lot',
            group: 'occupancy',
            apply: 'live',
            description:
                'Enable multi-camera CCTV cutover for lot $lot (false = legacy baseline).',
          ),
        boolItem(
          key: 'occupancy.feature_flags.report_cone_blocked_status',
          group: 'occupancy',
          apply: 'live',
          description: 'Emit cone-blocked empty bays as unknown (CCR-03).',
        ),
        boolItem(
          key: 'occupancy.feature_flags.emit_unknown_on_sustained_unreadable',
          group: 'occupancy',
          apply: 'live',
          description:
              'Emit unknown after sustained obstruction exceeds occlusion_ttl_s (CCR-02).',
        ),
        numItem(
          key: 'occupancy.config_reload_interval_s',
          group: 'occupancy',
          type: 'int',
          defaultValue: 60,
          min: 15,
          max: 300,
          step: 5,
          apply: 'restart',
          description: 'Background config pull interval (seconds).',
        ),
        numItem(
          key: 'occupancy.heartbeat_interval_s',
          group: 'occupancy',
          type: 'int',
          defaultValue: 60,
          min: 15,
          max: 90,
          step: 1,
          apply: 'restart',
          description: 'Device heartbeat interval (kept < 180 s offline limit).',
        ),
        for (final cam in cameraIds) rtspItem(cam),
      ],
    },
  );
}

/// Named preset of non-secret settings for an AI service group.
class ServiceSettingPreset {
  final String id;
  final String group; // 'occupancy' | 'alpr' | 'face'
  final String name;
  final String description;
  final Map<String, dynamic> values;
  final bool builtIn;

  const ServiceSettingPreset({
    required this.id,
    required this.group,
    required this.name,
    required this.description,
    required this.values,
    this.builtIn = false,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'group': group,
        'name': name,
        'description': description,
        'values': values,
        'built_in': builtIn,
      };

  factory ServiceSettingPreset.fromJson(Map<String, dynamic> json) {
    final rawValues = json['values'];
    final safeValues = <String, dynamic>{};
    if (rawValues is Map) {
      for (final entry in rawValues.entries) {
        final key = entry.key.toString();
        if (!key.startsWith('occupancy.rtsp_url.')) {
          safeValues[key] = entry.value;
        }
      }
    }
    return ServiceSettingPreset(
      id: json['id']?.toString() ?? '',
      group: json['group']?.toString() ?? '',
      name: json['name']?.toString() ?? '',
      description: json['description']?.toString() ?? '',
      values: safeValues,
      builtIn: json['built_in'] == true,
    );
  }
}

/// Built-in validated presets for `occupancy`, `alpr`, and `face`.
/// Never contains secret `occupancy.rtsp_url.*` keys.
List<ServiceSettingPreset> builtInServiceSettingsPresets(String group) {
  switch (group) {
    case 'occupancy':
      return const [
        ServiceSettingPreset(
          id: 'occupancy_balanced',
          group: 'occupancy',
          name: 'Balanced (Default)',
          description:
              'Canonical Contract 1.2.1 defaults for standard campus lighting and smoothing.',
          builtIn: true,
          values: {
            'occupancy.occupancy_threshold': 0.50,
            'occupancy.yolo_full_thresh': 0.24,
            'occupancy.yolo_zoom_thresh': 0.16,
            'occupancy.smoothing_consecutive_frames': 2,
            'occupancy.freshness_threshold_s': 30.0,
            'occupancy.occlusion_ttl_s': 60.0,
          },
        ),
        ServiceSettingPreset(
          id: 'occupancy_sensitive',
          group: 'occupancy',
          name: 'Sensitive Detection',
          description:
              'Lower confidence thresholds and 1-frame smoothing for dim or distant stalls.',
          builtIn: true,
          values: {
            'occupancy.occupancy_threshold': 0.42,
            'occupancy.yolo_full_thresh': 0.18,
            'occupancy.yolo_zoom_thresh': 0.12,
            'occupancy.smoothing_consecutive_frames': 1,
            'occupancy.freshness_threshold_s': 25.0,
            'occupancy.occlusion_ttl_s': 45.0,
          },
        ),
        ServiceSettingPreset(
          id: 'occupancy_antiflicker',
          group: 'occupancy',
          name: 'Anti-Flicker Stable',
          description:
              'Stricter detection cutoffs and 4-frame smoothing to suppress transient shadows.',
          builtIn: true,
          values: {
            'occupancy.occupancy_threshold': 0.58,
            'occupancy.yolo_full_thresh': 0.30,
            'occupancy.yolo_zoom_thresh': 0.22,
            'occupancy.smoothing_consecutive_frames': 4,
            'occupancy.freshness_threshold_s': 45.0,
            'occupancy.occlusion_ttl_s': 90.0,
          },
        ),
      ];
    case 'alpr':
      return const [
        ServiceSettingPreset(
          id: 'alpr_balanced',
          group: 'alpr',
          name: 'Balanced (Default)',
          description:
              'Standard ALPR plate detection, OCR confidence, and 90s duplicate cooldown.',
          builtIn: true,
          values: {
            'alpr.detection.conf_threshold': 0.25,
            'alpr.detection.ocr_conf_threshold': 0.48,
            'alpr.detection.min_reads': 3,
            'alpr.detection.cooldown_sec': 90,
            'alpr.api.timeout_sec': 5,
            'alpr.heartbeat_interval_s': 60,
          },
        ),
        ServiceSettingPreset(
          id: 'alpr_strict_precision',
          group: 'alpr',
          name: 'Strict High Precision',
          description:
              'Higher detection/OCR thresholds and 5-read confirmation to minimize false plate reads.',
          builtIn: true,
          values: {
            'alpr.detection.conf_threshold': 0.40,
            'alpr.detection.ocr_conf_threshold': 0.65,
            'alpr.detection.min_reads': 5,
            'alpr.detection.cooldown_sec': 120,
            'alpr.api.timeout_sec': 6,
          },
        ),
        ServiceSettingPreset(
          id: 'alpr_fast_capture',
          group: 'alpr',
          name: 'Fast Gate Capture',
          description:
              'Lower cutoffs and 2-read confirmation for fast-moving vehicles at busy gates.',
          builtIn: true,
          values: {
            'alpr.detection.conf_threshold': 0.18,
            'alpr.detection.ocr_conf_threshold': 0.38,
            'alpr.detection.min_reads': 2,
            'alpr.detection.cooldown_sec': 45,
            'alpr.api.timeout_sec': 4,
          },
        ),
      ];
    case 'face':
      return const [
        ServiceSettingPreset(
          id: 'face_balanced',
          group: 'face',
          name: 'Balanced (Default)',
          description:
              'Default cosine similarity placeholders (0.65/0.45) and standard quality gates.',
          builtIn: true,
          values: {
            'face.policy.accept_threshold': 0.65,
            'face.policy.reject_threshold': 0.45,
            'face.policy.runner_up_margin': 0.08,
            'face.detection.score_threshold': 0.50,
            'face.quality.min_face_px': 60,
            'face.quality.blur_min_laplacian_var': 30.0,
            'face.policy.frame_budget': 5,
            'face.policy.min_consistent_frames': 2,
          },
        ),
        ServiceSettingPreset(
          id: 'face_strict_security',
          group: 'face',
          name: 'Strict Security',
          description:
              'Tighter cosine similarity, sharper face crop requirement, and 3 consistent frames.',
          builtIn: true,
          values: {
            'face.policy.accept_threshold': 0.74,
            'face.policy.reject_threshold': 0.52,
            'face.policy.runner_up_margin': 0.12,
            'face.detection.score_threshold': 0.65,
            'face.quality.min_face_px': 80,
            'face.quality.blur_min_laplacian_var': 45.0,
            'face.policy.frame_budget': 7,
            'face.policy.min_consistent_frames': 3,
          },
        ),
        ServiceSettingPreset(
          id: 'face_fast_entry',
          group: 'face',
          name: 'Fast Entry',
          description:
              'Permissive quality gates and single-frame confirmation for faster gate throughput.',
          builtIn: true,
          values: {
            'face.policy.accept_threshold': 0.58,
            'face.policy.reject_threshold': 0.38,
            'face.policy.runner_up_margin': 0.06,
            'face.detection.score_threshold': 0.45,
            'face.quality.min_face_px': 50,
            'face.quality.blur_min_laplacian_var': 20.0,
            'face.policy.frame_budget': 4,
            'face.policy.min_consistent_frames': 1,
          },
        ),
      ];
    default:
      return const [];
  }
}
