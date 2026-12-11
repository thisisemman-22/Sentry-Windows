import 'dart:async';
import 'dart:typed_data';

import 'package:campus_parking_desktop/features/face_registration/data/face_registration_api.dart';
import 'package:campus_parking_desktop/features/face_registration/data/face_registration_config.dart';
import 'package:campus_parking_desktop/features/face_registration/data/face_registration_models.dart';
import 'package:campus_parking_desktop/features/face_registration/data/preview_frame_grabber.dart';
import 'package:campus_parking_desktop/features/face_registration/state/capture_logic.dart';
import 'package:campus_parking_desktop/features/face_registration/state/face_registration_controller.dart';
import 'package:flutter_test/flutter_test.dart';

/// Fake Face Service: scripted responses, records calls, no network.
class _FakeApi extends FaceRegistrationApi {
  _FakeApi()
      : super(
          config: const FaceRegistrationConfig(
              baseUrl: 'http://fake:8767', apiKey: 'k'),
        );

  final List<String> calls = [];
  int framesInFlight = 0;
  int maxFramesInFlight = 0;

  /// When set, `/frame` waits on this before answering.
  Completer<void>? frameGate;
  FaceApiResult<FaceFrameData> Function(int n) frameResponder =
      (_) => FaceApiResult.success(const FaceFrameData(accepted: true));
  FaceApiResult<FaceFinalizeData> finalizeResult = FaceApiResult.success(
    const FaceFinalizeData(
        status: 'ready_for_verification', samplesKept: 40, outliersDropped: 1),
  );
  FaceApiResult<FaceVerifyData> verifyResult = FaceApiResult.success(
    const FaceVerifyData(verified: true, templateId: 't1', templateVersion: '1'),
  );
  int _frames = 0;
  int probesSent = 0;

  @override
  Future<FaceApiResult<FaceHealthData>> health() async =>
      FaceApiResult.success(const FaceHealthData());

  @override
  Future<FaceApiResult<FaceStartData>> start(FaceStartRequest request) async {
    calls.add('start');
    return FaceApiResult.success(const FaceStartData(registrationId: 'reg-1'));
  }

  @override
  Future<FaceApiResult<FaceFrameData>> frame({
    required String registrationId,
    required Uint8List jpegBytes,
  }) async {
    calls.add('frame');
    framesInFlight++;
    if (framesInFlight > maxFramesInFlight) maxFramesInFlight = framesInFlight;
    try {
      if (frameGate != null) await frameGate!.future;
      return frameResponder(++_frames);
    } finally {
      framesInFlight--;
    }
  }

  @override
  Future<FaceApiResult<FaceFinalizeData>> finalize(String registrationId) async {
    calls.add('finalize');
    return finalizeResult;
  }

  @override
  Future<FaceApiResult<FaceVerifyData>> verify({
    required String registrationId,
    required List<Uint8List> probeJpegs,
  }) async {
    calls.add('verify');
    probesSent = probeJpegs.length;
    return verifyResult;
  }

  @override
  Future<FaceApiResult<FaceCancelData>> cancel(String registrationId) async {
    calls.add('cancel');
    return FaceApiResult.success(const FaceCancelData());
  }
}

class _FakeGrabber implements FrameGrabber {
  int grabs = 0;
  bool blank = false;
  @override
  Future<Uint8List?> grabJpeg() async {
    grabs++;
    return blank ? null : Uint8List.fromList([0xFF, 0xD8, grabs & 0xFF]);
  }
}

const _request = FaceStartRequest(
  enrollmentId: 'enr-1',
  userCode: 'U001',
  consentRef: 'c-1',
  operatorRef: 'op-1',
);

FaceFrameData _frame({
  bool accepted = true,
  String? reason,
  Map<String, int> counts = const {},
  int total = 0,
  bool ready = false,
}) =>
    FaceFrameData(
      accepted: accepted,
      reason: reason,
      poseBinCounts: counts,
      acceptedCount: total,
      readyToFinalize: ready,
    );

Map<String, int> _all(int n) => {for (final b in kFacePoseBins) b: n};

void main() {
  group('hintForReason', () {
    test('maps every documented reason to the documented hint', () {
      expect(hintForReason('no_face'),
          'No face detected — center your face in the camera.');
      expect(hintForReason('blurry'), 'Hold steady — frame is blurry.');
      expect(hintForReason('too_dark'), 'Too dark — move to a brighter area.');
      expect(hintForReason('too_bright'),
          'Too bright / glare — reduce direct light on your face.');
      expect(hintForReason('exposure_clipped'), hintForReason('too_bright'));
      expect(hintForReason('face_too_small'), 'Move closer to the camera.');
      expect(hintForReason('face_cut_off'),
          'Keep your whole face inside the frame.');
      expect(hintForReason('pose_roll'), 'Straighten your head slightly.');
      expect(hintForReason('pose_yaw'),
          'Angle too extreme — turn slightly back toward the camera.');
      expect(hintForReason('pose_pitch'), hintForReason('pose_yaw'));
      expect(hintForReason('pose_bin_full'),
          'This angle already has 10/10 frames — turn to a remaining angle.');
      expect(hintForReason('session_timeout'),
          'Session timed out (120 s) — please restart registration.');
    });

    test('silently ignores duplicate_frame and frame_spacing_too_short', () {
      expect(hintForReason('duplicate_frame'), isNull);
      expect(hintForReason('frame_spacing_too_short'), isNull);
      expect(hintForReason(null), isNull);
    });
  });

  test('user_code validation covers U001 – U99999999', () {
    for (final ok in ['U001', 'U123', 'U0001', 'U99999999']) {
      expect(isValidUserCode(ok), isTrue, reason: ok);
    }
    for (final bad in ['U000', 'U01', 'u001', 'U123456789', 'X001', '', 'U00A']) {
      expect(isValidUserCode(bad), isFalse, reason: bad);
    }
  });

  group('CaptureProgress (7-bin counting)', () {
    test('starts with 7 empty bins and nothing unlocked', () {
      const p = CaptureProgress();
      expect(p.targets.bins, kFacePoseBins);
      expect(p.remainingBins, hasLength(7));
      expect(p.canProceed, isFalse);
      expect(p.chipCaption('frontal'), '0 / 5+');
    });

    test('uses server counts; missing bins are zero; chip turns ✓ at 5+', () {
      final p = const CaptureProgress().apply(_frame(
        counts: {'frontal': 6, 'slight_left': 4},
        total: 10,
      ));
      expect(p.countFor('frontal'), 6);
      expect(p.countFor('far_right'), 0);
      expect(p.isBinComplete('frontal'), isTrue);
      expect(p.isBinComplete('slight_left'), isFalse);
      expect(p.chipCaption('frontal'), '✓ 6');
      expect(p.chipCaption('slight_left'), '4 / 5+');
      expect(p.remainingBins, isNot(contains('frontal')));
      expect(p.remainingBins, hasLength(6));
    });

    test('Proceed unlocks only on ready_to_finalize', () {
      // All bins at 5 but service not ready yet -> still locked.
      var p = const CaptureProgress()
          .apply(_frame(counts: _all(5), total: 35, ready: false));
      expect(p.remainingBins, isEmpty);
      expect(p.canProceed, isFalse);
      p = p.apply(_frame(counts: _all(5), total: 35, ready: true));
      expect(p.canProceed, isTrue);
      expect(p.shouldAutoAdvance, isFalse);
      p = p.apply(_frame(counts: _all(10), total: 70, ready: true));
      expect(p.shouldAutoAdvance, isTrue);
    });
  });

  group('SerialGate (busy flag)', () {
    test('drops overlapping calls; never runs two tasks at once', () async {
      final gate = SerialGate();
      final release = Completer<void>();
      var runs = 0;
      final first = gate.run(() async {
        runs++;
        await release.future;
        return 'first';
      });
      expect(gate.busy, isTrue);
      final second = await gate.run(() async {
        runs++;
        return 'second';
      });
      expect(second, isNull);
      expect(runs, 1);
      release.complete();
      expect(await first, 'first');
      expect(gate.busy, isFalse);
      expect(await gate.run(() async => 'third'), 'third');
    });

    test('idle completes after the in-flight task', () async {
      final gate = SerialGate();
      final release = Completer<void>();
      var done = false;
      unawaited(gate.run(() => release.future));
      final idle = gate.idle.then((_) => done = true);
      await Future<void>.delayed(Duration.zero);
      expect(done, isFalse);
      release.complete();
      await idle;
      expect(done, isTrue);
    });
  });

  group('FaceRegistrationController', () {
    late _FakeApi api;
    late _FakeGrabber grabber;
    late FaceRegistrationController c;

    setUp(() {
      api = _FakeApi();
      grabber = _FakeGrabber();
      c = FaceRegistrationController(
        api: api,
        useTimer: false,
        probeSpacing: Duration.zero,
      )..attachGrabber(grabber);
    });

    test('ticks are serialized: one /frame in flight, extra ticks dropped',
        () async {
      await c.start(_request);
      expect(c.state.step, FaceWizardStep.capture);

      api.frameGate = Completer<void>();
      final t1 = c.captureTick();
      await Future<void>.delayed(Duration.zero);
      expect(c.frameInFlight, isTrue);
      await c.captureTick();
      await c.captureTick();
      await c.manualCapture();
      expect(api.calls.where((x) => x == 'frame'), hasLength(1));
      api.frameGate!.complete();
      await t1;
      expect(api.maxFramesInFlight, 1);
      expect(c.frameInFlight, isFalse);

      api.frameGate = null;
      await c.captureTick();
      expect(api.calls.where((x) => x == 'frame'), hasLength(2));
    });

    test('auto-capture off stops ticks; manual capture still sends', () async {
      await c.start(_request);
      c.setAutoCapture(false);
      await c.captureTick();
      expect(api.calls.contains('frame'), isFalse);
      await c.manualCapture();
      expect(api.calls.where((x) => x == 'frame'), hasLength(1));
    });

    test('hints: shown for rejects, kept on silent reasons, cleared on accept',
        () async {
      await c.start(_request);
      final script = [
        _frame(accepted: false, reason: 'blurry'),
        _frame(accepted: false, reason: 'duplicate_frame'),
        _frame(accepted: false, reason: 'frame_spacing_too_short'),
        _frame(accepted: true),
      ];
      api.frameResponder = (n) => FaceApiResult.success(script[n - 1]);
      await c.captureTick();
      expect(c.state.hint, 'Hold steady — frame is blurry.');
      await c.captureTick();
      await c.captureTick();
      expect(c.state.hint, 'Hold steady — frame is blurry.');
      await c.captureTick();
      expect(c.state.hint, isNull);
    });

    test('full flow: auto-advance at max_samples -> finalize -> verify', () async {
      await c.start(_request);
      api.frameResponder = (_) => FaceApiResult.success(
          _frame(counts: _all(10), total: 70, ready: true));
      await c.captureTick();
      // Auto-advance runs unawaited; let it settle.
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      expect(api.calls, contains('finalize'));
      expect(c.state.step, FaceWizardStep.verify);
      expect(c.state.finalizeResult!.samplesKept, 40);

      await c.verify();
      expect(api.probesSent, 2);
      expect(c.state.step, FaceWizardStep.complete);
      expect(c.state.registrationId, isNull);
      expect(c.state.sessionActive, isFalse);
    });

    test('verify false stays on Step 4 with reason and allows retry', () async {
      await c.start(_request);
      api.frameResponder = (_) => FaceApiResult.success(
          _frame(counts: _all(5), total: 35, ready: true));
      await c.captureTick();
      expect(c.state.progress.canProceed, isTrue);
      await c.proceedToFinalize();
      api.verifyResult = FaceApiResult.success(
          const FaceVerifyData(verified: false, reason: 'low_margin'));
      await c.verify();
      expect(c.state.step, FaceWizardStep.verify);
      expect(c.state.verifyResult!.reason, 'low_margin');
      expect(c.state.working, isFalse);
      api.verifyResult = FaceApiResult.success(
          const FaceVerifyData(verified: true));
      await c.verify();
      expect(c.state.step, FaceWizardStep.complete);
    });

    test('finalize rejected returns to Step 1 with the reason', () async {
      await c.start(_request);
      api.finalizeResult = FaceApiResult.success(
          const FaceFinalizeData(status: 'rejected', reason: 'duplicate_identity'));
      await c.proceedToFinalize();
      expect(c.state.step, FaceWizardStep.setup);
      expect(c.state.registrationId, isNull);
      expect(c.state.notice, contains('duplicate_identity'));
      expect(api.calls, isNot(contains('cancel')));
    });

    test('session_timeout ends the session with a restart message', () async {
      await c.start(_request);
      api.frameResponder = (_) => FaceApiResult.success(
          _frame(accepted: false, reason: 'session_timeout'));
      await c.captureTick();
      expect(c.state.step, FaceWizardStep.setup);
      expect(c.state.notice, contains('120 s'));
    });

    test('503 during capture pauses auto-capture; retry is blocked', () async {
      await c.start(_request);
      api.frameResponder = (_) => FaceApiResult.failure(const FaceServiceError(
            httpStatus: 503,
            code: 'BACKEND_UNAVAILABLE',
            message: 'offline',
            kind: FaceServiceErrorKind.unavailable,
          ));
      await c.captureTick();
      expect(c.state.autoCapture, isFalse);
      expect(c.state.error!.kind, FaceServiceErrorKind.unavailable);
      expect(c.state.retryBlocked, isTrue);
      expect(c.state.step, FaceWizardStep.capture);
      final before = api.calls.length;
      await c.captureTick();
      expect(api.calls.length, before); // no blind auto-retry
    });

    test('blank grabs are counted and never uploaded', () async {
      await c.start(_request);
      grabber.blank = true;
      for (var i = 0; i < 72; i++) {
        await c.captureTick();
      }
      expect(api.calls.contains('frame'), isFalse);
      expect(c.state.cameraStalled, isTrue);
    });

    test('Cancel calls /cancel mid-session and returns to Step 1', () async {
      await c.start(_request);
      await c.cancel();
      expect(api.calls.last, 'cancel');
      expect(c.state.step, FaceWizardStep.setup);
      expect(c.state.registrationId, isNull);
    });

    test('leaving the screen mid-session calls /cancel', () async {
      await c.start(_request);
      c.dispose();
      await Future<void>.delayed(Duration.zero);
      expect(api.calls.last, 'cancel');
    });

    test('leaving after completion does not call /cancel', () async {
      await c.start(_request);
      await c.proceedToFinalize();
      await c.verify();
      c.dispose();
      await Future<void>.delayed(Duration.zero);
      expect(api.calls, isNot(contains('cancel')));
    });
  });

  group('Session expiry (422 REQUEST_INVALID vs 120 s lifetime)', () {
    late _FakeApi api;
    late FaceRegistrationController c;
    late DateTime now;
    const timeoutMessage =
        'Session timed out (120 s) — please restart registration.';
    final reqInvalid = FaceApiResult<Never>.failure(const FaceServiceError(
      httpStatus: 422,
      code: 'REQUEST_INVALID',
      message: 'unknown registration_id',
      kind: FaceServiceErrorKind.requestInvalid,
    ));

    setUp(() {
      api = _FakeApi();
      now = DateTime(2026, 12, 11, 9);
      c = FaceRegistrationController(
        api: api,
        useTimer: false,
        probeSpacing: Duration.zero,
        clock: () => now,
      )..attachGrabber(_FakeGrabber());
    });

    void expectExpired() {
      expect(c.state.step, FaceWizardStep.setup); // back to Step 1
      expect(c.state.registrationId, isNull);
      expect(c.state.notice, timeoutMessage);
      expect(c.state.error, isNull); // no Retry check / Verify retry shown
      expect(c.state.sessionActive, isFalse);
      expect(api.calls, isNot(contains('cancel')));
    }

    test('frame: 422 at >= 120 s ends the session without /cancel', () async {
      await c.start(_request);
      now = now.add(const Duration(seconds: 120));
      api.frameResponder = (_) => FaceApiResult.failure(reqInvalid.error!);
      await c.captureTick();
      expectExpired();
    });

    test('finalize: 422 at >= 120 s ends the session without /cancel',
        () async {
      await c.start(_request);
      now = now.add(const Duration(seconds: 125));
      api.finalizeResult = FaceApiResult.failure(reqInvalid.error!);
      await c.proceedToFinalize();
      expectExpired();
    });

    test('verify: 422 at >= 120 s ends the session without /cancel', () async {
      await c.start(_request);
      await c.proceedToFinalize();
      expect(c.state.step, FaceWizardStep.verify);
      now = now.add(const Duration(seconds: 130));
      api.verifyResult = FaceApiResult.failure(reqInvalid.error!);
      await c.verify();
      expectExpired();
    });

    test('422 before 120 s keeps today\'s behaviour (error, retry allowed)',
        () async {
      await c.start(_request);
      now = now.add(const Duration(seconds: 119));

      api.frameResponder = (_) => FaceApiResult.failure(reqInvalid.error!);
      await c.captureTick();
      expect(c.state.step, FaceWizardStep.capture);
      expect(c.state.autoCapture, isFalse);
      expect(c.state.error!.kind, FaceServiceErrorKind.requestInvalid);

      api.finalizeResult = FaceApiResult.failure(reqInvalid.error!);
      await c.proceedToFinalize();
      expect(c.state.step, FaceWizardStep.finalize);
      expect(c.state.error!.code, 'REQUEST_INVALID');
      expect(c.state.retryBlocked, isFalse); // "Retry check" still offered
      expect(c.state.notice, isNull);
      expect(api.calls, isNot(contains('cancel')));
    });

    test('a new session restarts the 120 s clock', () async {
      await c.start(_request);
      now = now.add(const Duration(seconds: 200));
      await c.cancel();
      await c.start(_request); // fresh /start at t = 200 s
      now = now.add(const Duration(seconds: 60));
      api.frameResponder = (_) => FaceApiResult.failure(reqInvalid.error!);
      await c.captureTick();
      expect(c.state.step, FaceWizardStep.capture);
      expect(c.state.error!.kind, FaceServiceErrorKind.requestInvalid);
    });
  });

  test('blank RGBA frames are detected and not encoded', () {
    final black = Uint8List(4 * 8 * 8);
    expect(isBlankRgba(black), isTrue);
    expect(encodeRgbaToJpeg(black, 8, 8, 85), isNull);
    final grey = Uint8List.fromList(List.filled(4 * 8 * 8, 128));
    final jpeg = encodeRgbaToJpeg(grey, 8, 8, 85);
    expect(jpeg, isNotNull);
    expect(jpeg!.sublist(0, 2), [0xFF, 0xD8]); // JPEG SOI marker
  });
}
