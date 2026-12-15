import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../app/providers.dart';
import '../../../core/theme/sentry_colors.dart';
import '../../../core/theme/sentry_theme.dart';
import '../../../shared/models/contract_1_1_0_models.dart';
import '../../../core/widgets/ui/sentry_ui.dart';
import '../../face_registration/presentation/face_registration_screen.dart';

final demoFaceOverridesProvider =
    StateProvider<Map<String, AdminUserFaceSummaryDto>>((ref) => const {});

final _matches = FutureProvider.autoDispose
    .family<List<AdminUserDto>, String>((ref, q) async {
  if (!ref.watch(appConfigProvider).isReal) {
    final dir = ref.watch(sentryScenarioProvider).participantDirectory;
    final needle = q.trim().toLowerCase();
    return dir
        .where((u) =>
            needle.isEmpty ||
            u.fullName.toLowerCase().contains(needle) ||
            u.userCode.toLowerCase().contains(needle) ||
            u.email.toLowerCase().contains(needle))
        .map((u) => AdminUserDto(
              userId: u.userId,
              universityId: u.userCode,
              fullName: u.fullName,
              role: u.roleCode,
              email: u.email,
              displayCode: u.userCode,
              status: u.status,
            ))
        .toList();
  }
  final response = await ref
      .watch(adminUsersRepositoryProvider)
      .listUsers(q: q.trim().isEmpty ? null : q.trim(), limit: 50);
  if (!response.ok || response.data == null) {
    throw StateError('Account search unavailable');
  }
  return response.data!.users;
});
final _status = FutureProvider.autoDispose
    .family<AdminUserFaceSummaryDto, String>((ref, id) async {
  if (!ref.watch(appConfigProvider).isReal) {
    final overrides = ref.watch(demoFaceOverridesProvider);
    if (overrides.containsKey(id)) return overrides[id]!;
    final dir = ref.watch(sentryScenarioProvider).participantDirectory;
    final match = dir.where((u) => u.userId == id).firstOrNull;
    final role = match?.roleCode ?? 'student';
    return AdminUserFaceSummaryDto(
      userId: id,
      role: role,
      roleAllowed: role != 'guest',
      mode: 'demo',
      status: (match?.faceEnrolled ?? false) ? 'enrolled' : 'not_enrolled',
      inProgress: false,
      sinceUtc: (match?.faceEnrolled ?? false)
          ? DateTime.now().toUtc().subtract(const Duration(days: 14))
          : null,
    );
  }
  final response =
      await ref.watch(adminUsersRepositoryProvider).getUserFace(id);
  if (!response.ok || response.data == null) {
    throw StateError('Enrollment status unavailable');
  }
  return response.data!;
});

class LiveFaceEnrollment extends ConsumerStatefulWidget {
  final String? initialCode;
  const LiveFaceEnrollment({super.key, this.initialCode});
  @override
  ConsumerState<LiveFaceEnrollment> createState() => _LiveFaceEnrollmentState();
}

class _LiveFaceEnrollmentState extends ConsumerState<LiveFaceEnrollment> {
  late String query = widget.initialCode ?? '';
  AdminUserDto? user;

  @override
  Widget build(BuildContext context) {
    final p = SentryPalette.of(context);
    final trimmed = query.trim();
    final matches = ref.watch(_matches(trimmed));

    final directoryPane = SentryCard(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SectionHeader(
            title: 'Accounts',
            subtitle: 'Select an account holder to inspect or update consent.',
          ),
          const SizedBox(height: 14),
          TextFormField(
            initialValue: query,
            decoration: const InputDecoration(
              labelText: 'Find an account by name or university ID',
              prefixIcon: Icon(Icons.search_rounded, size: 19),
            ),
            onChanged: (v) => setState(() => query = v),
          ),
          const SizedBox(height: 14),
          matches.when(
            loading: () => const Padding(
              padding: EdgeInsets.symmetric(vertical: 16),
              child: LinearProgressIndicator(),
            ),
            error: (_, __) => Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                icon: const Icon(Icons.refresh_rounded, size: 17),
                label: const Text('Retry account search'),
                onPressed: () => ref.invalidate(_matches(trimmed)),
              ),
            ),
            data: (users) {
              if (users.isEmpty) {
                return const EmptyState(
                  icon: Icons.person_search_outlined,
                  title: 'No matching accounts',
                  message:
                      'Try a different university ID or clear your search filter.',
                );
              }
              return SizedBox(
                height: 380,
                child: Material(
                  type: MaterialType.transparency,
                  child: ListView.separated(
                    itemCount: users.length,
                    separatorBuilder: (_, __) =>
                        Divider(color: p.line, height: 1),
                    itemBuilder: (ctx, i) {
                      final candidate = users[i];
                      final selected = user?.userId == candidate.userId;
                      return InkWell(
                        onTap: () => setState(() => user = candidate),
                        borderRadius: BorderRadius.circular(8),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: selected
                                ? p.crimsonTint.withValues(alpha: 0.55)
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(8),
                            border: Border(
                              left: BorderSide(
                                color: selected
                                    ? p.crimson
                                    : Colors.transparent,
                                width: 3,
                              ),
                            ),
                          ),
                          child: Row(
                            children: [
                              MonogramAvatar(
                                name: candidate.fullName,
                                size: 32,
                                highlight: selected,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      candidate.fullName,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w700,
                                        color: p.text,
                                      ),
                                    ),
                                    Text(
                                      '${candidate.universityId} · ${candidate.role}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: SentryTheme.mono(
                                        fontSize: 11.5,
                                        color: p.muted,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Icon(
                                Icons.chevron_right_rounded,
                                size: 17,
                                color: selected ? p.crimson : p.muted,
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );

    final dossierPane = user == null
        ? const SentryCard(
            child: EmptyState(
              icon: Icons.face_retouching_natural_outlined,
              title: 'Select an account',
              message:
                  'Choose an account from the list to inspect enrollment status and record biometric consent.',
            ),
          )
        : _EnrollmentRecord(key: ValueKey(user!.userId), user: user!);

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 880) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              directoryPane,
              const SizedBox(height: 18),
              dossierPane,
            ],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(width: 340, child: directoryPane),
            const SizedBox(width: 18),
            Expanded(child: dossierPane),
          ],
        );
      },
    );
  }
}

class _EnrollmentRecord extends ConsumerStatefulWidget {
  final AdminUserDto user;
  const _EnrollmentRecord({super.key, required this.user});
  @override
  ConsumerState<_EnrollmentRecord> createState() => _EnrollmentRecordState();
}

class _EnrollmentRecordState extends ConsumerState<_EnrollmentRecord> {
  bool consent = false, busy = false;
  String? enrollment, feedback;
  ({String enrollmentId, String? consentReference})? startedEnrollment;
  bool feedbackIsError = false;
  final template = TextEditingController(),
      version = TextEditingController(),
      reason = TextEditingController();
  @override
  void dispose() {
    template.dispose();
    version.dispose();
    reason.dispose();
    super.dispose();
  }

  Future<void> _save(String action) async {
    if (busy) {
      return;
    }
    final id = widget.user.userId;
    final repo = ref.read(adminUsersRepositoryProvider);
    setState(() {
      busy = true;
      feedback = null;
      feedbackIsError = false;
    });
    try {
      final isReal = ref.read(appConfigProvider).isReal;
      if (!isReal) {
        final current = ref.read(demoFaceOverridesProvider);
        switch (action) {
          case 'Start':
          case 'Re-enroll':
            if (!consent) return;
            final demoId = 'demo-enr-$id';
            final demoConsent = 'demo-consent-$id';
            enrollment = demoId;
            startedEnrollment = (
              enrollmentId: demoId,
              consentReference: demoConsent,
            );
            break;
          case 'Cancel':
            enrollment = null;
            startedEnrollment = null;
            break;
          case 'Complete':
            final prev = current[id];
            ref.read(demoFaceOverridesProvider.notifier).state = {
              ...current,
              id: AdminUserFaceSummaryDto(
                userId: id,
                role: widget.user.role,
                roleAllowed: true,
                mode: 'demo',
                status: 'enrolled',
                inProgress: false,
                sinceUtc: DateTime.now().toUtc(),
                history: [
                  {
                    'action': 'enrolled',
                    'template_id': template.text.trim(),
                    'template_version': version.text.trim(),
                  },
                  ...?prev?.history,
                ],
              ),
            };
            enrollment = null;
            startedEnrollment = null;
            break;
          case 'Withdraw':
            final prev = current[id];
            ref.read(demoFaceOverridesProvider.notifier).state = {
              ...current,
              id: AdminUserFaceSummaryDto(
                userId: id,
                role: widget.user.role,
                roleAllowed: true,
                mode: 'demo',
                status: 'withdrawn',
                inProgress: false,
                sinceUtc: DateTime.now().toUtc(),
                history: [
                  {
                    'action': 'withdrawn',
                    'reason_code': reason.text.trim(),
                  },
                  ...?prev?.history,
                ],
              ),
            };
            enrollment = null;
            startedEnrollment = null;
            break;
        }
        if (mounted) {
          ref.invalidate(_status(id));
          feedback = 'Enrollment updated (Demo)';
          feedbackIsError = false;
        }
        return;
      }

      switch (action) {
        case 'Start':
        case 'Re-enroll':
          if (!consent) {
            return;
          }
          const request = AdminFaceStartRequest();
          final res = action == 'Start'
              ? await repo.startUserFaceEnrollment(userId: id, request: request)
              : await repo.reEnrollUserFace(userId: id, request: request);
          if (!res.ok || res.data == null) {
            throw StateError(
                res.error?.message ?? 'Unable to start enrollment');
          }
          enrollment = res.data!.enrollmentId;
          startedEnrollment = (
            enrollmentId: res.data!.enrollmentId,
            consentReference: res.data!.consentReference,
          );
          break;
        case 'Cancel':
          final res = await repo.cancelFaceEnrollment(enrollment!);
          if (!res.ok) {
            throw StateError(res.error?.message ?? 'Unable to cancel');
          }
          enrollment = null;
          break;
        case 'Complete':
          final res = await repo.completeFaceEnrollment(
              enrollmentId: enrollment!,
              request: AdminFaceCompleteRequest(
                  templateId: template.text.trim(),
                  templateVersion: version.text.trim()));
          if (!res.ok) {
            throw StateError(res.error?.message ?? 'Unable to complete');
          }
          enrollment = null;
          break;
        case 'Withdraw':
          final res = await repo.withdrawUserFace(
              userId: id, reasonCode: reason.text.trim());
          if (!res.ok) {
            throw StateError(res.error?.message ?? 'Unable to withdraw');
          }
          enrollment = null;
          break;
      }
      if (mounted) {
        ref.invalidate(_status(id));
        feedback = 'Enrollment updated';
        feedbackIsError = false;
      }
    } catch (e) {
      feedback = e.toString();
      feedbackIsError = true;
    } finally {
      if (mounted) {
        setState(() => busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = SentryPalette.of(context);
    final status = ref.watch(_status(widget.user.userId));
    return SentryCard(
      padding: const EdgeInsets.all(24),
      child: status.when(
        loading: () => const Padding(
          padding: EdgeInsets.symmetric(vertical: 20),
          child: LinearProgressIndicator(),
        ),
        error: (_, __) => Align(
          alignment: Alignment.centerRight,
          child: TextButton(
            onPressed: () => ref.invalidate(_status(widget.user.userId)),
            child: const Text('Retry enrollment status'),
          ),
        ),
        data: (s) {
          final session = enrollment ??
              s.history
                  .where((h) => ['started', 'in_progress', 'pending']
                      .contains(h['state']))
                  .firstOrNull?['enrollment_id']
                  ?.toString();
          Widget primaryOrOutline(String label, bool enabled, {bool primary = false}) {
            void onPressed() {
              enrollment = session;
              _save(label);
            }

            if (primary) {
              return FilledButton(
                onPressed: busy || !enabled ? null : onPressed,
                child: Text(label),
              );
            }
            return OutlinedButton(
              onPressed: busy || !enabled ? null : onPressed,
              child: Text(label),
            );
          }

          final pillTone = switch (s.status) {
            'enrolled' => PillTone.ok,
            'needs_re_enrollment' => PillTone.warn,
            'withdrawn' => PillTone.err,
            _ => PillTone.neutral,
          };

          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SectionHeader(
                title: widget.user.fullName,
                subtitle: '${widget.user.universityId} · ${widget.user.role}',
                trailing: StatusPill(
                  label: s.status.replaceAll('_', ' '),
                  tone: pillTone,
                ),
              ),
              const SizedBox(height: 16),
              if (feedback != null) ...[
                Callout(
                  tone: feedbackIsError ? PillTone.err : PillTone.ok,
                  icon: feedbackIsError
                      ? Icons.error_outline_rounded
                      : Icons.check_circle_outline_rounded,
                  title: feedbackIsError ? 'Enrollment error' : 'Updated',
                  message: feedback!,
                ),
                const SizedBox(height: 16),
              ],
              if (s.roleAllowed && session == null) ...[
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: p.subtle,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: consent
                          ? p.crimson.withValues(alpha: 0.42)
                          : p.line,
                    ),
                  ),
                  child: Material(
                    type: MaterialType.transparency,
                    child: CheckboxListTile(
                      value: consent,
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      onChanged: busy
                          ? null
                          : (v) => setState(() => consent = v == true),
                      title: const Text(
                        'The account holder has given biometric enrollment consent',
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Align(
                  alignment: Alignment.centerRight,
                  child: primaryOrOutline(
                    s.status == 'enrolled' ? 'Re-enroll' : 'Start',
                    consent && !s.inProgress,
                    primary: true,
                  ),
                ),
              ],
              if (session != null) ...[
                TextField(
                  controller: template,
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(
                    labelText: 'Template ID from enrollment device',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: version,
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(
                    labelText: 'Template version',
                  ),
                ),
                const SizedBox(height: 14),
                Wrap(
                  alignment: WrapAlignment.end,
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton.icon(
                      key: const Key('open_live_face_registration'),
                      onPressed: busy
                          ? null
                          : () async {
                              await Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) => FaceRegistrationScreen(
                                    enrollmentId: session,
                                    consentRef:
                                        startedEnrollment?.enrollmentId ==
                                                session
                                            ? startedEnrollment
                                                ?.consentReference
                                            : null,
                                    userCode: widget.user.displayCode ??
                                        widget.user.universityId,
                                  ),
                                ),
                              );
                              if (!mounted) return;
                              // Same refresh as _save(): drop the local session
                              // and re-read status from the Backend.
                              setState(() => enrollment = null);
                              ref.invalidate(_status(widget.user.userId));
                            },
                      icon: const Icon(Icons.videocam_outlined, size: 17),
                      label: const Text('Live camera registration'),
                    ),
                    primaryOrOutline('Cancel', true),
                    primaryOrOutline(
                      'Complete',
                      template.text.trim().isNotEmpty &&
                          version.text.trim().isNotEmpty,
                      primary: true,
                    ),
                  ],
                ),
              ],
              if (s.status == 'enrolled') ...[
                const SizedBox(height: 12),
                Material(
                  type: MaterialType.transparency,
                  child: ExpansionTile(
                    title: const Text('Withdraw consent'),
                    children: [
                      const SizedBox(height: 8),
                      TextField(
                        controller: reason,
                        onChanged: (_) => setState(() {}),
                        maxLength: 100,
                        decoration: const InputDecoration(
                          labelText: 'Withdrawal reason code',
                        ),
                      ),
                      const SizedBox(height: 8),
                      Align(
                        alignment: Alignment.centerRight,
                        child: primaryOrOutline(
                          'Withdraw',
                          reason.text.trim().isNotEmpty,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              if (s.history.isNotEmpty) ...[
                const SizedBox(height: 8),
                Material(
                  type: MaterialType.transparency,
                  child: ExpansionTile(
                    title: const Text('Enrollment history'),
                    children: [
                      for (final h in s.history)
                        SentryRowTile(
                          title: (h['state'] ?? h['status'] ?? 'Enrollment')
                              .toString(),
                          subtitle: (h['started_at'] ?? '').toString(),
                        ),
                    ],
                  ),
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}
