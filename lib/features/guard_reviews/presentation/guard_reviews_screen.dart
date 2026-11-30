import '../../../core/widgets/ui/record_inspector.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../app/providers.dart';
import '../../../core/motion/motion.dart';
import '../../../core/theme/sentry_colors.dart';
import '../../../core/theme/sentry_theme.dart';
import '../../../core/widgets/plate_badge.dart';
import '../../../core/widgets/ui/sentry_ui.dart';
import '../../../shared/fixtures/synthetic_fixtures.dart';
import '../../../shared/models/review_models.dart';

/// View 4: `Reviews` — calm master-detail queue for uncertain gate cases.
///
/// Progressive disclosure:
/// - Left: clean case cards with plate badge, plain reason, and status pill.
/// - Right: focused decision workspace. Raw correlation/decision/evidence UUIDs
///   open in a right-hand details sheet when needed.
class GuardReviewsScreen extends ConsumerStatefulWidget {
  const GuardReviewsScreen({super.key});

  @override
  ConsumerState<GuardReviewsScreen> createState() => _GuardReviewsScreenState();
}

class _GuardReviewsScreenState extends ConsumerState<GuardReviewsScreen> {
  String? _selectedCaseId;
  int _filterIndex = 0; // 0 = all, 1 = pending, 2 = resolved
  final _reasonCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    if (ref.read(appConfigProvider).isMock) {
      _reasonCtrl.text =
          'Verified student ID card and physical vehicle credentials at Gate 1 booth.';
    }
  }

  int? _capturedExpectedVersion;
  String? _submissionFeedback;
  bool _submissionIsError = false;
  bool _isSubmittingReview = false;

  @override
  void dispose() {
    _reasonCtrl.dispose();
    super.dispose();
  }

  void _selectCase(GuardReviewQueueItem item) {
    setState(() {
      if (_selectedCaseId != item.reviewCaseId &&
          ref.read(appConfigProvider).isReal) {
        _reasonCtrl.clear();
      }
      _selectedCaseId = item.reviewCaseId;
      _capturedExpectedVersion = item.currentAttemptVersion;
      _submissionFeedback = null;
      _submissionIsError = false;
    });
  }

  Future<void> _submitReviewAction(
    GuardReviewQueueItem item,
    String action,
  ) async {
    if (_isSubmittingReview) return;
    setState(() {
      _isSubmittingReview = true;
      _submissionFeedback = null;
      _submissionIsError = false;
    });

    final actor = ref.read(authControllerProvider).profile ??
        SentryFixtures.guardOperator;
    final expectedVer = _capturedExpectedVersion ?? item.currentAttemptVersion;

    final result =
        await ref.read(sentryScenarioProvider.notifier).submitGuardReviewAsync(
              item: item,
              action: action,
              reason: _reasonCtrl.text,
              expectedAttemptVersion: expectedVer,
              actor: actor,
            );

    if (!mounted) return;
    setState(() {
      _isSubmittingReview = false;
      if (result.ok) {
        _submissionIsError = false;
        _submissionFeedback =
            'Recorded "$action" for ${item.reviewCaseId} (v$expectedVer -> v${result.data!.currentAttemptVersion}).';
        _capturedExpectedVersion = result.data!.currentAttemptVersion;
      } else {
        _submissionIsError = true;
        _submissionFeedback = '${result.error!.code}: ${result.error!.message}';
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = SentryPalette.of(context);
    final sysState = ref.watch(sentryScenarioProvider);
    final role = ref.watch(authControllerProvider).role;
    final isGuard = role.isGuard;

    final filteredQueue = sysState.reviewQueue.where((item) {
      if (_filterIndex == 1) return !item.isResolved;
      if (_filterIndex == 2) return item.isResolved;
      return true;
    }).toList();

    final selectedItem = filteredQueue
            .where((r) => r.reviewCaseId == _selectedCaseId)
            .firstOrNull ??
        filteredQueue.firstOrNull ??
        sysState.reviewQueue.firstOrNull;
    if (selectedItem != null) {
      _capturedExpectedVersion ??= selectedItem.currentAttemptVersion;
    }
    final canApprove = isGuard &&
        selectedItem != null &&
        selectedItem.canApprove() &&
        !_isSubmittingReview;

    return ScreenScaffold(
      children: [
        PageIntro(
          title: isGuard ? 'Review Queue' : 'Guard reviews',
          subtitle:
              'Select a case to inspect its evidence and decision history.',
          actions: [
            if (isGuard && ref.watch(appConfigProvider).isReal)
              OutlinedButton.icon(
                  icon: const Icon(Icons.assignment_ind_outlined),
                  label: const Text('Case assignments'),
                  onPressed: () {
                    final repo = ref.read(guardOpsRepositoryProvider);
                    showRecordInspector(context,
                        title: 'Case assignments',
                        load: repo.listCases,
                        content: (ctx, data) => recordList(data.cases.map((c) {
                              final type = c['case_type']?.toString(),
                                  id = c['case_id']?.toString();
                              final status =
                                  c['status']?.toString() ?? 'Unknown';
                              final claim =
                                  status == 'open' || status == 'pending';
                              return SentryRowTile(
                                  title: (c['plate_text'] ??
                                          c['plate_number'] ??
                                          c['reason'] ??
                                          type ??
                                          'Review case')
                                      .toString(),
                                  subtitle: status,
                                  actions: [
                                    if (type != null &&
                                        id != null &&
                                        (claim || status == 'claimed'))
                                      TextButton(
                                          child:
                                              Text(claim ? 'Claim' : 'Release'),
                                          onPressed: () async {
                                            Navigator.pop(ctx);
                                            final result = claim
                                                ? await repo.claimCase(
                                                    caseType: type, caseId: id)
                                                : await repo.releaseCase(
                                                    caseType: type, caseId: id);
                                            if (context.mounted) {
                                              showSentryToast(
                                                  context,
                                                  result.ok
                                                      ? (claim
                                                          ? 'Case claimed'
                                                          : 'Case released')
                                                      : (result
                                                              .error?.message ??
                                                          'Unable to update assignment'),
                                                  tone: result.ok
                                                      ? PillTone.ok
                                                      : PillTone.err);
                                            }
                                          }),
                                  ]);
                            }), empty: 'No case assignments.'));
                  }),
            if (!isGuard)
              const StatusPill(
                key: Key('resolved_by_guards_badge'),
                label: 'Resolved by Guards',
                icon: Icons.shield_outlined,
                tone: PillTone.neutral,
              ),
            SegmentTabs(
              labels: [
                'All (${sysState.reviewQueue.length})',
                'Pending (${sysState.reviewQueue.where((r) => !r.isResolved).length})',
                'Resolved (${sysState.reviewQueue.where((r) => r.isResolved).length})',
              ],
              selected: _filterIndex,
              onChanged: (i) => setState(() => _filterIndex = i),
            ),
          ],
        ),
        const SizedBox(height: 24),
        LayoutBuilder(
          builder: (context, constraints) {
            final queueColumn = Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (filteredQueue.isEmpty)
                  SentryCard(
                    child: EmptyState(
                      icon: Icons.check_circle_outline_rounded,
                      title: sysState.reviewQueue.isEmpty
                          ? 'No pending guard reviews'
                          : (_filterIndex == 2
                              ? 'No resolved cases'
                              : 'No cases in this view'),
                      message: sysState.reviewQueue.isEmpty
                          ? 'Gate encounters requiring manual guard verification will appear here automatically.'
                          : 'All matching review cases have been handled.',
                    ),
                  )
                else
                  for (var i = 0; i < filteredQueue.length; i++) ...[
                    if (i > 0) const SizedBox(height: 12),
                    Reveal(
                      index: i + 1,
                      child: _ReviewCaseCard(
                        item: filteredQueue[i],
                        selected: selectedItem != null &&
                            filteredQueue[i].reviewCaseId ==
                                selectedItem.reviewCaseId,
                        onTap: () => _selectCase(filteredQueue[i]),
                      ),
                    ),
                  ],
              ],
            );

            final inspectorCard = selectedItem == null
                ? const SentryCard(
                    child: EmptyState(
                      icon: Icons.fact_check_outlined,
                      title: 'No review case selected',
                      message:
                          'Uncertain gate encounters will appear here for guard verification.',
                    ),
                  )
                : SmoothSwitcher(
                    switchKey:
                        '${selectedItem.reviewCaseId}-${selectedItem.currentAttemptVersion}-${selectedItem.isResolved}-$isGuard',
                    child: _buildInspectorCard(
                      context,
                      p,
                      selectedItem,
                      canApprove,
                      isGuard: isGuard,
                    ),
                  );

            if (constraints.maxWidth < 960) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  queueColumn,
                  const SizedBox(height: 20),
                  inspectorCard,
                ],
              );
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(flex: 5, child: queueColumn),
                const SizedBox(width: 22),
                Expanded(flex: 7, child: inspectorCard),
              ],
            );
          },
        ),
      ],
    );
  }

  Widget _buildInspectorCard(
    BuildContext context,
    SentryPalette p,
    GuardReviewQueueItem selectedItem,
    bool canApprove, {
    required bool isGuard,
  }) {
    final participant =
        SentryFixtures.findParticipantByCode(selectedItem.userCode);
    final rosterMode =
        ref.watch(sentryScenarioProvider.select((s) => s.rosterMode));

    return SentryCard(
      padding: const EdgeInsets.all(28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              final isNarrow = constraints.maxWidth < 640;
              final buttons = Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (ref.watch(appConfigProvider).isMock)
                    OutlinedButton.icon(
                      key: const Key('simulate_stale_version_button'),
                      onPressed: () {
                        ref
                            .read(sentryScenarioProvider.notifier)
                            .simulateConcurrentVersionBump(
                              selectedItem.reviewCaseId,
                            );
                      },
                      icon: const Icon(Icons.sync_problem_outlined, size: 17),
                      label: const Text('Test version conflict'),
                    ),
                  IconButton(
                    tooltip: 'Inspect raw IDs and evidence envelope',
                    onPressed: () =>
                        _showCaseTechnicalSheet(context, selectedItem),
                    icon: const Icon(Icons.info_outline_rounded),
                  ),
                ],
              );

              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      PlateBadge(
                        plateText: selectedItem.plateText,
                        rfidUid: selectedItem.rfidUid,
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _humanReasonTitle(selectedItem.reasonCode),
                              style: SentryTheme.display(
                                fontSize: 20,
                                fontWeight: FontWeight.w800,
                                color: p.text,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              _laneLabel(selectedItem.laneId),
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                      if (!isNarrow) ...[
                        const SizedBox(width: 12),
                        buttons,
                      ],
                    ],
                  ),
                  if (isNarrow) ...[
                    const SizedBox(height: 12),
                    buttons,
                  ],
                ],
              );
            },
          ),

          const SizedBox(height: 16),
          Text(
            selectedItem.reasonMessage,
            style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                  color: p.slate,
                ),
          ),
          const SizedBox(height: 20),

          if (selectedItem.isHardSecurityDenial ||
              selectedItem.isAttemptExpired()) ...[
            Container(
              key: const Key('hard_denial_security_callout'),
              child: Callout(
                tone: PillTone.err,
                icon: Icons.gpp_bad_outlined,
                title: 'Approval locked for security denials',
                message:
                    'Hard security denials (${selectedItem.reasonCode}) and expired holds cannot be overridden into an active visit. You may record a denial or escalate to an administrator.',
              ),
            ),
            const SizedBox(height: 20),
          ],

          // Concise 3-row summary (IDs hidden in Info sheet)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
            decoration: BoxDecoration(
              color: p.subtle,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Column(
              children: [
                KeyValueRow(
                  label: 'Driver',
                  value: participant != null
                      ? '${participant.displayName(rosterMode)} (${participant.userCode})'
                      : (selectedItem.userCode ?? 'Unregistered visitor'),
                ),
                KeyValueRow(
                  label: 'Vehicle',
                  value:
                      '${selectedItem.vehicleCode ?? 'Unregistered'} · ${selectedItem.vehicleType}',
                  mono: true,
                ),
                KeyValueRow(
                  label: 'Face match score',
                  value: selectedItem.faceSimilarityScore != null
                      ? '${selectedItem.faceSimilarityScore!.toStringAsFixed(2)} cosine similarity'
                      : 'Not applicable',
                  mono: true,
                ),
              ],
            ),
          ),

          const SizedBox(height: 20),

          Text(
            isGuard
                ? 'Guard note (10–500 characters)'
                : 'Guard note (read-only — resolved by Guards)',
            style: Theme.of(context).textTheme.labelLarge,
          ),
          const SizedBox(height: 8),
          TextField(
            key: const Key('guard_review_reason_field'),
            controller: _reasonCtrl,
            enabled: isGuard,
            readOnly: !isGuard,
            maxLines: 2,
            decoration: const InputDecoration(
              hintText: 'Describe how you verified the driver and vehicle…',
            ),
          ),

          const SizedBox(height: 16),

          if (_submissionFeedback != null) ...[
            Container(
              key: const Key('guard_review_feedback_banner'),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: _submissionIsError ? p.errTint : p.okTint,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: (_submissionIsError ? p.err : p.ok)
                      .withValues(alpha: 0.4),
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    _submissionIsError
                        ? Icons.error_outline_rounded
                        : Icons.check_circle_outline_rounded,
                    size: 19,
                    color: _submissionIsError ? p.errText : p.okText,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      _submissionFeedback!,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: _submissionIsError ? p.errText : p.okText,
                      ),
                    ),
                  ),
                  if (_submissionIsError &&
                      _submissionFeedback!.contains('STALE_VERSION'))
                    TextButton(
                      key: const Key('sync_latest_version_button'),
                      onPressed: () {
                        setState(() {
                          _capturedExpectedVersion =
                              selectedItem.currentAttemptVersion;
                          _submissionFeedback =
                              'Updated to v${selectedItem.currentAttemptVersion}. You can submit again now.';
                          _submissionIsError = false;
                        });
                      },
                      child: const Text('Sync & retry'),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 16),
          ],

          Wrap(
            spacing: 10,
            runSpacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              FilledButton.icon(
                key: const Key('guard_review_approve_button'),
                onPressed: isGuard && canApprove
                    ? () => _submitReviewAction(selectedItem, 'approve')
                    : null,
                icon: const Icon(Icons.check_rounded, size: 18),
                label: const Text('Approve & hold bay'),
              ),
              OutlinedButton.icon(
                key: const Key('guard_review_deny_button'),
                onPressed:
                    !isGuard || selectedItem.isResolved || _isSubmittingReview
                        ? null
                        : () => _submitReviewAction(selectedItem, 'deny'),
                icon: const Icon(Icons.block_outlined, size: 18),
                label: const Text('Deny entry'),
              ),
              OutlinedButton.icon(
                key: const Key('guard_review_escalate_button'),
                onPressed:
                    !isGuard || selectedItem.isResolved || _isSubmittingReview
                        ? null
                        : () => _submitReviewAction(selectedItem, 'escalate'),
                icon: const Icon(Icons.flag_outlined, size: 18),
                label: const Text('Escalate'),
              ),
              if (!isGuard)
                const StatusPill(
                  label: 'Read-only · Resolved by Guards',
                  icon: Icons.visibility_outlined,
                  tone: PillTone.neutral,
                ),
            ],
          ),

          if (isGuard &&
              selectedItem.isResolved &&
              selectedItem.resolvedAction == 'approve') ...[
            const SizedBox(height: 20),
            Callout(
              tone: PillTone.ok,
              icon: Icons.verified_rounded,
              title: 'Approved — bay held for 30 seconds',
              message:
                  'Confirm once the vehicle physically crosses the barrier to start its active visit.',
              action: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: p.ok,
                  foregroundColor: Colors.white,
                ),
                onPressed: () {
                  final actor = ref.read(authControllerProvider).profile ??
                      SentryFixtures.guardOperator;
                  ref
                      .read(sentryScenarioProvider.notifier)
                      .confirmVehicleCrossedGate(
                        laneId: selectedItem.laneId,
                        notes:
                            'Confirmed physical crossing after Guard Review approval (${selectedItem.reviewCaseId}).',
                        actor: actor,
                      );
                  ref.read(selectedDesktopTabProvider.notifier).state =
                      DesktopNavTab.guardMonitor;
                },
                icon: const Icon(Icons.check_circle_rounded, size: 18),
                label: const Text('Confirm crossed'),
              ),
            ),
          ],
        ],
      ),
    );
  }

  void _showCaseTechnicalSheet(
    BuildContext context,
    GuardReviewQueueItem item,
  ) {
    showDetailsSheet<void>(
      context,
      title: 'Case ${item.reviewCaseId}',
      subtitle: 'Raw contract identifiers and optimistic concurrency state.',
      builder: (ctx) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          KeyValueRow(
            label: 'Reason code',
            value: item.reasonCode,
            mono: true,
          ),
          KeyValueRow(
            label: 'Correlation ID',
            value: item.correlationId,
            mono: true,
          ),
          KeyValueRow(
            label: 'Decision ID',
            value: item.decisionId,
            mono: true,
          ),
          KeyValueRow(
            label: 'Expected version',
            value: 'v$_capturedExpectedVersion',
            mono: true,
          ),
          KeyValueRow(
            label: 'Server version',
            value: 'v${item.currentAttemptVersion}',
            mono: true,
          ),
          KeyValueRow(
            label: 'Evidence events',
            value: item.evidenceEventIds.join('\n'),
            mono: true,
          ),
          if (item.supersedingDecisionId != null)
            KeyValueRow(
              label: 'Superseding decision',
              value: item.supersedingDecisionId!,
              mono: true,
            ),
        ],
      ),
    );
  }

  static String _humanReasonTitle(String code) {
    switch (code) {
      case 'IDENTITY_UNCERTAIN':
        return 'Uncertain plate or face read';
      case 'UNMATCHED_PLATE':
        return 'Unmatched plate read';
      case 'LOT_B5_OVERFLOW_EXIT':
        return 'Car leaving Lot B5 (Overflow)';
      case 'GUEST_PLATE_MISMATCH':
        return 'Guest plate mismatch / shared plate';
      case 'OCCUPANCY_CONFLICT':
        return 'Bay occupancy conflict';
      case 'IDENTITY_MISMATCH':
        return 'Driver does not match vehicle owner';
      case 'UNKNOWN_CREDENTIAL':
        return 'Unregistered plate or tag';
      case 'CREDENTIAL_REVOKED':
        return 'Revoked vehicle credential';
      case 'DUPLICATE_ACTIVE_VISIT':
        return 'Owner already has a vehicle inside';
      default:
        return code.replaceAll('_', ' ');
    }
  }

  static String _laneLabel(String laneId) {
    switch (laneId) {
      case 'lane-car-in':
        return 'Car entry lane';
      case 'lane-car-out':
        return 'Car exit lane';
      case 'lane-moto-in':
        return 'Motorcycle entry lane';
      case 'lane-moto-out':
        return 'Motorcycle exit lane';
      default:
        return laneId;
    }
  }
}

class _ReviewCaseCard extends StatelessWidget {
  final GuardReviewQueueItem item;
  final bool selected;
  final VoidCallback onTap;

  const _ReviewCaseCard({
    required this.item,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return SentryCard(
      key: Key('review_case_${item.reviewCaseId}'),
      selected: selected,
      padding: const EdgeInsets.all(18),
      radius: 16,
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: double.infinity,
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 6,
              children: [
                PlateBadge(
                  plateText: item.plateText,
                  rfidUid: item.rfidUid,
                  isCompact: true,
                ),
                StatusPill(
                  label: item.isResolved
                      ? 'Resolved (${item.resolvedAction})'
                      : item.isHardSecurityDenial
                          ? 'Hard denial'
                          : 'Needs review',
                  tone: item.isResolved
                      ? PillTone.ok
                      : item.isHardSecurityDenial
                          ? PillTone.err
                          : PillTone.warn,
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Text(
            _GuardReviewsScreenState._humanReasonTitle(item.reasonCode),
            style: Theme.of(context).textTheme.titleMedium,
          ),
        ],
      ),
    );
  }
}
