import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/face_registration_api.dart';
import '../data/face_registration_config.dart';
import '../data/face_registration_models.dart';
import '../data/preview_frame_grabber.dart';
import 'capture_logic.dart';

/// The 4-step wizard (+ terminal "complete" screen).
enum FaceWizardStep { setup, capture, finalize, verify, complete }

const Object _unset = Object();

class FaceRegistrationState {
  final FaceWizardStep step;
  final String? configError;

  final bool healthChecking;
  final FaceHealthData? health;
  final FaceServiceError? healthError;

  final String? registrationId;
  final CaptureProgress progress;
  final FaceFrameData? lastFrame;
  final Map<String, dynamic>? lastRawResponse;
  final String? hint;
  final bool autoCapture;
  final int consecutiveEmptyGrabs;

  /// A request other than `/frame` is in flight (start/finalize/verify/cancel).
  final bool working;
  final FaceServiceError? error;

  /// Informational message shown on Step 1 (e.g. after rejection or timeout).
  final String? notice;
  final FaceFinalizeData? finalizeResult;
  final FaceVerifyData? verifyResult;

  const FaceRegistrationState({
    this.step = FaceWizardStep.setup,
    this.configError,
    this.healthChecking = false,
    this.health,
    this.healthError,
    this.registrationId,
    this.progress = const CaptureProgress(),
    this.lastFrame,
    this.lastRawResponse,
    this.hint,
    this.autoCapture = true,
    this.consecutiveEmptyGrabs = 0,
    this.working = false,
    this.error,
    this.notice,
    this.finalizeResult,
    this.verifyResult,
  });

  /// A Face Service session exists that must be cancelled on abort.
  bool get sessionActive =>
      registrationId != null &&
      (step == FaceWizardStep.capture ||
          step == FaceWizardStep.finalize ||
          step == FaceWizardStep.verify);

  /// Retrying blindly is not allowed for these (§4.4).
  bool get retryBlocked =>
      error?.kind == FaceServiceErrorKind.unavailable ||
      error?.kind == FaceServiceErrorKind.authentication;

  /// ~3 s of empty grabs at 24 fps: the preview is not producing frames.
  bool get cameraStalled => consecutiveEmptyGrabs >= 72;

  FaceRegistrationState copyWith({
    FaceWizardStep? step,
    bool? healthChecking,
    Object? health = _unset,
    Object? healthError = _unset,
    Object? registrationId = _unset,
    CaptureProgress? progress,
    Object? lastFrame = _unset,
    Object? lastRawResponse = _unset,
    Object? hint = _unset,
    bool? autoCapture,
    int? consecutiveEmptyGrabs,
    bool? working,
    Object? error = _unset,
    Object? notice = _unset,
    Object? finalizeResult = _unset,
    Object? verifyResult = _unset,
  }) {
    return FaceRegistrationState(
      step: step ?? this.step,
      configError: configError,
      healthChecking: healthChecking ?? this.healthChecking,
      health: identical(health, _unset) ? this.health : health as FaceHealthData?,
      healthError: identical(healthError, _unset)
          ? this.healthError
          : healthError as FaceServiceError?,
      registrationId: identical(registrationId, _unset)
          ? this.registrationId
          : registrationId as String?,
      progress: progress ?? this.progress,
      lastFrame:
          identical(lastFrame, _unset) ? this.lastFrame : lastFrame as FaceFrameData?,
      lastRawResponse: identical(lastRawResponse, _unset)
          ? this.lastRawResponse
          : lastRawResponse as Map<String, dynamic>?,
      hint: identical(hint, _unset) ? this.hint : hint as String?,
      autoCapture: autoCapture ?? this.autoCapture,
      consecutiveEmptyGrabs: consecutiveEmptyGrabs ?? this.consecutiveEmptyGrabs,
      working: working ?? this.working,
      error: identical(error, _unset) ? this.error : error as FaceServiceError?,
      notice: identical(notice, _unset) ? this.notice : notice as String?,
      finalizeResult: identical(finalizeResult, _unset)
          ? this.finalizeResult
          : finalizeResult as FaceFinalizeData?,
      verifyResult: identical(verifyResult, _unset)
          ? this.verifyResult
          : verifyResult as FaceVerifyData?,
    );
  }
}

final faceRegistrationConfigProvider = Provider<FaceRegistrationConfig>(
  (ref) => FaceRegistrationConfig.fromEnvironment(),
);

final faceRegistrationApiProvider =
    Provider.autoDispose<FaceRegistrationApi>((ref) {
  final api =
      FaceRegistrationApi(config: ref.watch(faceRegistrationConfigProvider));
  // Non-forced close lets a fire-and-forget /cancel on screen exit complete.
  ref.onDispose(api.close);
  return api;
});

final faceRegistrationControllerProvider = StateNotifierProvider.autoDispose<
    FaceRegistrationController, FaceRegistrationState>((ref) {
  return FaceRegistrationController(
    api: ref.watch(faceRegistrationApiProvider),
    configError: ref.watch(faceRegistrationConfigProvider).validate(),
  );
});

/// Drives the 4-step Face Service registration wizard.
///
/// Concurrency: a periodic ~24 fps tick feeds [SerialGate], so at most one
/// capture + `/frame` upload is ever in flight; ticks that land while busy are
/// dropped. Frame bytes live only in local variables and are released as soon
/// as the request returns.
class FaceRegistrationController extends StateNotifier<FaceRegistrationState> {
  final FaceRegistrationApi _api;
  final Duration captureInterval;
  final Duration probeSpacing;
  final bool _useTimer;

  final SerialGate _gate = SerialGate();
  FrameGrabber? _grabber;
  Timer? _timer;

  /// Face Service capture-session lifetime (mechanics doc §2, Step 1).
  static const Duration sessionLifetime = Duration(seconds: 120);
  final DateTime Function() _now;

  /// When `/start` last succeeded; `null` when no session is open.
  DateTime? _startedAt;

  FaceRegistrationController({
    required FaceRegistrationApi api,
    String? configError,
    this.captureInterval = const Duration(milliseconds: 42),
    this.probeSpacing = const Duration(milliseconds: 300),
    @visibleForTesting bool useTimer = true,
    @visibleForTesting DateTime Function()? clock,
  })  : _api = api,
        _useTimer = useTimer,
        _now = clock ?? DateTime.now,
        super(FaceRegistrationState(configError: configError));

  bool get frameInFlight => _gate.busy;

  void attachGrabber(FrameGrabber? grabber) => _grabber = grabber;

  // ---------------------------------------------------------------- health

  Future<void> checkHealth() async {
    if (state.configError != null) return;
    state = state.copyWith(healthChecking: true, healthError: null);
    final res = await _api.health();
    if (!mounted) return;
    state = state.copyWith(
      healthChecking: false,
      health: res.data,
      healthError: res.error,
    );
  }

  // ------------------------------------------------------------ step 1

  Future<void> start(FaceStartRequest request) async {
    if (state.configError != null || state.working || state.sessionActive) {
      return;
    }
    state = state.copyWith(working: true, error: null, notice: null);
    final res = await _api.start(request);
    if (!mounted) return;
    final data = res.data;
    if (!res.ok || data == null || data.registrationId.isEmpty) {
      state = state.copyWith(
        working: false,
        error: res.error ??
            const FaceServiceError(
              httpStatus: null,
              code: FaceServiceError.responseInvalid,
              message: 'registration_id missing from /start response',
              kind: FaceServiceErrorKind.malformed,
            ),
        lastRawResponse: res.rawEnvelope,
      );
      return;
    }
    state = state.copyWith(
      step: FaceWizardStep.capture,
      working: false,
      registrationId: data.registrationId,
      progress: CaptureProgress(targets: CaptureTargets.fromStart(data)),
      lastFrame: null,
      lastRawResponse: res.rawEnvelope,
      hint: null,
      autoCapture: true,
      consecutiveEmptyGrabs: 0,
      finalizeResult: null,
      verifyResult: null,
    );
    _startedAt = _now();
    _startTimer();
  }

  /// The session is over when the service says `session_timeout`, or when it
  /// answers `422 REQUEST_INVALID` once the 120 s session lifetime has passed
  /// (an expired `registration_id`). A 422 earlier than that is a normal error.
  bool _isSessionExpired(FaceServiceError err) {
    if (err.isSessionTimeout) return true;
    final started = _startedAt;
    return err.kind == FaceServiceErrorKind.requestInvalid &&
        started != null &&
        _now().difference(started) >= sessionLifetime;
  }

  /// Ends an expired session: back to Step 1, no `/cancel` (nothing to cancel).
  void _endExpiredSession() =>
      _endSession(hintForReason(kSessionTimeoutReason));

  // ------------------------------------------------------------ step 2

  void setAutoCapture(bool on) {
    if (state.step != FaceWizardStep.capture) return;
    state = state.copyWith(
      autoCapture: on,
      // Re-enabling is an explicit operator decision after a pause.
      error: on ? null : state.error,
    );
  }

  /// Periodic tick; also callable directly in tests.
  @visibleForTesting
  Future<void> captureTick() async {
    if (!state.autoCapture || state.step != FaceWizardStep.capture) return;
    await _gate.run(_captureAndSend);
  }

  Future<void> manualCapture() async {
    if (state.step != FaceWizardStep.capture) return;
    state = state.copyWith(error: null);
    await _gate.run(_captureAndSend);
  }

  Future<void> _captureAndSend() async {
    final regId = state.registrationId;
    final grabber = _grabber;
    if (regId == null || grabber == null) return;

    Uint8List? jpeg;
    try {
      jpeg = await grabber.grabJpeg();
    } catch (_) {
      jpeg = null;
    }
    if (!mounted || state.registrationId != regId) return;
    if (jpeg == null) {
      state = state.copyWith(
          consecutiveEmptyGrabs: state.consecutiveEmptyGrabs + 1);
      return;
    }

    final res = await _api.frame(registrationId: regId, jpegBytes: jpeg);
    jpeg = null; // drop frame bytes immediately
    if (!mounted ||
        state.registrationId != regId ||
        state.step != FaceWizardStep.capture) {
      return;
    }

    final err = res.error;
    if (err != null) {
      if (_isSessionExpired(err)) {
        _endExpiredSession();
        return;
      }
      // Pause auto-capture; the operator decides whether to resume or cancel.
      state = state.copyWith(
        autoCapture: false,
        error: err,
        lastRawResponse: res.rawEnvelope,
        consecutiveEmptyGrabs: 0,
      );
      return;
    }

    final f = res.data!;
    if (f.reason == kSessionTimeoutReason) {
      _endSession(hintForReason(kSessionTimeoutReason));
      return;
    }

    final silent = kSilentFrameReasons.contains(f.reason);
    final progress = state.progress.apply(f);
    state = state.copyWith(
      progress: progress,
      lastFrame: f,
      lastRawResponse: res.rawEnvelope,
      hint: f.accepted ? null : (silent ? state.hint : hintForReason(f.reason)),
      consecutiveEmptyGrabs: 0,
    );

    if (progress.shouldAutoAdvance) {
      unawaited(proceedToFinalize());
    }
  }

  // ------------------------------------------------------------ step 3

  Future<void> proceedToFinalize() async {
    final regId = state.registrationId;
    if (regId == null) return;
    if (state.step == FaceWizardStep.capture) {
      _stopTimer();
      state = state.copyWith(step: FaceWizardStep.finalize, hint: null);
      await _gate.idle;
    } else if (state.step != FaceWizardStep.finalize) {
      return;
    }
    if (!mounted || state.working) return;
    state = state.copyWith(working: true, error: null);

    final res = await _api.finalize(regId);
    if (!mounted || state.registrationId != regId) return;
    final err = res.error;
    if (err != null) {
      if (_isSessionExpired(err)) {
        _endExpiredSession();
        return;
      }
      state = state.copyWith(
          working: false, error: err, lastRawResponse: res.rawEnvelope);
      return;
    }
    final d = res.data!;
    if (d.status == FaceFinalizeData.readyForVerification) {
      state = state.copyWith(
        step: FaceWizardStep.verify,
        working: false,
        finalizeResult: d,
        lastRawResponse: res.rawEnvelope,
      );
    } else if (d.status == FaceFinalizeData.rejected) {
      // Face Service already reported `rejected` to the Backend.
      _endSession(
        'Registration rejected by the consistency check: '
        '${d.reason ?? 'no reason given'}. Start a new enrollment.',
        raw: res.rawEnvelope,
      );
    } else {
      state = state.copyWith(
        working: false,
        lastRawResponse: res.rawEnvelope,
        error: FaceServiceError(
          httpStatus: res.httpStatus,
          code: FaceServiceError.responseInvalid,
          message: 'unexpected finalize status "${d.status}"',
          kind: FaceServiceErrorKind.malformed,
        ),
      );
    }
  }

  // ------------------------------------------------------------ step 4

  Future<void> verify() async {
    final regId = state.registrationId;
    final grabber = _grabber;
    if (regId == null ||
        grabber == null ||
        state.step != FaceWizardStep.verify ||
        state.working) {
      return;
    }
    state = state.copyWith(working: true, error: null, verifyResult: null);

    var probes = <Uint8List>[];
    for (var i = 0; i < 2; i++) {
      if (i > 0) await Future<void>.delayed(probeSpacing);
      Uint8List? b;
      try {
        b = await grabber.grabJpeg();
      } catch (_) {
        b = null;
      }
      if (b != null) probes.add(b);
    }
    if (!mounted) return;
    if (probes.length < 2) {
      state = state.copyWith(
        working: false,
        error: const FaceServiceError(
          httpStatus: null,
          code: 'CAMERA_FRAME_UNAVAILABLE',
          message: 'could not capture 2 probe frames from the camera',
          kind: FaceServiceErrorKind.other,
        ),
      );
      return;
    }

    final res = await _api.verify(registrationId: regId, probeJpegs: probes);
    probes = const []; // drop probe bytes immediately
    if (!mounted || state.registrationId != regId) return;
    final err = res.error;
    if (err != null) {
      if (_isSessionExpired(err)) {
        _endExpiredSession();
        return;
      }
      state = state.copyWith(
          working: false, error: err, lastRawResponse: res.rawEnvelope);
      return;
    }
    final d = res.data!;
    if (d.verified) {
      state = state.copyWith(
        step: FaceWizardStep.complete,
        working: false,
        registrationId: null, // session finished; nothing left to cancel
        verifyResult: d,
        lastRawResponse: res.rawEnvelope,
      );
    } else {
      state = state.copyWith(
        working: false,
        verifyResult: d,
        lastRawResponse: res.rawEnvelope,
      );
    }
  }

  // ------------------------------------------------------------ cancel

  /// Operator abort: always calls `/cancel` when a session is active.
  Future<void> cancel() async {
    final regId = state.registrationId;
    _stopTimer();
    if (regId == null || !state.sessionActive) {
      _resetToSetup(notice: null);
      return;
    }
    state = state.copyWith(working: true);
    await _gate.idle;
    final res = await _api.cancel(regId);
    if (!mounted) return;
    _resetToSetup(
      notice: res.ok
          ? 'Registration cancelled. In-memory biometrics were wiped on the Face Service.'
          : 'Cancel request failed (${res.error!.code}). The Face Service session '
              'will expire on its own after 120 s; refresh the enrollment state '
              'from the Backend before retrying.',
      raw: res.rawEnvelope,
    );
  }

  /// Back to Step 1 after completion or to start over.
  void restart() {
    if (state.sessionActive) return;
    _resetToSetup(notice: null);
  }

  void _endSession(String? notice, {Map<String, dynamic>? raw}) {
    _stopTimer();
    _resetToSetup(notice: notice, raw: raw);
  }

  void _resetToSetup({String? notice, Map<String, dynamic>? raw}) {
    _startedAt = null;
    state = state.copyWith(
      step: FaceWizardStep.setup,
      registrationId: null,
      working: false,
      error: null,
      hint: null,
      lastFrame: null,
      lastRawResponse: raw ?? state.lastRawResponse,
      notice: notice,
      autoCapture: true,
      consecutiveEmptyGrabs: 0,
    );
  }

  void _startTimer() {
    _stopTimer();
    if (!_useTimer) return;
    _timer = Timer.periodic(captureInterval, (_) => captureTick());
  }

  void _stopTimer() {
    _timer?.cancel();
    _timer = null;
  }

  @override
  void dispose() {
    _stopTimer();
    final regId = state.registrationId;
    if (regId != null && state.sessionActive) {
      // Leaving the screen mid-session counts as an operator abort.
      unawaited(_api.cancel(regId));
    }
    _grabber = null;
    super.dispose();
  }
}
