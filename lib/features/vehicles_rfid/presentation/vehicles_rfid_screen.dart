import 'live_fleet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../app/providers.dart';
import '../../../core/motion/motion.dart';
import '../../../core/theme/sentry_colors.dart';
import '../../../core/theme/sentry_theme.dart';
import '../../../core/widgets/plate_badge.dart';
import '../../../core/widgets/ui/sentry_ui.dart';
import '../../../shared/models/auth_models.dart';
import '../../../shared/models/participant_models.dart';
import '../../../shared/models/spec_2026_models.dart';

/// Section 4: `Vehicles & RFID` (Administrator Only)
/// - Sub-tab 0: Registered Vehicles (Add approved vehicle, Edit type/plate, Remove)
/// - Sub-tab 1: User Vehicle Requests Queue (Approve / Reject with required reason)
/// - Sub-tab 2: RFID Tags Inventory (Register, Assign, Deactivate, Replace)
class VehiclesRfidScreen extends ConsumerStatefulWidget {
  const VehiclesRfidScreen({super.key});

  @override
  ConsumerState<VehiclesRfidScreen> createState() => _VehiclesRfidScreenState();
}

class _VehiclesRfidScreenState extends ConsumerState<VehiclesRfidScreen> {
  static const int _pageSize = 25;
  String _reqFilter = 'all';
  int _vehPage = 0;
  int _reqPage = 0;
  int _rfidPage = 0;

  Widget _buildPaginationFooter(
    SentryPalette p, {
    required int total,
    required int page,
    required ValueChanged<int> onPageChanged,
  }) {
    final totalPages = total == 0 ? 1 : (total + _pageSize - 1) ~/ _pageSize;
    final safePage = page.clamp(0, totalPages - 1);
    final start = total == 0 ? 0 : safePage * _pageSize + 1;
    final end = total == 0 ? 0 : ((safePage + 1) * _pageSize).clamp(0, total);
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          Text(
            '$start–$end of $total · Page ${safePage + 1} of $totalPages',
            style: SentryTheme.mono(fontSize: 12, color: p.muted),
          ),
          const SizedBox(width: 6),
          IconButton(
            tooltip: 'Previous page',
            onPressed: safePage == 0 ? null : () => onPageChanged(safePage - 1),
            icon: const Icon(Icons.chevron_left),
          ),
          IconButton(
            tooltip: 'Next page',
            onPressed: (safePage + 1) >= totalPages
                ? null
                : () => onPageChanged(safePage + 1),
            icon: const Icon(Icons.chevron_right),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final profile = ref.watch(authControllerProvider).profile;
    if (profile == null || !profile.role.isAdmin) {
      return const RoleRestrictedPanel(featureName: 'Vehicles & RFID');
    }

    final subTab = ref.watch(vehiclesRfidSubTabProvider).clamp(0, 2);
    const titles = [
      'Vehicles',
      'Vehicle requests',
      'RFID tags',
    ];
    const subtitles = [
      'Approved vehicles eligible at campus entry and exit gates.',
      'Review pending student, faculty, and staff vehicle submissions.',
      'Register, assign, link, or deactivate motorcycle RFID credentials.',
    ];

    return ScreenScaffold(
      children: [
        PageIntro(
          title: titles[subTab],
          subtitle: subtitles[subTab],
        ),
        const SizedBox(height: 18),
        SmoothSwitcher(
          switchKey: subTab,
          child: ref.watch(appConfigProvider).isReal
              ? LiveFleet(key: ValueKey(subTab), tab: subTab)
              : switch (subTab) {
                  0 => _buildVehiclesTab(context, profile),
                  1 => _buildRequestsTab(context, profile),
                  _ => _buildRfidTab(context, profile),
                },
        ),
      ],
    );
  }

  Widget _buildVehiclesTab(BuildContext context, ProfileDto actor) {
    final p = SentryPalette.of(context);
    final sys = ref.watch(sentryScenarioProvider);
    final vehicles = <({ParticipantUserDto owner, ParticipantVehicleDto v})>[
      for (final u in sys.participantDirectory)
        for (final v in u.vehicles) (owner: u, v: v),
    ];

    final total = vehicles.length;
    final totalPages = total == 0 ? 1 : (total + _pageSize - 1) ~/ _pageSize;
    final safePage = _vehPage.clamp(0, totalPages - 1);
    final pageItems =
        vehicles.skip(safePage * _pageSize).take(_pageSize).toList();

    return SentryCard(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeader(
            title: 'Approved campus fleet ($total)',
            subtitle:
                'Cars require a plate number; motorcycles require an RFID tag.',
            trailing: FilledButton.icon(
              key: const Key('vehicles_add_btn'),
              onPressed: sys.participantDirectory.isEmpty
                  ? null
                  : () =>
                      _openAddVehicleDialog(actor, sys.participantDirectory),
              icon: const Icon(Icons.add_rounded, size: 18),
              label: const Text('Add Vehicle'),
            ),
          ),
          const SizedBox(height: 16),
          if (vehicles.isEmpty)
            const EmptyState(
              showBrandLogo: true,
              icon: Icons.directions_car_outlined,
              title: 'No vehicles loaded',
              message:
                  'Approved campus vehicles appear here once synced with the server.',
            )
          else
            Builder(builder: (context) {
              final plateWidth = PlateBadge.measureUniformWidth(
                context,
                pageItems.map((item) => (
                      plateText: item.v.plateNumberDisplay,
                      rfidUid: item.v.plateNumberDisplay == null
                          ? item.v.rfidUid
                          : null,
                    )),
                isCompact: true,
              );
              final fixedW = plateWidth > 0 ? plateWidth : null;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < pageItems.length; i++) ...[
                    if (i > 0) Divider(color: p.line, height: 1),
                    SentryRowTile(
                      leading: PlateBadge(
                        plateText: pageItems[i].v.plateNumberDisplay,
                        rfidUid: pageItems[i].v.plateNumberDisplay == null
                            ? pageItems[i].v.rfidUid
                            : null,
                        isCompact: true,
                        fixedWidth: fixedW,
                      ),
                      title: pageItems[i].owner.fullName,
                      subtitle: pageItems[i].v.vehicleType == 'motorcycle'
                          ? 'Motorcycle'
                          : 'Car',
                      badges: [
                        StatusPill(
                          label: pageItems[i].v.isGateEligible
                              ? 'Gate Eligible'
                              : StatusPill.humanize(
                                  pageItems[i].v.approvalStatus),
                          tone: pageItems[i].v.isGateEligible
                              ? PillTone.ok
                              : PillTone.warn,
                        ),
                      ],
                      onTap: () => showDetailsSheet<void>(
                        context,
                        frosted: true,
                        title:
                            '${pageItems[i].v.vehicleCode} · ${pageItems[i].owner.fullName}',
                        subtitle:
                            'Registered ${pageItems[i].v.vehicleType} credentials',
                        actionsBuilder: (ctx) => [
                          OutlinedButton(
                            key: Key(
                                'edit_vehicle_${pageItems[i].v.vehicleCode}'),
                            onPressed: () {
                              Navigator.pop(ctx);
                              _openEditVehicleDialog(
                                actor,
                                pageItems[i].owner,
                                pageItems[i].v,
                              );
                            },
                            child: const Text('Edit'),
                          ),
                          OutlinedButton(
                            key: Key(
                                'remove_vehicle_${pageItems[i].v.vehicleCode}'),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: SentryColors.crimson,
                            ),
                            onPressed: () {
                              Navigator.pop(ctx);
                              ref
                                  .read(sentryScenarioProvider.notifier)
                                  .editOrRemoveParticipantVehicle(
                                    actor: actor,
                                    userCode: pageItems[i].owner.userCode,
                                    vehicleCode: pageItems[i].v.vehicleCode,
                                    remove: true,
                                  );
                            },
                            child: const Text('Remove'),
                          ),
                        ],
                        builder: (ctx) => Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            KeyValueRow(
                                label: 'Owner',
                                value:
                                    '${pageItems[i].owner.fullName} (${pageItems[i].owner.userCode})'),
                            KeyValueRow(
                                label: 'Plate',
                                value: pageItems[i].v.plateNumberDisplay ?? '—',
                                mono: true),
                            KeyValueRow(
                                label: 'RFID UID',
                                value: pageItems[i].v.rfidUid ?? '—',
                                mono: true),
                            KeyValueRow(
                                label: 'Approval',
                                value: pageItems[i].v.approvalStatus,
                                mono: true),
                            KeyValueRow(
                                label: 'Authorization',
                                value: pageItems[i].v.authorizationStatus,
                                mono: true),
                            KeyValueRow(
                                label: 'Vehicle ID',
                                value: pageItems[i].v.vehicleId,
                                mono: true),
                          ],
                        ),
                      ),
                    ),
                  ],
                  _buildPaginationFooter(
                    p,
                    total: total,
                    page: safePage,
                    onPageChanged: (next) => setState(() => _vehPage = next),
                  ),
                ],
              );
            }),
        ],
      ),
    );
  }

  Widget _buildRequestsTab(BuildContext context, ProfileDto actor) {
    final p = SentryPalette.of(context);
    final ops = ref.watch(desktopOpsControllerProvider);
    final requests = ops.vehicleRequests.where((r) {
      if (_reqFilter == 'all') {
        return true;
      }
      return r.status == _reqFilter;
    }).toList();

    final total = requests.length;
    final totalPages = total == 0 ? 1 : (total + _pageSize - 1) ~/ _pageSize;
    final safePage = _reqPage.clamp(0, totalPages - 1);
    final pageRequests =
        requests.skip(safePage * _pageSize).take(_pageSize).toList();

    return SentryCard(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeader(
            title: 'User vehicle requests',
            subtitle: 'Approve eligible vehicles or reject with a reason.',
            trailing: Wrap(
              alignment: WrapAlignment.end,
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final f in const [
                  'all',
                  'pending',
                  'approved',
                  'rejected'
                ])
                  ChoiceChip(
                    label: Text(StatusPill.humanize(f)),
                    selected: _reqFilter == f,
                    onSelected: (_) => setState(() {
                      _reqFilter = f;
                      _reqPage = 0;
                    }),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          if (requests.isEmpty)
            const EmptyState(
              icon: Icons.rule_folder_outlined,
              title: 'No vehicle requests',
              message: 'No user vehicle submissions match this filter.',
            )
          else
            Builder(builder: (context) {
              final plateWidth = PlateBadge.measureUniformWidth(
                context,
                pageRequests.map((r) => (
                      plateText: r.plateNumber,
                      rfidUid: r.rfidUid,
                    )),
                isCompact: true,
              );
              final fixedW = plateWidth > 0 ? plateWidth : null;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < pageRequests.length; i++) ...[
                    if (i > 0) Divider(color: p.line, height: 1),
                    SentryRowTile(
                      leading: PlateBadge(
                        plateText: pageRequests[i].plateNumber,
                        rfidUid: pageRequests[i].rfidUid,
                        isCompact: true,
                        fixedWidth: fixedW,
                      ),
                      title: pageRequests[i].userFullName,
                      subtitle: pageRequests[i].rejectionReason != null
                          ? 'Reason: ${pageRequests[i].rejectionReason}'
                          : '${pageRequests[i].vehicleType == 'motorcycle' ? 'Motorcycle' : 'Car'} · ${pageRequests[i].userRole}',
                      badges: [
                        StatusPill(
                          label: StatusPill.humanize(pageRequests[i].status),
                          tone: pageRequests[i].status == 'approved'
                              ? PillTone.ok
                              : pageRequests[i].status == 'rejected'
                                  ? PillTone.err
                                  : PillTone.warn,
                        ),
                      ],
                      actions: [
                        if (pageRequests[i].status == 'pending') ...[
                          FilledButton(
                            key: Key(
                                'approve_vehicle_req_${pageRequests[i].requestId}'),
                            onPressed: () {
                              ref
                                  .read(desktopOpsControllerProvider.notifier)
                                  .reviewVehicleRequest(
                                    requestId: pageRequests[i].requestId,
                                    approve: true,
                                    actor: actor,
                                  );
                            },
                            child: const Text('Approve'),
                          ),
                          OutlinedButton(
                            key: Key(
                                'reject_vehicle_req_${pageRequests[i].requestId}'),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: SentryColors.crimson,
                            ),
                            onPressed: () =>
                                _openRejectRequestDialog(actor, pageRequests[i]),
                            child: const Text('Reject'),
                          ),
                        ],
                      ],
                    ),
                  ],
                  _buildPaginationFooter(
                    p,
                    total: total,
                    page: safePage,
                    onPageChanged: (next) => setState(() => _reqPage = next),
                  ),
                ],
              );
            }),
        ],
      ),
    );
  }

  Widget _buildRfidTab(BuildContext context, ProfileDto actor) {
    final p = SentryPalette.of(context);
    final ops = ref.watch(desktopOpsControllerProvider);
    final total = ops.rfidTags.length;
    final totalPages = total == 0 ? 1 : (total + _pageSize - 1) ~/ _pageSize;
    final safePage = _rfidPage.clamp(0, totalPages - 1);
    final pageTags =
        ops.rfidTags.skip(safePage * _pageSize).take(_pageSize).toList();

    return SentryCard(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeader(
            title: 'RFID tag inventory ($total)',
            subtitle:
                'Register tags, assign to users/vehicles, deactivate, or replace.',
            trailing: FilledButton.icon(
              key: const Key('rfid_register_tag_btn'),
              onPressed: () => _openRegisterTagDialog(actor),
              icon: const Icon(Icons.nfc_rounded, size: 18),
              label: const Text('Register RFID Tag'),
            ),
          ),
          const SizedBox(height: 16),
          if (ops.rfidTags.isEmpty)
            const EmptyState(
              icon: Icons.nfc_rounded,
              title: 'No RFID tags loaded',
              message: 'Registered RFID tags appear here once loaded.',
            )
          else
            Builder(builder: (context) {
              final plateWidth = PlateBadge.measureUniformWidth(
                context,
                pageTags.map((t) => (plateText: null, rfidUid: t.rfidUid)),
                isCompact: true,
              );
              final fixedW = plateWidth > 0 ? plateWidth : null;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < pageTags.length; i++) ...[
                    if (i > 0) Divider(color: p.line, height: 1),
                    SentryRowTile(
                      leading: PlateBadge(
                        rfidUid: pageTags[i].rfidUid,
                        isCompact: true,
                        fixedWidth: fixedW,
                      ),
                title: pageTags[i].rfidUid,
                subtitle: pageTags[i].assignedUserCode != null
                    ? 'Assigned to ${pageTags[i].assignedUserCode} · ${pageTags[i].assignedVehicleCode ?? '—'}'
                    : 'Unassigned tag',
                badges: [
                  StatusPill(
                    label: StatusPill.humanize(pageTags[i].status),
                    tone: pageTags[i].status == 'active'
                        ? PillTone.ok
                        : pageTags[i].status == 'deactivated'
                            ? PillTone.err
                            : PillTone.neutral,
                  ),
                ],
                actions: [
                  if (pageTags[i].status != 'deactivated' &&
                      pageTags[i].status != 'replaced') ...[
                    OutlinedButton(
                      onPressed: () {
                        ref
                            .read(desktopOpsControllerProvider.notifier)
                            .updateRfidTag(
                              tagId: pageTags[i].tagId,
                              status: 'deactivated',
                              actor: actor,
                            );
                      },
                      child: const Text('Deactivate'),
                    ),
                    OutlinedButton(
                      onPressed: () =>
                          _openReplaceTagDialog(actor, pageTags[i]),
                      child: const Text('Replace'),
                    ),
                  ],
                ],
              ),
            ],
            _buildPaginationFooter(
              p,
              total: total,
              page: safePage,
              onPageChanged: (next) => setState(() => _rfidPage = next),
            ),
                ],
              );
            }),
        ],
      ),
    );
  }

  void _openAddVehicleDialog(
    ProfileDto actor,
    List<ParticipantUserDto> users,
  ) {
    String selectedUserCode = users.first.userCode;
    String vType = 'car';
    final plateCtrl = TextEditingController();
    final rfidCtrl = TextEditingController();
    String? err;

    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setModalState) => AlertDialog(
          title: const Text('Add vehicle (approved immediately)'),
          content: SizedBox(
            width: 440,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: selectedUserCode,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'User'),
                  items: [
                    for (final u in users)
                      DropdownMenuItem(
                        value: u.userCode,
                        child: Text('${u.fullName} (${u.userCode})'),
                      ),
                  ],
                  onChanged: (v) {
                    if (v != null) {
                      setModalState(() => selectedUserCode = v);
                    }
                  },
                ),
                const SizedBox(height: 12),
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
                  key: const Key('add_vehicle_plate_field'),
                  controller: plateCtrl,
                  decoration: InputDecoration(
                    labelText: vType == 'car'
                        ? 'License plate *'
                        : 'License plate (optional)',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  key: const Key('add_vehicle_rfid_field'),
                  controller: rfidCtrl,
                  decoration: InputDecoration(
                    labelText: vType == 'motorcycle'
                        ? 'RFID tag UID * (required for motorcycle)'
                        : 'RFID tag UID (optional)',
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
              key: const Key('add_vehicle_submit_btn'),
              onPressed: () {
                if (vType == 'car' && plateCtrl.text.trim().isEmpty) {
                  setModalState(
                      () => err = 'License plate is required for cars.');
                  return;
                }
                if (vType == 'motorcycle' && rfidCtrl.text.trim().isEmpty) {
                  setModalState(
                      () => err = 'RFID tag UID is required for motorcycles.');
                  return;
                }
                final owner =
                    users.firstWhere((u) => u.userCode == selectedUserCode);
                ref
                    .read(sentryScenarioProvider.notifier)
                    .registerParticipantVehicle(
                      actor: actor,
                      userCode: selectedUserCode,
                      vehicleCode:
                          'V${(owner.vehicles.length + 20).toString().padLeft(3, '0')}',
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
              child: const Text('Save vehicle'),
            ),
          ],
        ),
      ),
    );
  }

  void _openEditVehicleDialog(
    ProfileDto actor,
    ParticipantUserDto owner,
    ParticipantVehicleDto vehicle,
  ) {
    String vType = vehicle.vehicleType;
    final plateCtrl =
        TextEditingController(text: vehicle.plateNumberDisplay ?? '');
    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setModalState) => AlertDialog(
          title: Text('Edit ${vehicle.vehicleCode} (type & plate only)'),
          content: SizedBox(
            width: 400,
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
                    if (v != null) setModalState(() => vType = v);
                  },
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: plateCtrl,
                  decoration: const InputDecoration(labelText: 'License plate'),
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
                    .editOrRemoveParticipantVehicle(
                      actor: actor,
                      userCode: owner.userCode,
                      vehicleCode: vehicle.vehicleCode,
                      newVehicleType: vType,
                      newPlateDisplay: plateCtrl.text,
                    );
                Navigator.of(ctx).pop();
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    ).whenComplete(plateCtrl.dispose);
  }

  void _openRejectRequestDialog(
    ProfileDto actor,
    VehicleApprovalRequestDto req,
  ) {
    final reasonCtrl = TextEditingController();
    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setModalState) => AlertDialog(
          title: Text('Reject vehicle request ${req.requestId}'),
          content: SizedBox(
            width: 420,
            child: TextField(
              key: const Key('vehicle_reject_reason_field'),
              controller: reasonCtrl,
              maxLines: 3,
              decoration: const InputDecoration(
                labelText: 'Required rejection reason',
                hintText: 'Explain why the request cannot be approved…',
              ),
              onChanged: (_) => setModalState(() {}),
            ),
          ),
          actions: [
            OutlinedButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton(
              key: const Key('vehicle_confirm_reject_btn'),
              onPressed: reasonCtrl.text.trim().isEmpty
                  ? null
                  : () async {
                      await ref
                          .read(desktopOpsControllerProvider.notifier)
                          .reviewVehicleRequest(
                            requestId: req.requestId,
                            approve: false,
                            rejectionReason: reasonCtrl.text,
                            actor: actor,
                          );
                      if (ctx.mounted) Navigator.of(ctx).pop();
                    },
              child: const Text('Confirm reject'),
            ),
          ],
        ),
      ),
    ).whenComplete(reasonCtrl.dispose);
  }

  void _openRegisterTagDialog(ProfileDto actor) {
    final uidCtrl = TextEditingController();
    final userCtrl = TextEditingController();
    final vehCtrl = TextEditingController();
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Register RFID Tag'),
        content: SizedBox(
          width: 400,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: uidCtrl,
                decoration: const InputDecoration(
                    labelText: 'RFID UID (e.g. 04AA1122)'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: userCtrl,
                decoration: const InputDecoration(
                    labelText: 'Assign to User Code (optional)'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: vehCtrl,
                decoration: const InputDecoration(
                    labelText: 'Assign to Vehicle Code (optional)'),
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
              if (uidCtrl.text.trim().isEmpty) return;
              ref.read(desktopOpsControllerProvider.notifier).registerRfidTag(
                    uid: uidCtrl.text,
                    userCode:
                        userCtrl.text.trim().isEmpty ? null : userCtrl.text,
                    vehicleCode:
                        vehCtrl.text.trim().isEmpty ? null : vehCtrl.text,
                    actor: actor,
                  );
              Navigator.of(ctx).pop();
            },
            child: const Text('Register'),
          ),
        ],
      ),
    );
  }

  void _openReplaceTagDialog(ProfileDto actor, RfidTagDto oldTag) {
    final newUidCtrl = TextEditingController();
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Replace tag ${oldTag.rfidUid}'),
        content: SizedBox(
          width: 400,
          child: TextField(
            controller: newUidCtrl,
            decoration: const InputDecoration(labelText: 'New RFID UID'),
          ),
        ),
        actions: [
          OutlinedButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              if (newUidCtrl.text.trim().isEmpty) return;
              ref.read(desktopOpsControllerProvider.notifier).updateRfidTag(
                    tagId: oldTag.tagId,
                    status: 'replaced',
                    replacedByUid: newUidCtrl.text,
                    actor: actor,
                  );
              Navigator.of(ctx).pop();
            },
            child: const Text('Replace tag'),
          ),
        ],
      ),
    ).whenComplete(newUidCtrl.dispose);
  }
}
