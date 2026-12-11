import 'dart:async';

import '../data/face_registration_models.dart';

/// Operator-facing label and prompt for each of the 7 angles.
const Map<String, ({String label, String prompt})> kPoseBinText = {
  'frontal': (label: 'Frontal', prompt: 'Look straight at the camera'),
  'slight_left': (label: 'Slight left', prompt: 'Turn head slightly left'),
  'far_left': (label: 'Far left', prompt: 'Turn head further left'),
  'slight_right': (label: 'Slight right', prompt: 'Turn head slightly right'),
  'far_right': (label: 'Far right', prompt: 'Turn head further right'),
  'up': (label: 'Up', prompt: 'Tilt chin slightly up'),
  'down': (label: 'Down', prompt: 'Tilt chin slightly down'),
};

String poseBinLabel(String bin) => kPoseBinText[bin]?.label ?? bin;

/// Rejection reasons that are normal at 24 fps and must be ignored silently.
const Set<String> kSilentFrameReasons = {
  'duplicate_frame',
  'frame_spacing_too_short',
};

const String kSessionTimeoutReason = 'session_timeout';

/// Friendly hint for a rejected frame `reason`
/// (`FRONTEND_REGISTRATION_MECHANICS.md` §3C). Returns `null` for reasons that
/// are ignored silently, or when there is no reason.
String? hintForReason(String? reason) {
  if (reason == null || reason.isEmpty) return null;
  switch (reason) {
    case 'no_face':
      return 'No face detected — center your face in the camera.';
    case 'blurry':
      return 'Hold steady — frame is blurry.';
    case 'too_dark':
      return 'Too dark — move to a brighter area.';
    case 'too_bright':
    case 'exposure_clipped':
      return 'Too bright / glare — reduce direct light on your face.';
    case 'face_too_small':
      return 'Move closer to the camera.';
    case 'face_cut_off':
      return 'Keep your whole face inside the frame.';
    case 'pose_roll':
      return 'Straighten your head slightly.';
    case 'pose_yaw':
    case 'pose_pitch':
      return 'Angle too extreme — turn slightly back toward the camera.';
    case 'pose_bin_full':
      return 'This angle already has 10/10 frames — turn to a remaining angle.';
    case 'duplicate_frame':
    case 'frame_spacing_too_short':
      return null;
    case kSessionTimeoutReason:
      return 'Session timed out (120 s) — please restart registration.';
  }
  // Unknown reason: show it verbatim rather than inventing a meaning.
  return 'Frame not accepted ($reason).';
}

/// Validates `user_code` in the range `U001` – `U99999999`.
bool isValidUserCode(String value) {
  final m = RegExp(r'^U(\d{3,8})$').firstMatch(value.trim());
  if (m == null) return false;
  return int.parse(m.group(1)!) >= 1;
}

/// Capture targets returned by `/start`.
class CaptureTargets {
  final int minSamples;
  final int maxSamples;
  final int minPerPose;
  final int maxPerPose;
  final List<String> bins;

  const CaptureTargets({
    this.minSamples = 35,
    this.maxSamples = 70,
    this.minPerPose = 5,
    this.maxPerPose = 10,
    this.bins = kFacePoseBins,
  });

  factory CaptureTargets.fromStart(FaceStartData d) => CaptureTargets(
        minSamples: d.minSamples,
        maxSamples: d.maxSamples,
        minPerPose: d.minPerPose,
        maxPerPose: d.maxPerPose,
        bins: d.requiredPoseBins,
      );
}

/// Immutable 7-bin progress, driven entirely by the Face Service's
/// authoritative counters (`pose_bin_counts`, `accepted_count`,
/// `ready_to_finalize`). The UI never classifies poses itself.
class CaptureProgress {
  final CaptureTargets targets;
  final Map<String, int> counts;
  final int acceptedCount;
  final bool readyToFinalize;

  const CaptureProgress({
    this.targets = const CaptureTargets(),
    this.counts = const {},
    this.acceptedCount = 0,
    this.readyToFinalize = false,
  });

  /// Applies one `/frame` response. Responses carry the full counters, so a
  /// rejected frame still refreshes them.
  CaptureProgress apply(FaceFrameData f) {
    final next = <String, int>{for (final b in targets.bins) b: 0};
    f.poseBinCounts.forEach((k, v) => next[k] = v);
    return CaptureProgress(
      targets: targets,
      counts: next,
      acceptedCount: f.acceptedCount,
      readyToFinalize: f.readyToFinalize,
    );
  }

  int countFor(String bin) => counts[bin] ?? 0;

  /// Chip turns green once the bin reaches `min_per_pose` (5+).
  bool isBinComplete(String bin) => countFor(bin) >= targets.minPerPose;

  /// Angles still under `min_per_pose`, for the prompt banner.
  List<String> get remainingBins =>
      [for (final b in targets.bins) if (!isBinComplete(b)) b];

  /// "Proceed to Step 3" unlocks when the service says `ready_to_finalize`.
  bool get canProceed => readyToFinalize;

  /// Auto-advance to Step 3 once `accepted_count >= max_samples`.
  bool get shouldAutoAdvance => acceptedCount >= targets.maxSamples;

  /// Chip caption, e.g. `3 / 5+` or `✓ 7`.
  String chipCaption(String bin) => isBinComplete(bin)
      ? '✓ ${countFor(bin)}'
      : '${countFor(bin)} / ${targets.minPerPose}+';
}

/// Single-flight gate: at most one frame capture + upload in flight. A tick
/// that arrives while busy is dropped (never queued, never parallel).
class SerialGate {
  Future<void>? _inFlight;

  bool get busy => _inFlight != null;

  /// Runs [task] if idle; returns `null` without calling it when busy.
  Future<T?> run<T>(Future<T> Function() task) async {
    if (_inFlight != null) return null;
    final done = Completer<void>();
    _inFlight = done.future;
    try {
      return await task();
    } finally {
      _inFlight = null;
      done.complete();
    }
  }

  /// Completes once any in-flight task has finished.
  Future<void> get idle => _inFlight ?? Future<void>.value();
}
