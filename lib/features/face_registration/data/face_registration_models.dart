/// DTOs for the Face Service Registration API
/// (see `DESKTOP_REGISTRATION_API.md`). Only fields named in the handoff docs
/// are modelled; the full decoded `data` map is kept in [raw] for the
/// "Technical Details" drawer.
library;

/// The 7 required angles, in display order.
const List<String> kFacePoseBins = [
  'frontal',
  'slight_left',
  'far_left',
  'slight_right',
  'far_right',
  'up',
  'down',
];

Map<String, dynamic> _map(Object? v) =>
    v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};

int? _int(Object? v) => v is num ? v.toInt() : int.tryParse('${v ?? ''}');

double? _double(Object? v) =>
    v is num ? v.toDouble() : double.tryParse('${v ?? ''}');

String? _str(Object? v) => v?.toString();

List<String> _strList(Object? v) =>
    v is List ? v.map((e) => e.toString()).toList() : const <String>[];

List<double>? _doubleList(Object? v) {
  if (v is! List) return null;
  final out = <double>[];
  for (final e in v) {
    final d = _double(e);
    if (d == null) return null;
    out.add(d);
  }
  return out;
}

/// Error category the UI reacts to (`FRONTEND_REGISTRATION_MECHANICS.md` §4.4).
enum FaceServiceErrorKind {
  /// `401 AUTHENTICATION_REQUIRED` — check `REGISTRATION_API_KEY`.
  authentication,

  /// `422 REQUEST_INVALID` — bad payload, undecodable frame, or
  /// expired/unknown `registration_id`.
  requestInvalid,

  /// `503 SERVICE_UNAVAILABLE` / `BACKEND_UNAVAILABLE` — do not auto-retry.
  unavailable,

  /// Face Service unreachable (connection refused, timeout, DNS…).
  network,

  /// Response could not be parsed as the `{ok, data, error}` envelope.
  malformed,

  /// Any other non-OK outcome.
  other,
}

class FaceServiceError {
  final int? httpStatus;
  final String code;
  final String message;
  final FaceServiceErrorKind kind;

  const FaceServiceError({
    required this.httpStatus,
    required this.code,
    required this.message,
    required this.kind,
  });

  static const String authenticationRequired = 'AUTHENTICATION_REQUIRED';
  static const String requestInvalid = 'REQUEST_INVALID';
  static const String serviceUnavailable = 'SERVICE_UNAVAILABLE';
  static const String backendUnavailable = 'BACKEND_UNAVAILABLE';
  static const String networkUnreachable = 'FACE_SERVICE_UNREACHABLE';
  static const String responseInvalid = 'RESPONSE_INVALID';

  /// Maps an `error.code` and/or HTTP status to a [FaceServiceErrorKind].
  /// An explicit `error.code` wins over the HTTP status.
  static FaceServiceErrorKind classify(String? code, int? status) {
    switch (code?.toUpperCase()) {
      case authenticationRequired:
        return FaceServiceErrorKind.authentication;
      case requestInvalid:
        return FaceServiceErrorKind.requestInvalid;
      case serviceUnavailable:
      case backendUnavailable:
        return FaceServiceErrorKind.unavailable;
    }
    switch (status) {
      case 401:
        return FaceServiceErrorKind.authentication;
      case 422:
        return FaceServiceErrorKind.requestInvalid;
      case 503:
        return FaceServiceErrorKind.unavailable;
    }
    return FaceServiceErrorKind.other;
  }

  static String defaultCodeFor(int? status) {
    switch (status) {
      case 401:
        return authenticationRequired;
      case 422:
        return requestInvalid;
      case 503:
        return serviceUnavailable;
      case null:
        return responseInvalid;
      default:
        return 'HTTP_$status';
    }
  }

  /// True when the service reports the 120 s capture session has expired.
  bool get isSessionTimeout =>
      code.toLowerCase().contains('session_timeout') ||
      message.toLowerCase().contains('session_timeout');

  /// Operator-facing explanation. Never includes the API key.
  String get operatorMessage {
    if (isSessionTimeout) {
      return 'Session timed out (120 s) — please restart registration.';
    }
    switch (kind) {
      case FaceServiceErrorKind.authentication:
        return 'The Face Service rejected this workstation (AUTHENTICATION_REQUIRED). '
            'Check the REGISTRATION_API_KEY configuration.';
      case FaceServiceErrorKind.requestInvalid:
        return 'The Face Service rejected the request (REQUEST_INVALID): $message. '
            'If the registration session expired, restart registration.';
      case FaceServiceErrorKind.unavailable:
        return 'The SENTRY Backend is offline or returned an uncertain outcome ($code). '
            'Do not retry yet — refresh the enrollment state from the Backend first.';
      case FaceServiceErrorKind.network:
        return 'Cannot reach the Face Service. Check the network connection and '
            'FACE_SERVICE_BASE_URL. ($message)';
      case FaceServiceErrorKind.malformed:
        return 'The Face Service returned an unexpected response ($message).';
      case FaceServiceErrorKind.other:
        return '$code: $message';
    }
  }

  @override
  String toString() => 'FaceServiceError($httpStatus $code: $message)';
}

/// Result of one Face Service call: either [data] or [error], plus the raw
/// decoded envelope for the Technical Details drawer.
class FaceApiResult<T> {
  final T? data;
  final FaceServiceError? error;
  final int? httpStatus;
  final Map<String, dynamic>? rawEnvelope;

  const FaceApiResult._(this.data, this.error, this.httpStatus, this.rawEnvelope);

  const FaceApiResult.success(T data, {int? httpStatus, Map<String, dynamic>? raw})
      : this._(data, null, httpStatus, raw);

  FaceApiResult.failure(FaceServiceError error, {Map<String, dynamic>? raw})
      : this._(null, error, error.httpStatus, raw);

  bool get ok => error == null && data != null;
}

/// `GET /api/v1/registration/health`
class FaceHealthData {
  final int? minSamples;
  final int? minPerPose;
  final int? maxPerPose;
  final List<String> requiredPoseBins;
  final Map<String, dynamic> raw;

  const FaceHealthData({
    this.minSamples,
    this.minPerPose,
    this.maxPerPose,
    this.requiredPoseBins = const [],
    this.raw = const {},
  });

  factory FaceHealthData.fromJson(Object? json) {
    final m = _map(json);
    return FaceHealthData(
      minSamples: _int(m['min_samples']),
      minPerPose: _int(m['min_per_pose']),
      maxPerPose: _int(m['max_per_pose']),
      requiredPoseBins: _strList(m['required_pose_bins']),
      raw: m,
    );
  }
}

/// `POST /api/v1/registration/start` request.
class FaceStartRequest {
  final String enrollmentId;
  final String userCode;
  final String consentRef;
  final String operatorRef;

  const FaceStartRequest({
    required this.enrollmentId,
    required this.userCode,
    required this.consentRef,
    required this.operatorRef,
  });

  Map<String, dynamic> toJson() => {
        'enrollment_id': enrollmentId,
        'user_code': userCode,
        'consent_ref': consentRef,
        'operator_ref': operatorRef,
      };
}

/// `POST /api/v1/registration/start` response `data`.
class FaceStartData {
  final String registrationId;
  final String? enrollmentId;
  final String? userCode;
  final String? state;
  final int minSamples;
  final int? targetSamples;
  final int maxSamples;
  final int minPerPose;
  final int maxPerPose;
  final List<String> requiredPoseBins;
  final Map<String, dynamic> backend;
  final Map<String, dynamic> raw;

  const FaceStartData({
    required this.registrationId,
    this.enrollmentId,
    this.userCode,
    this.state,
    this.minSamples = 35,
    this.targetSamples,
    this.maxSamples = 70,
    this.minPerPose = 5,
    this.maxPerPose = 10,
    this.requiredPoseBins = kFacePoseBins,
    this.backend = const {},
    this.raw = const {},
  });

  factory FaceStartData.fromJson(Object? json) {
    final m = _map(json);
    final bins = _strList(m['required_pose_bins']);
    return FaceStartData(
      registrationId: _str(m['registration_id']) ?? '',
      enrollmentId: _str(m['enrollment_id']),
      userCode: _str(m['user_code']),
      state: _str(m['state']),
      minSamples: _int(m['min_samples']) ?? 35,
      targetSamples: _int(m['target_samples']),
      maxSamples: _int(m['max_samples']) ?? 70,
      minPerPose: _int(m['min_per_pose']) ?? 5,
      maxPerPose: _int(m['max_per_pose']) ?? 10,
      requiredPoseBins: bins.isEmpty ? kFacePoseBins : bins,
      backend: _map(m['backend']),
      raw: m,
    );
  }
}

class FaceLighting {
  final String status;
  final double? meanIntensity;
  final double? clippedFraction;
  final String? message;

  const FaceLighting({
    required this.status,
    this.meanIntensity,
    this.clippedFraction,
    this.message,
  });

  static FaceLighting? fromJson(Object? json) {
    if (json is! Map) return null;
    final m = _map(json);
    return FaceLighting(
      status: _str(m['status']) ?? 'unknown',
      meanIntensity: _double(m['mean_intensity']),
      clippedFraction: _double(m['clipped_fraction']),
      message: _str(m['message']),
    );
  }
}

/// `POST /api/v1/registration/frame` response `data`.
class FaceFrameData {
  final bool accepted;
  final String? reason;
  final String? poseBin;
  final int acceptedCount;
  final int? minSamples;
  final int? maxSamples;
  final int? minPerPose;
  final Map<String, int> poseBinCounts;
  final List<String> coveredPoseBins;
  final List<String> missingPoseBins;
  final bool readyToFinalize;

  /// Target face box. The handoff example is `[180.0, 95.0, 220.0, 260.0]`;
  /// it is interpreted as `[x, y, width, height]` (see [faceBoxRect]).
  final List<double>? faceBox;
  final List<List<double>> otherFaceBoxes;
  final bool closestFaceSelected;

  /// `[width, height]` of the frame the boxes refer to.
  final List<double>? frameSize;
  final double? liveYaw;
  final double? livePitch;
  final FaceLighting? lighting;
  final Map<String, dynamic> raw;

  const FaceFrameData({
    required this.accepted,
    this.reason,
    this.poseBin,
    this.acceptedCount = 0,
    this.minSamples,
    this.maxSamples,
    this.minPerPose,
    this.poseBinCounts = const {},
    this.coveredPoseBins = const [],
    this.missingPoseBins = const [],
    this.readyToFinalize = false,
    this.faceBox,
    this.otherFaceBoxes = const [],
    this.closestFaceSelected = false,
    this.frameSize,
    this.liveYaw,
    this.livePitch,
    this.lighting,
    this.raw = const {},
  });

  factory FaceFrameData.fromJson(Object? json) {
    final m = _map(json);
    final counts = <String, int>{};
    _map(m['pose_bin_counts']).forEach((k, v) {
      final n = _int(v);
      if (n != null) counts[k] = n;
    });
    final others = <List<double>>[];
    final rawOthers = m['other_face_boxes'];
    if (rawOthers is List) {
      for (final b in rawOthers) {
        final box = _doubleList(b);
        if (box != null && box.length == 4) others.add(box);
      }
    }
    final box = _doubleList(m['face_box']);
    final size = _doubleList(m['frame_size']);
    final pose = _map(m['live_pose']);
    return FaceFrameData(
      accepted: m['accepted'] == true,
      reason: _str(m['reason']),
      poseBin: _str(m['pose_bin']),
      acceptedCount: _int(m['accepted_count']) ?? 0,
      minSamples: _int(m['min_samples']),
      maxSamples: _int(m['max_samples']),
      minPerPose: _int(m['min_per_pose']),
      poseBinCounts: counts,
      coveredPoseBins: _strList(m['covered_pose_bins']),
      missingPoseBins: _strList(m['missing_pose_bins']),
      readyToFinalize: m['ready_to_finalize'] == true,
      faceBox: box != null && box.length == 4 ? box : null,
      otherFaceBoxes: others,
      closestFaceSelected: m['closest_face_selected'] == true,
      frameSize: size != null && size.length == 2 ? size : null,
      liveYaw: _double(pose['yaw']),
      livePitch: _double(pose['pitch']),
      lighting: FaceLighting.fromJson(m['lighting']),
      raw: m,
    );
  }
}

/// `POST /api/v1/registration/finalize` response `data`.
class FaceFinalizeData {
  static const String readyForVerification = 'ready_for_verification';
  static const String rejected = 'rejected';

  final String status;
  final int? samplesKept;
  final int? outliersDropped;
  final String? reason;
  final Map<String, dynamic> raw;

  const FaceFinalizeData({
    required this.status,
    this.samplesKept,
    this.outliersDropped,
    this.reason,
    this.raw = const {},
  });

  factory FaceFinalizeData.fromJson(Object? json) {
    final m = _map(json);
    return FaceFinalizeData(
      status: _str(m['status']) ?? '',
      samplesKept: _int(m['samples_kept']),
      outliersDropped: _int(m['outliers_dropped']),
      reason: _str(m['reason']),
      raw: m,
    );
  }
}

/// `POST /api/v1/registration/verify` response `data`.
class FaceVerifyData {
  final bool verified;
  final String? reason;
  final String? templateId;
  final String? templateVersion;
  final String? backendState;
  final Map<String, dynamic> raw;

  const FaceVerifyData({
    required this.verified,
    this.reason,
    this.templateId,
    this.templateVersion,
    this.backendState,
    this.raw = const {},
  });

  factory FaceVerifyData.fromJson(Object? json) {
    final m = _map(json);
    return FaceVerifyData(
      verified: m['verified'] == true,
      reason: _str(m['reason']),
      templateId: _str(m['template_id']),
      templateVersion: _str(m['template_version']),
      backendState: _str(_map(m['backend'])['state']),
      raw: m,
    );
  }
}

/// `POST /api/v1/registration/cancel` response `data` (shape not specified;
/// kept raw).
class FaceCancelData {
  final Map<String, dynamic> raw;
  const FaceCancelData({this.raw = const {}});
  factory FaceCancelData.fromJson(Object? json) => FaceCancelData(raw: _map(json));
}
