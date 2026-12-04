import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../app/demo_controls_sheet.dart';
import '../../../app/providers.dart';
import '../../../core/motion/motion.dart';
import '../../../core/theme/sentry_colors.dart';
import '../../../core/theme/sentry_theme.dart';
import '../../../core/widgets/plate_badge.dart';
import '../../../core/widgets/sentry_interactive_logo.dart';
import '../../../core/widgets/ui/sentry_ui.dart';
import '../../../shared/fixtures/synthetic_fixtures.dart';
import '../../../shared/models/attempt_models.dart';
import '../../guard_ops/presentation/live_operations.dart';

/// Unified `Live Gates` view: one Entry Gate and one Exit Gate for all
/// vehicle types, surfacing only essential driver, verification, and bay state.
class LiveGateMonitoringScreen extends ConsumerWidget {
  const LiveGateMonitoringScreen({super.key});

  static const _entryLanes = ['lane-car-in', 'lane-moto-in'];
  static const _exitLanes = ['lane-car-out', 'lane-moto-out'];

  static bool _isExitLane(String laneId) => _exitLanes.contains(laneId);

  static AttemptDto? _resolveGateAttempt(
    Map<String, AttemptDto> lanes,
    String focusedLaneId, {
    required bool isExit,
  }) {
    final group = isExit ? _exitLanes : _entryLanes;
    if (group.contains(focusedLaneId) && lanes[focusedLaneId] != null) {
      return lanes[focusedLaneId];
    }
    final first = lanes[group[0]];
    final second = lanes[group[1]];
    if (first != null && second != null) {
      return second.startedAtUtc.isAfter(first.startedAtUtc) ? second : first;
    }
    return first ?? second;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(appConfigProvider).isReal) {
      return const LiveOperations(
        title: 'Live gates',
        sections: [OperationsFeed.events],
      );
    }

    final sysState = ref.watch(sentryScenarioProvider);
    final selectedLaneId = ref.watch(focusedLaneProvider);
    final isExitSelected = _isExitLane(selectedLaneId);

    final entryAttempt = _resolveGateAttempt(
      sysState.activeLaneAttempts,
      selectedLaneId,
      isExit: false,
    );
    final exitAttempt = _resolveGateAttempt(
      sysState.activeLaneAttempts,
      selectedLaneId,
      isExit: true,
    );
    final activeAttempt = isExitSelected ? exitAttempt : entryAttempt;
    final participant =
        SentryFixtures.findParticipantByCode(activeAttempt?.userCode);

    return ScreenScaffold(
      children: [
        PageIntro(
          title: 'Live gates',
          subtitle:
              'Confirm authorized vehicles as they cross Entry Gate or Exit Gate.',
          actions: [
            if (ref.watch(appConfigProvider).isMock)
              OutlinedButton.icon(
                onPressed: () => showDemoControlsSheet(context),
                icon: const Icon(Icons.science_outlined, size: 17),
                label: const Text('Simulate encounter'),
              ),
          ],
        ),
        const SizedBox(height: 20),

        // 2 unified gates: Entry Gate & Exit Gate (cars + motorcycles together)
        LayoutBuilder(
          builder: (context, constraints) {
            final entryTile = _GateSelectorCard(
              key: const Key('lane_tab_lane-car-in'),
              title: 'Entry Gate',
              subtitle: 'Campus entrance',
              icon: Icons.login_rounded,
              selected: !isExitSelected,
              attempt: entryAttempt,
              onTap: () {
                ref.read(focusedLaneProvider.notifier).state =
                    entryAttempt?.laneId ?? 'lane-car-in';
              },
            );
            final exitTile = _GateSelectorCard(
              key: const Key('lane_tab_lane-car-out'),
              title: 'Exit Gate',
              subtitle: 'Campus exit',
              icon: Icons.logout_rounded,
              selected: isExitSelected,
              attempt: exitAttempt,
              onTap: () {
                ref.read(focusedLaneProvider.notifier).state =
                    exitAttempt?.laneId ?? 'lane-car-out';
              },
            );

            if (constraints.maxWidth < 640) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  entryTile,
                  const SizedBox(height: 12),
                  exitTile,
                ],
              );
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: entryTile),
                const SizedBox(width: 14),
                Expanded(child: exitTile),
              ],
            );
          },
        ),

        const SizedBox(height: 18),

        SmoothSwitcher(
          switchKey:
              '${isExitSelected ? 'exit' : 'entry'}-${activeAttempt?.correlationId ?? 'idle'}-${activeAttempt?.attemptVersion ?? 0}-${activeAttempt?.state ?? ''}',
          child: activeAttempt == null
              ? SentryCard(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 24, vertical: 34),
                  child: Column(
                    children: [
                      const SentryInteractiveLogo(size: 46),
                      const SizedBox(height: 14),
                      Text(
                        '${isExitSelected ? 'Exit Gate' : 'Entry Gate'} is clear',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Approaching vehicles will appear here automatically.',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                )
              : _UnifiedGatePanel(
                  attempt: activeAttempt,
                  ownerName: participant?.displayName(sysState.rosterMode) ??
                      'Unregistered visitor',
                  userCode: participant?.userCode,
                  onConfirmPassage: () =>
                      _openConfirmPassageDialog(context, ref, activeAttempt),
                  onCancelHold: () {
                    ref
                        .read(sentryScenarioProvider.notifier)
                        .cancelAttemptBeforePassageAsync(activeAttempt.laneId);
                  },
                  onOpenReview: () {
                    ref.read(monitoringSubTabProvider.notifier).state = 1;
                    ref.read(selectedDesktopTabProvider.notifier).state =
                        DesktopNavTab.monitoring;
                  },
                ),
        ),
      ],
    );
  }

  void _openConfirmPassageDialog(
    BuildContext context,
    WidgetRef ref,
    AttemptDto attempt,
  ) {
    final p = SentryPalette.of(context);
    final isEntry = attempt.direction == 'entry';
    final vehicleLabel =
        attempt.vehicleType == 'motorcycle' ? 'motorcycle' : 'car';
    final defaultNote = isEntry
        ? 'Witnessed $vehicleLabel (${attempt.plateText ?? attempt.rfidUid ?? 'vehicle'}) crossing Entry Gate.'
        : 'Witnessed $vehicleLabel (${attempt.plateText ?? attempt.rfidUid ?? 'vehicle'}) crossing Exit Gate.';
    final notesCtrl = TextEditingController(text: defaultNote);
    String? validationError;
    bool isSubmitting = false;

    showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            return AlertDialog(
              title: Text(
                isEntry ? 'Confirm vehicle entry' : 'Confirm vehicle exit',
              ),
              content: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: 540,
                  maxHeight: MediaQuery.sizeOf(context).height * 0.85,
                ),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        isEntry
                            ? 'Confirms the vehicle crossed Entry Gate and assigns bay ${attempt.spaceCode ?? 'reserved bay'}.'
                            : 'Closes this campus visit and reopens bay ${attempt.spaceCode ?? ''}.',
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                      const SizedBox(height: 16),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          ActionChip(
                            label: const Text('Witnessed crossing at gate'),
                            onPressed: () {
                              setModalState(() {
                                notesCtrl.text =
                                    'Witnessed vehicle crossing ${isEntry ? 'Entry Gate' : 'Exit Gate'}.';
                                validationError = null;
                              });
                            },
                          ),
                          ActionChip(
                            label: const Text('Manual gate confirmation'),
                            onPressed: () {
                              setModalState(() {
                                notesCtrl.text =
                                    'Guard visually verified vehicle crossing the gate lane.';
                                validationError = null;
                              });
                            },
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      TextField(
                        key: const Key('passage_attestation_notes_field'),
                        controller: notesCtrl,
                        maxLines: 3,
                        decoration: InputDecoration(
                          labelText: 'Guard note (10–500 characters)',
                          errorText: validationError,
                          fillColor: p.subtle,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              actions: [
                OutlinedButton(
                  onPressed: isSubmitting
                      ? null
                      : () => Navigator.of(dialogContext).pop(),
                  child: const Text('Cancel'),
                ),
                FilledButton.icon(
                  key: const Key('submit_passage_attestation_button'),
                  onPressed: isSubmitting
                      ? null
                      : () async {
                          setModalState(() {
                            isSubmitting = true;
                            validationError = null;
                          });
                          final actor =
                              ref.read(authControllerProvider).profile ??
                                  SentryFixtures.guardOperator;
                          final result = await ref
                              .read(sentryScenarioProvider.notifier)
                              .confirmVehicleCrossedGateAsync(
                                laneId: attempt.laneId,
                                notes: notesCtrl.text,
                                actor: actor,
                              );
                          if (!dialogContext.mounted) {
                            return;
                          }
                          if (!result.ok) {
                            setModalState(() {
                              isSubmitting = false;
                              validationError = result.error?.message;
                            });
                            return;
                          }
                          Navigator.of(dialogContext).pop();
                        },
                  icon: const Icon(Icons.check_rounded, size: 18),
                  label: Text(
                    isSubmitting
                        ? 'Confirming…'
                        : (isEntry ? 'Confirm entry' : 'Confirm exit'),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }
}

class _GateSelectorCard extends StatelessWidget {
  final String title;
  final String subtitle;
  final IconData icon;
  final bool selected;
  final AttemptDto? attempt;
  final VoidCallback onTap;

  const _GateSelectorCard({
    super.key,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.selected,
    required this.attempt,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final p = SentryPalette.of(context);
    final current = attempt;
    final vehicleKind = current == null
        ? null
        : (current.vehicleType == 'motorcycle' ? 'Motorcycle' : 'Car');

    return SentryCard(
      selected: selected,
      padding: const EdgeInsets.all(18),
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: selected ? p.crimsonTint : p.subtle,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: selected
                        ? p.crimson.withValues(alpha: 0.35)
                        : p.line,
                  ),
                ),
                child: Icon(
                  icon,
                  size: 18,
                  color: selected ? p.crimson : p.slate,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: p.text,
                      ),
                    ),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: p.muted,
                      ),
                    ),
                  ],
                ),
              ),
              if (vehicleKind != null) ...[
                const SizedBox(width: 8),
                StatusPill(
                  label: vehicleKind,
                  tone: PillTone.neutral,
                ),
              ],
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: Text(
                  current?.plateText ?? current?.rfidUid ?? 'Gate clear',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: SentryTheme.mono(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: current != null ? p.text : p.muted,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              StatusPill.fromDecisionOutcome(
                current?.latestDecision?.outcome ?? 'idle',
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _UnifiedGatePanel extends StatelessWidget {
  final AttemptDto attempt;
  final String ownerName;
  final String? userCode;
  final VoidCallback onConfirmPassage;
  final VoidCallback onCancelHold;
  final VoidCallback onOpenReview;

  const _UnifiedGatePanel({
    required this.attempt,
    required this.ownerName,
    this.userCode,
    required this.onConfirmPassage,
    required this.onCancelHold,
    required this.onOpenReview,
  });

  String _plainHeadline() {
    final isEntry = attempt.direction == 'entry';
    final reasonCode = attempt.latestDecision?.reasonCode ?? '';
    if (attempt.passageConfirmed || attempt.state == 'completed') {
      return isEntry ? 'Entry confirmed' : 'Exit confirmed';
    }
    if (attempt.canConfirmPassage()) {
      return isEntry
          ? 'Verified — ready to enter'
          : 'Verified — ready to exit';
    }
    if (attempt.state == 'guard_review_required') {
      return switch (reasonCode) {
        'IDENTITY_UNCERTAIN' => 'Face check unclear — inspect driver ID',
        'UNMATCHED_PLATE' => 'Plate unreadable — inspect vehicle',
        'IDENTITY_MISMATCH' => 'Driver does not match registered owner',
        'UNKNOWN_CREDENTIAL' => 'Unregistered vehicle at gate',
        'GUEST_PLATE_MISMATCH' => 'Guest plate mismatch — verify pass',
        'LOT_B5_OVERFLOW_EXIT' => 'Vehicle leaving Lot B5 overflow',
        'OCCUPANCY_CONFLICT' => 'Parking bay conflict — check assignment',
        _ => 'Needs guard check',
      };
    }
    if (attempt.state == 'authorization_denied') {
      return switch (reasonCode) {
        'IDENTITY_MISMATCH' => 'Access denied — driver mismatch',
        'CREDENTIAL_REVOKED' => 'Access denied — credential deactivated',
        'DUPLICATE_ACTIVE_VISIT' => 'Access denied — vehicle already inside',
        'UNKNOWN_CREDENTIAL' => 'Access denied — unregistered vehicle',
        _ => 'Access denied',
      };
    }
    if (attempt.state == 'expired') {
      return 'Hold expired — re-scan vehicle';
    }
    if (attempt.state == 'cancelled') {
      return 'Hold cancelled before crossing';
    }
    return 'Checking vehicle at gate…';
  }

  String _plainSubtitle() {
    final isEntry = attempt.direction == 'entry';
    final reasonCode = attempt.latestDecision?.reasonCode ?? '';
    if (attempt.passageConfirmed || attempt.state == 'completed') {
      return isEntry
          ? 'Visit recorded${attempt.spaceCode != null ? ' in bay ${attempt.spaceCode}' : ''}.'
          : 'Visit closed${attempt.spaceCode != null ? ' and bay ${attempt.spaceCode} reopened' : ''}.';
    }
    if (attempt.canConfirmPassage()) {
      return isEntry
          ? 'Bay ${attempt.spaceCode ?? 'assigned'} is held for 30 seconds until the vehicle crosses.'
          : 'Confirm once the vehicle clears the exit lane.';
    }
    if (attempt.state == 'guard_review_required') {
      return switch (reasonCode) {
        'IDENTITY_UNCERTAIN' =>
          'Compare the driver’s university ID in Review Cases before letting them through.',
        'UNMATCHED_PLATE' =>
          'Open Review Cases to verify the plate and complete entry manually.',
        'GUEST_PLATE_MISMATCH' =>
          'Check the guest pass details in Review Cases before confirming.',
        _ => 'Open Review Cases to inspect this vehicle and record a decision.',
      };
    }
    if (attempt.state == 'authorization_denied') {
      return switch (reasonCode) {
        'IDENTITY_MISMATCH' =>
          'Registered vehicle detected, but the driver did not match the owner profile.',
        'CREDENTIAL_REVOKED' =>
          'This plate or RFID tag is inactive and cannot enter campus.',
        'DUPLICATE_ACTIVE_VISIT' =>
          'Another vehicle for this owner currently has an open campus visit.',
        'UNKNOWN_CREDENTIAL' =>
          'No active vehicle record was found for this plate or RFID tag.',
        _ => 'Entry is blocked for this gate attempt.',
      };
    }
    if (attempt.state == 'expired') {
      return 'The 30-second hold ended without a crossing, so the bay was released.';
    }
    return 'Waiting for gate verification to finish.';
  }

  (String label, PillTone tone) _identitySummary() {
    if (attempt.direction == 'exit' ||
        attempt.faceRecognitionStatus == 'not_required') {
      return ('Not needed on exit', PillTone.info);
    }
    return switch (attempt.faceRecognitionStatus) {
      'matched' => ('Verified', PillTone.ok),
      'uncertain' || 'no_face' || 'multiple_faces' => (
        'Needs ID check',
        PillTone.warn,
      ),
      'pending' => ('Checking', PillTone.neutral),
      _ => ('Mismatch', PillTone.err),
    };
  }

  @override
  Widget build(BuildContext context) {
    final p = SentryPalette.of(context);
    final canConfirm = attempt.canConfirmPassage();
    final needsReview = attempt.state == 'guard_review_required';
    final isEntry = attempt.direction == 'entry';
    final (identityLabel, identityTone) = _identitySummary();
    final driverText =
        userCode != null ? '$ownerName ($userCode)' : ownerName;
    final bayText = attempt.spaceCode != null
        ? 'Lot ${attempt.lotCode ?? '—'} · Bay ${attempt.spaceCode}'
        : 'No bay assigned';

    return SentryCard(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              final badges = Wrap(
                spacing: 10,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  PlateBadge(
                    plateText: attempt.plateText,
                    rfidUid: attempt.rfidUid,
                  ),
                  StatusPill(
                    label: attempt.vehicleType == 'motorcycle'
                        ? 'Motorcycle'
                        : 'Car',
                    tone: PillTone.neutral,
                  ),
                  StatusPill.fromAttemptState(attempt.state),
                ],
              );

              final ctaButtons = Wrap(
                alignment: WrapAlignment.end,
                spacing: 10,
                runSpacing: 10,
                children: [
                  if (attempt.canCancelBeforePassage)
                    OutlinedButton.icon(
                      key: const Key('cancel_attempt_button'),
                      onPressed: onCancelHold,
                      icon: const Icon(Icons.close_rounded, size: 17),
                      label: const Text('Cancel hold'),
                    ),
                  if (canConfirm)
                    FilledButton.icon(
                      key: const Key('confirm_vehicle_crossed_button'),
                      onPressed: onConfirmPassage,
                      icon: const Icon(Icons.check_circle_rounded, size: 18),
                      label: Text(
                        isEntry ? 'Confirm entry' : 'Confirm exit',
                      ),
                    ),
                  if (needsReview)
                    FilledButton.icon(
                      onPressed: onOpenReview,
                      icon: const Icon(Icons.fact_check_outlined, size: 18),
                      label: const Text('Open review case'),
                    ),
                ],
              );

              if (constraints.maxWidth < 760) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    badges,
                    if (attempt.canCancelBeforePassage ||
                        canConfirm ||
                        needsReview) ...[
                      const SizedBox(height: 14),
                      Align(
                        alignment: Alignment.centerRight,
                        child: ctaButtons,
                      ),
                    ],
                  ],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(child: badges),
                  const SizedBox(width: 16),
                  ctaButtons,
                ],
              );
            },
          ),
          const SizedBox(height: 18),
          Text(
            _plainHeadline(),
            style: SentryTheme.display(
              fontSize: 20,
              fontWeight: FontWeight.w700,
              color: p.text,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            _plainSubtitle(),
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: p.slate,
                ),
          ),
          Divider(color: p.line, height: 32),

          // Essential summary strip: Driver, Identity check, Assigned bay
          LayoutBuilder(
            builder: (context, constraints) {
              final driverCol = _SummaryCell(
                label: 'Driver',
                value: driverText,
              );
              final identityCol = _SummaryCell(
                label: 'Driver check',
                value: identityLabel,
                valueKey: const Key('gate_identity_check_status'),
                pillTone: identityTone,
              );
              final bayCol = _SummaryCell(
                label: 'Assigned bay',
                value: bayText,
              );

              if (constraints.maxWidth < 680) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    driverCol,
                    const SizedBox(height: 12),
                    identityCol,
                    const SizedBox(height: 12),
                    bayCol,
                  ],
                );
              }
              return IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: driverCol),
                    VerticalDivider(color: p.line, width: 28),
                    Expanded(child: identityCol),
                    VerticalDivider(color: p.line, width: 28),
                    Expanded(child: bayCol),
                  ],
                ),
              );
            },
          ),

          const SizedBox(height: 22),
          _CalmProgressSteps(stageNumber: attempt.currentStageNumber),
        ],
      ),
    );
  }
}

class _SummaryCell extends StatelessWidget {
  final String label;
  final String value;
  final Key? valueKey;
  final PillTone? pillTone;

  const _SummaryCell({
    required this.label,
    required this.value,
    this.valueKey,
    this.pillTone,
  });

  @override
  Widget build(BuildContext context) {
    final p = SentryPalette.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: p.muted,
          ),
        ),
        const SizedBox(height: 6),
        if (pillTone != null)
          StatusPill(
            key: valueKey,
            label: value,
            tone: pillTone!,
          )
        else
          Text(
            value,
            key: valueKey,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: p.text,
            ),
          ),
      ],
    );
  }
}

class _CalmProgressSteps extends StatelessWidget {
  final int stageNumber;
  const _CalmProgressSteps({required this.stageNumber});

  static const _labels = [
    '1. Detected',
    '2. Verified',
    '3. Bay held',
    '4. Crossed',
  ];

  int get _mappedStep {
    if (stageNumber >= 6) return 4;
    if (stageNumber >= 3) return 3;
    if (stageNumber >= 2) return 2;
    return 1;
  }

  @override
  Widget build(BuildContext context) {
    final p = SentryPalette.of(context);
    final active = _mappedStep;
    return Row(
      children: List.generate(_labels.length, (index) {
        final step = index + 1;
        final reached = active >= step;
        final color =
            reached ? (active == 4 ? p.ok : SentryColors.crimson) : p.line;
        return Expanded(
          child: Padding(
            padding:
                EdgeInsets.only(right: index < _labels.length - 1 ? 10 : 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AnimatedContainer(
                  duration: SentryMotion.of(context, SentryMotion.medium),
                  height: 5,
                  decoration: BoxDecoration(
                    color: color,
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  _labels[index],
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: reached ? FontWeight.w700 : FontWeight.w500,
                    color: reached ? p.text : p.muted,
                  ),
                ),
              ],
            ),
          ),
        );
      }),
    );
  }
}
