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
import '../../../core/widgets/ui/record_inspector.dart';
import '../../../core/widgets/ui/sentry_ui.dart';
import '../../../shared/fixtures/scenario_simulator.dart';
import '../../../shared/models/contract_1_1_0_models.dart';
import '../../../shared/models/parking_models.dart';
import '../../../shared/models/spec_2026_models.dart';
import '../../access_logs/presentation/report_export_dialog.dart';
import '../data/admin_reports_repository.dart';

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

/// Admin-only `Reports` workspace:
/// - Defaults to `All reports` (no implicit pre-filtering) and dynamically
///   hides unrelated report sections as report type, date, lot, role, or status
///   filters are narrowed.
class ReportsScreen extends ConsumerStatefulWidget {
  const ReportsScreen({super.key});

  @override
  ConsumerState<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends ConsumerState<ReportsScreen> {
  ContractReportType? _selectedReport;
  String _dateWindow = 'All dates';
  String _lotFilter = 'All';
  String _roleFilter = 'All';
  String _statusFilter = 'All';
  bool _isExporting = false;
  String? _exportFeedback;
  bool _exportIsError = false;

  bool get _hasActiveFilters =>
      _selectedReport != null ||
      _dateWindow != 'All dates' ||
      _lotFilter != 'All' ||
      _roleFilter != 'All' ||
      _statusFilter != 'All';

  void _selectReport(ContractReportType? next) {
    setState(() {
      _selectedReport = next;
      _statusFilter = 'All';
      _exportFeedback = null;
      _exportIsError = false;
    });
  }

  void _resetFilters() {
    setState(() {
      _selectedReport = null;
      _dateWindow = 'All dates';
      _lotFilter = 'All';
      _roleFilter = 'All';
      _statusFilter = 'All';
      _exportFeedback = null;
      _exportIsError = false;
    });
  }

  bool _matchesDateWindow(DateTime? timestampUtc) {
    if (_dateWindow == 'All dates' || timestampUtc == null) return true;
    final now = DateTime.now().toUtc();
    final cutoff = switch (_dateWindow) {
      'Today' => now.subtract(const Duration(hours: 24)),
      'Last 7 Days' => now.subtract(const Duration(days: 7)),
      _ => now.subtract(const Duration(days: 30)),
    };
    return timestampUtc.isAfter(cutoff);
  }

  bool _reportMatchesScope(ContractReportType report) {
    if (_selectedReport != null && report != _selectedReport) {
      return false;
    }
    if (_lotFilter != 'All') {
      if (report != ContractReportType.parking &&
          report != ContractReportType.access) {
        return false;
      }
    }
    if (_roleFilter != 'All') {
      final matchesRoleReport = report == ContractReportType.users ||
          report == ContractReportType.vehicles ||
          (_roleFilter == 'guard' && report == ContractReportType.guards) ||
          (_roleFilter == 'guest' && report == ContractReportType.guests);
      if (!matchesRoleReport) {
        return false;
      }
    }
    return true;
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
    final isReal = ref.watch(appConfigProvider).isReal;

    final statusOptions = <String>[
      'All',
      if (_selectedReport != null) ..._selectedReport!.allowedStatuses,
    ];
    final effectiveStatus =
        statusOptions.contains(_statusFilter) ? _statusFilter : 'All';

    final candidateReports =
        ContractReportType.values.where(_reportMatchesScope).toList();
    final mockSections = <ContractReportType, List<List<String>>>{};
    if (!isReal) {
      for (final report in candidateReports) {
        final rows = _buildPreviewRows(report, sysState, ops, effectiveStatus);
        if (_selectedReport != null || !_hasActiveFilters || rows.length > 1) {
          mockSections[report] = rows;
        }
      }
    }
    final visibleReports =
        isReal ? candidateReports : mockSections.keys.toList();

    final liveQuery = _selectedReport == null
        ? null
        : (
            report: _selectedReport!,
            lot: _lotFilter,
            role: _roleFilter,
            status: effectiveStatus,
          );
    final livePreviewAsync =
        isReal && liveQuery != null
            ? ref.watch(_liveReportPreviewProvider(liveQuery))
            : null;
    final singleReportRows = _selectedReport == null
        ? const <List<String>>[]
        : isReal
            ? (livePreviewAsync?.valueOrNull != null
                ? _buildLivePreviewRows(
                    _selectedReport!,
                    livePreviewAsync!.valueOrNull!,
                  )
                : const <List<String>>[])
            : (mockSections[_selectedReport!] ?? const <List<String>>[]);

    return ScreenScaffold(
      children: [
        PageIntro(
          title: 'Reports',
          subtitle:
              'Showing all ${ContractReportType.values.length} campus reports by default — apply filters to hide unrelated sections.',
          actions: [
            if (isReal)
              TextButton.icon(
                icon: const Icon(Icons.bookmarks_outlined),
                label: const Text('Saved presets'),
                onPressed: () => _openSavedPresetsSheet(
                  context,
                  effectiveStatus: effectiveStatus,
                ),
              ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  key: const Key('reports_export_csv_btn'),
                  onPressed: _isExporting || visibleReports.isEmpty
                      ? null
                      : () => _exportCurrentSelection(
                            format: 'csv',
                            visibleReports: visibleReports,
                            mockSections: mockSections,
                            singleLiveRows: singleReportRows,
                            actor: profile,
                            effectiveStatus: effectiveStatus,
                          ),
                  icon: const Icon(Icons.table_chart_outlined, size: 17),
                  label: const Text('Export CSV'),
                ),
                FilledButton.icon(
                  key: const Key('reports_export_pdf_btn'),
                  onPressed: _isExporting || visibleReports.isEmpty
                      ? null
                      : () => _exportCurrentSelection(
                            format: 'pdf',
                            visibleReports: visibleReports,
                            mockSections: mockSections,
                            singleLiveRows: singleReportRows,
                            actor: profile,
                            effectiveStatus: effectiveStatus,
                          ),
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

        // Unified filter bar: Report type lives alongside Date range, Lot, Role, and Status
        SentryCard(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                runAlignment: WrapAlignment.center,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 12,
                runSpacing: 8,
                children: [
                  Text(
                    'FILTERS',
                    style: SentryTheme.eyebrow(color: p.muted),
                  ),
                  Wrap(
                    alignment: WrapAlignment.end,
                    spacing: 10,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      StatusPill(
                        key: const Key('reports_visible_count_pill'),
                        label:
                            'Showing ${visibleReports.length} of ${ContractReportType.values.length} reports',
                        tone: visibleReports.length ==
                                ContractReportType.values.length
                            ? PillTone.neutral
                            : PillTone.crimson,
                      ),
                      if (_hasActiveFilters)
                        TextButton.icon(
                          key: const Key('reports_reset_filters_btn'),
                          onPressed: _resetFilters,
                          icon: const Icon(Icons.restart_alt_rounded, size: 17),
                          label: const Text('Reset filters'),
                        ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 12,
                runSpacing: 12,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SizedBox(
                    width: 220,
                    child: DropdownButtonFormField<ContractReportType?>(
                      key: const Key('report_selector'),
                      initialValue: _selectedReport,
                      isExpanded: true,
                      selectedItemBuilder: (_) => [
                        const Align(
                          alignment: Alignment.centerLeft,
                          child: Text(
                            'All reports',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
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
                        const DropdownMenuItem<ContractReportType?>(
                          value: null,
                          child: Text(
                            'All reports',
                            key: Key('report_preset_all'),
                          ),
                        ),
                        for (final report in ContractReportType.values)
                          DropdownMenuItem<ContractReportType?>(
                            value: report,
                            child: Text(
                              report.label,
                              key: Key('report_preset_${report.wireValue}'),
                            ),
                          ),
                      ],
                      onChanged: _selectReport,
                    ),
                  ),
                  _buildDropdownFilter(
                    key: const Key('report_date_window_dropdown'),
                    label: 'Date range',
                    value: _dateWindow,
                    items: const [
                      'All dates',
                      'Today',
                      'Last 7 Days',
                      'Last 30 Days',
                    ],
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
                    itemLabel: StatusPill.humanize,
                    onChanged: (v) => setState(() => _roleFilter = v),
                  ),
                  if (_selectedReport?.supportsStatusFilter ?? false)
                    _buildDropdownFilter(
                      key: const Key('report_status_dropdown'),
                      label: 'Status',
                      value: effectiveStatus,
                      items: statusOptions,
                      onChanged: (v) => setState(() => _statusFilter = v),
                    ),
                ],
              ),
            ],
          ),
        ),

        const SizedBox(height: 18),

        KeyedSubtree(
          key: const Key('reports_preview_table'),
          child: visibleReports.isEmpty
              ? SentryCard(
                  padding: const EdgeInsets.all(24),
                  child: EmptyState(
                    icon: Icons.filter_alt_off_outlined,
                    title: 'No reports match these filters',
                    message:
                        'No report matches the current combination of type, lot, role, or status filters.',
                    action: OutlinedButton.icon(
                      onPressed: _resetFilters,
                      icon: const Icon(Icons.restart_alt_rounded, size: 17),
                      label: const Text('Show all reports'),
                    ),
                  ),
                )
              : isReal
                  ? _buildRealReportsBody(
                      context,
                      p,
                      visibleReports,
                      livePreviewAsync,
                      liveQuery,
                      singleReportRows,
                      profile,
                      effectiveStatus,
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (var idx = 0; idx < visibleReports.length; idx++) ...[
                          if (idx > 0) const SizedBox(height: 14),
                          _buildMockReportSectionCard(
                            context,
                            p,
                            visibleReports[idx],
                            mockSections[visibleReports[idx]] ?? const [],
                            singleFocused: visibleReports.length == 1,
                            actor: profile,
                            effectiveStatus: effectiveStatus,
                          ),
                        ],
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
                trailing: isReal
                    ? Wrap(
                        spacing: 4,
                        children: [
                          TextButton(
                            onPressed: () {
                              final repo =
                                  ref.read(adminReportsRepositoryProvider);
                              showRecordInspector(
                                context,
                                title: 'Report runs',
                                load: () => repo.listReportRuns(limit: 50),
                                content: (ctx, data) {
                                  final rawRuns =
                                      data['runs'] ?? data['items'] ?? const [];
                                  final runs = rawRuns is List
                                      ? rawRuns
                                          .whereType<Map>()
                                          .map(Map<String, dynamic>.from)
                                          .toList()
                                      : const <Map<String, dynamic>>[];
                                  return recordList(
                                    runs.map((run) {
                                      final reportName =
                                          run['report']?.toString() ??
                                              run['run_id']?.toString() ??
                                              'Report run';
                                      final format = run['format']?.toString();
                                      final status =
                                          run['status']?.toString() ??
                                              'completed';
                                      final created = run['created_at']
                                          ?.toString();
                                      return SentryRowTile(
                                        title: format == null
                                            ? reportName
                                            : '$reportName · ${format.toUpperCase()}',
                                        subtitle: created == null
                                            ? status
                                            : '$status · $created',
                                      );
                                    }),
                                    empty: 'No report runs recorded.',
                                  );
                                },
                              );
                            },
                            child: const Text('Report runs'),
                          ),
                          TextButton(
                            onPressed: () {
                              final repo =
                                  ref.read(adminReportsRepositoryProvider);
                              showRecordInspector(
                                context,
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
                                                        'sentry-report.${job.format == 'pdf' ? 'pdf' : 'csv'}',
                                                  );
                                                  if (dest == null) {
                                                    return;
                                                  }
                                                  final response = await repo
                                                      .downloadExport(
                                                          job.exportId);
                                                  if (!response.ok ||
                                                      response.data == null) {
                                                    throw StateError(
                                                        'Download unavailable');
                                                  }
                                                  await File(dest.path)
                                                      .writeAsBytes(
                                                          response.data!);
                                                  if (ctx.mounted) {
                                                    showSentryToast(
                                                        ctx, 'Report saved');
                                                  }
                                                } catch (_) {
                                                  if (ctx.mounted) {
                                                    showSentryToast(
                                                      ctx,
                                                      'Unable to save report',
                                                      tone: PillTone.err,
                                                    );
                                                  }
                                                }
                                              },
                                            ),
                                        ],
                                      )),
                                  empty: 'No export jobs.',
                                ),
                              );
                            },
                            child: const Text('Recent exports'),
                          ),
                        ],
                      )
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

  Widget _buildRealReportsBody(
    BuildContext context,
    SentryPalette p,
    List<ContractReportType> visibleReports,
    AsyncValue<Map<String, dynamic>>? livePreviewAsync,
    _LiveReportQuery? liveQuery,
    List<List<String>> singleReportRows,
    dynamic actor,
    String effectiveStatus,
  ) {
    if (_selectedReport != null) {
      final report = _selectedReport!;
      return SentryCard(
        key: Key('report_section_${report.wireValue}'),
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SectionHeader(
              title: report.label,
              subtitle: livePreviewAsync?.isLoading == true
                  ? 'Fetching live report rows…'
                  : '${singleReportRows.length > 1 ? singleReportRows.length - 1 : 0} row(s) matching filters.',
              trailing: TextButton.icon(
                onPressed: liveQuery == null
                    ? null
                    : () =>
                        ref.invalidate(_liveReportPreviewProvider(liveQuery)),
                icon: const Icon(Icons.refresh_rounded, size: 17),
                label: const Text('Reload'),
              ),
            ),
            const SizedBox(height: 12),
            if (livePreviewAsync?.isLoading == true &&
                livePreviewAsync?.valueOrNull == null)
              const LinearProgressIndicator()
            else if (livePreviewAsync?.hasError == true)
              Callout(
                tone: PillTone.err,
                icon: Icons.error_outline_rounded,
                title: 'Live report preview unavailable',
                message: livePreviewAsync!.error.toString(),
                action: OutlinedButton(
                  onPressed: liveQuery == null
                      ? null
                      : () =>
                          ref.invalidate(_liveReportPreviewProvider(liveQuery)),
                  child: const Text('Retry'),
                ),
              )
            else if (singleReportRows.length <= 1)
              const EmptyState(
                icon: Icons.assessment_outlined,
                title: 'No matching report rows',
                message:
                    'Adjust your filters or wait for live telemetry to populate rows.',
              )
            else
              _buildDataTable(p, singleReportRows, maxRows: 15),
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < visibleReports.length; i++) ...[
          if (i > 0) const SizedBox(height: 12),
          Builder(
            builder: (context) {
              final report = visibleReports[i];
              return SentryCard(
                key: Key('report_section_${report.wireValue}'),
                padding: const EdgeInsets.all(18),
                child: SentryRowTile(
                  title: report.label,
                  subtitle: _reportDescription(report),
                  actions: [
                    OutlinedButton.icon(
                      onPressed: () => _selectReport(report),
                      icon: const Icon(Icons.visibility_outlined, size: 16),
                      label: const Text('Preview rows'),
                    ),
                    OutlinedButton(
                      onPressed: _isExporting
                          ? null
                          : () => _exportSingleReport(
                                report: report,
                                format: 'csv',
                                rows: const [],
                                actor: actor,
                                effectiveStatus: effectiveStatus,
                              ),
                      child: const Text('CSV'),
                    ),
                    FilledButton(
                      onPressed: _isExporting
                          ? null
                          : () => _exportSingleReport(
                                report: report,
                                format: 'pdf',
                                rows: const [],
                                actor: actor,
                                effectiveStatus: effectiveStatus,
                              ),
                      child: const Text('PDF'),
                    ),
                  ],
                ),
              );
            },
          ),
        ],
      ],
    );
  }

  Widget _buildMockReportSectionCard(
    BuildContext context,
    SentryPalette p,
    ContractReportType report,
    List<List<String>> rows, {
    required bool singleFocused,
    required dynamic actor,
    required String effectiveStatus,
  }) {
    final rowCount = rows.length > 1 ? rows.length - 1 : 0;
    return SentryCard(
      key: Key('report_section_${report.wireValue}'),
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeader(
            title: report.label,
            subtitle:
                '${_reportDescription(report)} · $rowCount matching row(s)',
            trailing: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 300),
              child: Wrap(
                spacing: 8,
                runSpacing: 6,
                alignment: WrapAlignment.end,
                children: [
                if (!singleFocused)
                  TextButton(
                    key: Key('report_focus_${report.wireValue}'),
                    onPressed: () => _selectReport(report),
                    child: const Text('Focus report'),
                  ),
                OutlinedButton(
                  onPressed: _isExporting || rowCount == 0
                      ? null
                      : () => _exportSingleReport(
                            report: report,
                            format: 'csv',
                            rows: rows,
                            actor: actor,
                            effectiveStatus: effectiveStatus,
                          ),
                  child: const Text('CSV'),
                ),
                OutlinedButton(
                  onPressed: _isExporting || rowCount == 0
                      ? null
                      : () => _exportSingleReport(
                            report: report,
                            format: 'pdf',
                            rows: rows,
                            actor: actor,
                            effectiveStatus: effectiveStatus,
                          ),
                  child: const Text('PDF'),
                ),
              ],
            ),
            ),
          ),
          const SizedBox(height: 12),
          if (rowCount == 0)
            const EmptyState(
              icon: Icons.assessment_outlined,
              title: 'No matching rows',
              message: 'Try adjusting the filters above.',
            )
          else
            _buildDataTable(p, rows, maxRows: singleFocused ? 15 : 5),
        ],
      ),
    );
  }

  Widget _buildDataTable(
    SentryPalette p,
    List<List<String>> rows, {
    required int maxRows,
  }) {
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: ConstrainedBox(
          constraints: BoxConstraints(minWidth: constraints.maxWidth),
          child: DataTable(
        columns: [
          for (final h in rows.first)
            DataColumn(
              label: Text(
                h,
                style: SentryTheme.eyebrow(color: p.muted),
              ),
            ),
        ],
        rows: [
          for (final row in rows.skip(1).take(maxRows))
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
      ),
    );
  }

  String _reportDescription(ContractReportType report) {
    return switch (report) {
      ContractReportType.access => 'Campus gate entry and exit stays',
      ContractReportType.cases => 'Gate review cases and guard outcomes',
      ContractReportType.devices => 'Camera, RFID, and barrier device health',
      ContractReportType.guards => 'Security guard roster and gate assignments',
      ContractReportType.guests => 'Guest visit requests and pass status',
      ContractReportType.parking => 'Lot B1–B5 capacity and bay utilization',
      ContractReportType.rfid => 'Registered RFID tags and assignments',
      ContractReportType.users => 'Directory accounts and enrollment state',
      ContractReportType.vehicles => 'Registered cars and motorcycles',
    };
  }

  Widget _buildDropdownFilter({
    required Key key,
    required String label,
    required String value,
    required List<String> items,
    required ValueChanged<String> onChanged,
    String Function(String)? itemLabel,
  }) {
    return SizedBox(
      width: 170,
      child: DropdownButtonFormField<String>(
        key: key,
        initialValue: items.contains(value) ? value : items.first,
        isExpanded: true,
        decoration: InputDecoration(labelText: label, isDense: true),
        items: [
          for (final item in items)
            DropdownMenuItem(
              value: item,
              child: Text(
                itemLabel != null ? itemLabel(item) : item,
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
          if (!_matchesDateWindow(v.enteredAtUtc)) {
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
          const ['Code', 'Device', 'Kind', 'Location', 'Status'],
          for (final d in sys.devices)
            [
              d.deviceCode,
              d.displayName
                  .replaceAll(RegExp(r'\s*\([^)]*(?:YOLO|OCR|ArcFace)[^)]*\)'), '')
                  .trim(),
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
        final reqs = ops.guestVisitRequests.where((g) {
          if (statusFilter != 'All' && g.status != statusFilter) return false;
          if (!_matchesDateWindow(g.windowStartUtc)) return false;
          return true;
        });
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
              c.reasonCode.replaceAll('_', ' ').toLowerCase(),
              c.outcome,
              c.isResolved ? (c.resolvedAction ?? 'resolved') : 'open',
            ],
        ];
    }
  }

  Future<void> _exportCurrentSelection({
    required String format,
    required List<ContractReportType> visibleReports,
    required Map<ContractReportType, List<List<String>>> mockSections,
    required List<List<String>> singleLiveRows,
    required dynamic actor,
    required String effectiveStatus,
  }) async {
    if (_selectedReport != null) {
      await _exportSingleReport(
        report: _selectedReport!,
        format: format,
        rows: singleLiveRows,
        actor: actor,
        effectiveStatus: effectiveStatus,
      );
      return;
    }

    if (ref.read(appConfigProvider).isReal) {
      await _exportSingleReport(
        report: visibleReports.first,
        format: format,
        rows: const [],
        actor: actor,
        effectiveStatus: effectiveStatus,
      );
      return;
    }

    final combinedRows = <List<String>>[
      const ['Report', 'Details'],
      for (final r in visibleReports)
        for (final row in (mockSections[r] ?? const <List<String>>[]).skip(1))
          [r.label, row.join(' | ')],
    ];
    await _exportCombinedMockReport(
      format: format,
      rows: combinedRows,
      actor: actor,
      visibleCount: visibleReports.length,
    );
  }

  Future<void> _exportCombinedMockReport({
    required String format,
    required List<List<String>> rows,
    required dynamic actor,
    required int visibleCount,
  }) async {
    setState(() {
      _isExporting = true;
      _exportIsError = false;
      _exportFeedback = null;
    });

    final ext = format.toLowerCase();
    final fileName =
        'sentry_all_reports_${DateTime.now().millisecondsSinceEpoch}.$ext';
    final Uint8List bytes;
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
      ref.read(desktopOpsControllerProvider.notifier).recordReportExport(
            presetLabel: 'All reports ($visibleCount)',
            format: format,
            filterSummary:
                'Window=$_dateWindow, Lot=$_lotFilter, Role=$_roleFilter',
            actor: actor,
          );
    }
    setState(() {
      _isExporting = false;
      _exportIsError = false;
      _exportFeedback = savedPath != null
          ? 'Saved ${format.toUpperCase()} bundle to $savedPath (${bytes.length} bytes).'
          : 'Export cancelled.';
    });
  }

  Future<void> _exportSingleReport({
    required ContractReportType report,
    required String format,
    required List<List<String>> rows,
    required dynamic actor,
    required String effectiveStatus,
  }) async {
    setState(() {
      _isExporting = true;
      _exportIsError = false;
      _exportFeedback = null;
    });

    final ext = format.toLowerCase();
    var fileName =
        'sentry_${report.wireValue}_${DateTime.now().millisecondsSinceEpoch}.$ext';
    final config = ref.read(appConfigProvider);
    Uint8List? bytes;

    if (config.isReal) {
      final reportsRepo = ref.read(adminReportsRepositoryProvider);
      final reqRes = await reportsRepo.requestExport(
        report: report,
        request: AdminReportExportRequest(
          format: ext,
          lot: _lotFilter == 'All' ? null : _lotFilter,
          role: _roleFilter == 'All' ? null : _roleFilter,
          status: report.supportsStatusFilter && effectiveStatus != 'All'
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
              '${reqRes.error?.code ?? 'EXPORT_FAILED'}: ${reqRes.error?.message ?? 'Unable to queue report export.'}';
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
              '${polled.error?.code ?? 'EXPORT_DOWNLOAD_FAILED'}: ${polled.error?.message ?? 'Export download failed.'}';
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
          'Window=$_dateWindow, Lot=$_lotFilter, Role=$_roleFilter${report.supportsStatusFilter ? ', Status=$effectiveStatus' : ''}';
      ref.read(desktopOpsControllerProvider.notifier).recordReportExport(
            presetLabel: report.label,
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

  Future<void> _openSavedPresetsSheet(
    BuildContext context, {
    required String effectiveStatus,
  }) async {
    final repo = ref.read(adminReportsRepositoryProvider);
    final selectedReport = _selectedReport;
    final currentFilters = <String, dynamic>{
      if (_lotFilter != 'All') 'lot': _lotFilter,
      if (_roleFilter != 'All') 'role': _roleFilter,
      if (selectedReport?.supportsStatusFilter == true &&
          effectiveStatus != 'All')
        'status': effectiveStatus,
    };

    await showDetailsSheet<void>(
      context,
      title: 'Saved presets',
      builder: (_) => _SavedPresetsSheetContent(
        repo: repo,
        currentReport: selectedReport,
        currentFilters: currentFilters,
        onApply: (type, filters) {
          setState(() {
            _selectedReport = type;
            _statusFilter = filters['status']?.toString() ?? 'All';
            _lotFilter = filters['lot']?.toString() ?? 'All';
            _roleFilter = filters['role']?.toString() ?? 'All';
            _exportFeedback = null;
          });
        },
      ),
    );
  }
}

class _SavedPresetsSheetContent extends StatefulWidget {
  final AdminReportsRepository repo;
  final ContractReportType? currentReport;
  final Map<String, dynamic> currentFilters;
  final void Function(ContractReportType type, Map<String, dynamic> filters)
      onApply;

  const _SavedPresetsSheetContent({
    required this.repo,
    required this.currentReport,
    required this.currentFilters,
    required this.onApply,
  });

  @override
  State<_SavedPresetsSheetContent> createState() =>
      _SavedPresetsSheetContentState();
}

class _SavedPresetsSheetContentState extends State<_SavedPresetsSheetContent> {
  late Future<ApiEnvelope<List<AdminReportPresetDto>>> _future =
      widget.repo.listPresets();
  bool _busy = false;

  void _reload() {
    setState(() {
      _future = widget.repo.listPresets();
    });
  }

  Future<void> _saveCurrentPreset() async {
    final report = widget.currentReport ?? ContractReportType.parking;
    final nameCtrl = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Save report preset'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Saves ${report.label} with active filters (${widget.currentFilters.isEmpty ? 'none' : widget.currentFilters.entries.map((e) => '${e.key}: ${e.value}').join(', ')}).',
            ),
            const SizedBox(height: 12),
            TextField(
              controller: nameCtrl,
              autofocus: true,
              decoration: const InputDecoration(
                labelText: 'Preset name',
                hintText: 'e.g. Morning Lot B1 check',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, nameCtrl.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    nameCtrl.dispose();
    if (name == null || name.isEmpty || !mounted) return;

    setState(() => _busy = true);
    final res = await widget.repo.createPreset(
      AdminReportPresetCreateRequest(
        name: name,
        report: report.wireValue,
        filters: widget.currentFilters,
      ),
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (!res.ok) {
      showSentryToast(
        context,
        res.error?.message ?? 'Unable to save preset',
        tone: PillTone.err,
      );
      return;
    }
    showSentryToast(context, 'Preset "$name" saved', tone: PillTone.ok);
    _reload();
  }

  Future<void> _deletePreset(AdminReportPresetDto preset) async {
    setState(() => _busy = true);
    final res = await widget.repo.deletePreset(preset.presetId);
    if (!mounted) return;
    setState(() => _busy = false);
    if (!res.ok) {
      showSentryToast(
        context,
        res.error?.message ?? 'Unable to delete preset',
        tone: PillTone.err,
      );
      return;
    }
    showSentryToast(context, 'Preset deleted');
    _reload();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: Alignment.centerRight,
          child: FilledButton.tonalIcon(
            onPressed: _busy ? null : _saveCurrentPreset,
            icon: const Icon(Icons.bookmark_add_outlined, size: 17),
            label: Text(
              widget.currentReport == null
                  ? 'Save (${ContractReportType.parking.label})'
                  : 'Save current preset',
            ),
          ),
        ),
        const SizedBox(height: 12),
        FutureBuilder<ApiEnvelope<List<AdminReportPresetDto>>>(
          future: _future,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const LinearProgressIndicator(
                semanticsLabel: 'Loading presets',
              );
            }
            final response = snapshot.data;
            final data = response?.data;
            if (response?.ok != true || data == null) {
              return EmptyState(
                icon: Icons.cloud_off_outlined,
                title: 'Presets unavailable',
                message: response?.error?.message ??
                    'Check the connection and try again.',
                action: OutlinedButton(
                  onPressed: _reload,
                  child: const Text('Retry'),
                ),
              );
            }
            return recordList(
              data.map((preset) {
                final type = ContractReportType.values
                    .where((r) => r.wireValue == preset.report)
                    .firstOrNull;
                final filters = preset.filters;
                final supported = filters.keys
                        .every((k) => ['status', 'lot', 'role'].contains(k)) &&
                    (filters['lot'] == null ||
                        kCampusParkingLots
                            .any((l) => l.lotCode == filters['lot'])) &&
                    (filters['role'] == null ||
                        ['student', 'faculty', 'staff', 'guard', 'guest']
                            .contains(filters['role'])) &&
                    (filters['status'] == null ||
                        type?.allowedStatuses.contains(filters['status']) ==
                            true);
                return SentryRowTile(
                  title: preset.name,
                  subtitle: type?.label ?? preset.report,
                  onTap: type == null || !supported
                      ? null
                      : () {
                          Navigator.pop(context);
                          widget.onApply(type, filters);
                        },
                  actions: [
                    IconButton(
                      tooltip: 'Delete preset',
                      icon: const Icon(Icons.delete_outline_rounded),
                      onPressed: _busy ? null : () => _deletePreset(preset),
                    ),
                  ],
                );
              }),
              empty: 'No saved report presets.',
            );
          },
        ),
      ],
    );
  }
}
