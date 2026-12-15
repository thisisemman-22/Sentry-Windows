import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../app/providers.dart';
import '../../../core/network/api_envelope.dart';
import '../../../core/theme/sentry_colors.dart';
import '../../../core/theme/sentry_theme.dart';
import '../../../core/widgets/plate_badge.dart';
import '../../../core/widgets/ui/record_inspector.dart';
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
    if (!response.ok || data == null) {
      throw StateError('RFID inventory unavailable');
    }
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
  if (!response.ok || data == null) {
    throw StateError('Fleet unavailable');
  }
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
    if (updated == true && mounted) {
      ref.invalidate(_records);
    }
  }

  Future<void> _openRfidRequests() async {
    await showDetailsSheet<void>(
      context,
      title: 'RFID tag requests',
      builder: (_) => _RfidRequestsSheet(
        onChanged: () => ref.invalidate(_records),
      ),
    );
  }

  Future<void> _activateTag(AdminRfidCredentialDto tag) async {
    final res = await ref
        .read(adminVehiclesRfidRepositoryProvider)
        .activateRfidCredential(tag.credentialId);
    if (!mounted) {
      return;
    }
    if (res.ok) {
      ref.invalidate(_records);
      showSentryToast(context, 'RFID tag activated', tone: PillTone.ok);
    } else {
      showSentryToast(
        context,
        res.error?.message ?? 'Unable to activate RFID tag',
        tone: PillTone.err,
      );
    }
  }

  Future<void> _openTagActivity(AdminRfidCredentialDto tag) async {
    final repo = ref.read(adminVehiclesRfidRepositoryProvider);
    await showRecordInspector<Map<String, dynamic>>(
      context,
      title: 'Tag activity · ${tag.rfidUid}',
      load: () => repo.getRfidActivity(tag.credentialId, limit: 50),
      content: (ctx, data) {
        final rawEvents =
            data['events'] ?? data['activity'] ?? data['items'] ?? const [];
        final rows = rawEvents is List
            ? rawEvents
                .whereType<Map>()
                .map(Map<String, dynamic>.from)
                .toList()
            : const <Map<String, dynamic>>[];
        return recordList(
          rows.map(
            (e) => SentryRowTile(
              title: (e['event_type'] ?? e['action'] ?? 'Tag event').toString(),
              subtitle: [
                if (e['occurred_at'] != null) e['occurred_at'].toString(),
                if (e['reason'] != null) e['reason'].toString(),
                if (e['gate_id'] != null) e['gate_id'].toString(),
              ].join(' · '),
            ),
          ),
          empty: 'No RFID tag activity recorded.',
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = SentryPalette.of(context);
    final q = (tab: widget.tab, page: page, search: query.trim());
    final records = ref.watch(_records(q));

    return SentryCard(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeader(
            title: [
              'Campus vehicles',
              'Pending vehicle requests',
              'RFID inventory',
            ][widget.tab],
            subtitle: [
              'Approved vehicles eligible for gate passage.',
              'Review incoming vehicle registrations and plate assignments.',
              'Issue, assign, replace, or deactivate physical RFID tags.',
            ][widget.tab],
            trailing: widget.tab == 1
                ? null
                : Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      if (widget.tab == 2)
                        OutlinedButton.icon(
                          onPressed: _openRfidRequests,
                          icon: const Icon(Icons.inbox_outlined, size: 17),
                          label: const Text('RFID requests'),
                        ),
                      FilledButton.icon(
                        onPressed: () => _open(
                            widget.tab == 0 ? 'Add vehicle' : 'Register tag'),
                        icon: const Icon(Icons.add_rounded, size: 18),
                        label: Text(
                            widget.tab == 0 ? 'Add vehicle' : 'Register tag'),
                      ),
                    ],
                  ),
          ),
          const SizedBox(height: 16),
          Divider(color: p.line, height: 1),
          const SizedBox(height: 16),
          Align(
            alignment: Alignment.centerRight,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 360),
              child: TextField(
                decoration: const InputDecoration(
                  labelText: 'Search records',
                  prefixIcon: Icon(Icons.search_rounded, size: 19),
                  isDense: true,
                ),
                onChanged: (v) => setState(() {
                  query = v;
                  page = 0;
                }),
              ),
            ),
          ),
          const SizedBox(height: 16),
          records.when(
            loading: () => const LinearProgressIndicator(),
            error: (_, __) => Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: () => ref.invalidate(_records(q)),
                child: const Text('Records unavailable · Retry'),
              ),
            ),
            data: (d) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (d.total == 0)
                  EmptyState(
                    icon: widget.tab == 2
                        ? Icons.nfc_rounded
                        : Icons.directions_car_outlined,
                    title: 'No matching records',
                    message:
                        'Matching vehicles or RFID tags appear here once synced.',
                  )
                else
                  Builder(builder: (context) {
                    final plateWidth = PlateBadge.measureUniformWidth(
                      context,
                      [
                        for (final v in d.vehicles)
                          (
                            plateText: v.plate,
                            rfidUid: v.plate == null ? v.displayCode : null,
                          ),
                        for (final t in d.tags)
                          (plateText: t.vehiclePlate, rfidUid: t.rfidUid),
                      ],
                      isCompact: true,
                    );
                    final fixedW = plateWidth > 0 ? plateWidth : null;
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (var i = 0; i < d.vehicles.length; i++) ...[
                          if (i > 0) Divider(color: p.line, height: 1),
                          Builder(builder: (context) {
                            final v = d.vehicles[i];
                            final details = [
                              v.vehicleType == 'motorcycle'
                                  ? 'Motorcycle'
                                  : 'Car',
                              if (v.make != null && v.make!.trim().isNotEmpty)
                                v.make!.trim(),
                              if (v.model != null && v.model!.trim().isNotEmpty)
                                v.model!.trim(),
                              if (v.color != null && v.color!.trim().isNotEmpty)
                                v.color!.trim(),
                            ].join(' · ');
                            return SentryRowTile(
                              leading: PlateBadge(
                                plateText: v.plate,
                                rfidUid:
                                    v.plate == null ? v.displayCode : null,
                                isCompact: true,
                                fixedWidth: fixedW,
                              ),
                              title: (v.ownerName != null &&
                                      v.ownerName!.trim().isNotEmpty)
                                  ? v.ownerName!
                                  : v.displayCode,
                              subtitle: details,
                              badges: [
                                StatusPill(
                                  label: StatusPill.humanize(v.status),
                                  tone: v.status == 'approved'
                                      ? PillTone.ok
                                      : v.status == 'rejected'
                                          ? PillTone.err
                                          : PillTone.warn,
                                ),
                              ],
                              actions: [
                                _menu(
                                  widget.tab == 1
                                      ? ['Approve', 'Reject']
                                      : [
                                          'Edit vehicle',
                                          'Transfer vehicle',
                                          'Deactivate vehicle',
                                        ],
                                  (a) => _open(a, vehicle: v),
                                ),
                              ],
                            );
                          }),
                        ],
                        for (var i = 0; i < d.tags.length; i++) ...[
                          if (i > 0) Divider(color: p.line, height: 1),
                          Builder(builder: (context) {
                            final t = d.tags[i];
                            final tagTitle = (t.holderName != null &&
                                    t.holderName!.trim().isNotEmpty)
                                ? t.holderName!
                                : (t.universityId ?? t.rfidUid);
                            final tagSubtitle = [
                              t.rfidUid,
                              if (t.vehicleDisplayCode != null &&
                                  t.vehicleDisplayCode!.trim().isNotEmpty)
                                t.vehicleDisplayCode!,
                              if (t.tagRef != null &&
                                  t.tagRef!.trim().isNotEmpty)
                                t.tagRef!,
                            ].join(' · ');
                            return SentryRowTile(
                              leading: PlateBadge(
                                plateText: t.vehiclePlate,
                                rfidUid: t.rfidUid,
                                isCompact: true,
                                fixedWidth: fixedW,
                              ),
                              title: tagTitle,
                              subtitle: tagSubtitle,
                              badges: [
                                StatusPill(
                                  label: StatusPill.humanize(t.status),
                                  tone: t.status == 'active'
                                      ? PillTone.ok
                                      : t.status == 'deactivated'
                                          ? PillTone.err
                                          : PillTone.neutral,
                                ),
                              ],
                              actions: [
                                _menu(
                                  [
                                    'Assign tag',
                                    'Link vehicle',
                                    if (t.status != 'active') 'Activate tag',
                                    'Replace tag',
                                    'Deactivate tag',
                                    'Tag activity',
                                  ],
                                  (a) {
                              if (a == 'Activate tag') {
                                _activateTag(t);
                              } else if (a == 'Tag activity') {
                                _openTagActivity(t);
                              } else {
                                _open(a, tag: t);
                              }
                            },
                          ),
                        ],
                      );
                    }),
                  ],
                ],
              );
            }),
                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    Text(
                      '${d.total} records',
                      style: SentryTheme.mono(fontSize: 12.5, color: p.muted),
                    ),
                    const SizedBox(width: 4),
                    IconButton(
                      tooltip: 'Previous page',
                      onPressed:
                          page == 0 ? null : () => setState(() => page--),
                      icon: const Icon(Icons.chevron_left),
                    ),
                    IconButton(
                      tooltip: 'Next page',
                      onPressed: (page + 1) * 25 >= d.total
                          ? null
                          : () => setState(() => page++),
                      icon: const Icon(Icons.chevron_right),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _menu(List<String> actions, ValueChanged<String> select) =>
      PopupMenuButton<String>(
        tooltip: 'Record actions',
        onSelected: select,
        itemBuilder: (_) => [
          for (final a in actions) PopupMenuItem(value: a, child: Text(a)),
        ],
      );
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
      type = widget.vehicle?.vehicleType ?? 'car',
      linkedVehicleId = widget.tag?.vehicleId ?? '';
  bool busy = false;
  Future<void> _save() async {
    if (busy) {
      return;
    }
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
        'Transfer vehicle' => await repo.transferVehicle(
            vehicleId: v!.vehicleId,
            request: AdminVehicleTransferRequest(
              ownerUserId: userId!,
              reason: reason.trim(),
            ),
          ),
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
        'Link vehicle' => await repo.linkRfidVehicle(
            credentialId: t!.credentialId,
            vehicleId:
                linkedVehicleId.trim().isEmpty ? null : linkedVehicleId.trim(),
          ),
        'Replace tag' => await repo.replaceRfidCredential(
            credentialId: t!.credentialId,
            request: AdminRfidReplaceRequest(rfidUid: uid.trim(), kind: kind)),
        _ => await repo.deactivateRfidCredential(
            credentialId: t!.credentialId, reason: reason.trim())
      };
      if (!mounted) {
        return;
      }
      if (response.ok) {
        Navigator.pop(context, true);
        return;
      }
      setState(
          () => error = response.error?.message ?? 'Unable to save changes');
    } catch (e) {
      if (mounted) {
        setState(() => error = 'Unable to save changes');
      }
    } finally {
      if (mounted) {
        setState(() => busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final a = widget.action;
    final person = [
      'Assign tag',
      'Register tag',
      'Add vehicle',
      'Transfer vehicle',
    ].contains(a);
    final vehicle = a == 'Add vehicle' || a == 'Edit vehicle';
    final needsUid = a == 'Register tag' ||
        a == 'Replace tag' ||
        (a == 'Add vehicle' && type == 'motorcycle');
    final needsReason =
        a.startsWith('Deactivate') || a == 'Reject' || a == 'Transfer vehicle';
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
                      if (value.text.trim().isEmpty) {
                        return [];
                      }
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
              if (a == 'Link vehicle')
                TextFormField(
                  initialValue: linkedVehicleId,
                  decoration: const InputDecoration(
                    labelText: 'Vehicle ID (leave blank to unlink)',
                  ),
                  onChanged: (v) => setState(() => linkedVehicleId = v),
                ),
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

class _RfidRequestsSheet extends ConsumerStatefulWidget {
  final VoidCallback onChanged;

  const _RfidRequestsSheet({required this.onChanged});

  @override
  ConsumerState<_RfidRequestsSheet> createState() => _RfidRequestsSheetState();
}

class _RfidRequestsSheetState extends ConsumerState<_RfidRequestsSheet> {
  late Future<ApiEnvelope<AdminRfidRequestsListDto>> _future =
      ref.read(adminVehiclesRfidRepositoryProvider).listRfidRequests(limit: 50);
  bool _busy = false;

  void _reload() {
    setState(() {
      _future = ref
          .read(adminVehiclesRfidRepositoryProvider)
          .listRfidRequests(limit: 50);
    });
  }

  Future<void> _closeRequest(AdminRfidRequestDto req) async {
    var status = 'fulfilled';
    var resolution = '';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) => AlertDialog(
          title: Text('Close RFID request · ${req.kind}'),
          content: SizedBox(
            width: 380,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: status,
                  decoration: const InputDecoration(labelText: 'Resolution status'),
                  items: const [
                    DropdownMenuItem(
                      value: 'fulfilled',
                      child: Text('Fulfilled'),
                    ),
                    DropdownMenuItem(
                      value: 'rejected',
                      child: Text('Rejected'),
                    ),
                  ],
                  onChanged: (v) {
                    if (v != null) update(() => status = v);
                  },
                ),
                const SizedBox(height: 12),
                TextField(
                  autofocus: true,
                  decoration: const InputDecoration(labelText: 'Resolution note'),
                  onChanged: (v) => update(() => resolution = v),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: resolution.trim().isEmpty
                  ? null
                  : () => Navigator.pop(ctx, true),
              child: const Text('Close request'),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true || resolution.trim().isEmpty || !mounted) {
      return;
    }
    setState(() => _busy = true);
    final res =
        await ref.read(adminVehiclesRfidRepositoryProvider).closeRfidRequest(
              requestId: req.requestId,
              request: AdminRfidCloseRequest(
                status: status,
                resolution: resolution.trim(),
              ),
            );
    if (!mounted) {
      return;
    }
    setState(() => _busy = false);
    if (res.ok) {
      showSentryToast(context, 'RFID request closed', tone: PillTone.ok);
      widget.onChanged();
      _reload();
    } else {
      showSentryToast(
        context,
        res.error?.message ?? 'Unable to close request',
        tone: PillTone.err,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<ApiEnvelope<AdminRfidRequestsListDto>>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const LinearProgressIndicator(
            semanticsLabel: 'Loading RFID requests',
          );
        }
        final response = snapshot.data;
        final data = response?.data;
        if (response?.ok != true || data == null) {
          return EmptyState(
            icon: Icons.cloud_off_outlined,
            title: 'RFID requests unavailable',
            message: response?.error?.message ??
                'Check the connection and try again.',
            action: OutlinedButton(
              onPressed: _reload,
              child: const Text('Retry'),
            ),
          );
        }
        return recordList(
          data.requests.map((req) {
            final isOpen = req.status == 'open';
            return SentryRowTile(
              title:
                  '${StatusPill.humanize(req.kind)} · ${req.universityId ?? req.userId}',
              subtitle:
                  req.note ?? req.resolution ?? StatusPill.humanize(req.status),
              badges: [
                StatusPill(
                  label: StatusPill.humanize(req.status),
                  tone: isOpen ? PillTone.warn : PillTone.neutral,
                ),
              ],
              actions: [
                if (isOpen)
                  OutlinedButton(
                    onPressed: _busy ? null : () => _closeRequest(req),
                    child: const Text('Close'),
                  ),
              ],
            );
          }),
          empty: 'No RFID tag requests.',
        );
      },
    );
  }
}
