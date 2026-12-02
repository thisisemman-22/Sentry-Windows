import 'dart:convert';
import 'dart:io' show Platform;
import 'package:camera/camera.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../app/providers.dart';
import '../../../core/config/roster_mode.dart';
import '../../../core/motion/motion.dart';
import '../../../core/network/api_envelope.dart';
import '../../../core/theme/sentry_colors.dart';
import '../../../core/theme/sentry_theme.dart';
import '../../../core/widgets/plate_badge.dart';
import '../../../core/widgets/ui/sentry_ui.dart';
import '../../../shared/models/auth_models.dart';
import '../../../shared/models/participant_models.dart';
import '../../authentication/presentation/change_password_dialog.dart';
import '../data/dto/phase4_admin_dtos.dart';
import '../state/register_form_controller.dart';
import 'activation_help_page.dart';
import 'receipt_dialog.dart';

/// In-memory staged face frame prior to ArcFace embedding extraction.
/// Discarded immediately from memory once enrollment is submitted.
class _StagedFaceFrame {
  final String fileName;
  final String sourceLabel; // 'File upload' | 'Webcam capture'
  final Uint8List? previewBytes;
  final String base64Payload;
  final DateTime capturedAtUtc;

  const _StagedFaceFrame({
    required this.fileName,
    required this.sourceLabel,
    this.previewBytes,
    required this.base64Payload,
    required this.capturedAtUtc,
  });
}

/// View 8: `Administration` — operator session, registered drivers/vehicles (`P01–P06`),
/// manual user & vehicle registration (`POST /api/v1/admin/users/register`),
/// RA 10173-compliant facial recognition enrollment (`/api/v1/admin/users/{user_id}/face-enrollment`),
/// and the system security audit trail.
class AdministrationScreen extends ConsumerStatefulWidget {
  /// When non-null, renders only the requested internal sub-view without a
  /// nested [ScreenScaffold] (used by [UsersScreen] sub-tabs).
  /// `0 = Phase 4 Account reg`, `1 = Activation help`, `2 = Face enrollment`,
  /// `3 = Manual User & Vehicle Registration`, `4 = Legacy drivers`.
  final int? embeddedSubTab;
  final VoidCallback? onOpenFaceEnrollmentTab;
  final VoidCallback? onOpenActivationHelpTab;
  final VoidCallback? onOpenPhase4Tab;
  final String? initialEnrollmentUserCode;
  final ValueChanged<String>? onProceedToFacialEnrollmentWithCode;
  final String? externalPhase4ReceiptId;
  final ValueChanged<String>? onPhase4ReceiptRecorded;

  const AdministrationScreen({
    super.key,
    this.embeddedSubTab,
    this.onOpenFaceEnrollmentTab,
    this.onOpenActivationHelpTab,
    this.onOpenPhase4Tab,
    this.initialEnrollmentUserCode,
    this.onProceedToFacialEnrollmentWithCode,
    this.externalPhase4ReceiptId,
    this.onPhase4ReceiptRecorded,
  });

  @override
  ConsumerState<AdministrationScreen> createState() =>
      _AdministrationScreenState();
}

class _AdministrationScreenState extends ConsumerState<AdministrationScreen> {
  // 0 = Account registration (Phase 4), 1 = Activation help (Phase 4),
  // 2 = Facial enrollment (Planned), 3 = Drivers & vehicles (Planned), 4 = Audit log (Planned)
  int _adminSubTab = 0;
  bool _showLegacyPrototypeRegForm = false;
  String? _lastPhase4ReceiptId;

  // --- Feature 1: Manual User & Vehicle Registration State ---
  final _fullNameCtrl = TextEditingController();
  final _userCodeCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _plateNumberCtrl = TextEditingController();
  final _rfidUidCtrl = TextEditingController();
  String _selectedRoleCode = 'student';
  String? _selectedBuildingCode = 'CICS';
  bool _includeVehicle = true;
  String _selectedVehicleType = 'car';
  bool _isSubmittingRegistration = false;
  Map<String, String> _regFieldErrors = const {};
  String? _regGeneralError;
  ManualUserRegistrationResponse? _lastCreatedRegistration;

  // --- Feature 2: Facial Recognition Enrollment State (RA 10173 Compliant) ---
  String? _selectedEnrollmentUserCode;
  String _enrollmentUserSearchQuery = '';
  bool _ra10173ConsentAccepted = false;
  final List<_StagedFaceFrame> _stagedFaceFrames = [];
  bool _isSubmittingEnrollment = false;
  bool _isRevokingEnrollment = false;
  String? _enrollmentErrorBanner;
  String? _enrollmentSuccessBanner;
  FaceEnrollmentStatusDto? _realFetchedEnrollment;

  @override
  void initState() {
    super.initState();
    _selectedEnrollmentUserCode = widget.initialEnrollmentUserCode;
  }

  @override
  void didUpdateWidget(covariant AdministrationScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    final incomingCode = widget.initialEnrollmentUserCode;
    if (incomingCode != null &&
        incomingCode != oldWidget.initialEnrollmentUserCode) {
      _selectedEnrollmentUserCode = incomingCode;
    }
  }

  @override
  void dispose() {
    _stagedFaceFrames.clear();
    _fullNameCtrl.dispose();
    _userCodeCtrl.dispose();
    _emailCtrl.dispose();
    _plateNumberCtrl.dispose();
    _rfidUidCtrl.dispose();
    super.dispose();
  }

  void _openRegisterVehicleDialog(String userCode) {
    final codeCtrl = TextEditingController(text: 'V009');
    final plateCtrl = TextEditingController(text: 'BSU 2026');
    String selectedType = 'car';

    showDialog<void>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            return AlertDialog(
              title: Text('Add vehicle for $userCode'),
              content: SizedBox(
                width: 420,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      controller: codeCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Vehicle code (e.g. V009)',
                      ),
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      initialValue: selectedType,
                      isExpanded: true,
                      items: const [
                        DropdownMenuItem(value: 'car', child: Text('Car')),
                        DropdownMenuItem(
                          value: 'motorcycle',
                          child: Text('Motorcycle'),
                        ),
                      ],
                      onChanged: (v) {
                        if (v != null) setModalState(() => selectedType = v);
                      },
                      decoration:
                          const InputDecoration(labelText: 'Vehicle type'),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: plateCtrl,
                      decoration: const InputDecoration(
                        labelText: 'License plate (e.g. BSU 2026)',
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                OutlinedButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  onPressed: () {
                    final actor = ref.read(authControllerProvider).profile!;
                    ref
                        .read(sentryScenarioProvider.notifier)
                        .registerParticipantVehicle(
                          actor: actor,
                          userCode: userCode,
                          vehicleCode: codeCtrl.text.trim(),
                          vehicleType: selectedType,
                          plateDisplay: plateCtrl.text.trim(),
                        );
                    Navigator.of(ctx).pop();
                  },
                  child: const Text('Register vehicle'),
                ),
              ],
            );
          },
        );
      },
    ).whenComplete(() {
      codeCtrl.dispose();
      plateCtrl.dispose();
    });
  }

  Future<void> _submitManualRegistration(ProfileDto actor) async {
    final effectiveIncludeVehicle =
        _selectedRoleCode == 'student' ? true : _includeVehicle;
    final effectiveBuilding = _selectedRoleCode == 'student'
        ? _selectedBuildingCode
        : _selectedBuildingCode;

    final request = ManualUserRegistrationRequest(
      fullName: _fullNameCtrl.text,
      userCode: _userCodeCtrl.text.trim().isEmpty ? null : _userCodeCtrl.text,
      email: _emailCtrl.text,
      roleCode: _selectedRoleCode,
      buildingCode: effectiveBuilding,
      includeVehicle: effectiveIncludeVehicle,
      vehicleType: _selectedVehicleType,
      plateNumber: _plateNumberCtrl.text.toUpperCase(),
      rfidUid: _rfidUidCtrl.text.toUpperCase(),
    );

    final clientErrors = request.validate();
    if (ref.read(appConfigProvider).isReal) {
      clientErrors.remove('user_code');
      if ((request.userCode ?? '').trim().isEmpty) {
        clientErrors['user_code'] = 'Enter a university ID.';
      }
    }
    if (clientErrors.isNotEmpty) {
      setState(() {
        _regFieldErrors = clientErrors;
        _regGeneralError = null;
        _lastCreatedRegistration = null;
      });
      return;
    }

    setState(() {
      _isSubmittingRegistration = true;
      _regFieldErrors = const {};
      _regGeneralError = null;
      _lastCreatedRegistration = null;
    });

    final config = ref.read(appConfigProvider);
    ApiEnvelope<ManualUserRegistrationResponse> response;
    if (config.isReal) {
      response = await ref
          .read(administrationRepositoryProvider)
          .registerUserAndVehicleReal(request);
      if (!response.ok && response.error != null) {
        ref
            .read(sentryScenarioProvider.notifier)
            .recordRealApiFailure(response.error!);
      }
    } else {
      response = ref
          .read(sentryScenarioProvider.notifier)
          .registerUserAndVehicle(actor: actor, request: request);
    }

    if (!mounted) return;
    if (!response.ok || response.data == null) {
      final err = response.error;
      setState(() {
        _isSubmittingRegistration = false;
        _regFieldErrors = err?.fieldErrors ?? const {};
        _regGeneralError = err != null
            ? '${err.httpStatus} ${err.code}: ${err.message}'
            : 'Registration failed.';
      });
      return;
    }

    final created = response.data!;
    setState(() {
      _isSubmittingRegistration = false;
      _lastCreatedRegistration = created;
      _regFieldErrors = const {};
      _regGeneralError = null;
      _fullNameCtrl.clear();
      _userCodeCtrl.clear();
      _emailCtrl.clear();
      _plateNumberCtrl.clear();
      _rfidUidCtrl.clear();
    });
  }

  void _proceedToFacialEnrollmentForUser(String userCode) {
    setState(() {
      _selectedEnrollmentUserCode = userCode;
      _ra10173ConsentAccepted = false;
      _stagedFaceFrames.clear();
      _enrollmentErrorBanner = null;
      _enrollmentSuccessBanner = null;
      _adminSubTab = 2;
    });
    widget.onProceedToFacialEnrollmentWithCode?.call(userCode);
    widget.onOpenFaceEnrollmentTab?.call();
  }

  Future<void> _pickFaceImagesFromDisk() async {
    if (!_ra10173ConsentAccepted) return;
    if (_stagedFaceFrames.length >= 5) {
      setState(() {
        _enrollmentErrorBanner =
            'Maximum of 5 face photos reached. Remove a photo before adding another.';
      });
      return;
    }

    try {
      const typeGroup = XTypeGroup(
        label: 'Face Photos (JPG, PNG)',
        extensions: <String>['jpg', 'jpeg', 'png'],
      );
      final files =
          await openFiles(acceptedTypeGroups: <XTypeGroup>[typeGroup]);
      if (files.isEmpty) return;

      final remainingSlots = 5 - _stagedFaceFrames.length;
      final selectedSlice = files.take(remainingSlots);
      final newFrames = <_StagedFaceFrame>[];
      for (final xfile in selectedSlice) {
        final bytes = await xfile.readAsBytes();
        newFrames.add(
          _StagedFaceFrame(
            fileName: xfile.name,
            sourceLabel: 'File upload',
            previewBytes: bytes,
            base64Payload: base64Encode(bytes),
            capturedAtUtc: DateTime.now().toUtc(),
          ),
        );
      }
      if (!mounted) return;
      setState(() {
        _stagedFaceFrames.addAll(newFrames);
        _enrollmentErrorBanner = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _enrollmentErrorBanner =
            'Could not open native file picker ($e). You can use "Capture from Webcam" to stage enrollment frames.';
      });
    }
  }

  static final Uint8List _kDevTestPngBytes = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
  );

  Future<void> _captureFromWebcamFrame() async {
    if (!_ra10173ConsentAccepted) return;
    if (_stagedFaceFrames.length >= 5) {
      setState(() {
        _enrollmentErrorBanner =
            'Maximum of 5 face frames reached (1–5 photos allowed per enrollment).';
      });
      return;
    }

    final isMock = ref.read(appConfigProvider).isMock;
    final isFlutterTest = Platform.environment.containsKey('FLUTTER_TEST');
    List<CameraDescription> cameras = const [];
    if (!isFlutterTest) {
      try {
        cameras = await availableCameras().timeout(
          const Duration(seconds: 2),
          onTimeout: () => const <CameraDescription>[],
        );
      } on CameraException {
        cameras = const [];
      } on PlatformException {
        cameras = const [];
      } on MissingPluginException {
        cameras = const [];
      } catch (_) {
        cameras = const [];
      }
    }

    if (!mounted) return;

    if (cameras.isNotEmpty) {
      final capturedBytes = await showDialog<Uint8List>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => _WindowsWebcamCaptureDialog(cameras: cameras),
      );
      if (!mounted || capturedBytes == null) return;
      final frameNumber = _stagedFaceFrames.length + 1;
      final now = DateTime.now().toUtc();
      final userCode = _selectedEnrollmentUserCode ?? 'user';
      setState(() {
        _stagedFaceFrames.add(
          _StagedFaceFrame(
            fileName:
                '${userCode.toLowerCase()}_webcam_frame_0$frameNumber.jpg',
            sourceLabel: 'Webcam capture',
            previewBytes: capturedBytes,
            base64Payload: base64Encode(capturedBytes),
            capturedAtUtc: now,
          ),
        );
        _enrollmentErrorBanner = null;
      });
      return;
    }

    // No physical Windows webcam detected.
    // In production mode (DATA_SOURCE=real), strictly fail closed and never
    // generate fake placeholder frames.
    if (!isMock) {
      setState(() {
        _enrollmentErrorBanner =
            "No webcam detected — use Upload Face Images to select photos from disk.";
      });
      return;
    }

    // In Developer Test Mode (DATA_SOURCE=mock) when running on a headless machine:
    final frameNumber = _stagedFaceFrames.length + 1;
    final now = DateTime.now().toUtc();
    final userCode = _selectedEnrollmentUserCode ?? 'user';
    setState(() {
      _stagedFaceFrames.add(
        _StagedFaceFrame(
          fileName: '${userCode.toLowerCase()}_webcam_frame_0$frameNumber.png',
          sourceLabel: 'Webcam capture (Dev Test Mode)',
          previewBytes: _kDevTestPngBytes,
          base64Payload: base64Encode(_kDevTestPngBytes),
          capturedAtUtc: now,
        ),
      );
      _enrollmentErrorBanner = null;
    });
  }

  Future<void> _submitFacialEnrollment(
    ProfileDto actor,
    ParticipantUserDto targetUser,
  ) async {
    if (!_ra10173ConsentAccepted || _stagedFaceFrames.isEmpty) return;

    setState(() {
      _isSubmittingEnrollment = true;
      _enrollmentErrorBanner = null;
      _enrollmentSuccessBanner = null;
    });

    final request = FaceEnrollmentSubmissionRequest(
      userId: targetUser.userId,
      userCode: targetUser.userCode,
      consentAccepted: _ra10173ConsentAccepted,
      consentVersion: 'RA10173-BSU-2026.1',
      framesBase64: _stagedFaceFrames.map((f) => f.base64Payload).toList(),
      frameNames: _stagedFaceFrames.map((f) => f.fileName).toList(),
    );

    final config = ref.read(appConfigProvider);
    ApiEnvelope<FaceEnrollmentStatusDto> response;
    if (config.isReal) {
      response = await ref
          .read(administrationRepositoryProvider)
          .submitFaceEnrollmentReal(request);
      if (!response.ok && response.error != null) {
        ref
            .read(sentryScenarioProvider.notifier)
            .recordRealApiFailure(response.error!);
      }
    } else {
      response = ref
          .read(sentryScenarioProvider.notifier)
          .submitFaceEnrollment(actor: actor, request: request);
    }

    if (!mounted) return;
    if (!response.ok || response.data == null) {
      final err = response.error;
      setState(() {
        _isSubmittingEnrollment = false;
        _enrollmentErrorBanner = err != null
            ? '${err.httpStatus} ${err.code}: ${err.message}'
            : 'Facial enrollment failed.';
      });
      return;
    }

    // Immediately purge raw staged frames from client memory per RA 10173 privacy rule!
    final enrolled = response.data!;
    ref.read(desktopOpsControllerProvider.notifier).recordFaceHistory(
          userCode: targetUser.userCode,
          action: 'enrolled',
          actor: actor,
        );
    setState(() {
      _isSubmittingEnrollment = false;
      _stagedFaceFrames.clear();
      _realFetchedEnrollment = enrolled;
      _enrollmentSuccessBanner =
          'Enrolled ArcFace template ${enrolled.faceTemplateId} for ${targetUser.fullName} (${targetUser.userCode}). Raw photos purged from memory.';
    });
  }

  Future<void> _confirmAndRevokeFaceEnrollment(
    ProfileDto actor,
    ParticipantUserDto targetUser,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Revoke consent & delete biometric embedding?'),
        content: SizedBox(
          width: 440,
          child: Text(
            'This will immediately purge the encrypted ArcFace embedding for ${targetUser.fullName} (${targetUser.userCode}) under RA 10173 Data Privacy rights. Entry lane facial verification will require re-enrollment.',
          ),
        ),
        actions: [
          OutlinedButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const Key('confirm_revoke_face_enrollment_button'),
            style: FilledButton.styleFrom(
              backgroundColor: SentryColors.crimson,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Delete embedding'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted || _isRevokingEnrollment) return;

    setState(() {
      _isRevokingEnrollment = true;
      _enrollmentErrorBanner = null;
    });

    final config = ref.read(appConfigProvider);
    ApiEnvelope<FaceEnrollmentStatusDto> response;
    if (config.isReal) {
      response = await ref
          .read(administrationRepositoryProvider)
          .deleteFaceEnrollmentReal(targetUser.userId);
      if (!response.ok && response.error != null) {
        ref
            .read(sentryScenarioProvider.notifier)
            .recordRealApiFailure(response.error!);
      }
    } else {
      response = ref.read(sentryScenarioProvider.notifier).deleteFaceEnrollment(
            actor: actor,
            userCodeOrId: targetUser.userCode,
          );
    }

    if (!mounted) return;
    if (!response.ok || response.data == null) {
      final err = response.error;
      setState(() {
        _isRevokingEnrollment = false;
        _enrollmentErrorBanner = err != null
            ? '${err.httpStatus} ${err.code}: ${err.message}'
            : 'Failed to revoke facial enrollment.';
      });
      return;
    }

    ref.read(desktopOpsControllerProvider.notifier).recordFaceHistory(
          userCode: targetUser.userCode,
          action: 'withdrawn',
          actor: actor,
        );
    setState(() {
      _isRevokingEnrollment = false;
      _realFetchedEnrollment = response.data;
      _stagedFaceFrames.clear();
      _ra10173ConsentAccepted = false;
      _enrollmentErrorBanner = null;
      _enrollmentSuccessBanner =
          'Biometric embedding purged and status set to not_enrolled for ${targetUser.fullName} (${targetUser.userCode}).';
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = SentryPalette.of(context);
    final authState = ref.watch(authControllerProvider);
    final sysState = ref.watch(sentryScenarioProvider);
    final session = authState.session;
    if (session == null) return const SizedBox.shrink();
    final profile = session.profile;
    final isAdmin = profile.role.isAdmin;
    // Strict Guard isolation: Guards never render AdministrationScreen or
    // construct any Admin-only registration/recovery providers.
    if (!isAdmin) return const SizedBox.shrink();

    if (widget.embeddedSubTab != null) {
      final mode = widget.embeddedSubTab!;
      return switch (mode) {
        0 => _Phase4AccountRegistrationCard(
            onReceiptRecorded: (regId) {
              setState(() => _lastPhase4ReceiptId = regId);
              widget.onPhase4ReceiptRecorded?.call(regId);
            },
            onOpenActivationHelp: (regId) {
              setState(() => _lastPhase4ReceiptId = regId);
              widget.onPhase4ReceiptRecorded?.call(regId);
              widget.onOpenActivationHelpTab?.call();
            },
          ),
        1 => ActivationHelpPage(
            initialRegistrationId:
                widget.externalPhase4ReceiptId ?? _lastPhase4ReceiptId,
            onSwitchToReclaim: () {
              ref
                  .read(registerFormControllerProvider.notifier)
                  .setFlow(AdminRegistrationFlow.reclaimStudentOrGuard);
              widget.onOpenPhase4Tab?.call();
            },
          ),
        2 => _buildFacialEnrollmentCard(context, p, profile),
        3 => _buildManualRegistrationCard(context, p, profile),
        _ => _buildParticipantsCard(context, p, profile),
      };
    }

    return ScreenScaffold(
      children: [
        PageIntro(
          title: 'Administration',
          subtitle:
              'Phase 4 account registration & OTP activation help, plus planned biometric, fleet, and audit modules.',
          actions: [
            SegmentTabs(
              keyPrefix: 'admin_subtab',
              labels: [
                'Account registration',
                'Activation help',
                'Facial enrollment (Planned)',
                'Drivers & vehicles (Planned · ${sysState.participantDirectory.length})',
                'Audit log (Planned · ${sysState.auditLogs.length})',
              ],
              icons: const [
                Icons.how_to_reg_outlined,
                Icons.support_agent_rounded,
                Icons.face_retouching_natural_outlined,
                Icons.directions_car_outlined,
                Icons.policy_outlined,
              ],
              selected: _adminSubTab,
              onChanged: (i) => setState(() {
                _adminSubTab = i;
                if (i != 3) _showLegacyPrototypeRegForm = false;
              }),
            ),
          ],
        ),
        const SizedBox(height: 24),

        // Fail-closed API error banner if DATA_SOURCE=real encountered a failure
        if (sysState.lastRealApiError != null) ...[
          Callout(
            tone: PillTone.err,
            icon: Icons.error_outline_rounded,
            title:
                'Real API Error (${sysState.lastRealApiError!.httpStatus} ${sysState.lastRealApiError!.code})',
            message: sysState.lastRealApiError!.message,
            action: OutlinedButton.icon(
              key: const Key('real_api_retry_button'),
              onPressed: () {
                ref.read(sentryScenarioProvider.notifier).clearRealApiFailure();
              },
              icon: const Icon(Icons.refresh_rounded, size: 16),
              label: const Text('Retry'),
            ),
          ),
          const SizedBox(height: 16),
        ],

        // 1. Operator Session Card
        Reveal(
          index: 1,
          child: SentryCard(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 48,
                      height: 48,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: isAdmin ? p.text : SentryColors.crimson,
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        isAdmin
                            ? Icons.admin_panel_settings_rounded
                            : Icons.shield_rounded,
                        color: isAdmin ? p.card : Colors.white,
                        size: 22,
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: 10,
                            runSpacing: 4,
                            children: [
                              Text(
                                profile.fullName,
                                style: Theme.of(context).textTheme.titleLarge,
                              ),
                              StatusPill(
                                label: isAdmin ? 'Administrator' : 'Guard',
                                tone: isAdmin ? PillTone.ok : PillTone.crimson,
                              ),
                            ],
                          ),
                          const SizedBox(height: 3),
                          Text(
                            '${profile.username} · ${profile.assignedStation} · Session valid until ${ManilaTime.formatTimeOnly(session.expiresAtUtc)}',
                            style: Theme.of(context).textTheme.bodySmall,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    if (ref.watch(appConfigProvider).isMock) ...[
                      OutlinedButton.icon(
                        onPressed: () {
                          final nextRoster =
                              sysState.rosterMode == RosterMode.classDemo
                                  ? RosterMode.contractSynthetic
                                  : RosterMode.classDemo;
                          ref
                              .read(sentryScenarioProvider.notifier)
                              .setRosterMode(nextRoster);
                        },
                        icon: const Icon(Icons.groups_2_outlined, size: 18),
                        label: Text(
                          sysState.rosterMode == RosterMode.classDemo
                              ? 'Roster: Class Demo'
                              : 'Roster: Synthetic',
                        ),
                      ),
                      OutlinedButton.icon(
                        key: const Key('simulate_ws_1008_expiry_button'),
                        onPressed: () {
                          ref
                              .read(authControllerProvider.notifier)
                              .expireSessionWith1008();
                        },
                        icon: const Icon(Icons.timer_off_outlined, size: 18),
                        label: const Text('Test session expiry'),
                      ),
                    ],
                    OutlinedButton.icon(
                      key: const Key('admin_change_password_button'),
                      onPressed: () => showChangePasswordDialog(context),
                      icon: const Icon(Icons.password_rounded, size: 18),
                      label: const Text('Change password'),
                    ),
                    FilledButton.icon(
                      key: const Key('admin_logout_button'),
                      onPressed: () {
                        ref.read(authControllerProvider.notifier).signOut();
                      },
                      icon: const Icon(Icons.logout_rounded, size: 18),
                      label: const Text('Sign out'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),

        const SizedBox(height: 20),

        // 2. Administrator Phase 4 & Planned Sections
        SmoothSwitcher(
          switchKey: _adminSubTab,
          child: switch (_adminSubTab) {
            0 => _Phase4AccountRegistrationCard(
                onReceiptRecorded: (regId) {
                  setState(() => _lastPhase4ReceiptId = regId);
                },
                onOpenActivationHelp: (regId) {
                  setState(() {
                    _lastPhase4ReceiptId = regId;
                    _adminSubTab = 1;
                  });
                },
              ),
            1 => ActivationHelpPage(
                initialRegistrationId: _lastPhase4ReceiptId,
                onSwitchToReclaim: () {
                  ref
                      .read(registerFormControllerProvider.notifier)
                      .setFlow(AdminRegistrationFlow.reclaimStudentOrGuard);
                  setState(() => _adminSubTab = 0);
                },
              ),
            2 => _buildFacialEnrollmentCard(context, p, profile),
            3 => _showLegacyPrototypeRegForm
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton.icon(
                          onPressed: () => setState(
                            () => _showLegacyPrototypeRegForm = false,
                          ),
                          icon: const Icon(Icons.arrow_back_rounded, size: 17),
                          label: const Text('Back to Drivers & vehicles'),
                        ),
                      ),
                      const SizedBox(height: 12),
                      _buildManualRegistrationCard(context, p, profile),
                    ],
                  )
                : _buildParticipantsCard(context, p, profile),
            _ => _buildAuditLogsCard(context, p),
          },
        ),
      ],
    );
  }

  Widget _buildParticipantsCard(
    BuildContext context,
    SentryPalette p,
    ProfileDto profile,
  ) {
    final sysState = ref.watch(sentryScenarioProvider);
    return SentryCard(
      padding: const EdgeInsets.all(26),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeader(
            title: 'Registered drivers & vehicles (Planned)',
            subtitle:
                'Planned post-Phase 4 extension: manage vehicles, check facial enrollment status, or toggle participant authorization.',
            hint:
                'Participant directory endpoints (/api/v1/participants/...) with admission_evaluated: false.',
            trailing: FilledButton.icon(
              key: const Key('open_manual_registration_tab_button'),
              onPressed: () =>
                  setState(() => _showLegacyPrototypeRegForm = true),
              icon: const Icon(Icons.person_add_alt_1_rounded, size: 18),
              label: const Text('Legacy manual user & vehicle form'),
            ),
          ),
          const SizedBox(height: 14),
          const Callout(
            tone: PillTone.info,
            icon: Icons.extension_outlined,
            title: 'Planned Extension — Outside Phase 4 OpenAPI Scope',
            message:
                'Official Phase 4 account provisioning lives under Account registration & Activation help. Drivers & vehicles remains here for planned P01–P06 fleet and enrollment workflows.',
          ),
          const SizedBox(height: 20),
          if (sysState.participantDirectory.isEmpty)
            EmptyState(
              icon: Icons.badge_outlined,
              title: 'No registered participants loaded',
              message:
                  'Registered drivers and vehicles will appear here once synchronized with FastAPI.',
              action: OutlinedButton.icon(
                key: const Key('admin_participants_retry_button'),
                onPressed: () {
                  ref
                      .read(sentryScenarioProvider.notifier)
                      .refreshRealSnapshot();
                },
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: const Text('Retry'),
              ),
            )
          else
            for (var i = 0; i < sysState.participantDirectory.length; i++) ...[
              if (i > 0) const SizedBox(height: 12),
              Builder(builder: (context) {
                final u = sysState.participantDirectory[i];
                final faceStatus = sysState.faceEnrollments[u.userCode];
                final isEnrolled = faceStatus?.isEnrolled ?? u.faceEnrolled;
                return Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    color: p.subtle,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 12,
                        runSpacing: 8,
                        children: [
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Wrap(
                                spacing: 8,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Text(
                                    '${u.fullName} (${u.userCode})',
                                    style:
                                        Theme.of(context).textTheme.titleMedium,
                                  ),
                                  StatusPill(
                                    label: isEnrolled
                                        ? 'Face enrolled'
                                        : 'Face not enrolled',
                                    tone: isEnrolled
                                        ? PillTone.ok
                                        : PillTone.warn,
                                  ),
                                  if (u.buildingCode != null)
                                    StatusPill(
                                      label: u.buildingCode!,
                                      tone: PillTone.neutral,
                                    ),
                                ],
                              ),
                              const SizedBox(height: 2),
                              Text(
                                u.email,
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ],
                          ),
                          Wrap(
                            spacing: 8,
                            children: [
                              TextButton.icon(
                                key: Key('manage_face_${u.userCode}'),
                                onPressed: () =>
                                    _proceedToFacialEnrollmentForUser(
                                        u.userCode),
                                icon: const Icon(
                                  Icons.face_retouching_natural_outlined,
                                  size: 17,
                                ),
                                label: const Text('Facial enrollment'),
                              ),
                              OutlinedButton.icon(
                                key: Key('p05_add_vehicle_${u.userCode}'),
                                onPressed: () =>
                                    _openRegisterVehicleDialog(u.userCode),
                                icon: const Icon(Icons.add_rounded, size: 18),
                                label: const Text('Add vehicle'),
                              ),
                            ],
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      if (u.vehicles.isEmpty)
                        Text(
                          'No vehicles registered.',
                          style: Theme.of(context).textTheme.bodySmall,
                        )
                      else
                        Wrap(
                          spacing: 10,
                          runSpacing: 10,
                          children: [
                            for (final v in u.vehicles)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 10,
                                ),
                                decoration: BoxDecoration(
                                  color: p.card,
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(color: p.line),
                                ),
                                child: Wrap(
                                  spacing: 8,
                                  runSpacing: 6,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    Text(
                                      v.vehicleCode,
                                      style: SentryTheme.mono(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w700,
                                        color: p.text,
                                      ),
                                    ),
                                    PlateBadge(
                                      plateText: v.plateNumberDisplay,
                                      rfidUid: v.rfidUid,
                                      isCompact: true,
                                    ),
                                    StatusPill(
                                      label:
                                          v.authorizationStatus == 'authorized'
                                              ? 'Authorized'
                                              : 'Revoked',
                                      tone:
                                          v.authorizationStatus == 'authorized'
                                              ? PillTone.ok
                                              : PillTone.err,
                                    ),
                                    TextButton(
                                      key: Key(
                                          'p06_toggle_${u.userCode}_${v.vehicleCode}'),
                                      onPressed: () {
                                        ref
                                            .read(
                                                sentryScenarioProvider.notifier)
                                            .toggleVehicleAuthorizationStatus(
                                              actor: profile,
                                              userCode: u.userCode,
                                              vehicleCode: v.vehicleCode,
                                            );
                                      },
                                      child: Text(
                                        v.authorizationStatus == 'authorized'
                                            ? 'Revoke'
                                            : 'Authorize',
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                    ],
                  ),
                );
              }),
            ],
        ],
      ),
    );
  }

  /// Feature 1: Manual User & Vehicle Registration (`POST /api/v1/admin/users/register`).
  Widget _buildManualRegistrationCard(
    BuildContext context,
    SentryPalette p,
    ProfileDto actor,
  ) {
    final isStudent = _selectedRoleCode == 'student';
    final showVehicleSection = isStudent || _includeVehicle;

    return SentryCard(
      padding: const EdgeInsets.all(28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SectionHeader(
            title: 'Register a campus user',
          ),
          const SizedBox(height: 20),

          if (_lastCreatedRegistration != null) ...[
            Callout(
              tone: PillTone.ok,
              icon: Icons.check_circle_outline_rounded,
              title:
                  '201 Created · Registered ${_lastCreatedRegistration!.fullName} (${_lastCreatedRegistration!.userCode})',
              message:
                  'User ID: ${_lastCreatedRegistration!.userId}${_lastCreatedRegistration!.vehicleId != null ? ' · Vehicle ID: ${_lastCreatedRegistration!.vehicleId} (${_lastCreatedRegistration!.vehicleCode})' : ''}',
              action: FilledButton.icon(
                key: const Key('proceed_to_facial_enrollment_button'),
                onPressed: () => _proceedToFacialEnrollmentForUser(
                  _lastCreatedRegistration!.userCode,
                ),
                icon: const Icon(Icons.arrow_forward_rounded, size: 17),
                label: const Text('Proceed to Facial Enrollment →'),
              ),
            ),
            const SizedBox(height: 20),
          ],

          if (_regGeneralError != null) ...[
            Callout(
              tone: PillTone.err,
              icon: Icons.error_outline_rounded,
              title: 'Registration conflict or validation error',
              message: _regGeneralError!,
            ),
            const SizedBox(height: 20),
          ],

          // Row 1: Full Name + User Code
          LayoutBuilder(
            builder: (context, constraints) {
              final wide = constraints.maxWidth >= 680;
              final nameField = TextField(
                key: const Key('reg_full_name_field'),
                controller: _fullNameCtrl,
                decoration: InputDecoration(
                  labelText: 'Full name *',
                  hintText: 'e.g. Juan Dela Cruz',
                  errorText: _regFieldErrors['full_name'],
                ),
              );
              final codeField = TextField(
                key: const Key('reg_user_code_field'),
                controller: _userCodeCtrl,
                decoration: InputDecoration(
                  labelText: ref.watch(appConfigProvider).isReal
                      ? 'University ID *'
                      : 'User code (optional)',
                  hintText:
                      ref.watch(appConfigProvider).isReal ? null : 'e.g. U008',
                  errorText: _regFieldErrors['user_code'],
                ),
              );
              if (!wide) {
                return Column(
                  children: [
                    nameField,
                    const SizedBox(height: 14),
                    codeField,
                  ],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(flex: 3, child: nameField),
                  const SizedBox(width: 16),
                  Expanded(flex: 2, child: codeField),
                ],
              );
            },
          ),
          const SizedBox(height: 16),

          // Row 2: Email + Role + Building
          LayoutBuilder(
            builder: (context, constraints) {
              final wide = constraints.maxWidth >= 680;
              final emailField = TextField(
                key: const Key('reg_email_field'),
                controller: _emailCtrl,
                decoration: InputDecoration(
                  labelText: 'Institutional email *',
                  hintText: 'e.g. student008@sentry.test',
                  errorText: _regFieldErrors['email'],
                ),
              );
              final roleDropdown = DropdownButtonFormField<String>(
                key: const Key('reg_role_dropdown'),
                initialValue: _selectedRoleCode,
                isExpanded: true,
                decoration: InputDecoration(
                  labelText: 'Role *',
                  errorText: _regFieldErrors['role_code'],
                ),
                items: const [
                  DropdownMenuItem(value: 'student', child: Text('Student')),
                  DropdownMenuItem(value: 'faculty', child: Text('Faculty')),
                  DropdownMenuItem(value: 'staff', child: Text('Staff')),
                  DropdownMenuItem(value: 'guard', child: Text('Guard')),
                  DropdownMenuItem(
                    value: 'administrator',
                    child: Text('Administrator'),
                  ),
                ],
                onChanged: (v) {
                  if (v == null) return;
                  setState(() {
                    _selectedRoleCode = v;
                    if (v == 'student') {
                      _includeVehicle = true;
                      _selectedBuildingCode ??= 'CICS';
                    } else if (v == 'faculty' || v == 'staff') {
                      _selectedBuildingCode ??= 'CEAFA';
                    } else {
                      _selectedBuildingCode = null;
                    }
                  });
                },
              );
              final buildingDropdown = ref.watch(appConfigProvider).isReal
                  ? const SizedBox.shrink()
                  : DropdownButtonFormField<String?>(
                      key: const Key('reg_building_dropdown'),
                      initialValue: _selectedBuildingCode,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Destination building',
                      ),
                      items: const [
                        DropdownMenuItem<String?>(
                          value: null,
                          child: Text('None (Guard / Admin)'),
                        ),
                        DropdownMenuItem(value: 'CET', child: Text('CET')),
                        DropdownMenuItem(
                          value: 'REGISTRAR',
                          child: Text('REGISTRAR'),
                        ),
                        DropdownMenuItem(
                            value: 'STEERHUB', child: Text('STEERHUB')),
                        DropdownMenuItem(
                          value: 'FITNESS CENTER',
                          child: Text('FITNESS CENTER'),
                        ),
                        DropdownMenuItem(value: 'CEAFA', child: Text('CEAFA')),
                        DropdownMenuItem(value: 'CICS', child: Text('CICS')),
                        DropdownMenuItem(value: 'RGR', child: Text('RGR')),
                      ],
                      onChanged: (v) =>
                          setState(() => _selectedBuildingCode = v),
                    );

              if (!wide) {
                return Column(
                  children: [
                    emailField,
                    const SizedBox(height: 14),
                    roleDropdown,
                    const SizedBox(height: 14),
                    buildingDropdown,
                  ],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(flex: 3, child: emailField),
                  const SizedBox(width: 16),
                  Expanded(flex: 2, child: roleDropdown),
                  const SizedBox(width: 16),
                  Expanded(flex: 2, child: buildingDropdown),
                ],
              );
            },
          ),
          const SizedBox(height: 22),

          // Vehicle Section
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: p.subtle,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: p.line),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Primary vehicle registration',
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          isStudent
                              ? 'Required for Student parking access. Plates are normalized (uppercase, stripped spaces/hyphens) on submit.'
                              : 'Optional for Guard or Administrator staff accounts.',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                    if (!isStudent)
                      Switch(
                        key: const Key('reg_include_vehicle_switch'),
                        value: _includeVehicle,
                        onChanged: (v) => setState(() => _includeVehicle = v),
                      ),
                  ],
                ),
                if (showVehicleSection) ...[
                  const SizedBox(height: 16),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final wide = constraints.maxWidth >= 640;
                      final typeField = DropdownButtonFormField<String>(
                        key: const Key('reg_vehicle_type_dropdown'),
                        initialValue: _selectedVehicleType,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Vehicle type *',
                        ),
                        items: const [
                          DropdownMenuItem(value: 'car', child: Text('Car')),
                          DropdownMenuItem(
                            value: 'motorcycle',
                            child: Text('Motorcycle'),
                          ),
                        ],
                        onChanged: (v) {
                          if (v != null) {
                            setState(() => _selectedVehicleType = v);
                          }
                        },
                      );
                      final plateField = TextField(
                        key: const Key('reg_plate_number_field'),
                        controller: _plateNumberCtrl,
                        textCapitalization: TextCapitalization.characters,
                        onChanged: (val) {
                          final upper = val.toUpperCase();
                          if (upper != val) {
                            _plateNumberCtrl.value =
                                _plateNumberCtrl.value.copyWith(
                              text: upper,
                              selection: TextSelection.collapsed(
                                offset: upper.length,
                              ),
                            );
                          }
                        },
                        decoration: InputDecoration(
                          labelText: _selectedVehicleType == 'car'
                              ? 'License plate * (auto-uppercased)'
                              : 'License plate (optional for motorcycle)',
                          hintText: 'e.g. UKQ 247 or ABC 1234',
                          errorText: _regFieldErrors['plate_number'],
                        ),
                      );
                      final rfidField = TextField(
                        key: const Key('reg_rfid_uid_field'),
                        controller: _rfidUidCtrl,
                        textCapitalization: TextCapitalization.characters,
                        decoration: InputDecoration(
                          labelText: _selectedVehicleType == 'motorcycle'
                              ? 'RFID Tag UID * (required for motorcycle)'
                              : 'RFID Tag UID (optional for car)',
                          hintText: 'e.g. 04A1B2C3',
                          errorText: _regFieldErrors['rfid_uid'],
                        ),
                      );
                      if (!wide) {
                        return Column(
                          children: [
                            typeField,
                            const SizedBox(height: 12),
                            plateField,
                            const SizedBox(height: 12),
                            rfidField,
                          ],
                        );
                      }
                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(flex: 2, child: typeField),
                          const SizedBox(width: 16),
                          Expanded(flex: 3, child: plateField),
                          const SizedBox(width: 16),
                          Expanded(flex: 3, child: rfidField),
                        ],
                      );
                    },
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 20),

          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              OutlinedButton(
                onPressed: () {
                  setState(() {
                    _fullNameCtrl.clear();
                    _userCodeCtrl.clear();
                    _emailCtrl.clear();
                    _plateNumberCtrl.clear();
                    _rfidUidCtrl.clear();
                    _regFieldErrors = const {};
                    _regGeneralError = null;
                  });
                },
                child: const Text('Clear form'),
              ),
              const SizedBox(width: 12),
              FilledButton.icon(
                key: const Key('submit_manual_registration_button'),
                onPressed: _isSubmittingRegistration
                    ? null
                    : () => _submitManualRegistration(actor),
                icon: const Icon(Icons.how_to_reg_rounded, size: 18),
                label: Text(
                  _isSubmittingRegistration
                      ? 'Registering…'
                      : 'Register user & vehicle',
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  String _enrollmentStatusFilter = 'all';

  /// Feature 2: Facial Recognition Enrollment (RA 10173 Compliant)
  /// (`GET / POST / DELETE /api/v1/admin/users/{user_id}/face-enrollment`).
  Widget _buildFacialEnrollmentCard(
    BuildContext context,
    SentryPalette p,
    ProfileDto actor,
  ) {
    final sysState = ref.watch(sentryScenarioProvider);
    final filteredUsers = sysState.participantDirectory.where((u) {
      final st = sysState.faceEnrollments[u.userCode]?.status ??
          (u.faceEnrolled ? 'enrolled' : 'not_enrolled');
      if (_enrollmentStatusFilter == 'enrolled' && st != 'enrolled') {
        return false;
      }
      if (_enrollmentStatusFilter == 'not_enrolled' && st == 'enrolled') {
        return false;
      }
      final q = _enrollmentUserSearchQuery.trim().toUpperCase();
      if (q.isEmpty) {
        return true;
      }
      return u.userCode.toUpperCase().contains(q) ||
          u.fullName.toUpperCase().contains(q) ||
          u.email.toUpperCase().contains(q);
    }).toList();

    if (sysState.participantDirectory.isEmpty) {
      return const SentryCard(
        child: EmptyState(
          showBrandLogo: true,
          icon: Icons.face_retouching_natural_outlined,
          title: 'No registered users available',
          message:
              'Register a user in Register User first or sync the participant directory.',
        ),
      );
    }

    final isMock = ref.watch(appConfigProvider).isMock;
    final selectedUser = _selectedEnrollmentUserCode != null
        ? sysState.participantDirectory
            .where((u) => u.userCode == _selectedEnrollmentUserCode)
            .firstOrNull
        : (isMock
            ? (sysState.participantDirectory
                    .where((u) => u.userCode == 'U001')
                    .firstOrNull ??
                sysState.participantDirectory.firstOrNull)
            : null);

    final enrollmentStatus = selectedUser != null
        ? (_realFetchedEnrollment?.userCode == selectedUser.userCode
            ? _realFetchedEnrollment!
            : (sysState.faceEnrollments[selectedUser.userCode] ??
                FaceEnrollmentStatusDto(
                  userId: selectedUser.userId,
                  userCode: selectedUser.userCode,
                  status:
                      selectedUser.faceEnrolled ? 'enrolled' : 'not_enrolled',
                  faceTemplateId: selectedUser.faceEnrolled
                      ? selectedUser.faceTemplateId
                      : null,
                )))
        : null;

    final canSubmitEnrollment = _ra10173ConsentAccepted &&
        _stagedFaceFrames.isNotEmpty &&
        !_isSubmittingEnrollment;

    final masterDirectoryPane = SentryCard(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeader(
            title: 'Accounts',
            subtitle: '${filteredUsers.length} matching records',
          ),
          const SizedBox(height: 12),
          TextField(
            key: const Key('face_enrollment_user_search_field'),
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search_rounded, size: 18),
              hintText: 'Search by name or U-code…',
              isDense: true,
            ),
            onChanged: (v) => setState(() => _enrollmentUserSearchQuery = v),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              ChoiceChip(
                label: const Text('All'),
                selected: _enrollmentStatusFilter == 'all',
                onSelected: (_) =>
                    setState(() => _enrollmentStatusFilter = 'all'),
              ),
              ChoiceChip(
                label: const Text('Enrolled'),
                selected: _enrollmentStatusFilter == 'enrolled',
                onSelected: (_) =>
                    setState(() => _enrollmentStatusFilter = 'enrolled'),
              ),
              ChoiceChip(
                label: const Text('Not enrolled'),
                selected: _enrollmentStatusFilter == 'not_enrolled',
                onSelected: (_) =>
                    setState(() => _enrollmentStatusFilter = 'not_enrolled'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Divider(color: p.line, height: 1),
          const SizedBox(height: 8),
          SizedBox(
            height: 440,
            child: filteredUsers.isEmpty
                ? const EmptyState(
                    icon: Icons.person_search_outlined,
                    title: 'No matching accounts',
                    message: 'Try a different name, U-code, or status filter.',
                  )
                : Material(
                    type: MaterialType.transparency,
                    child: ListView.separated(
                      itemCount: filteredUsers.length,
                      separatorBuilder: (_, __) =>
                          Divider(color: p.line, height: 1),
                      itemBuilder: (context, index) {
                        final u = filteredUsers[index];
                        final st = sysState.faceEnrollments[u.userCode]?.status ??
                            (u.faceEnrolled ? 'enrolled' : 'not_enrolled');
                        final isSelected =
                            selectedUser?.userCode == u.userCode;
                        return InkWell(
                          key: ValueKey(u.userCode),
                          borderRadius: BorderRadius.circular(8),
                          onTap: () => setState(() {
                            _selectedEnrollmentUserCode = u.userCode;
                            _ra10173ConsentAccepted = false;
                            _realFetchedEnrollment = null;
                            _stagedFaceFrames.clear();
                            _enrollmentErrorBanner = null;
                            _enrollmentSuccessBanner = null;
                          }),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 10,
                            ),
                            decoration: BoxDecoration(
                              color: isSelected
                                  ? p.crimsonTint.withValues(alpha: 0.55)
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(8),
                              border: Border(
                                left: BorderSide(
                                  color: isSelected
                                      ? p.crimson
                                      : Colors.transparent,
                                  width: 3,
                                ),
                              ),
                            ),
                            child: Row(
                              children: [
                                MonogramAvatar(
                                  name: u.fullName,
                                  size: 32,
                                  highlight: isSelected,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        u.fullName,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.w700,
                                          color: p.text,
                                        ),
                                      ),
                                      Text(
                                        u.userCode,
                                        style: SentryTheme.mono(
                                          fontSize: 11.5,
                                          color: p.muted,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                StatusPill(
                                  label: st == 'enrolled'
                                      ? 'Enrolled'
                                      : 'Pending',
                                  tone: st == 'enrolled'
                                      ? PillTone.ok
                                      : PillTone.neutral,
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
          ),
        ],
      ),
    );

    final detailDossierPane = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_enrollmentSuccessBanner != null) ...[
          Callout(
            tone: PillTone.ok,
            icon: Icons.check_circle_outline_rounded,
            title: 'Biometric enrollment updated',
            message: _enrollmentSuccessBanner!,
          ),
          const SizedBox(height: 16),
        ],
        if (_enrollmentErrorBanner != null) ...[
          Callout(
            tone: PillTone.err,
            icon: Icons.error_outline_rounded,
            title: 'Facial enrollment notice',
            message: _enrollmentErrorBanner!,
          ),
          const SizedBox(height: 16),
        ],
        if (selectedUser == null || enrollmentStatus == null)
          const SentryCard(
            child: EmptyState(
              icon: Icons.person_search_outlined,
              title: 'No user selected',
              message:
                  'Select a registered account from the directory to inspect biometric status and capture facial templates.',
            ),
          )
        else ...[
          _buildEnrollmentStatusCard(
            context,
            p,
            actor,
            selectedUser,
            enrollmentStatus,
          ),
          const SizedBox(height: 18),
          _buildConsentAndCaptureCard(
            context,
            p,
            actor,
            selectedUser,
            canSubmitEnrollment,
          ),
        ],
      ],
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 960) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              masterDirectoryPane,
              const SizedBox(height: 18),
              detailDossierPane,
            ],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(width: 340, child: masterDirectoryPane),
            const SizedBox(width: 18),
            Expanded(child: detailDossierPane),
          ],
        );
      },
    );
  }

  Widget _buildEnrollmentStatusCard(
    BuildContext context,
    SentryPalette p,
    ProfileDto actor,
    ParticipantUserDto selectedUser,
    FaceEnrollmentStatusDto statusDto,
  ) {
    final isEnrolled = statusDto.status == 'enrolled';
    final statusTone = switch (statusDto.status) {
      'enrolled' => PillTone.ok,
      'needs_re_enrollment' => PillTone.warn,
      'withdrawn' => PillTone.err,
      _ => PillTone.neutral,
    };

    return SentryCard(
      padding: const EdgeInsets.all(22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeader(
            title: 'Enrollment status',
            subtitle: '${selectedUser.fullName} · ${selectedUser.userCode}',
            trailing: StatusPill(
              key: const Key('face_enrollment_status_pill'),
              label: statusDto.status,
              tone: statusTone,
              monospace: true,
            ),
          ),
          const SizedBox(height: 14),
          KeyValueRow(
            label: 'Enrolled at',
            value: ManilaTime.formatDateTime(statusDto.enrolledAtUtc),
            mono: true,
          ),
          KeyValueRow(
            label: 'Consent version',
            value: statusDto.consentVersion,
            mono: true,
          ),
          const SizedBox(height: 16),
          Align(
            alignment: Alignment.centerRight,
            child: Wrap(
              alignment: WrapAlignment.end,
              spacing: 10,
              runSpacing: 8,
              children: [
                TextButton.icon(
                  onPressed: () {
                    final history = ref
                        .read(desktopOpsControllerProvider)
                        .faceHistory
                        .where((h) => h.userCode == selectedUser.userCode)
                        .toList();
                    showDetailsSheet<void>(
                      context,
                      frosted: true,
                      title: 'Biometric metadata',
                      subtitle:
                          '${selectedUser.fullName} (${selectedUser.userCode})',
                      builder: (ctx) => Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          KeyValueRow(
                            label: 'User ID',
                            value: selectedUser.userId,
                            mono: true,
                          ),
                          KeyValueRow(
                            label: 'Status',
                            value: statusDto.status,
                            mono: true,
                          ),
                          KeyValueRow(
                            label: 'Face template ID',
                            value: statusDto.faceTemplateId ??
                                'None (not_enrolled)',
                            mono: true,
                          ),
                          KeyValueRow(
                            label: 'Model version',
                            value: statusDto.modelVersion,
                            mono: true,
                          ),
                          KeyValueRow(
                            label: 'Encrypted ref',
                            value: statusDto.artifactReference ?? '—',
                            mono: true,
                          ),
                          KeyValueRow(
                            label: 'Retention expires',
                            value: ManilaTime.formatDateTime(
                              statusDto.retentionExpiresAtUtc,
                            ),
                            mono: true,
                          ),
                          if (history.isNotEmpty) ...[
                            const Divider(height: 24),
                            const SectionHeader(
                              title: 'Consent & enrollment history',
                            ),
                            const SizedBox(height: 8),
                            for (final h in history)
                              KeyValueRow(
                                label: '${h.action} (${h.consentVersion})',
                                value:
                                    '${h.actorUserCode} · ${ManilaTime.formatDateTime(h.occurredAtUtc)}',
                                mono: true,
                              ),
                          ],
                        ],
                      ),
                    );
                  },
                  icon: const Icon(Icons.description_outlined, size: 17),
                  label: const Text('Inspect technical metadata'),
                ),
                OutlinedButton.icon(
                  key: const Key('revoke_face_enrollment_button'),
                  onPressed: isEnrolled && !_isRevokingEnrollment
                      ? () =>
                          _confirmAndRevokeFaceEnrollment(actor, selectedUser)
                      : null,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: SentryColors.crimson,
                  ),
                  icon: const Icon(Icons.delete_forever_outlined, size: 18),
                  label: Text(
                    _isRevokingEnrollment
                        ? 'Deleting embedding…'
                        : 'Revoke & Delete Embedding',
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildConsentAndCaptureCard(
    BuildContext context,
    SentryPalette p,
    ProfileDto actor,
    ParticipantUserDto selectedUser,
    bool canSubmitEnrollment,
  ) {
    return SentryCard(
      padding: const EdgeInsets.all(22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SectionHeader(
            title: 'Consent and capture',
            subtitle:
                'Explicit consent is required before uploading or capturing face photos.',
          ),
          const SizedBox(height: 14),

          // Mandatory RA 10173 Consent Gate Checkbox (neutral architectural frame)
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: p.subtle,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: _ra10173ConsentAccepted
                    ? p.crimson.withValues(alpha: 0.42)
                    : p.line,
              ),
            ),
            child: Material(
              color: Colors.transparent,
              child: CheckboxListTile(
                key: const Key('ra10173_consent_checkbox'),
                value: _ra10173ConsentAccepted,
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: Text(
                  'User has signed explicit RA 10173 biometric enrollment consent',
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                subtitle: Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    'Images are processed by ArcFace into encrypted numerical embeddings on the backend. Raw photos are discarded after embedding extraction.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
                onChanged: (checked) {
                  setState(() {
                    _ra10173ConsentAccepted = checked == true;
                  });
                },
              ),
            ),
          ),
          const SizedBox(height: 16),

          // Upload & Webcam Buttons (disabled until consent checkbox is checked!)
          Align(
            alignment: Alignment.centerRight,
            child: Wrap(
              alignment: WrapAlignment.end,
              spacing: 10,
              runSpacing: 10,
              children: [
                OutlinedButton.icon(
                  key: const Key('upload_face_images_button'),
                  onPressed: _ra10173ConsentAccepted
                      ? _pickFaceImagesFromDisk
                      : null,
                  icon: const Icon(Icons.upload_file_rounded, size: 18),
                  label: const Text('Upload Face Images (1–5 photos)'),
                ),
                OutlinedButton.icon(
                  key: const Key('capture_webcam_button'),
                  onPressed: _ra10173ConsentAccepted
                      ? _captureFromWebcamFrame
                      : null,
                  icon: const Icon(Icons.camera_alt_outlined, size: 18),
                  label: const Text('Capture from Webcam'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // In-memory thumbnail previews before submission
          if (_stagedFaceFrames.isEmpty)
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: p.subtle,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: p.line),
              ),
              child: Text(
                _ra10173ConsentAccepted
                    ? 'No frames staged yet. Upload 1–5 face photos (.jpg, .jpeg, .png) or capture a frame from the webcam.'
                    : 'Check the RA 10173 consent box above to unlock photo upload and webcam capture.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            )
          else
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Staged in-memory frames (${_stagedFaceFrames.length}/5 · purged immediately after submit):',
                  style: Theme.of(context).textTheme.labelMedium,
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    for (var i = 0; i < _stagedFaceFrames.length; i++)
                      Container(
                        width: 148,
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: p.subtle,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: p.line),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              height: 68,
                              width: double.infinity,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: p.card,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: _stagedFaceFrames[i].previewBytes != null
                                  ? ClipRRect(
                                      borderRadius: BorderRadius.circular(8),
                                      child: Image.memory(
                                        _stagedFaceFrames[i].previewBytes!,
                                        height: 68,
                                        width: double.infinity,
                                        fit: BoxFit.cover,
                                        errorBuilder: (_, __, ___) =>
                                            const Icon(
                                          Icons.face_retouching_natural_rounded,
                                          size: 28,
                                        ),
                                      ),
                                    )
                                  : const Icon(
                                      Icons.face_retouching_natural_rounded,
                                      size: 28,
                                    ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              _stagedFaceFrames[i].fileName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: SentryTheme.mono(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: p.text,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Expanded(
                                  child: Text(
                                    _stagedFaceFrames[i].sourceLabel,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style:
                                        Theme.of(context).textTheme.bodySmall,
                                  ),
                                ),
                                InkWell(
                                  onTap: () {
                                    setState(() {
                                      _stagedFaceFrames.removeAt(i);
                                    });
                                  },
                                  child: Icon(
                                    Icons.close_rounded,
                                    size: 16,
                                    color: p.muted,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ],
            ),

          const SizedBox(height: 18),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton.icon(
              key: const Key('submit_face_enrollment_button'),
              onPressed: canSubmitEnrollment
                  ? () => _submitFacialEnrollment(actor, selectedUser)
                  : null,
              icon: const Icon(Icons.verified_user_outlined, size: 18),
              label: Text(
                _isSubmittingEnrollment
                    ? 'Extracting ArcFace embedding…'
                    : 'Enroll ArcFace embedding (${_stagedFaceFrames.length} frame${_stagedFaceFrames.length == 1 ? '' : 's'})',
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAuditLogsCard(BuildContext context, SentryPalette p) {
    final sysState = ref.watch(sentryScenarioProvider);
    return SentryCard(
      padding: const EdgeInsets.all(26),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeader(
            title: 'System audit log (Planned)',
            subtitle:
                'Chronological record of guard confirmations, reviews, user registrations, and biometric enrollments.',
            trailing: StatusPill(
              label: '${sysState.auditLogs.length} entries · Planned',
              tone: PillTone.info,
            ),
          ),
          const SizedBox(height: 14),
          const Callout(
            tone: PillTone.info,
            icon: Icons.extension_outlined,
            title: 'Planned Extension — Outside Phase 4 OpenAPI Scope',
            message:
                'Global audit log feed is retained for the telemetry/operations roadmap alongside Phase 4 request_id tracing.',
          ),
          const SizedBox(height: 18),
          for (var i = 0; i < sysState.auditLogs.length; i++) ...[
            if (i > 0) Divider(color: p.line, height: 22),
            Builder(builder: (context) {
              final log = sysState.auditLogs[i];
              final timeLabel = Text(
                '${log.actorUserCode} · ${ManilaTime.formatShort(log.occurredAtUtc)}',
                style: SentryTheme.mono(fontSize: 12.5, color: p.muted),
              );

              return LayoutBuilder(
                builder: (context, constraints) {
                  final isNarrow = constraints.maxWidth < 640;
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          StatusPill(
                            label: log.action,
                            tone: PillTone.info,
                            monospace: true,
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Text(
                              log.summary,
                              style: Theme.of(context)
                                  .textTheme
                                  .bodyMedium
                                  ?.copyWith(
                                    color: p.text,
                                    fontWeight: FontWeight.w600,
                                  ),
                            ),
                          ),
                          if (!isNarrow) ...[
                            const SizedBox(width: 14),
                            timeLabel,
                          ],
                        ],
                      ),
                      if (isNarrow) ...[
                        const SizedBox(height: 6),
                        timeLabel,
                      ],
                    ],
                  );
                },
              );
            }),
          ],
        ],
      ),
    );
  }
}

/// Live Windows Webcam Preview & Frame Capture Dialog using `camera` / `camera_windows`.
class _WindowsWebcamCaptureDialog extends StatefulWidget {
  final List<CameraDescription> cameras;

  const _WindowsWebcamCaptureDialog({required this.cameras});

  @override
  State<_WindowsWebcamCaptureDialog> createState() =>
      _WindowsWebcamCaptureDialogState();
}

class _WindowsWebcamCaptureDialogState
    extends State<_WindowsWebcamCaptureDialog> {
  CameraController? _controller;
  int _selectedCameraIndex = 0;
  bool _isInitializing = true;
  bool _isCapturing = false;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _initCamera(0);
  }

  Future<void> _initCamera(int index) async {
    final prev = _controller;
    setState(() {
      _isInitializing = true;
      _errorText = null;
      _selectedCameraIndex = index;
    });
    if (prev != null) {
      await prev.dispose();
    }

    final controller = CameraController(
      widget.cameras[index],
      ResolutionPreset.medium,
      enableAudio: false,
    );
    _controller = controller;
    try {
      await controller.initialize();
      if (!mounted) return;
      setState(() {
        _isInitializing = false;
      });
    } on CameraException catch (e) {
      if (!mounted) return;
      setState(() {
        _isInitializing = false;
        _errorText =
            "Camera initialization failed (${e.code}): ${e.description ?? 'Unable to open Windows webcam.'}";
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isInitializing = false;
        _errorText = 'Unable to open Windows webcam ($e).';
      });
    }
  }

  Future<void> _captureFrame() async {
    final ctrl = _controller;
    if (ctrl == null || !ctrl.value.isInitialized || _isCapturing) return;
    setState(() {
      _isCapturing = true;
      _errorText = null;
    });
    try {
      final xfile = await ctrl.takePicture();
      final bytes = await xfile.readAsBytes();
      if (!mounted) return;
      Navigator.of(context).pop(bytes);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isCapturing = false;
        _errorText = 'Failed to capture frame from webcam ($e).';
      });
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = SentryPalette.of(context);
    final ctrl = _controller;
    return AlertDialog(
      title: const Text('Capture face photo from Windows webcam'),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (widget.cameras.length > 1) ...[
                DropdownButtonFormField<int>(
                  initialValue: _selectedCameraIndex,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Select camera device',
                    isDense: true,
                  ),
                  items: [
                    for (var i = 0; i < widget.cameras.length; i++)
                      DropdownMenuItem(
                        value: i,
                        child: Text(
                          widget.cameras[i].name,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: _isInitializing || _isCapturing
                      ? null
                      : (idx) {
                          if (idx != null) _initCamera(idx);
                        },
                ),
                const SizedBox(height: 12),
              ],
              Container(
                height: 300,
                decoration: BoxDecoration(
                  color: Colors.black,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: p.line),
                ),
                clipBehavior: Clip.antiAlias,
                alignment: Alignment.center,
                child: _isInitializing
                    ? const CircularProgressIndicator()
                    : _errorText != null
                        ? Padding(
                            padding: const EdgeInsets.all(20),
                            child: Text(
                              _errorText!,
                              textAlign: TextAlign.center,
                              style: const TextStyle(color: Colors.white),
                            ),
                          )
                        : (ctrl != null && ctrl.value.isInitialized)
                            ? CameraPreview(ctrl)
                            : const Text(
                                'Webcam preview unavailable',
                                style: TextStyle(color: Colors.white),
                              ),
              ),
              const SizedBox(height: 10),
              Text(
                'Center the participant\'s face in the frame. Raw image bytes are discarded immediately after ArcFace embedding extraction.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
      ),
      actions: [
        OutlinedButton(
          onPressed: _isCapturing ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton.icon(
          key: const Key('confirm_webcam_capture_button'),
          onPressed: (!_isInitializing &&
                  _errorText == null &&
                  ctrl != null &&
                  ctrl.value.isInitialized &&
                  !_isCapturing)
              ? _captureFrame
              : null,
          icon: const Icon(Icons.camera_alt_rounded, size: 18),
          label: Text(_isCapturing ? 'Capturing…' : 'Capture Frame'),
        ),
      ],
    );
  }
}

/// Phase 4 OpenAPI Administrator account registration & reclaim workflow
/// (operations `registerStudentOrGuard`, `reclaimStudentOrGuardRegistration`,
/// `registerFacultyOrStaff`, `reclaimFacultyOrStaffRegistration`).
///
/// Instantiated ONLY when the active operator is an Administrator.
class _Phase4AccountRegistrationCard extends ConsumerStatefulWidget {
  final ValueChanged<String> onReceiptRecorded;
  final ValueChanged<String> onOpenActivationHelp;

  const _Phase4AccountRegistrationCard({
    required this.onReceiptRecorded,
    required this.onOpenActivationHelp,
  });

  @override
  ConsumerState<_Phase4AccountRegistrationCard> createState() =>
      _Phase4AccountRegistrationCardState();
}

class _Phase4AccountRegistrationCardState
    extends ConsumerState<_Phase4AccountRegistrationCard> {
  late final TextEditingController _identifierCtrl;
  late final TextEditingController _issuerCtrl;
  late final TextEditingController _emailCtrl;
  late final TextEditingController _fullNameCtrl;
  late final TextEditingController _buildingCtrl;
  late final TextEditingController _attestationCtrl;
  bool _obscureAttestation = true;

  @override
  void initState() {
    super.initState();
    final initial = ref.read(registerFormControllerProvider);
    _identifierCtrl = TextEditingController(text: initial.identifier);
    _issuerCtrl = TextEditingController(text: initial.identityIssuer);
    _emailCtrl = TextEditingController(text: initial.email);
    _fullNameCtrl = TextEditingController(text: initial.fullName);
    _buildingCtrl = TextEditingController(text: initial.buildingId);
    _attestationCtrl =
        TextEditingController(text: initial.attestationReference);
  }

  @override
  void dispose() {
    _identifierCtrl.dispose();
    _issuerCtrl.dispose();
    _emailCtrl.dispose();
    _fullNameCtrl.dispose();
    _buildingCtrl.dispose();
    _attestationCtrl.dispose();
    super.dispose();
  }

  void _syncControllersOnReset(RegisterFormState next) {
    if (next.attestationReference.isEmpty && _attestationCtrl.text.isNotEmpty) {
      _attestationCtrl.clear();
    }
    final isEmptyAll = next.identifier.isEmpty &&
        next.identityIssuer.isEmpty &&
        next.email.isEmpty &&
        next.fullName.isEmpty &&
        next.buildingId.isEmpty &&
        next.attestationReference.isEmpty &&
        next.pendingIdempotencyKey == null &&
        next.lastReceipt == null;
    if (isEmptyAll) {
      if (_identifierCtrl.text.isNotEmpty) _identifierCtrl.clear();
      if (_issuerCtrl.text.isNotEmpty) _issuerCtrl.clear();
      if (_emailCtrl.text.isNotEmpty) _emailCtrl.clear();
      if (_fullNameCtrl.text.isNotEmpty) _fullNameCtrl.clear();
      if (_buildingCtrl.text.isNotEmpty) _buildingCtrl.clear();
      if (_attestationCtrl.text.isNotEmpty) _attestationCtrl.clear();
    }
  }

  Future<void> _submit({bool manualRetry = false}) async {
    final ctrl = ref.read(registerFormControllerProvider.notifier);
    final receipt = manualRetry
        ? await ctrl.retrySameSubmission()
        : await ctrl.submitNewIntent();
    if (!mounted || receipt == null) return;
    _attestationCtrl.clear();
    widget.onReceiptRecorded(receipt.registrationId);
    await showRegistrationReceiptDialog(
      context,
      receipt: receipt,
      onOpenActivationHelp: () =>
          widget.onOpenActivationHelp(receipt.registrationId),
    );
  }

  String _flowLabel(AdminRegistrationFlow flow) => switch (flow) {
        AdminRegistrationFlow.registerStudentOrGuard =>
          'Register Student / Guard',
        AdminRegistrationFlow.reclaimStudentOrGuard =>
          'Reclaim Student / Guard',
        AdminRegistrationFlow.registerFacultyOrStaff =>
          'Register Faculty / Staff',
        AdminRegistrationFlow.reclaimFacultyOrStaff =>
          'Reclaim Faculty / Staff',
      };

  Key _flowKey(AdminRegistrationFlow flow) => switch (flow) {
        AdminRegistrationFlow.registerStudentOrGuard =>
          const Key('p4_flow_register_student_guard'),
        AdminRegistrationFlow.reclaimStudentOrGuard =>
          const Key('p4_flow_reclaim_student_guard'),
        AdminRegistrationFlow.registerFacultyOrStaff =>
          const Key('p4_flow_register_employee'),
        AdminRegistrationFlow.reclaimFacultyOrStaff =>
          const Key('p4_flow_reclaim_employee'),
      };

  @override
  Widget build(BuildContext context) {
    ref.listen<RegisterFormState>(registerFormControllerProvider, (_, next) {
      _syncControllersOnReset(next);
    });

    final form = ref.watch(registerFormControllerProvider);
    final ctrl = ref.read(registerFormControllerProvider.notifier);
    final blocked = (form.retryAfterRemaining ?? 0) > 0;
    final allowedKinds = IdentityKind.allowedFor(form.studentGuardRole);

    return SentryCard(
      padding: const EdgeInsets.all(26),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SectionHeader(
            title: 'Account registration',
            subtitle:
                'Create a campus account or reclaim an existing registration.',
          ),
          const SizedBox(height: 18),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final flow in AdminRegistrationFlow.values)
                ChoiceChip(
                  key: _flowKey(flow),
                  label: Text(_flowLabel(flow)),
                  selected: form.flow == flow,
                  onSelected:
                      form.isSubmitting ? null : (_) => ctrl.setFlow(flow),
                ),
            ],
          ),
          const SizedBox(height: 16),
          if (form.isEmployeeFlow) ...[
            const Callout(
              tone: PillTone.warn,
              icon: Icons.verified_user_outlined,
              title: 'Administrator attestation fails closed (D-05)',
              message:
                  'attestation.reference is NEVER echoed by the server and cannot be retrieved later. Faculty & Staff must activate and manage passwords via SENTRY Mobile — not the desktop shell.',
            ),
            const SizedBox(height: 16),
          ],
          if (form.errorMessage != null) ...[
            Callout(
              tone: PillTone.err,
              icon: Icons.error_outline_rounded,
              title: form.requestId != null
                  ? '${form.errorCode ?? 'Error'} · Request ID: ${form.requestId}'
                  : (form.errorCode ?? 'Error'),
              message: form.errorMessage!,
              action: Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  if (form.canRetrySameSubmission)
                    OutlinedButton.icon(
                      key: const Key('p4_retry_same_button'),
                      onPressed: (form.isSubmitting || blocked)
                          ? null
                          : () => _submit(manualRetry: true),
                      icon: const Icon(Icons.replay_rounded, size: 17),
                      label: const Text('Retry same submission'),
                    ),
                  if (form.errorCode == ErrorCatalog.registrationConflict &&
                      !form.isReclaimFlow)
                    OutlinedButton.icon(
                      onPressed: form.isSubmitting
                          ? null
                          : () => ctrl.setFlow(
                                form.isEmployeeFlow
                                    ? AdminRegistrationFlow
                                        .reclaimFacultyOrStaff
                                    : AdminRegistrationFlow
                                        .reclaimStudentOrGuard,
                              ),
                      icon: const Icon(Icons.swap_horiz_rounded, size: 17),
                      label: const Text('Switch to expired reclaim'),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 16),
          ],
          Wrap(
            spacing: 16,
            runSpacing: 12,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (!form.isEmployeeFlow) ...[
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      'Role:',
                      style: Theme.of(context).textTheme.labelLarge,
                    ),
                    for (final r in RegistrationRole.values)
                      ChoiceChip(
                        key: Key('p4_role_${r.wireValue}'),
                        label: Text(r.label),
                        selected: form.studentGuardRole == r,
                        onSelected: form.isSubmitting
                            ? null
                            : (_) => ctrl.setStudentGuardRole(r),
                      ),
                  ],
                ),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      'Identity kind:',
                      style: Theme.of(context).textTheme.labelLarge,
                    ),
                    for (final k in allowedKinds)
                      ChoiceChip(
                        key: Key('p4_kind_${k.wireValue}'),
                        label: Text(k.label),
                        selected: form.identityKind == k,
                        onSelected: form.isSubmitting
                            ? null
                            : (_) => ctrl.setIdentityKind(k),
                      ),
                  ],
                ),
              ] else ...[
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      'Employee role:',
                      style: Theme.of(context).textTheme.labelLarge,
                    ),
                    for (final r in EmployeeRegistrationRole.values)
                      ChoiceChip(
                        key: Key('p4_emp_role_${r.wireValue}'),
                        label: Text(r.label),
                        selected: form.employeeRole == r,
                        onSelected: form.isSubmitting
                            ? null
                            : (_) => ctrl.setEmployeeRole(r),
                      ),
                  ],
                ),
                const StatusPill(
                  label: 'Identity kind: employee',
                  tone: PillTone.info,
                ),
              ],
            ],
          ),
          const SizedBox(height: 16),
          LayoutBuilder(
            builder: (context, constraints) {
              final wide = constraints.maxWidth >= 680;
              final idField = TextField(
                key: const Key('p4_identifier_field'),
                controller: _identifierCtrl,
                onChanged: (v) => ctrl.updateFields(identifier: v),
                decoration: const InputDecoration(
                  labelText: 'University ID (identifier) *',
                  hintText: 'e.g. 22-04123 or GUARD-104',
                ),
              );
              final issuerField = TextField(
                key: const Key('p4_issuer_field'),
                controller: _issuerCtrl,
                onChanged: (v) => ctrl.updateFields(identityIssuer: v),
                decoration: const InputDecoration(
                  labelText: 'Identity issuer *',
                  hintText: 'e.g. batstate-u.edu.ph',
                ),
              );
              final emailField = TextField(
                key: const Key('p4_email_field'),
                controller: _emailCtrl,
                onChanged: (v) => ctrl.updateFields(email: v),
                decoration: const InputDecoration(
                  labelText: 'Institutional email *',
                  hintText: 'e.g. user@g.batstate-u.edu.ph',
                ),
              );
              final nameField = TextField(
                key: const Key('p4_full_name_field'),
                controller: _fullNameCtrl,
                onChanged: (v) => ctrl.updateFields(fullName: v),
                decoration: const InputDecoration(
                  labelText: 'Full name *',
                  hintText: 'e.g. Juan Dela Cruz',
                ),
              );
              final buildingField = TextField(
                key: const Key('p4_building_field'),
                controller: _buildingCtrl,
                onChanged: (v) => ctrl.updateFields(buildingId: v),
                decoration: const InputDecoration(
                  labelText: 'Building UUID (optional)',
                  hintText: 'Canonical UUID or leave blank for null',
                ),
              );
              final attestationField = form.isEmployeeFlow
                  ? TextField(
                      key: const Key('p4_attestation_field'),
                      controller: _attestationCtrl,
                      obscureText: _obscureAttestation,
                      onChanged: (v) =>
                          ctrl.updateFields(attestationReference: v),
                      decoration: InputDecoration(
                        labelText: 'Attestation reference *',
                        helperText:
                            '1–64 printable ASCII chars, no leading/trailing spaces.',
                        suffixIcon: IconButton(
                          onPressed: () => setState(
                            () => _obscureAttestation = !_obscureAttestation,
                          ),
                          icon: Icon(
                            _obscureAttestation
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined,
                          ),
                        ),
                      ),
                    )
                  : null;

              if (!wide) {
                return Column(
                  children: [
                    idField,
                    const SizedBox(height: 12),
                    issuerField,
                    const SizedBox(height: 12),
                    emailField,
                    const SizedBox(height: 12),
                    nameField,
                    const SizedBox(height: 12),
                    buildingField,
                    if (attestationField != null) ...[
                      const SizedBox(height: 12),
                      attestationField,
                    ],
                  ],
                );
              }

              return Column(
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: idField),
                      const SizedBox(width: 14),
                      Expanded(child: issuerField),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: emailField),
                      const SizedBox(width: 14),
                      Expanded(child: nameField),
                    ],
                  ),
                  const SizedBox(height: 12),
                  if (attestationField != null)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: buildingField),
                        const SizedBox(width: 14),
                        Expanded(child: attestationField),
                      ],
                    )
                  else
                    buildingField,
                ],
              );
            },
          ),
          const SizedBox(height: 18),
          Align(
            alignment: Alignment.centerRight,
            child: Wrap(
              alignment: WrapAlignment.end,
              spacing: 12,
              runSpacing: 10,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (form.pendingIdempotencyKey != null)
                  Text(
                    'Idempotency key active (${form.pendingIdempotencyKey!.substring(0, 8)}…)',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          fontFamily: 'monospace',
                        ),
                  ),
                OutlinedButton.icon(
                  key: const Key('p4_clear_button'),
                  onPressed: form.isSubmitting
                      ? null
                      : () {
                          ctrl.resetAll();
                          _identifierCtrl.clear();
                          _issuerCtrl.clear();
                          _emailCtrl.clear();
                          _fullNameCtrl.clear();
                          _buildingCtrl.clear();
                          _attestationCtrl.clear();
                        },
                  icon: const Icon(Icons.clear_all_rounded, size: 18),
                  label: const Text('Clear'),
                ),
                FilledButton.icon(
                  key: const Key('p4_submit_button'),
                  onPressed: (form.isSubmitting || blocked) ? null : _submit,
                  icon: const Icon(Icons.send_rounded, size: 18),
                  label: Text(
                    blocked
                        ? 'Wait ${form.retryAfterRemaining}s'
                        : (form.isSubmitting
                            ? 'Submitting…'
                            : 'Submit ${_flowLabel(form.flow)}'),
                  ),
                ),
              ],
            ),
          ),
          if (form.lastReceipt != null) ...[
            const SizedBox(height: 18),
            Callout(
              tone: PillTone.ok,
              icon: Icons.receipt_long_outlined,
              title: form.lastReceipt!.operationTitle,
              message:
                  'Registration ID: ${form.lastReceipt!.registrationId} · Delivery: ${form.lastReceipt!.activationCodeDelivery.displayTitle} · Request ID: ${form.lastReceipt!.requestId}',
              action: Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  OutlinedButton(
                    onPressed: () => showRegistrationReceiptDialog(
                      context,
                      receipt: form.lastReceipt!,
                      onOpenActivationHelp: () => widget.onOpenActivationHelp(
                        form.lastReceipt!.registrationId,
                      ),
                    ),
                    child: const Text('View receipt'),
                  ),
                  FilledButton(
                    onPressed: () => widget.onOpenActivationHelp(
                      form.lastReceipt!.registrationId,
                    ),
                    child: const Text('Open Activation Help'),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
