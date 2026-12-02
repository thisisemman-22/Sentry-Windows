import '../../../core/widgets/ui/record_inspector.dart';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../app/providers.dart';
import '../../../core/network/api_envelope.dart';
import '../../../core/theme/sentry_colors.dart';
import '../../../core/theme/sentry_theme.dart';
import '../../../core/widgets/ui/sentry_ui.dart';
import '../../../shared/fixtures/scenario_simulator.dart';
import '../../../shared/models/contract_1_1_0_models.dart';
import '../../../shared/models/parking_models.dart';
import '../../../shared/models/spec_2026_models.dart';
import '../../access_logs/presentation/report_export_dialog.dart';

typedef _LiveReportQuery = ({
  ContractReportType report,
  String lot,
  String role,
  String status,
});

final _liveReportPreviewProvider = FutureProvider.autoDispose
    .family<Map<String, dynamic>, _LiveReportQuery>((ref, q) async {
  final repo = ref.watch(adminReportsRepositoryProvider);
  final query = AdminReportQuery(
    limit: 50,
    lot: q.lot == 'All' ? null : q.lot,
    role: q.role == 'All' ? null : q.role,
    status: q.report.supportsStatusFilter && q.status != 'All'
        ? q.status
        : null,
  );
  final res = await repo.getReport(q.report, query: query);
  if (!res.ok || res.data == null) {
    throw StateError(res.error?.message ?? 'Report preview unavailable');
  }
  return res.data!;
});

/// Admin-only `Reports` workspace aligned with Contract 1.1.0 (all 9 reports):
/// - `access`, `cases`, `devices`, `guards`, `guests`, `parking`, `rfid`, `users`, `vehicles`
/// - Strictly enforces Contract 1.1.0 `status` filter rules (hides/omits `status` on
///   `access`, `devices`, `guards`, and `parking` to prevent `422 STATUS_FILTER`).
/// - Async export polling in `DATA_SOURCE=real`:
///   `POST /api/v1/admin/reports/{report}/export` -> poll `GET /exports/{id}` -> download via `file_selector`.
class ReportsScreen extends ConsumerStatefulWidget {
  const ReportsScreen({super.key});

  @override
  ConsumerState<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends ConsumerState<ReportsScreen> {
  ContractReportType _report = ContractReportType.parking;
  String _dateWindow = 'Last 7 Days';
  String _lotFilter = 'All';
  String _roleFilter = 'All';
  String _statusFilter = 'All';
  bool _isExporting = false;
  bool _showFilters = false;
  String? _exportFeedback;
  bool _exportIsError = false;

  void _selectReport(ContractReportType next) {
    setState(() {
      _report = next;
      // Reset status filter whenever switching report so an invalid status can never be sent.
      _statusFilter = 'All';
      _exportFeedback = null;
      _exportIsError = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = SentryPalette.of(context);
    final profile = ref.watch(authControllerProvider).profile;
    final isAdmin = profile?.role.isAdmin ?? false;
    if (!isAdmin) {
      return const ScreenScaffold(
        children: [
          RoleRestrictedPanel(
            featureName: 'Reports & Exports',
            minimumRole: 'administrator',
          ),
        ],
      );
    }
    final sysState = ref.watch(sentryScenarioProvider);
    final ops = ref.watch(desktopOpsControllerProvider);

    final statusOptions = <String>[
      'All',
      ..._report.allowedStatuses,
    ];
    final effectiveStatus =
        statusOptions.contains(_statusFilter) ? _statusFilter : 'All';
    final isReal = ref.watch(appConfigProvider).isReal;
    final liveQuery = (
      report: _report,
      lot: _lotFilter,
      role: _roleFilter,
      status: effectiveStatus,
    );
    final livePreviewAsync =
        isReal ? ref.watch(_liveReportPreviewProvider(liveQuery)) : null;

    final previewRows = isReal
        ? (livePreviewAsync?.valueOrNull != null
            ? _buildLivePreviewRows(_report, livePreviewAsync!.valueOrNull!)
            : const <List<String>>[])
        : _buildPreviewRows(_report, sysState, ops, effectiveStatus);

    return ScreenScaffold(
      children: [
        PageIntro(
          title: 'Reports',
          subtitle: 'Preview campus records and export a report.',
          actions: [
            if (ref.watch(appConfigProvider).isReal)
              TextButton.icon(
                  icon: const Icon(Icons.bookmarks_outlined),
                  label: const Text('Saved presets'),
                  onPressed: () {
                    final repo = ref.read(adminReportsRepositoryProvider);
                    showRecordInspector(context,
                        title: 'Saved presets',
                        load: repo.listPresets,
                        content: (ctx, data) => recordList(data.map((preset) {
                              final type = ContractReportType.values
                                  .where((r) => r.wireValue == preset.report)
                                  .firstOrNull;
                              final filters = preset.filters;
                              final supported = filters.keys.every((k) =>
                                      ['status', 'lot', 'role'].contains(k)) &&
                                  (filters['lot'] == null ||
                                      kCampusParkingLots.any((l) =>
                                          l.lotCode == filters['lot'])) &&
                                  (filters['role'] == null ||
                                      [
                                        'student',
                                        'faculty',
                                        'staff',
                                        'guard',
                                        'guest'
                                      ].contains(filters['role'])) &&
                                  (filters['status'] == null ||
                                      type?.allowedStatuses
                                              .contains(filters['status']) ==
                                          true);
                              return SentryRowTile(
                                  title: preset.name,
                                  subtitle: type?.label ?? preset.report,
                                  onTap: type == null || !supported
                                      ? null
                                      : () {
                                          Navigator.pop(ctx);
                                          setState(() {
                                            _report = type;
                                            _statusFilter =
                                                filters['status']?.toString() ??
                                                    'All';
                                            _lotFilter =
                                                filters['lot']?.toString() ??
                                                    'All';
                                            _roleFilter =
                                                filters['role']?.toString() ??
                                                    'All';
                                            _exportFeedback = null;
                                          });
                                        });
                            }), empty: 'No saved report presets.'));
                  }),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  key: const Key('reports_export_csv_btn'),
                  onPressed: _isExporting || profile == null
                      ? null
                      : () => _exportReport(
                          'csv', previewRows, profile, effectiveStatus),
                  icon: const Icon(Icons.table_chart_outlined, size: 17),
                  label: const Text('Export CSV'),
                ),
                FilledButton.icon(
                  key: const Key('reports_export_pdf_btn'),
                  onPressed: _isExporting || profile == null
                      ? null
                      : () => _exportReport(
                          'pdf', previewRows, profile, effectiveStatus),
                  icon: const Icon(Icons.picture_as_pdf_outlined, size: 17),
                  label: const Text('Export PDF'),
                ),
              ],
            ),
          ],
        ),
        if (_isExporting)
          const LinearProgressIndicator(semanticsLabel: 'Preparing export'),
        if (_exportFeedback != null) ...[
          const SizedBox(height: 14),
          Callout(
            tone: _exportIsError ? PillTone.err : PillTone.ok,
            icon: _exportIsError
                ? Icons.error_outline_rounded
                : Icons.file_download_done_outlined,
            title: _exportIsError ? 'Export failed' : 'Report exported',
            message: _exportFeedback!,
          ),
        ],
        const SizedBox(height: 18),
        SentryCard(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              LayoutBuilder(
                builder: (context, constraints) {
                  final wide = constraints.maxWidth >= 640;
                  final selector = SizedBox(
                    width: wide ? 240 : double.infinity,
                    child: DropdownButtonFormField<ContractReportType>(
                      key: const Key('report_selector'),
                      initialValue: _report,
                      isExpanded: true,
                      selectedItemBuilder: (_) => [
                        for (final r in ContractReportType.values)
                          Align(
                            alignment: Alignment.centerLeft,
                            child: Text(
                              r.label,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      decoration: const InputDecoration(
                        labelText: 'Report type',
                        isDense: true,
                      ),
                      items: [
                        for (final report in ContractReportType.values)
                          DropdownMenuItem(
                            value: report,
                            child: Text(
                              report.label,
                              key: Key('report_preset_${report.wireValue}'),
                            ),
                          ),
                      ],
                      onChanged: (value) {
                        if (value != null) {
                          _selectReport(value);
                        }
                      },
                    ),
                  );
                  final filterActions = Wrap(
                    alignment: WrapAlignment.end,
                    spacing: 10,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      StatusPill(
                        label: [
                          _dateWindow,
                          if (_lotFilter != 'All') _lotFilter,
                          if (_roleFilter != 'All') _roleFilter,
                          if (effectiveStatus != 'All') effectiveStatus,
                        ].join(' · '),
                        tone: PillTone.neutral,
                      ),
                      OutlinedButton.icon(
                        key: const Key('report_filters_toggle'),
                        icon: const Icon(Icons.tune_rounded, size: 17),
                        label: Text(_showFilters ? 'Hide filters' : 'Filters'),
                        onPressed: () =>
                            setState(() => _showFilters = !_showFilters),
                      ),
                    ],
                  );
                  if (!wide) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        selector,
                        const SizedBox(height: 12),
                        Align(
                          alignment: Alignment.centerRight,
                          child: filterActions,
                        ),
                      ],
                    );
                  }
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      selector,
                      const SizedBox(width: 16),
                      Expanded(
                        child: Align(
                          alignment: Alignment.centerRight,
                          child: filterActions,
                        ),
                      ),
                    ],
                  );
                },
              ),
              if (_showFilters) const SizedBox(height: 14),
              if (_showFilters)
                Align(
                  alignment: Alignment.centerRight,
                  child: Wrap(
                    alignment: WrapAlignment.end,
                    spacing: 12,
                    runSpacing: 10,
                    children: [
                      _buildDropdownFilter(
                        key: const Key('report_date_window_dropdown'),
                        label: 'Date range',
                        value: _dateWindow,
                        items: const ['Today', 'Last 7 Days', 'Last 30 Days'],
                        onChanged: (v) => setState(() => _dateWindow = v),
                      ),
                      _buildDropdownFilter(
                        key: const Key('report_lot_dropdown'),
                        label: 'Lot',
                        value: _lotFilter,
                        items: [
                          'All',
                          for (final meta in kCampusParkingLots) meta.lotCode,
                        ],
                        onChanged: (v) => setState(() => _lotFilter = v),
                      ),
                      _buildDropdownFilter(
                        key: const Key('report_role_dropdown'),
                        label: 'Role',
                        value: _roleFilter,
                        items: const [
                          'All',
                          'student',
                          'faculty',
                          'staff',
                          'guard',
                          'guest',
                        ],
                        onChanged: (v) => setState(() => _roleFilter = v),
                      ),
                      if (_report.supportsStatusFilter)
                        _buildDropdownFilter(
                          key: const Key('report_status_dropdown'),
                          label: 'Status',
                          value: effectiveStatus,
                          items: statusOptions,
                          onChanged: (v) => setState(() => _statusFilter = v),
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        SentryCard(
          key: const Key('reports_preview_table'),
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SectionHeader(
                title: 'Preview — ${_report.label}',
                subtitle: isReal && livePreviewAsync?.isLoading == true
                    ? 'Fetching live report rows…'
                    : '${previewRows.length > 1 ? previewRows.length - 1 : 0} row(s) matching filters.',
                trailing: isReal
                    ? TextButton.icon(
                        onPressed: () =>
                            ref.invalidate(_liveReportPreviewProvider(liveQuery)),
                        icon: const Icon(Icons.refresh_rounded, size: 17),
                        label: const Text('Reload'),
                      )
                    : null,
              ),
              const SizedBox(height: 12),
              if (isReal &&
                  livePreviewAsync?.isLoading == true &&
                  livePreviewAsync?.valueOrNull == null)
                const LinearProgressIndicator()
              else if (isReal && livePreviewAsync?.hasError == true)
                Callout(
                  tone: PillTone.err,
                  icon: Icons.error_outline_rounded,
                  title: 'Live report preview unavailable',
                  message: livePreviewAsync!.error.toString(),
                  action: OutlinedButton(
                    onPressed: () =>
                        ref.invalidate(_liveReportPreviewProvider(liveQuery)),
                    child: const Text('Retry'),
                  ),
                )
              else if (previewRows.length <= 1)
                const EmptyState(
                  icon: Icons.assessment_outlined,
                  title: 'No matching report rows',
                  message:
                      'Adjust your filters or wait for live telemetry to populate rows.',
                )
              else
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: DataTable(
                    columns: [
                      for (final h in previewRows.first)
                        DataColumn(
                          label: Text(
                            h,
                            style: SentryTheme.eyebrow(color: p.muted),
                          ),
                        ),
                    ],
                    rows: [
                      for (final row in previewRows.skip(1).take(15))
                        DataRow(
                          cells: [
                            for (final cell in row)
                              DataCell(
                                Text(
                                  cell,
                                  style: SentryTheme.mono(
                                    fontSize: 12.5,
                                    color: p.text,
                                  ),
                                ),
                              ),
                          ],
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        SentryCard(
          key: const Key('reports_export_history_table'),
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SectionHeader(
                title: 'Export history',
                trailing: ref.watch(appConfigProvider).isReal
                    ? TextButton(
                        onPressed: () {
                          final repo = ref.read(adminReportsRepositoryProvider);
                          showRecordInspector(context,
                              title: 'Recent exports',
                              load: () => repo.listExports(limit: 50),
                              content: (ctx, data) => recordList(
                                  data.map((job) => SentryRowTile(
                                          title:
                                              '${job.report} · ${job.format.toUpperCase()}',
                                          subtitle: job.status,
                                          actions: [
                                            if (job.status == 'ready')
                                              IconButton(
                                                  tooltip: 'Save export',
                                                  icon: const Icon(
                                                      Icons.download_outlined),
                                                  onPressed: () async {
                                                    try {
                                                      final dest =
                                                          await getSaveLocation(
                                                              suggestedName:
                                                                  'sentry-report.${job.format == 'pdf' ? 'pdf' : 'csv'}');
                                                      if (dest == null) {
                                                        return;
                                                      }
                                                      final response =
                                                          await repo
                                                              .downloadExport(
                                                                  job.exportId);
                                                      if (!response.ok ||
                                                          response.data ==
                                                              null) {
                                                        throw StateError(
                                                            'Download unavailable');
                                                      }
                                                      await File(dest.path)
                                                          .writeAsBytes(
                                                              response.data!);
                                                      if (ctx.mounted) {
                                                        showSentryToast(ctx,
                                                            'Report saved');
                                                      }
                                                    } catch (_) {
                                                      if (ctx.mounted) {
                                                        showSentryToast(ctx,
                                                            'Unable to save report',
                                                            tone: PillTone.err);
                                                      }
                                                    }
                                                  }),
                                          ])),
                                  empty: 'No export jobs.'));
                        },
                        child: const Text('Recent exports'))
                    : null,
                subtitle: 'CSV and PDF exports generated in this session.',
              ),
              const SizedBox(height: 12),
              if (ops.exportHistory.isEmpty)
                const EmptyState(
                  showBrandLogo: true,
                  icon: Icons.history_toggle_off_outlined,
                  title: 'No exports yet',
                  message:
                      'Use Export CSV or Export PDF above to download a report.',
                )
              else
                for (var i = 0; i < ops.exportHistory.length; i++) ...[
                  if (i > 0) Divider(color: p.line, height: 1),
                  SentryRowTile(
                    title:
                        '${ops.exportHistory[i].presetLabel} (${ops.exportHistory[i].format})',
                    subtitle:
                        'Exported by ${ops.exportHistory[i].exportedByUserCode} · ${ManilaTime.formatDateTime(ops.exportHistory[i].exportedAtUtc)}',
                    badges: [
                      StatusPill(
                        label: ops.exportHistory[i].format,
                        tone: PillTone.info,
                        monospace: true,
                      ),
                    ],
                    onTap: () => showDetailsSheet<void>(
                      context,
                      frosted: true,
                      title:
                          '${ops.exportHistory[i].presetLabel} (${ops.exportHistory[i].format})',
                      subtitle:
                          'Exported by ${ops.exportHistory[i].exportedByUserCode}',
                      builder: (ctx) => Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          KeyValueRow(
                            label: 'Export ID',
                            value: ops.exportHistory[i].exportId,
                            mono: true,
                          ),
                          KeyValueRow(
                            label: 'Filters applied',
                            value: ops.exportHistory[i].filterSummary,
                            mono: true,
                          ),
                          KeyValueRow(
                            label: 'Generated at',
                            value: ManilaTime.formatDateTime(
                                ops.exportHistory[i].exportedAtUtc),
                            mono: true,
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildDropdownFilter({
    required Key key,
    required String label,
    required String value,
    required List<String> items,
    required ValueChanged<String> onChanged,
  }) {
    return SizedBox(
      width: 170,
      child: DropdownButtonFormField<String>(
        key: key,
        initialValue: items.contains(value) ? value : items.first,
        isExpanded: true,
        decoration: InputDecoration(labelText: label),
        items: [
          for (final item in items)
            DropdownMenuItem(
              value: item,
              child: Text(
                item,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
        ],
        onChanged: (v) {
          if (v != null) {
            onChanged(v);
          }
        },
      ),
    );
  }

  List<List<String>> _buildLivePreviewRows(
    ContractReportType report,
    Map<String, dynamic> payload,
  ) {
    final dynamic candidate = payload['rows'] ??
        payload['items'] ??
        payload[report.wireValue] ??
        payload['data'];
    if (candidate is! List || candidate.isEmpty) {
      return const [];
    }
    final maps = candidate.whereType<Map>().toList();
    if (maps.isEmpty) {
      return const [];
    }
    final cols = maps.first.keys.take(6).map((k) => k.toString()).toList();
    return [
      cols,
      for (final row in maps)
        [
          for (final col in cols)
            row[col] == null ? '—' : row[col].toString(),
        ],
    ];
  }

  List<List<String>> _buildPreviewRows(
    ContractReportType report,
    SentrySystemState sys,
    dynamic ops,
    String statusFilter,
  ) {
    switch (report) {
      case ContractReportType.parking:
        final summaries = sys.computeLotSummaries().where(
              (l) => _lotFilter == 'All' || l.lotCode == _lotFilter,
            );
        return [
          const [
            'Lot',
            'Campus Label',
            'Formal Bays',
            'Free',
            'Occupied',
            'Held'
          ],
          for (final l in summaries)
            [
              l.lotCode,
              l.lotName,
              '${l.totalSpaces}',
              '${l.trulyAvailableSpaces}',
              '${l.physicalOccupied}',
              '${l.allocationHeld}',
            ],
        ];
      case ContractReportType.access:
        final visits = sys.visits.where((v) {
          if (_lotFilter != 'All' && v.lotCode != _lotFilter) {
            return false;
          }
          return true;
        });
        return [
          const [
            'Visit',
            'Driver (Masked)',
            'Vehicle',
            'Bay',
            'Status',
            'Entered'
          ],
          for (final v in visits)
            [
              v.visitCode,
              maskIdentifierForReport(v.userCode),
              v.vehicleCode,
              v.spaceCode ?? 'Pending',
              v.status,
              ManilaTime.formatDateTime(v.enteredAtUtc),
            ],
        ];
      case ContractReportType.devices:
        return [
          const ['Code', 'Producer', 'Kind', 'Location', 'Status'],
          for (final d in sys.devices)
            [
              d.deviceCode,
              d.producerId,
              d.deviceType,
              d.locationLabel,
              d.effectiveStatus(),
            ],
        ];
      case ContractReportType.guards:
        return [
          const ['Code', 'Guard', 'Station', 'Status'],
          for (final g in ops.guardAccounts)
            [
              g.userCode,
              g.fullName,
              g.assignedStation,
              g.isActive ? 'active' : 'inactive',
            ],
        ];
      case ContractReportType.rfid:
        return [
          const ['Tag ID', 'RFID UID', 'Vehicle', 'User', 'Status'],
          for (final t in ops.rfidTags.where(
            (t) => statusFilter == 'All' || t.status == statusFilter,
          ))
            [
              t.tagId,
              t.rfidUid,
              t.assignedVehicleCode ?? 'Unassigned',
              t.assignedUserCode ?? '—',
              t.status,
            ],
        ];
      case ContractReportType.vehicles:
        final rows = <List<String>>[
          const ['User (Masked)', 'Role', 'Vehicle', 'Plate / RFID', 'Status'],
        ];
        for (final u in sys.participantDirectory) {
          if (_roleFilter != 'All' && u.roleCode != _roleFilter) {
            continue;
          }
          for (final v in u.vehicles) {
            if (statusFilter != 'All' && v.approvalStatus != statusFilter) {
              continue;
            }
            rows.add([
              maskIdentifierForReport(u.email),
              u.roleCode,
              v.vehicleType,
              v.plateNumberDisplay ?? v.rfidUid ?? v.vehicleCode,
              v.approvalStatus,
            ]);
          }
        }
        return rows;
      case ContractReportType.users:
        return [
          const [
            'Code',
            'Identifier (Masked)',
            'Role',
            'Face Status',
            'Account'
          ],
          for (final u in sys.participantDirectory.where((u) {
            if (_roleFilter != 'All' && u.roleCode != _roleFilter) return false;
            if (statusFilter != 'All' && u.status != statusFilter) return false;
            return true;
          }))
            [
              u.userCode,
              maskIdentifierForReport(u.email),
              u.roleCode,
              u.faceEnrolled ? 'enrolled' : 'not_enrolled',
              u.status,
            ],
        ];
      case ContractReportType.guests:
        final reqs = ops.guestVisitRequests.where(
          (g) => statusFilter == 'All' || g.status == statusFilter,
        );
        return [
          const ['Guest', 'Contact (Masked)', 'Host', 'Plate', 'Status'],
          for (final g in reqs)
            [
              g.guestFullName,
              maskIdentifierForReport(g.guestEmail),
              g.hostName,
              g.plateNumber,
              g.status,
            ],
        ];
      case ContractReportType.cases:
        final cases = sys.reviewQueue.where((c) {
          if (statusFilter == 'open' && c.isResolved) return false;
          if (statusFilter == 'resolved' && !c.isResolved) return false;
          return true;
        });
        return [
          const ['Case', 'Plate / ID', 'Reason', 'Outcome', 'Status'],
          for (final c in cases)
            [
              c.reviewCaseId,
              c.plateText ?? c.rfidUid ?? 'Unknown',
              c.reasonMessage,
              c.outcome,
              c.isResolved ? (c.resolvedAction ?? 'resolved') : 'open',
            ],
        ];
    }
  }

  Future<void> _exportReport(
    String format,
    List<List<String>> rows,
    dynamic actor,
    String effectiveStatus,
  ) async {
    setState(() {
      _isExporting = true;
      _exportIsError = false;
      _exportFeedback = null;
    });

    final ext = format.toLowerCase();
    var fileName =
        'sentry_${_report.wireValue}_${DateTime.now().millisecondsSinceEpoch}.$ext';
    final config = ref.read(appConfigProvider);
    Uint8List? bytes;

    if (config.isReal) {
      final reportsRepo = ref.read(adminReportsRepositoryProvider);
      final reqRes = await reportsRepo.requestExport(
        report: _report,
        request: AdminReportExportRequest(
          format: ext,
          lot: _lotFilter == 'All' ? null : _lotFilter,
          role: _roleFilter == 'All' ? null : _roleFilter,
          status: _report.supportsStatusFilter && effectiveStatus != 'All'
              ? effectiveStatus
              : null,
        ),
      );
      if (!mounted) return;
      if (!reqRes.ok || reqRes.data == null) {
        setState(() {
          _isExporting = false;
          _exportIsError = true;
          _exportFeedback =
              '${reqRes.error?.code ?? 'EXPORT_FAILED'}: ${reqRes.error?.message ?? 'Unable to queue report export.'} [Request ID: ${reqRes.meta.requestId}]';
        });
        return;
      }
      final polled =
          await reportsRepo.pollAndDownloadExport(reqRes.data!.exportId);
      if (!mounted) return;
      if (!polled.ok || polled.data == null) {
        setState(() {
          _isExporting = false;
          _exportIsError = true;
          _exportFeedback =
              '${polled.error?.code ?? 'EXPORT_DOWNLOAD_FAILED'}: ${polled.error?.message ?? 'Export download failed.'} [Request ID: ${polled.meta.requestId}]';
        });
        return;
      }
      bytes = polled.data!.bytes;
      if (polled.data!.job.fileName != null &&
          polled.data!.job.fileName!.isNotEmpty) {
        fileName = polled.data!.job.fileName!;
      }
    } else {
      if (ext == 'csv') {
        final csvText = rows
            .map((r) => r.map((c) => '"${c.replaceAll('"', '""')}"').join(','))
            .join('\r\n');
        bytes = Uint8List.fromList(utf8.encode('$csvText\r\n'));
      } else {
        final now = DateTime.now().toUtc();
        bytes = LocalReportGenerator.generatePdfBytes(
          scope: ReportExportScope.parkingUtilization,
          state: ref.read(sentryScenarioProvider),
          dateFromUtc: now.subtract(const Duration(days: 7)),
          dateToUtc: now,
        );
      }
    }

    String? savedPath;
    final override = ref.read(reportSaveFileOverrideProvider);
    if (override != null) {
      savedPath = await override(fileName, bytes);
    } else {
      final location = await getSaveLocation(suggestedName: fileName);
      if (location != null) {
        await File(location.path).writeAsBytes(bytes);
        savedPath = location.path;
      }
    }

    if (!mounted) return;
    if (savedPath != null) {
      final summary =
          'Window=$_dateWindow, Lot=$_lotFilter, Role=$_roleFilter${_report.supportsStatusFilter ? ', Status=$effectiveStatus' : ''}';
      ref.read(desktopOpsControllerProvider.notifier).recordReportExport(
            presetLabel: _report.label,
            format: format,
            filterSummary: summary,
            actor: actor,
          );
    }
    setState(() {
      _isExporting = false;
      _exportIsError = false;
      _exportFeedback = savedPath != null
          ? 'Saved ${format.toUpperCase()} report to $savedPath (${bytes!.length} bytes).'
          : 'Export cancelled.';
    });
  }
}
