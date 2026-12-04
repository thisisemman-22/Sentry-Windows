import 'live_account.dart';
import 'live_face_enrollment.dart';
import '../../../core/widgets/ui/record_inspector.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../app/providers.dart';
import '../../../core/motion/motion.dart';
import '../../../core/network/api_envelope.dart';
import '../../../core/theme/sentry_colors.dart';
import '../../../core/theme/sentry_theme.dart';
import '../../../core/widgets/plate_badge.dart';
import '../../../core/widgets/ui/sentry_ui.dart';
import '../../../shared/models/auth_models.dart';
import '../../../shared/models/participant_models.dart';
import '../../../shared/models/spec_2026_models.dart';
import '../../administration/presentation/administration_screen.dart';

/// Section 3 & 5: `Users` (Administrator Only)
/// - Sub-tab 0: Directory with Role/Status filters, General Password control
///   (masked + audited Show/Change), quick Reset Password (enforcing second-Admin
///   rule `targetUserId != currentAdminId`), and full User Detail sheet
///   (Edit, Suspend/Reactivate, Vehicles + inline Add Vehicle, RFID, Face, Recent visits).
/// - Sub-tab 1: Register User Unified Form (Student/Faculty/Staff/Guard/Admin,
///   car/motorcycle rules, RA 10173 consent + General First-Login Password assignment).
/// - Sub-tab 2: Desktop-Only Face Enrollment (`not_enrolled | enrolled | withdrawn`,
///   RA 10173 consent, webcam/upload, enrollment history, zero stored images).
/// - Sub-tab 3: Phase 4 OTP Onboarding & Activation Help.
typedef _DirectoryQuery = ({
  String search,
  String role,
  String status,
  int page
});
final _directoryPage = FutureProvider.autoDispose
    .family<({int total, List<ParticipantUserDto> users}), _DirectoryQuery>(
        (ref, q) async {
  final repo = ref.watch(adminUsersRepositoryProvider);
  final result = await repo.listUsers(
      q: q.search.isEmpty ? null : q.search,
      role: q.role == 'all' ? null : q.role,
      status: q.status == 'all' ? null : q.status,
      offset: q.page * 25,
      limit: 25);
  if (!result.ok || result.data == null) {
    throw StateError(result.error?.message ?? 'Directory unavailable');
  }
  final data = result.data!;
  return (
    total: data.total,
    users: [
      for (final u in data.users)
        ParticipantUserDto.fromJson({
          ...u.extra,
          'user_id': u.userId,
          'user_code': u.displayCode ?? u.universityId,
          'role_code': u.role,
          'full_name': u.fullName,
          'email': u.email,
          'status': u.status ?? 'unknown'
        })
    ]
  );
});

class UsersScreen extends ConsumerStatefulWidget {
  const UsersScreen({super.key});

  @override
  ConsumerState<UsersScreen> createState() => _UsersScreenState();
}

class _UsersScreenState extends ConsumerState<UsersScreen> {
  static const int _pageSize = 25;
  String _search = '';
  int _page = 0;
  bool _filtersOpen = false;
  String _roleFilter = 'all';
  String _statusFilter = 'all';
  String? _selectedFaceUserCode;
  bool _recoverActivation = false;
  String? _lastPhase4ReceiptId;

  @override
  Widget build(BuildContext context) {
    final p = SentryPalette.of(context);
    final authState = ref.watch(authControllerProvider);
    final profile = authState.profile;
    if (profile == null || !profile.role.isAdmin) {
      return const RoleRestrictedPanel(
        featureName: 'Users & Biometric Enrollment',
      );
    }

    final subTab = ref.watch(usersSubTabProvider);
    final sysState = ref.watch(sentryScenarioProvider);
    final opsState = ref.watch(desktopOpsControllerProvider);

    const titles = [
      'Directory',
      'Register user',
      'Face enrollment',
      'OTP & activation',
    ];
    const subtitles = [
      'Search and manage campus accounts, roles, and password policies.',
      'Register new student, faculty, staff, guard, or administrator accounts.',
      'Enroll, replace, or withdraw RA 10173 biometric templates.',
      'First-login OTP help, SMS templates, and activation recovery.',
    ];
    final safeSubTab = subTab.clamp(0, 3);

    return ScreenScaffold(
      children: [
        PageIntro(
          title: titles[safeSubTab],
          subtitle: subtitles[safeSubTab],
        ),
        const SizedBox(height: 18),
        SmoothSwitcher(
          switchKey: subTab,
          child: switch (subTab) {
            0 => _buildDirectoryTab(context, p, profile, sysState),
            1 => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  AdministrationScreen(
                    embeddedSubTab: 3,
                    onProceedToFacialEnrollmentWithCode: (code) {
                      setState(() => _selectedFaceUserCode = code);
                      ref.read(usersSubTabProvider.notifier).state = 2;
                    },
                    onOpenFaceEnrollmentTab: () =>
                        ref.read(usersSubTabProvider.notifier).state = 2,
                    onOpenActivationHelpTab: () =>
                        ref.read(usersSubTabProvider.notifier).state = 3,
                    onOpenPhase4Tab: () =>
                        ref.read(usersSubTabProvider.notifier).state = 3,
                  ),
                ],
              ),
            2 => ref.watch(appConfigProvider).isReal
                ? LiveFaceEnrollment(initialCode: _selectedFaceUserCode)
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      AdministrationScreen(
                        embeddedSubTab: 2,
                        initialEnrollmentUserCode: _selectedFaceUserCode,
                        onOpenFaceEnrollmentTab: () =>
                            ref.read(usersSubTabProvider.notifier).state = 2,
                      ),
                      if (opsState.faceHistory.isNotEmpty) ...[
                        const SizedBox(height: 18),
                        _FaceHistoryCard(history: opsState.faceHistory),
                      ],
                    ],
                  ),
            _ => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Align(
                    alignment: Alignment.centerRight,
                    child: SegmentTabs(
                      labels: const [
                        'Register or reclaim account',
                        'Recover activation',
                      ],
                      icons: const [
                        Icons.app_registration_rounded,
                        Icons.key_rounded,
                      ],
                      selected: _recoverActivation ? 1 : 0,
                      onChanged: (i) =>
                          setState(() => _recoverActivation = i == 1),
                    ),
                  ),
                  const SizedBox(height: 16),
                  if (!_recoverActivation)
                    AdministrationScreen(
                      embeddedSubTab: 0,
                      onPhase4ReceiptRecorded: (regId) {
                        setState(() => _lastPhase4ReceiptId = regId);
                      },
                      onOpenActivationHelpTab: () {
                        setState(() => _recoverActivation = true);
                      },
                    ),
                  if (_recoverActivation)
                    AdministrationScreen(
                      embeddedSubTab: 1,
                      externalPhase4ReceiptId: _lastPhase4ReceiptId,
                      onOpenPhase4Tab: () =>
                          setState(() => _recoverActivation = false),
                    ),
                ],
              ),
          },
        ),
      ],
    );
  }

  Widget _buildDirectoryTab(
    BuildContext context,
    SentryPalette p,
    ProfileDto actor,
    dynamic sysState,
  ) {
    final opsCtrl = ref.read(desktopOpsControllerProvider.notifier);
    final real = ref.watch(appConfigProvider).isReal;
    final query = (
      search: _search.trim(),
      role: _roleFilter,
      status: _statusFilter,
      page: _page
    );
    final response = real ? ref.watch(_directoryPage(query)) : null;
    final dir = real
        ? (response?.valueOrNull?.users ?? <ParticipantUserDto>[])
        : (sysState.participantDirectory as List<ParticipantUserDto>);

    // Build combined directory (participants + operator accounts A001/G001 for visibility & second-Admin rule checks).
    final allRows = <ParticipantUserDto>[
      ...dir,
      if (ref.read(appConfigProvider).isMock)
        ParticipantUserDto(
          userId: actor.userId,
          userCode: actor.userCode,
          fullName: actor.fullName,
          email: actor.email ?? actor.username,
          roleCode: actor.role.wireValue,
          status: 'active',
          faceTemplateId: '',
          faceEnrolled: false,
          vehicles: const [],
        ),
    ];

    final filtered = real
        ? dir
        : allRows.where((u) {
            final effectiveStatus = opsCtrl.userStatusFor(u);
            if (_roleFilter != 'all' && u.roleCode != _roleFilter) {
              return false;
            }
            if (_statusFilter != 'all' && effectiveStatus != _statusFilter) {
              return false;
            }
            if (_search.trim().isNotEmpty) {
              final q = _search.trim().toUpperCase();
              if (!u.fullName.toUpperCase().contains(q) &&
                  !u.userCode.toUpperCase().contains(q) &&
                  !u.email.toUpperCase().contains(q)) {
                return false;
              }
            }
            return true;
          }).toList();

    Widget buildToolbarActions() {
      return Wrap(
        alignment: WrapAlignment.end,
        spacing: 8,
        runSpacing: 8,
        children: [
          if (real)
            OutlinedButton.icon(
              icon: const Icon(Icons.pending_actions_outlined, size: 17),
              label: const Text('Reset approvals'),
              onPressed: () {
                final repo = ref.read(adminUsersRepositoryProvider);
                showRecordInspector(
                  context,
                  title: 'Password reset approvals',
                  load: repo.listPasswordResets,
                  content: (ctx, data) => recordList(
                    data.approvals.map(
                      (a) => SentryRowTile(
                        title: a.reason.isEmpty ? 'Password reset' : a.reason,
                        subtitle: a.createdAtUtc == null
                            ? null
                            : ManilaTime.formatDateTime(a.createdAtUtc!),
                        badges: [
                          StatusPill(label: a.status, tone: PillTone.neutral),
                        ],
                        actions: [
                          if (a.status == 'pending' &&
                              a.requestedByUserId != actor.userId &&
                              a.targetUserId != actor.userId)
                            OutlinedButton(
                              child: const Text('Review request'),
                              onPressed: () async {
                                final approved = await showDialog<bool>(
                                  context: ctx,
                                  builder: (dialog) => AlertDialog(
                                    title: const Text('Approve password reset?'),
                                    content: Text(
                                      'Target account: ${a.targetUserId}\nReason: ${a.reason}',
                                    ),
                                    actions: [
                                      TextButton(
                                        onPressed: () =>
                                            Navigator.pop(dialog, false),
                                        child: const Text('Cancel'),
                                      ),
                                      FilledButton(
                                        onPressed: () =>
                                            Navigator.pop(dialog, true),
                                        child: const Text('Approve reset'),
                                      ),
                                    ],
                                  ),
                                );
                                if (approved != true || !ctx.mounted) {
                                  return;
                                }
                                Navigator.pop(ctx);
                                final response =
                                    await repo.approvePasswordReset(
                                  a.approvalId,
                                );
                                if (context.mounted) {
                                  showSentryToast(
                                    context,
                                    response.ok
                                        ? 'Reset approved'
                                        : response.error?.message ??
                                            'Approval failed',
                                    tone: response.ok
                                        ? PillTone.ok
                                        : PillTone.err,
                                  );
                                }
                              },
                            ),
                        ],
                      ),
                    ),
                    empty: 'No reset requests.',
                  ),
                );
              },
            ),
          OutlinedButton.icon(
            key: const Key('manage_general_password'),
            icon: const Icon(Icons.key_outlined, size: 17),
            label: const Text('First-login password'),
            onPressed: () async {
              await showDetailsSheet<void>(
                context,
                title: 'General first-login password',
                subtitle:
                    'Temporary password for newly created or reset accounts.',
                builder: (ctx) => Consumer(
                  builder: (ctx, ref, _) {
                    final gp = ref
                        .watch(desktopOpsControllerProvider)
                        .generalPassword;
                    final revealed = gp?.revealedValue;
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SelectableText(
                          revealed ?? gp?.maskedValue ?? '••••••••',
                          key: const Key('general_password_display_text'),
                          style: SentryTheme.mono(fontSize: 18, color: p.text),
                        ),
                        const SizedBox(height: 16),
                        Wrap(
                          alignment: WrapAlignment.end,
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            OutlinedButton(
                              key: const Key('general_password_show_btn'),
                              child: Text(revealed == null ? 'Show' : 'Hide'),
                              onPressed: () async {
                                if (revealed != null) {
                                  opsCtrl.hideGeneralPassword();
                                  return;
                                }
                                await opsCtrl.revealGeneralPassword(
                                    actor: actor);
                                if (!ctx.mounted && mounted) {
                                  opsCtrl.hideGeneralPassword();
                                }
                              },
                            ),
                            FilledButton(
                              key: const Key('general_password_change_btn'),
                              onPressed: () {
                                Navigator.pop(ctx);
                                _openChangeGeneralPasswordDialog(actor);
                              },
                              child: const Text('Change password'),
                            ),
                          ],
                        ),
                      ],
                    );
                  },
                ),
              );
              if (mounted) {
                opsCtrl.hideGeneralPassword();
              }
            },
          ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SentryCard(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SectionHeader(
                title: 'Account directory',
                subtitle:
                    'Manage user roles, status, and temporary first-login access.',
                trailing: buildToolbarActions(),
              ),
              const SizedBox(height: 16),
              Divider(color: p.line, height: 1),
              const SizedBox(height: 16),
              LayoutBuilder(
                builder: (context, constraints) {
                  final wide = constraints.maxWidth >= 680;
                  final searchField = SizedBox(
                    width: wide ? 320 : double.infinity,
                    child: TextField(
                      key: const Key('users_search_field'),
                      decoration: const InputDecoration(
                        prefixIcon: Icon(Icons.search_rounded, size: 19),
                        hintText: 'Search name, university ID, email…',
                      ),
                      onChanged: (v) => setState(() {
                        _page = 0;
                        _search = v;
                      }),
                    ),
                  );
                  final filtersBtn = OutlinedButton.icon(
                    icon: const Icon(Icons.tune_rounded, size: 17),
                    label: Text(
                      _filtersOpen
                          ? 'Hide filters'
                          : [_roleFilter, _statusFilter].any((v) => v != 'all')
                              ? 'Filters applied'
                              : 'Filters',
                    ),
                    onPressed: () =>
                        setState(() => _filtersOpen = !_filtersOpen),
                  );
                  final filterControls = Wrap(
                    alignment: WrapAlignment.end,
                    spacing: 10,
                    runSpacing: 10,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (_filtersOpen) ...[
                        SizedBox(
                          width: 165,
                          child: DropdownButtonFormField<String>(
                            key: const Key('users_role_filter'),
                            initialValue: _roleFilter,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              labelText: 'Role',
                              isDense: true,
                            ),
                            items: const [
                              DropdownMenuItem(
                                  value: 'all', child: Text('All roles')),
                              DropdownMenuItem(
                                  value: 'student', child: Text('Student')),
                              DropdownMenuItem(
                                  value: 'faculty', child: Text('Faculty')),
                              DropdownMenuItem(
                                  value: 'staff', child: Text('Staff')),
                              DropdownMenuItem(
                                  value: 'guard', child: Text('Guard')),
                              DropdownMenuItem(
                                  value: 'administrator',
                                  child: Text('Administrator')),
                            ],
                            onChanged: (v) {
                              if (v != null) {
                                setState(() {
                                  _page = 0;
                                  _roleFilter = v;
                                });
                              }
                            },
                          ),
                        ),
                        SizedBox(
                          width: 185,
                          child: DropdownButtonFormField<String>(
                            key: const Key('users_status_filter'),
                            initialValue: _statusFilter,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              labelText: 'Status',
                              isDense: true,
                            ),
                            items: const [
                              DropdownMenuItem(
                                  value: 'all', child: Text('All statuses')),
                              DropdownMenuItem(
                                  value: 'active', child: Text('Active')),
                              DropdownMenuItem(
                                  value: 'suspended', child: Text('Suspended')),
                              DropdownMenuItem(
                                  value: 'first_login_required',
                                  child: Text('First login required')),
                            ],
                            onChanged: (v) {
                              if (v != null) {
                                setState(() {
                                  _page = 0;
                                  _statusFilter = v;
                                });
                              }
                            },
                          ),
                        ),
                      ],
                      filtersBtn,
                    ],
                  );
                  if (!wide) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        searchField,
                        const SizedBox(height: 12),
                        Align(
                          alignment: Alignment.centerRight,
                          child: filterControls,
                        ),
                      ],
                    );
                  }
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      searchField,
                      const SizedBox(width: 14),
                      Expanded(
                        child: Align(
                          alignment: Alignment.centerRight,
                          child: filterControls,
                        ),
                      ),
                    ],
                  );
                },
              ),
              const SizedBox(height: 18),
              Builder(builder: (context) {
                final totalCount = real
                    ? (response?.valueOrNull?.total ?? 0)
                    : filtered.length;
                final totalPages = totalCount == 0
                    ? 1
                    : (totalCount + _pageSize - 1) ~/ _pageSize;
                final safePage = _page.clamp(0, totalPages - 1);
                final start =
                    totalCount == 0 ? 0 : safePage * _pageSize + 1;
                final end = totalCount == 0
                    ? 0
                    : ((safePage + 1) * _pageSize).clamp(0, totalCount);
                final visibleRows = real
                    ? filtered
                    : filtered
                        .skip(safePage * _pageSize)
                        .take(_pageSize)
                        .toList();

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (response?.isLoading == true &&
                        response?.valueOrNull == null)
                      const LinearProgressIndicator()
                    else if (response?.hasError == true)
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton(
                          onPressed: () => ref.invalidate(_directoryPage(query)),
                          child: const Text('Directory unavailable · Retry'),
                        ),
                      )
                    else if (visibleRows.isEmpty)
                      const EmptyState(
                        showBrandLogo: true,
                        icon: Icons.people_outline_rounded,
                        title: 'No registered users loaded',
                        message:
                            'User accounts appear here once synced with FastAPI.',
                      )
                    else ...[
                      for (var i = 0; i < visibleRows.length; i++) ...[
                        if (i > 0) Divider(color: p.line, height: 1),
                        Builder(builder: (context) {
                          final u = visibleRows[i];
                          final status = opsCtrl.userStatusFor(u);
                          return SentryRowTile(
                            key: Key('user_row_${u.userCode}'),
                            leading: MonogramAvatar(
                              name: u.fullName,
                              highlight: u.roleCode == 'administrator',
                            ),
                            title: u.fullName,
                            subtitle:
                                '${u.roleCode} · ${maskIdentifierForReport(u.email)}',
                            badges: [
                              StatusPill(
                                label: status == 'first_login_required'
                                    ? 'First login required'
                                    : status,
                                tone: status == 'active'
                                    ? PillTone.ok
                                    : status == 'suspended'
                                        ? PillTone.err
                                        : PillTone.warn,
                              ),
                            ],
                            onTap: () => _openUserDetailSheet(context, actor, u),
                          );
                        }),
                      ],
                      if (totalCount > 0) ...[
                        const SizedBox(height: 12),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            Text(
                              '$start–$end of $totalCount · Page ${safePage + 1} of $totalPages',
                              style: SentryTheme.mono(
                                  fontSize: 12, color: p.muted),
                            ),
                            const SizedBox(width: 6),
                            IconButton(
                              tooltip: 'Previous page',
                              onPressed: safePage == 0
                                  ? null
                                  : () => setState(() => _page = safePage - 1),
                              icon: const Icon(Icons.chevron_left),
                            ),
                            IconButton(
                              tooltip: 'Next page',
                              onPressed: (safePage + 1) >= totalPages
                                  ? null
                                  : () => setState(() => _page = safePage + 1),
                              icon: const Icon(Icons.chevron_right),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ],
                );
              }),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _confirmResetPassword(
    BuildContext context,
    ProfileDto actor,
    ParticipantUserDto user,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Reset password for ${user.userCode}?'),
        content: const Text(
          'Reset to the general password? Active sessions will be signed out.',
        ),
        actions: [
          OutlinedButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const Key('confirm_reset_to_general_pwd_btn'),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Reset password'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final res = await ref
        .read(desktopOpsControllerProvider.notifier)
        .resetUserPasswordToGeneral(
          targetUserId: user.userId,
          targetUserCode: user.userCode,
          actor: actor,
        );
    if (!context.mounted) return;
    showSentryToast(
      context,
      res.ok
          ? 'Reset ${user.userCode} to General Password (sessions signed out).'
          : (res.error?.message ?? 'Reset failed.'),
      tone: res.ok ? PillTone.ok : PillTone.err,
    );
  }

  void _openChangeGeneralPasswordDialog(ProfileDto actor) {
    final ctrl = TextEditingController();
    String? err;
    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setModalState) => AlertDialog(
          title: const Text('Change General First-Login Password'),
          content: SizedBox(
            width: 420,
            child: TextField(
              key: const Key('general_password_new_field'),
              controller: ctrl,
              obscureText: true,
              decoration: InputDecoration(
                labelText: 'New General Password (min 12 chars)',
                errorText: err,
              ),
            ),
          ),
          actions: [
            OutlinedButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton(
              key: const Key('general_password_save_btn'),
              onPressed: () async {
                final res = await ref
                    .read(desktopOpsControllerProvider.notifier)
                    .changeGeneralPassword(
                      newPassword: ctrl.text,
                      actor: actor,
                    );
                if (!ctx.mounted) return;
                if (!res.ok) {
                  setModalState(() => err = res.error?.message);
                  return;
                }
                Navigator.of(ctx).pop();
                if (mounted) {
                  showSentryToast(
                    this.context,
                    'Updated General First-Login Password (audited).',
                    tone: PillTone.ok,
                  );
                }
              },
              child: const Text('Confirm change'),
            ),
          ],
        ),
      ),
    );
  }

  void _openUserDetailSheet(
    BuildContext context,
    ProfileDto actor,
    ParticipantUserDto user,
  ) {
    if (ref.read(appConfigProvider).isReal) {
      showDetailsSheet<void>(context,
          title: user.fullName,
          builder: (_) => LiveAccount(
              id: user.userId, changed: () => ref.invalidate(_directoryPage)));
      return;
    }
    showDetailsSheet<void>(
      context,
      frosted: true,
      title: '${user.fullName} · ${user.userCode}',
      subtitle: '${user.email} · ${user.roleCode}',
      actionsBuilder: (ctx) => [
        OutlinedButton.icon(
            key: Key('reset_user_pwd_${user.userCode}'),
            icon: const Icon(Icons.lock_reset),
            label: const Text('Reset password'),
            onPressed: actor.userId == user.userId
                ? null
                : () {
                    Navigator.pop(ctx);
                    _confirmResetPassword(context, actor, user);
                  }),
      ],
      builder: (ctx) => Consumer(
        builder: (context, ref, _) {
          final sys = ref.watch(sentryScenarioProvider);
          final ops = ref.watch(desktopOpsControllerProvider);
          final opsCtrl = ref.read(desktopOpsControllerProvider.notifier);
          final freshUser = sys.participantDirectory
                  .where((u) => u.userCode == user.userCode)
                  .firstOrNull ??
              user;
          final status = opsCtrl.userStatusFor(freshUser);
          final isSuspended = status == 'suspended';
          final tags = ops.rfidTags
              .where((t) => t.assignedUserCode == freshUser.userCode)
              .toList();
          final recentVisits = sys.visits
              .where((v) => v.userCode == freshUser.userCode)
              .take(5)
              .toList();

          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  StatusPill(
                    label: status,
                    tone: status == 'active'
                        ? PillTone.ok
                        : status == 'suspended'
                            ? PillTone.err
                            : PillTone.warn,
                  ),
                  OutlinedButton.icon(
                    onPressed: () => _openEditUserDialog(actor, freshUser),
                    icon: const Icon(Icons.edit_outlined, size: 16),
                    label: const Text('Edit'),
                  ),
                  if (freshUser.userId != actor.userId)
                    OutlinedButton(
                      key: Key('toggle_user_suspend_${freshUser.userCode}'),
                      onPressed: () {
                        opsCtrl.setUserSuspended(
                          userCode: freshUser.userCode,
                          suspend: !isSuspended,
                          actor: actor,
                        );
                      },
                      child: Text(isSuspended ? 'Reactivate' : 'Suspend'),
                    ),
                ],
              ),
              const SizedBox(height: 18),
              SectionHeader(
                title: 'Vehicles (${freshUser.vehicles.length})',
                trailing: OutlinedButton.icon(
                  key: const Key('user_detail_add_vehicle_btn'),
                  onPressed: () => _openQuickAddVehicle(actor, freshUser),
                  icon: const Icon(Icons.add_rounded, size: 16),
                  label: const Text('Add Vehicle'),
                ),
              ),
              const SizedBox(height: 8),
              if (freshUser.vehicles.isEmpty)
                Text('No registered vehicles.',
                    style: Theme.of(context).textTheme.bodySmall)
              else
                Builder(builder: (context) {
                  final plateWidth = PlateBadge.measureUniformWidth(
                    context,
                    freshUser.vehicles.map((v) => (
                          plateText: v.plateNumberDisplay,
                          rfidUid: v.rfidUid,
                        )),
                    isCompact: true,
                  );
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final v in freshUser.vehicles)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Row(
                            children: [
                              PlateBadge(
                                plateText: v.plateNumberDisplay,
                                rfidUid: v.rfidUid,
                                isCompact: true,
                                fixedWidth: plateWidth > 0 ? plateWidth : null,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  '${v.vehicleCode} · ${v.vehicleType}',
                                  style: Theme.of(context).textTheme.bodyMedium,
                                ),
                              ),
                              StatusPill(
                                label: v.approvalStatus,
                                tone: v.isGateEligible
                                    ? PillTone.ok
                                    : PillTone.warn,
                              ),
                            ],
                          ),
                        ),
                    ],
                  );
                }),
              const SizedBox(height: 16),
              const SectionHeader(title: 'RFID Tags & Face Enrollment'),
              const SizedBox(height: 8),
              KeyValueRow(
                label: 'Face Enrollment',
                value: freshUser.faceEnrolled ? 'enrolled' : 'not_enrolled',
                mono: true,
              ),
              KeyValueRow(
                label: 'RFID Tags',
                value: tags.isEmpty
                    ? 'None assigned'
                    : tags.map((t) => '${t.rfidUid} (${t.status})').join(', '),
                mono: true,
              ),
              const SizedBox(height: 16),
              const SectionHeader(title: 'Recent Entries & Exits'),
              const SizedBox(height: 8),
              if (recentVisits.isEmpty)
                Text('No recorded campus stays yet.',
                    style: Theme.of(context).textTheme.bodySmall)
              else
                for (final v in recentVisits)
                  KeyValueRow(
                    label: '${v.vehicleCode} · ${v.spaceCode ?? '—'}',
                    value: v.isActive
                        ? 'Inside · ${ManilaTime.formatTimeOnly(v.enteredAtUtc)}'
                        : 'Exited · ${ManilaTime.formatTimeOnly(v.exitedAtUtc)}',
                    mono: true,
                  ),
            ],
          );
        },
      ),
    );
  }

  void _openEditUserDialog(ProfileDto actor, ParticipantUserDto user) {
    final nameCtrl = TextEditingController(text: user.fullName);
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Edit ${user.userCode}'),
        content: SizedBox(
          width: 400,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(labelText: 'Full name'),
              ),
              const SizedBox(height: 12),
              KeyValueRow(
                label: 'Role',
                value: user.roleCode,
                mono: true,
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
              ref
                  .read(sentryScenarioProvider.notifier)
                  .updateParticipantProfile(
                    actor: actor,
                    userCode: user.userCode,
                    fullName: nameCtrl.text,
                    roleCode: user.roleCode,
                  );
              Navigator.of(ctx).pop();
            },
            child: const Text('Save changes'),
          ),
        ],
      ),
    );
  }

  void _openQuickAddVehicle(ProfileDto actor, ParticipantUserDto user) {
    final plateCtrl = TextEditingController();
    final rfidCtrl = TextEditingController();
    String vType = 'car';
    String? err;

    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setModalState) => AlertDialog(
          title: Text('Add approved vehicle to ${user.userCode}'),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: vType,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Vehicle type'),
                  items: const [
                    DropdownMenuItem(value: 'car', child: Text('Car')),
                    DropdownMenuItem(
                        value: 'motorcycle', child: Text('Motorcycle')),
                  ],
                  onChanged: (v) {
                    if (v != null) {
                      setModalState(() => vType = v);
                    }
                  },
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: plateCtrl,
                  decoration: InputDecoration(
                    labelText: vType == 'car'
                        ? 'Plate number *'
                        : 'Plate number (optional)',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: rfidCtrl,
                  decoration: InputDecoration(
                    labelText: vType == 'motorcycle'
                        ? 'RFID Tag UID * (required for motorcycle)'
                        : 'RFID Tag UID (optional)',
                  ),
                ),
                if (err != null) ...[
                  const SizedBox(height: 8),
                  Text(err!,
                      style: const TextStyle(color: SentryColors.crimson)),
                ],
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
                if (vType == 'car' && plateCtrl.text.trim().isEmpty) {
                  setModalState(
                      () => err = 'Plate number is required for cars.');
                  return;
                }
                if (vType == 'motorcycle' && rfidCtrl.text.trim().isEmpty) {
                  setModalState(
                      () => err = 'RFID Tag UID is required for motorcycles.');
                  return;
                }
                final count = user.vehicles.length + 10;
                ref
                    .read(sentryScenarioProvider.notifier)
                    .registerParticipantVehicle(
                      actor: actor,
                      userCode: user.userCode,
                      vehicleCode: 'V${count.toString().padLeft(3, '0')}',
                      vehicleType: vType,
                      plateDisplay: plateCtrl.text.trim().isEmpty
                          ? null
                          : plateCtrl.text.trim().toUpperCase(),
                      rfidUid: rfidCtrl.text.trim().isEmpty
                          ? null
                          : rfidCtrl.text.trim().toUpperCase(),
                    );
                Navigator.of(ctx).pop();
              },
              child: const Text('Approve & save'),
            ),
          ],
        ),
      ),
    );
  }
}

class _FaceHistoryCard extends StatelessWidget {
  final List<FaceEnrollmentHistoryEntry> history;
  const _FaceHistoryCard({required this.history});

  @override
  Widget build(BuildContext context) {
    final p = SentryPalette.of(context);
    return SentryCard(
      padding: const EdgeInsets.all(22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SectionHeader(
            title: 'Enrollment history (metadata only)',
            subtitle:
                'Raw face images are never stored or previewed on Admin workstations.',
          ),
          const SizedBox(height: 12),
          for (var i = 0; i < history.length; i++) ...[
            if (i > 0) Divider(color: p.line, height: 18),
            Row(
              children: [
                StatusPill(
                  label: history[i].action,
                  tone: history[i].action == 'withdrawn'
                      ? PillTone.err
                      : PillTone.info,
                  monospace: true,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    '${history[i].userCode} · ${history[i].consentVersion}',
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ),
                Text(
                  '${history[i].actorUserCode} · ${ManilaTime.formatShort(history[i].occurredAtUtc)}',
                  style: SentryTheme.mono(fontSize: 12, color: p.muted),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
