import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../app/providers.dart';
import '../../../core/widgets/plate_badge.dart';
import '../../../core/widgets/ui/sentry_ui.dart';
import '../../../core/network/api_envelope.dart';
import '../../../shared/models/contract_1_1_0_models.dart';

class LiveAccount extends ConsumerStatefulWidget {
  final String id;
  final bool guest;
  final VoidCallback changed;
  const LiveAccount(
      {super.key, required this.id, required this.changed, this.guest = false});
  @override
  ConsumerState<LiveAccount> createState() => _LiveAccountState();
}

class _LiveAccountState extends ConsumerState<LiveAccount> {
  AdminUserDto? account;
  List<AdminVehicleDto> vehicles = const [];
  AdminUserFaceSummaryDto? faceSummary;
  bool busy = true;
  String? message;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final result = widget.guest
          ? await ref.read(adminGuestsRepositoryProvider).getGuest(widget.id)
          : await ref.read(adminUsersRepositoryProvider).getUser(widget.id);
      List<AdminVehicleDto> loadedVehicles = const [];
      AdminUserFaceSummaryDto? loadedFace;
      if (!widget.guest && result.ok && result.data != null) {
        try {
          final vehRes = await ref
              .read(adminVehiclesRfidRepositoryProvider)
              .listVehicles(ownerUserId: widget.id, limit: 25);
          if (vehRes.ok && vehRes.data != null) {
            loadedVehicles = vehRes.data!.vehicles;
          }
        } catch (_) {}
        try {
          final faceRes = await ref
              .read(adminUsersRepositoryProvider)
              .getUserFace(widget.id);
          if (faceRes.ok && faceRes.data != null) {
            loadedFace = faceRes.data;
          }
        } catch (_) {}
      }
      if (mounted) {
        setState(() {
          account = result.data;
          vehicles = loadedVehicles;
          faceSummary = loadedFace;
          message = result.error?.message;
          busy = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          message = 'Account unavailable';
          busy = false;
        });
      }
    }
  }

  Future<void> action(String label) async {
    if (busy) {
      return;
    }
    String input = label == 'Edit name' ? account!.fullName : '';
    final accepted = await showDialog<bool>(
        context: context,
        builder: (ctx) => StatefulBuilder(
            builder: (ctx, update) => AlertDialog(
                    title: Text(label),
                    content: Column(mainAxisSize: MainAxisSize.min, children: [
                      Text(account!.fullName),
                      if (label == 'Reset password')
                        const Text(
                            'Check the university ID. Resetting the password signs out active sessions.'),
                      if (label != 'Reactivate')
                        TextFormField(
                            initialValue: input,
                            decoration: InputDecoration(
                                labelText: label == 'Edit name'
                                    ? 'Full name'
                                    : 'Reason'),
                            onChanged: (v) => update(() => input = v)),
                    ]),
                    actions: [
                      TextButton(
                          onPressed: () => Navigator.pop(ctx, false),
                          child: const Text('Cancel')),
                      FilledButton(
                          onPressed:
                              label != 'Reactivate' && input.trim().isEmpty
                                  ? null
                                  : () => Navigator.pop(ctx, true),
                          child: Text(label))
                    ])));
    if (!mounted || accepted != true) return;
    setState(() => busy = true);
    final users = ref.read(adminUsersRepositoryProvider),
        guests = ref.read(adminGuestsRepositoryProvider);
    try {
      final ApiEnvelope<dynamic> result = switch (label) {
        'Reset password' => await users.triggerUserPasswordReset(
            userId: widget.id, reason: input),
        'Edit name' => await users.updateUser(
            userId: widget.id,
            request: AdminUpdateUserRequest(fullName: input.trim())),
        'Reactivate' => widget.guest
            ? await guests.activateGuest(widget.id)
            : await users.activateUser(widget.id),
        'Deactivate' => await guests.deactivateGuest(
            userId: widget.id,
            reason: input.trim(),
          ),
        _ => widget.guest
            ? await guests.suspendGuest(userId: widget.id, reason: input)
            : await users.suspendUser(userId: widget.id, reason: input)
      };
      if (!mounted) {
        return;
      }
      if (result.ok) {
        widget.changed();
        await load();
        if (mounted) {
          setState(() => message = label == 'Reset password'
              ? 'Password reset request recorded'
              : 'Account updated');
        }
      } else {
        setState(() =>
            message = result.error?.message ?? 'Unable to update account');
      }
    } finally {
      if (mounted) {
        setState(() => busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final a = account;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (busy) const LinearProgressIndicator(),
      if (message != null) Text(message!),
      if (a == null && !busy)
        TextButton(onPressed: load, child: const Text('Retry')),
      if (a != null) ...[
        KeyValueRow(label: 'University ID', value: a.universityId),
        KeyValueRow(label: 'Email', value: a.email ?? 'Unavailable'),
        KeyValueRow(label: 'Role', value: StatusPill.humanize(a.role)),
        KeyValueRow(label: 'Status', value: StatusPill.humanize(a.status)),
        if (!widget.guest && faceSummary != null)
          KeyValueRow(
            label: 'Face enrollment',
            value: StatusPill.humanize(faceSummary!.status),
          ),
        if (!widget.guest && vehicles.isNotEmpty) ...[
          const Divider(height: 20),
          const SectionHeader(title: 'Vehicles'),
          const SizedBox(height: 8),
          Builder(builder: (context) {
            final plateWidth = PlateBadge.measureUniformWidth(
              context,
              vehicles.map((v) => (
                    plateText: v.plate,
                    rfidUid: v.plate == null ? v.displayCode : null,
                  )),
              isCompact: true,
            );
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final v in vehicles)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(
                      children: [
                        PlateBadge(
                          plateText: v.plate,
                          rfidUid: v.plate == null ? v.displayCode : null,
                          isCompact: true,
                          fixedWidth: plateWidth > 0 ? plateWidth : null,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            '${v.displayCode} · ${v.vehicleType}',
                            style: Theme.of(context).textTheme.bodyMedium,
                          ),
                        ),
                        StatusPill(
                          label: StatusPill.humanize(v.status),
                          tone: v.status == 'approved'
                              ? PillTone.ok
                              : PillTone.warn,
                        ),
                      ],
                    ),
                  ),
              ],
            );
          }),
        ],
        const Divider(height: 24),
        Wrap(alignment: WrapAlignment.end, spacing: 8, children: [
          if (!widget.guest)
            TextButton(
                onPressed: busy ? null : () => action('Edit name'),
                child: const Text('Edit name')),
          if (ref.watch(authControllerProvider).profile?.userId !=
              a.userId) ...[
            TextButton(
                onPressed: busy
                    ? null
                    : () => action(
                        (a.status == 'suspended' || a.status == 'deactivated')
                            ? 'Reactivate'
                            : 'Suspend'),
                child: Text(
                    (a.status == 'suspended' || a.status == 'deactivated')
                        ? 'Reactivate'
                        : 'Suspend')),
            if (widget.guest && a.status != 'deactivated')
              TextButton(
                  onPressed: busy ? null : () => action('Deactivate'),
                  child: const Text('Deactivate')),
            TextButton(
                onPressed: busy ? null : () => action('Reset password'),
                child: const Text('Reset password'))
          ]
        ])
      ]
    ]);
  }
}
