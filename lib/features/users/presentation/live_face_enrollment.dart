import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../app/providers.dart';
import '../../../shared/models/contract_1_1_0_models.dart';
import '../../../core/widgets/ui/sentry_ui.dart';

final _matches = FutureProvider.autoDispose
    .family<List<AdminUserDto>, String>((ref, q) async {
  final response =
      await ref.watch(adminUsersRepositoryProvider).listUsers(q: q, limit: 25);
  if (!response.ok || response.data == null)
    throw StateError('Account search unavailable');
  return response.data!.users;
});
final _status = FutureProvider.autoDispose
    .family<AdminUserFaceSummaryDto, String>((ref, id) async {
  final response =
      await ref.watch(adminUsersRepositoryProvider).getUserFace(id);
  if (!response.ok || response.data == null)
    throw StateError('Enrollment status unavailable');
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
    final matches =
        query.trim().isEmpty ? null : ref.watch(_matches(query.trim()));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const SectionHeader(title: 'Face enrollment'),
      const SizedBox(height: 12),
      TextFormField(
          initialValue: query,
          decoration: const InputDecoration(
              labelText: 'Find an account by name or university ID',
              prefixIcon: Icon(Icons.search)),
          onChanged: (v) => setState(() => query = v)),
      if (matches != null)
        matches.when(
            loading: () => const LinearProgressIndicator(),
            error: (_, __) => TextButton(
                child: const Text('Retry account search'),
                onPressed: () => ref.invalidate(_matches(query.trim()))),
            data: (users) => SizedBox(
                height: 168,
                child: users.isEmpty
                    ? const Center(child: Text('No matching accounts'))
                    : ListView.builder(
                        itemCount: users.length,
                        itemBuilder: (ctx, i) => ListTile(
                            title: Text(users[i].fullName),
                            trailing: Text(users[i].universityId),
                            onTap: () => setState(() => user = users[i]))))),
      if (user != null)
        _EnrollmentRecord(key: ValueKey(user!.userId), user: user!),
    ]);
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
    if (busy) return;
    final id = widget.user.userId;
    final repo = ref.read(adminUsersRepositoryProvider);
    setState(() {
      busy = true;
      feedback = null;
    });
    try {
      switch (action) {
        case 'Start':
        case 'Re-enroll':
          if (!consent) return;
          const request = AdminFaceStartRequest();
          final res = action == 'Start'
              ? await repo.startUserFaceEnrollment(userId: id, request: request)
              : await repo.reEnrollUserFace(userId: id, request: request);
          if (!res.ok || res.data == null)
            throw StateError(
                res.error?.message ?? 'Unable to start enrollment');
          enrollment = res.data!.enrollmentId;
          break;
        case 'Cancel':
          final res = await repo.cancelFaceEnrollment(enrollment!);
          if (!res.ok)
            throw StateError(res.error?.message ?? 'Unable to cancel');
          enrollment = null;
          break;
        case 'Complete':
          final res = await repo.completeFaceEnrollment(
              enrollmentId: enrollment!,
              request: AdminFaceCompleteRequest(
                  templateId: template.text.trim(),
                  templateVersion: version.text.trim()));
          if (!res.ok)
            throw StateError(res.error?.message ?? 'Unable to complete');
          enrollment = null;
          break;
        case 'Withdraw':
          final res = await repo.withdrawUserFace(
              userId: id, reasonCode: reason.text.trim());
          if (!res.ok)
            throw StateError(res.error?.message ?? 'Unable to withdraw');
          enrollment = null;
          break;
      }
      if (mounted) {
        ref.invalidate(_status(id));
        feedback = 'Enrollment updated';
      }
    } catch (e) {
      feedback = e.toString();
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final status = ref.watch(_status(widget.user.userId));
    return status.when(
        loading: () => const LinearProgressIndicator(),
        error: (_, __) => TextButton(
            onPressed: () => ref.invalidate(_status(widget.user.userId)),
            child: const Text('Retry enrollment status')),
        data: (s) {
          final session = enrollment ??
              s.history
                  .where((h) => ['started', 'in_progress', 'pending']
                      .contains(h['state']))
                  .firstOrNull?['enrollment_id']
                  ?.toString();
          Widget button(String label, bool enabled) => OutlinedButton(
              onPressed: busy || !enabled
                  ? null
                  : () {
                      enrollment = session;
                      _save(label);
                    },
              child: Text(label));
          return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Divider(height: 28),
                SectionHeader(
                    title: widget.user.fullName,
                    subtitle: s.status.replaceAll('_', ' ')),
                if (s.roleAllowed && session == null) ...[
                  CheckboxListTile(
                      value: consent,
                      onChanged: busy
                          ? null
                          : (v) => setState(() => consent = v == true),
                      title: const Text(
                          'The account holder has given biometric enrollment consent')),
                  Align(
                      alignment: Alignment.centerRight,
                      child: button(
                          s.status == 'enrolled' ? 'Re-enroll' : 'Start',
                          consent && !s.inProgress))
                ],
                if (session != null) ...[
                  TextField(
                      controller: template,
                      onChanged: (_) => setState(() {}),
                      decoration: const InputDecoration(
                          labelText: 'Template ID from enrollment device')),
                  TextField(
                      controller: version,
                      onChanged: (_) => setState(() {}),
                      decoration:
                          const InputDecoration(labelText: 'Template version')),
                  Wrap(alignment: WrapAlignment.end, spacing: 8, children: [
                    button('Cancel', true),
                    button(
                        'Complete',
                        template.text.trim().isNotEmpty &&
                            version.text.trim().isNotEmpty)
                  ])
                ],
                if (s.status == 'enrolled')
                  ExpansionTile(
                      title: const Text('Withdraw consent'),
                      children: [
                        TextField(
                            controller: reason,
                            onChanged: (_) => setState(() {}),
                            maxLength: 100,
                            decoration: const InputDecoration(
                                labelText: 'Withdrawal reason code')),
                        Align(
                            alignment: Alignment.centerRight,
                            child: button(
                                'Withdraw', reason.text.trim().isNotEmpty))
                      ]),
                if (s.history.isNotEmpty)
                  ExpansionTile(
                      title: const Text('Enrollment history'),
                      children: [
                        for (final h in s.history)
                          ListTile(
                              title: Text(
                                  (h['state'] ?? h['status'] ?? 'Enrollment')
                                      .toString()),
                              subtitle:
                                  Text((h['started_at'] ?? '').toString()))
                      ]),
                if (feedback != null) Text(feedback!),
              ]);
        });
  }
}
