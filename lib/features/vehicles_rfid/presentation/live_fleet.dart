import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../app/providers.dart';
import '../../../core/network/api_envelope.dart';
import '../../../core/widgets/ui/sentry_ui.dart';
import '../../../shared/models/contract_1_1_0_models.dart';

typedef _Query = ({int tab, int page, String search});
typedef _Page = ({
  int total,
  List<AdminVehicleDto> vehicles,
  List<AdminRfidCredentialDto> tags
});
final _records =
    FutureProvider.autoDispose.family<_Page, _Query>((ref, q) async {
  final repo = ref.watch(adminVehiclesRfidRepositoryProvider);
  if (q.tab == 2) {
    final response = await repo.listRfidCredentials(
        q: q.search, limit: 25, offset: q.page * 25);
    final data = response.data;
    if (!response.ok || data == null)
      throw StateError('RFID inventory unavailable');
    return (
      total: data.total,
      vehicles: <AdminVehicleDto>[],
      tags: data.credentials
    );
  }
  final response = await repo.listVehicles(
      status: q.tab == 1 ? 'pending' : null,
      q: q.search,
      limit: 25,
      offset: q.page * 25);
  final data = response.data;
  if (!response.ok || data == null) throw StateError('Fleet unavailable');
  return (
    total: data.total,
    vehicles: data.vehicles,
    tags: <AdminRfidCredentialDto>[]
  );
});

class LiveFleet extends ConsumerStatefulWidget {
  final int tab;
  const LiveFleet({super.key, required this.tab});
  @override
  ConsumerState<LiveFleet> createState() => _LiveFleetState();
}

class _LiveFleetState extends ConsumerState<LiveFleet> {
  String query = '';
  int page = 0;
  Future<void> _open(String action,
      {AdminVehicleDto? vehicle, AdminRfidCredentialDto? tag}) async {
    final updated = await showDialog<bool>(
        context: context,
        builder: (_) =>
            _FleetAction(action: action, vehicle: vehicle, tag: tag));
    if (updated == true && mounted) ref.invalidate(_records);
  }

  @override
  Widget build(BuildContext context) {
    final q = (tab: widget.tab, page: page, search: query.trim());
    final records = ref.watch(_records(q));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SectionHeader(
          title: [
            'Campus vehicles',
            'Pending vehicle requests',
            'RFID inventory'
          ][widget.tab],
          trailing: widget.tab == 1
              ? null
              : FilledButton(
                  onPressed: () =>
                      _open(widget.tab == 0 ? 'Add vehicle' : 'Register tag'),
                  child:
                      Text(widget.tab == 0 ? 'Add vehicle' : 'Register tag'))),
      const SizedBox(height: 12),
      TextField(
          decoration: const InputDecoration(
              labelText: 'Search records', prefixIcon: Icon(Icons.search)),
          onChanged: (v) => setState(() {
                query = v;
                page = 0;
              })),
      records.when(
          loading: () => const LinearProgressIndicator(),
          error: (_, __) => TextButton(
              onPressed: () => ref.invalidate(_records(q)),
              child: const Text('Records unavailable · Retry')),
          data: (d) => Column(children: [
                for (final v in d.vehicles)
                  SentryRowTile(
                      title: v.plate ?? v.displayCode,
                      subtitle: v.vehicleType,
                      badges: [
                        Text(v.status)
                      ],
                      actions: [
                        _menu(
                            widget.tab == 1
                                ? ['Approve', 'Reject']
                                : ['Edit vehicle', 'Deactivate vehicle'],
                            (a) => _open(a, vehicle: v))
                      ]),
                for (final t in d.tags)
                  SentryRowTile(
                      title: t.rfidUid,
                      subtitle: t.vehiclePlate ?? t.tagRef,
                      badges: [
                        Text(t.status)
                      ],
                      actions: [
                        _menu(['Assign tag', 'Replace tag', 'Deactivate tag'],
                            (a) => _open(a, tag: t))
                      ]),
                if (d.total == 0)
                  const ListTile(title: Text('No matching records')),
                Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                  Text('${d.total} records'),
                  IconButton(
                      tooltip: 'Previous page',
                      onPressed:
                          page == 0 ? null : () => setState(() => page--),
                      icon: const Icon(Icons.chevron_left)),
                  IconButton(
                      tooltip: 'Next page',
                      onPressed: (page + 1) * 25 >= d.total
                          ? null
                          : () => setState(() => page++),
                      icon: const Icon(Icons.chevron_right))
                ])
              ]))
    ]);
  }

  Widget _menu(List<String> actions, ValueChanged<String> select) =>
      PopupMenuButton<String>(
          tooltip: 'Record actions',
          onSelected: select,
          itemBuilder: (_) => [
                for (final a in actions) PopupMenuItem(value: a, child: Text(a))
              ]);
}

class _FleetAction extends ConsumerStatefulWidget {
  final String action;
  final AdminVehicleDto? vehicle;
  final AdminRfidCredentialDto? tag;
  const _FleetAction({required this.action, this.vehicle, this.tag});
  @override
  ConsumerState<_FleetAction> createState() => _FleetActionState();
}

class _FleetActionState extends ConsumerState<_FleetAction> {
  String? userId, error;
  String uid = '', reason = '', kind = 'lost';
  late String plate = widget.vehicle?.plate ?? '',
      type = widget.vehicle?.vehicleType ?? 'car';
  bool busy = false;
  Future<void> _save() async {
    if (busy) return;
    final a = widget.action, v = widget.vehicle, t = widget.tag;
    final repo = ref.read(adminVehiclesRfidRepositoryProvider);
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final ApiEnvelope<dynamic> response = switch (a) {
        'Approve' => await repo.approveVehicle(vehicleId: v!.vehicleId),
        'Reject' => await repo.rejectVehicle(
            vehicleId: v!.vehicleId, reason: reason.trim()),
        'Deactivate vehicle' => await repo.deactivateVehicle(
            vehicleId: v!.vehicleId, reason: reason.trim()),
        'Edit vehicle' => await repo.updateVehicle(
            vehicleId: v!.vehicleId,
            request: AdminVehicleUpdateRequest(
                vehicleType: type,
                plate: plate.trim().isEmpty ? null : plate.trim())),
        'Add vehicle' => await ref
            .read(adminUsersRepositoryProvider)
            .addUserVehicle(
                userId: userId!,
                request: AdminAddUserVehicleRequest(
                    vehicleType: type,
                    plate: plate.isEmpty ? null : plate.trim(),
                    rfidUid: uid.isEmpty ? null : uid.trim())),
        'Register tag' => await repo.registerRfidCredential(
            AdminRfidRegisterRequest(userId: userId!, rfidUid: uid.trim())),
        'Assign tag' => await repo.assignRfidCredential(
            credentialId: t!.credentialId, userId: userId!),
        'Replace tag' => await repo.replaceRfidCredential(
            credentialId: t!.credentialId,
            request: AdminRfidReplaceRequest(rfidUid: uid.trim(), kind: kind)),
        _ => await repo.deactivateRfidCredential(
            credentialId: t!.credentialId, reason: reason.trim())
      };
      if (!mounted) return;
      if (response.ok) {
        Navigator.pop(context, true);
        return;
      }
      setState(
          () => error = response.error?.message ?? 'Unable to save changes');
    } catch (e) {
      if (mounted) setState(() => error = 'Unable to save changes');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final a = widget.action;
    final person = ['Assign tag', 'Register tag', 'Add vehicle'].contains(a);
    final vehicle = a == 'Add vehicle' || a == 'Edit vehicle';
    final needsUid = a == 'Register tag' ||
        a == 'Replace tag' ||
        (a == 'Add vehicle' && type == 'motorcycle');
    final needsReason = a.startsWith('Deactivate') || a == 'Reject';
    final valid = (!person || userId != null) &&
        (!needsUid || uid.trim().isNotEmpty) &&
        (!needsReason || reason.trim().isNotEmpty) &&
        (!vehicle || type != 'car' || plate.trim().isNotEmpty);
    return AlertDialog(
        title: Text(a),
        scrollable: true,
        content: SizedBox(
            width: 390,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              if (widget.vehicle != null)
                ListTile(
                    title: Text(
                        widget.vehicle!.plate ?? widget.vehicle!.displayCode)),
              if (widget.tag != null)
                ListTile(title: Text(widget.tag!.rfidUid)),
              if (person)
                Autocomplete<AdminUserDto>(
                    displayStringForOption: (u) => u.fullName,
                    optionsBuilder: (value) async {
                      if (value.text.trim().isEmpty) return [];
                      final res = await ref
                          .read(adminUsersRepositoryProvider)
                          .listUsers(q: value.text.trim(), limit: 15);
                      return res.data?.users ?? [];
                    },
                    fieldViewBuilder: (context, controller, focus, submit) =>
                        TextField(
                            controller: controller,
                            focusNode: focus,
                            decoration: const InputDecoration(
                                labelText:
                                    'Find account by name or university ID'),
                            onChanged: (_) => setState(() => userId = null)),
                    onSelected: (u) => setState(() => userId = u.userId)),
              if (vehicle) ...[
                DropdownButtonFormField<String>(
                    initialValue: type,
                    decoration:
                        const InputDecoration(labelText: 'Vehicle type'),
                    items: [
                      for (final t in ['car', 'motorcycle'])
                        DropdownMenuItem(value: t, child: Text(t))
                    ],
                    onChanged: (v) => setState(() => type = v!)),
                TextFormField(
                    initialValue: plate,
                    decoration: const InputDecoration(labelText: 'Plate'),
                    onChanged: (v) => setState(() => plate = v))
              ],
              if (needsUid || a == 'Add vehicle')
                TextField(
                    decoration: InputDecoration(
                        labelText:
                            needsUid ? 'RFID UID' : 'RFID UID (optional)'),
                    onChanged: (v) => setState(() => uid = v)),
              if (a == 'Replace tag')
                DropdownButtonFormField<String>(
                    initialValue: kind,
                    decoration: const InputDecoration(
                        labelText: 'Reason for replacement'),
                    items: [
                      for (final k in ['lost', 'damaged'])
                        DropdownMenuItem(value: k, child: Text(k))
                    ],
                    onChanged: (v) => setState(() => kind = v!)),
              if (needsReason)
                TextField(
                    decoration: const InputDecoration(labelText: 'Reason'),
                    onChanged: (v) => setState(() => reason = v)),
              if (error != null) Text(error!),
            ])),
        actions: [
          TextButton(
              onPressed: busy ? null : () => Navigator.pop(context),
              child: const Text('Cancel')),
          FilledButton(onPressed: valid && !busy ? _save : null, child: Text(a))
        ]);
  }
}
