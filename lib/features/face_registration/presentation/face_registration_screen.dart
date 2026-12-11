import 'dart:async';
import 'dart:math' as math;

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';
import '../../../core/theme/sentry_colors.dart';
import '../../../core/widgets/ui/sentry_ui.dart';
import '../data/face_registration_models.dart';
import '../data/preview_frame_grabber.dart';
import '../state/capture_logic.dart';
import '../state/face_registration_controller.dart';
import 'face_registration_widgets.dart';

/// Live-camera facial registration against the Face Service Registration API.
///
/// Opened from Users → Face enrollment once the SENTRY Backend has started an
/// enrollment (which supplies [enrollmentId] and [consentRef]). All four
/// Step 1 inputs stay editable.
class FaceRegistrationScreen extends ConsumerStatefulWidget {
  final String? enrollmentId;
  final String? consentRef;
  final String? userCode;
  final String? operatorRef;

  const FaceRegistrationScreen({
    super.key,
    this.enrollmentId,
    this.consentRef,
    this.userCode,
    this.operatorRef,
  });

  @override
  ConsumerState<FaceRegistrationScreen> createState() =>
      _FaceRegistrationScreenState();
}

class _FaceRegistrationScreenState
    extends ConsumerState<FaceRegistrationScreen> {
  final _formKey = GlobalKey<FormState>();
  final _previewKey = GlobalKey();
  late final TextEditingController _enrollment =
      TextEditingController(text: widget.enrollmentId ?? '');
  late final TextEditingController _userCode =
      TextEditingController(text: widget.userCode ?? '');
  late final TextEditingController _consent =
      TextEditingController(text: widget.consentRef ?? '');
  late final TextEditingController _operator = TextEditingController(
    text: widget.operatorRef ??
        ref.read(authControllerProvider).profile?.userCode ??
        '',
  );

  List<CameraDescription> _cameras = const [];
  bool _camerasLoaded = false;
  int _cameraIndex = 0;
  CameraController? _camera;
  bool _cameraInitializing = false;
  String? _cameraError;

  @override
  void initState() {
    super.initState();
    final controller = ref.read(faceRegistrationControllerProvider.notifier);
    controller.attachGrabber(PreviewFrameGrabber(
      boundaryKey: _previewKey,
      isReady: () =>
          mounted &&
          !_cameraInitializing &&
          (_camera?.value.isInitialized ?? false),
      targetWidth: () =>
          math.min(_camera?.value.previewSize?.width ?? 640, 960).toDouble(),
    ));
    scheduleMicrotask(controller.checkHealth);
    _loadCameras();
  }

  Future<void> _loadCameras() async {
    List<CameraDescription> cams;
    try {
      cams = await availableCameras().timeout(
        const Duration(seconds: 3),
        onTimeout: () => const <CameraDescription>[],
      );
    } on CameraException {
      cams = const [];
    } on PlatformException {
      cams = const [];
    } on MissingPluginException {
      cams = const [];
    } catch (_) {
      cams = const [];
    }
    if (!mounted) return;
    setState(() {
      _cameras = cams;
      _camerasLoaded = true;
    });
    // 1 camera → auto-select; 2+ → preselect the first, operator can switch.
    if (cams.isNotEmpty) await _selectCamera(0);
  }

  Future<void> _selectCamera(int index) async {
    final prev = _camera;
    setState(() {
      _cameraIndex = index;
      _cameraInitializing = true;
      _cameraError = null;
      _camera = null;
    });
    await prev?.dispose();
    final cam = CameraController(
      _cameras[index],
      ResolutionPreset.medium,
      enableAudio: false,
    );
    try {
      await cam.initialize();
      if (!mounted) {
        await cam.dispose();
        return;
      }
      setState(() {
        _camera = cam;
        _cameraInitializing = false;
      });
    } catch (e) {
      await cam.dispose();
      if (!mounted) return;
      setState(() {
        _cameraInitializing = false;
        _cameraError = e is CameraException
            ? 'Camera could not be opened (${e.code}).'
            : 'Camera could not be opened.';
      });
    }
  }

  @override
  void dispose() {
    _camera?.dispose();
    _enrollment.dispose();
    _userCode.dispose();
    _consent.dispose();
    _operator.dispose();
    super.dispose();
  }

  FaceRegistrationController get _ctrl =>
      ref.read(faceRegistrationControllerProvider.notifier);

  Future<void> _close() async {
    final s = ref.read(faceRegistrationControllerProvider);
    if (s.sessionActive) await _ctrl.cancel();
    // pop() (not maybePop) so a not-yet-rebuilt PopScope cannot re-enter here.
    if (mounted) Navigator.of(context).pop();
  }

  void _start() {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    _ctrl.start(FaceStartRequest(
      enrollmentId: _enrollment.text.trim(),
      userCode: _userCode.text.trim(),
      consentRef: _consent.text.trim(),
      operatorRef: _operator.text.trim(),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final p = SentryPalette.of(context);
    final s = ref.watch(faceRegistrationControllerProvider);
    final stepIndex = switch (s.step) {
      FaceWizardStep.setup => 0,
      FaceWizardStep.capture => 1,
      FaceWizardStep.finalize => 2,
      FaceWizardStep.verify => 3,
      FaceWizardStep.complete => 4,
    };

    return PopScope(
      canPop: !s.sessionActive,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _close();
      },
      child: Scaffold(
        backgroundColor: p.bg,
        body: SafeArea(
          child: ScreenScaffold(
            children: [
              PageIntro(
                title: 'Live face registration',
                subtitle:
                    'Live camera capture sent directly to the Face Service. '
                    'No photos are saved on this workstation.',
                actions: [
                  _HealthPill(state: s),
                  OutlinedButton.icon(
                    key: const Key('face_reg_close'),
                    onPressed: s.working ? null : _close,
                    icon: const Icon(Icons.close_rounded, size: 17),
                    label: Text(s.sessionActive ? 'Cancel & close' : 'Close'),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              FaceWizardStepper(current: stepIndex),
              const SizedBox(height: 16),
              if (s.configError != null) ...[
                Callout(
                  tone: PillTone.err,
                  icon: Icons.settings_outlined,
                  title: 'Face Service not configured',
                  message: s.configError,
                ),
                const SizedBox(height: 16),
              ],
              if (s.notice != null) ...[
                Callout(
                  tone: PillTone.warn,
                  icon: Icons.info_outline_rounded,
                  title: 'Registration ended',
                  message: s.notice,
                ),
                const SizedBox(height: 16),
              ],
              if (s.error != null) ...[
                Callout(
                  key: const Key('face_reg_error'),
                  tone: PillTone.err,
                  icon: Icons.error_outline_rounded,
                  title: 'Face Service error (${s.error!.code})',
                  message: s.error!.operatorMessage,
                ),
                const SizedBox(height: 16),
              ],
              LayoutBuilder(builder: (context, c) {
                final camera = _buildCameraPane(s);
                final panel = _buildStepPanel(s);
                if (s.step == FaceWizardStep.complete) return panel;
                if (c.maxWidth < 980) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [camera, const SizedBox(height: 16), panel],
                  );
                }
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 6, child: camera),
                    const SizedBox(width: 16),
                    Expanded(flex: 5, child: panel),
                  ],
                );
              }),
              const SizedBox(height: 16),
              SentryCard(
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
                child: TechnicalDetailsDrawer(
                  registrationId: s.registrationId,
                  frame: s.lastFrame,
                  rawResponse: s.lastRawResponse,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ----------------------------------------------------------- camera pane

  Widget _buildCameraPane(FaceRegistrationState s) {
    final p = SentryPalette.of(context);
    final cam = _camera;
    final canSwitch = _cameras.length > 1 &&
        !s.working &&
        s.step != FaceWizardStep.finalize;

    Widget preview;
    if (!_camerasLoaded) {
      preview = const Center(child: CircularProgressIndicator());
    } else if (_cameras.isEmpty) {
      preview = const EmptyState(
        key: Key('face_reg_no_camera'),
        icon: Icons.videocam_off_outlined,
        title: 'No camera available',
        message: 'Connect a USB webcam to this workstation, then reopen '
            'this screen.',
      );
    } else if (_cameraError != null) {
      preview = EmptyState(
        icon: Icons.videocam_off_outlined,
        title: 'Camera unavailable',
        message: _cameraError!,
      );
    } else if (cam == null || _cameraInitializing || !cam.value.isInitialized) {
      preview = const Center(child: CircularProgressIndicator());
    } else {
      preview = AspectRatio(
        aspectRatio: cam.value.aspectRatio,
        child: Stack(
          fit: StackFit.expand,
          children: [
            // Only the raw preview is snapshotted; overlays sit outside.
            RepaintBoundary(key: _previewKey, child: CameraPreview(cam)),
            if (s.step == FaceWizardStep.capture)
              CustomPaint(painter: FaceBoxOverlayPainter(s.lastFrame)),
          ],
        ),
      );
    }

    return SentryCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_cameras.length > 1) ...[
            DropdownButtonFormField<int>(
              key: const Key('face_reg_camera_dropdown'),
              initialValue: _cameraIndex,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Camera',
                isDense: true,
              ),
              items: [
                for (var i = 0; i < _cameras.length; i++)
                  DropdownMenuItem(
                    value: i,
                    child: Text(_cameras[i].name,
                        overflow: TextOverflow.ellipsis),
                  ),
              ],
              onChanged: canSwitch
                  ? (i) {
                      if (i != null && i != _cameraIndex) _selectCamera(i);
                    }
                  : null,
            ),
            const SizedBox(height: 12),
          ] else if (_cameras.length == 1) ...[
            Row(
              children: [
                Icon(Icons.videocam_outlined, size: 17, color: p.muted),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    _cameras.first.name,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: p.slate, fontSize: 13),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
          ],
          if (s.step == FaceWizardStep.capture) ...[
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                LightingPill(lighting: s.lastFrame?.lighting),
                if (s.lastFrame?.closestFaceSelected ?? false)
                  const StatusPill(
                    label: 'Closest face selected',
                    tone: PillTone.info,
                    icon: Icons.center_focus_strong_outlined,
                  ),
              ],
            ),
            const SizedBox(height: 12),
          ],
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: Container(
              constraints: const BoxConstraints(minHeight: 260),
              color: p.subtle,
              alignment: Alignment.center,
              child: preview,
            ),
          ),
          if (s.cameraStalled &&
              (s.step == FaceWizardStep.capture ||
                  s.step == FaceWizardStep.verify)) ...[
            const SizedBox(height: 12),
            const Callout(
              tone: PillTone.warn,
              icon: Icons.videocam_off_outlined,
              title: 'No frames from the camera',
              message: 'The live preview is not producing usable frames. '
                  'Check that the camera is not covered or in use by another '
                  'app, or switch cameras.',
            ),
          ],
        ],
      ),
    );
  }

  // ------------------------------------------------------------ step panel

  Widget _buildStepPanel(FaceRegistrationState s) {
    return switch (s.step) {
      FaceWizardStep.setup => _setupPanel(s),
      FaceWizardStep.capture => _capturePanel(s),
      FaceWizardStep.finalize => _finalizePanel(s),
      FaceWizardStep.verify => _verifyPanel(s),
      FaceWizardStep.complete => _completePanel(s),
    };
  }

  Widget _setupPanel(FaceRegistrationState s) {
    final hasCamera = _camera?.value.isInitialized ?? false;
    final canStart = s.configError == null && !s.working && hasCamera;
    String? required(String? v) =>
        (v == null || v.trim().isEmpty) ? 'Required' : null;

    return SentryCard(
      padding: const EdgeInsets.all(20),
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SectionHeader(
              title: 'Step 1 · Camera, profile & consent',
              subtitle: 'Enrollment ID and consent reference come from the '
                  'SENTRY Backend enrollment.',
            ),
            const SizedBox(height: 16),
            TextFormField(
              key: const Key('face_reg_enrollment_id'),
              controller: _enrollment,
              enabled: !s.working,
              decoration: const InputDecoration(labelText: 'Enrollment ID'),
              validator: required,
            ),
            const SizedBox(height: 12),
            TextFormField(
              key: const Key('face_reg_user_code'),
              controller: _userCode,
              enabled: !s.working,
              decoration: const InputDecoration(
                labelText: 'User code',
                helperText: 'U001 – U99999999',
              ),
              validator: (v) => isValidUserCode(v ?? '')
                  ? null
                  : 'Use the format U001 – U99999999',
            ),
            const SizedBox(height: 12),
            TextFormField(
              key: const Key('face_reg_consent_ref'),
              controller: _consent,
              enabled: !s.working,
              decoration:
                  const InputDecoration(labelText: 'Consent reference'),
              validator: required,
            ),
            const SizedBox(height: 12),
            TextFormField(
              key: const Key('face_reg_operator_ref'),
              controller: _operator,
              enabled: !s.working,
              decoration: const InputDecoration(labelText: 'Operator reference'),
              validator: required,
            ),
            const SizedBox(height: 18),
            if (_camerasLoaded && _cameras.isEmpty) ...[
              const Callout(
                tone: PillTone.warn,
                icon: Icons.videocam_off_outlined,
                title: 'No camera available',
                message: 'Registration needs a live camera on this workstation.',
              ),
              const SizedBox(height: 12),
            ],
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton.icon(
                key: const Key('face_reg_start'),
                onPressed: canStart ? _start : null,
                icon: s.working
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.play_arrow_rounded, size: 18),
                label: const Text('Start registration'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _capturePanel(FaceRegistrationState s) {
    final p = SentryPalette.of(context);
    final progress = s.progress;
    final remaining = progress.remainingBins;
    return SentryCard(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeader(
            title: 'Step 2 · Multi-angle capture',
            subtitle: 'Move your head naturally — any order works.',
            trailing: Text(
              '${progress.acceptedCount} / ${progress.targets.minSamples}+',
              key: const Key('face_reg_accepted_count'),
              style: TextStyle(fontWeight: FontWeight.w700, color: p.text),
            ),
          ),
          const SizedBox(height: 14),
          PoseBinChips(progress: progress),
          const SizedBox(height: 14),
          Callout(
            tone: remaining.isEmpty ? PillTone.ok : PillTone.info,
            icon: remaining.isEmpty
                ? Icons.check_circle_outline_rounded
                : Icons.face_retouching_natural_outlined,
            title: remaining.isEmpty
                ? 'All angles covered — you can proceed'
                : 'Still needed',
            message: remaining.isEmpty
                ? 'Keep capturing extra frames (up to '
                    '${progress.targets.maxSamples}) or proceed now.'
                : remaining
                    .map((b) => kPoseBinText[b]?.prompt ?? b)
                    .join(' · '),
          ),
          if (s.hint != null) ...[
            const SizedBox(height: 10),
            Callout(
              key: const Key('face_reg_hint'),
              tone: PillTone.warn,
              icon: Icons.tips_and_updates_outlined,
              title: s.hint!,
            ),
          ],
          const SizedBox(height: 14),
          Material(
            type: MaterialType.transparency,
            child: SwitchListTile(
              key: const Key('face_reg_auto_capture'),
              contentPadding: EdgeInsets.zero,
              value: s.autoCapture,
              onChanged: _ctrl.setAutoCapture,
              title: const Text('Auto-capture (~24 fps)'),
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            alignment: WrapAlignment.end,
            spacing: 8,
            runSpacing: 8,
            children: [
              TextButton(
                key: const Key('face_reg_cancel'),
                onPressed: s.working ? null : _ctrl.cancel,
                child: const Text('Cancel'),
              ),
              OutlinedButton.icon(
                key: const Key('face_reg_manual_capture'),
                onPressed: _ctrl.manualCapture,
                icon: const Icon(Icons.camera_alt_outlined, size: 17),
                label: const Text('Manual Capture'),
              ),
              FilledButton.icon(
                key: const Key('face_reg_proceed'),
                onPressed: progress.canProceed ? _ctrl.proceedToFinalize : null,
                icon: const Icon(Icons.arrow_forward_rounded, size: 18),
                label: const Text('Proceed to Step 3'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _finalizePanel(FaceRegistrationState s) {
    return SentryCard(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SectionHeader(
            title: 'Step 3 · Consistency, outlier & duplicate check',
            subtitle: 'Capture stopped. The Face Service is checking the '
                'samples.',
          ),
          const SizedBox(height: 16),
          if (s.working) const LinearProgressIndicator(),
          if (!s.working && s.error != null)
            Wrap(
              alignment: WrapAlignment.end,
              spacing: 8,
              children: [
                TextButton(
                  onPressed: _ctrl.cancel,
                  child: const Text('Cancel registration'),
                ),
                if (!s.retryBlocked)
                  FilledButton(
                    onPressed: _ctrl.proceedToFinalize,
                    child: const Text('Retry check'),
                  ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _verifyPanel(FaceRegistrationState s) {
    final f = s.finalizeResult;
    final v = s.verifyResult;
    return SentryCard(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SectionHeader(
            title: 'Step 4 · Verify & save',
            subtitle: 'Look straight at the camera and click Verify & Save.',
          ),
          const SizedBox(height: 14),
          if (f != null) ...[
            KeyValueRow(label: 'Samples kept', value: '${f.samplesKept ?? '—'}'),
            KeyValueRow(
                label: 'Outliers dropped',
                value: '${f.outliersDropped ?? '—'}'),
            const SizedBox(height: 14),
          ],
          if (v != null && !v.verified) ...[
            Callout(
              key: const Key('face_reg_verify_failed'),
              tone: PillTone.warn,
              icon: Icons.person_off_outlined,
              title: 'Not verified — try again',
              message: v.reason ?? 'The live face did not match the new '
                  'template.',
            ),
            const SizedBox(height: 14),
          ],
          Wrap(
            alignment: WrapAlignment.end,
            spacing: 8,
            runSpacing: 8,
            children: [
              TextButton(
                onPressed: s.working ? null : _ctrl.cancel,
                child: const Text('Cancel'),
              ),
              FilledButton.icon(
                key: const Key('face_reg_verify'),
                onPressed: s.working || s.retryBlocked ? null : _ctrl.verify,
                icon: s.working
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.verified_user_outlined, size: 18),
                label: const Text('Verify & Save'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _completePanel(FaceRegistrationState s) {
    final v = s.verifyResult;
    return SentryCard(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Callout(
            key: Key('face_reg_complete'),
            tone: PillTone.ok,
            icon: Icons.check_circle_rounded,
            title: 'Registration Complete',
            message: 'The user is now active for gate entry.',
          ),
          const SizedBox(height: 14),
          KeyValueRow(label: 'Template ID', value: v?.templateId ?? '—'),
          KeyValueRow(
              label: 'Template version', value: v?.templateVersion ?? '—'),
          KeyValueRow(label: 'Backend state', value: v?.backendState ?? '—'),
          const SizedBox(height: 16),
          Wrap(
            alignment: WrapAlignment.end,
            spacing: 8,
            children: [
              OutlinedButton(
                onPressed: _ctrl.restart,
                child: const Text('Register another'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(context).maybePop(),
                child: const Text('Done'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _HealthPill extends StatelessWidget {
  final FaceRegistrationState state;
  const _HealthPill({required this.state});

  @override
  Widget build(BuildContext context) {
    if (state.configError != null) {
      return const StatusPill(
        label: 'Face Service: not configured',
        tone: PillTone.err,
        icon: Icons.cloud_off_outlined,
      );
    }
    if (state.healthChecking) {
      return const StatusPill(
        label: 'Face Service: checking…',
        tone: PillTone.neutral,
        icon: Icons.cloud_queue_outlined,
      );
    }
    if (state.healthError != null) {
      return StatusPill(
        label: 'Face Service: ${state.healthError!.code}',
        tone: PillTone.err,
        icon: Icons.cloud_off_outlined,
        tooltip: state.healthError!.operatorMessage,
      );
    }
    if (state.health != null) {
      return const StatusPill(
        label: 'Face Service: ready',
        tone: PillTone.ok,
        icon: Icons.cloud_done_outlined,
      );
    }
    return const SizedBox.shrink();
  }
}
