import '../../../core/widgets/ui/record_inspector.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../app/providers.dart';
import '../../../core/network/api_envelope.dart';
import '../../../core/theme/sentry_colors.dart';
import '../../../core/theme/sentry_theme.dart';
import '../../../core/widgets/ui/sentry_ui.dart';
import '../../../shared/models/audit_models.dart';

/// Admin-only `Audit` log explorer — searchable, role-filtered timeline of
/// authentication, password reset, slot overrides, guest decisions, and exports.
class AuditScreen extends ConsumerStatefulWidget {
  const AuditScreen({super.key});

  @override
  ConsumerState<AuditScreen> createState() => _AuditScreenState();
}

class _AuditScreenState extends ConsumerState<AuditScreen> {
  static const int _pageSize = 25;
  String _searchQuery = '';
  String _roleFilter = 'all';
  int _mockPage = 0;

  @override
  Widget build(BuildContext context) {
    final p = SentryPalette.of(context);
    final profile = ref.watch(authControllerProvider).profile;
    final isAdmin = profile?.role.isAdmin ?? false;
    if (!isAdmin) {
      return const ScreenScaffold(
        children: [
          PageIntro(
            title: 'Audit log',
            subtitle: 'Immutable administrative and security action history.',
          ),
          SizedBox(height: 18),
          RoleRestrictedPanel(
            featureName: 'System Security Audit Trail',
            minimumRole: 'administrator',
          ),
        ],
      );
    }

    if (ref.watch(appConfigProvider).isReal) {
      return const _LiveAudit();
    }
    final sysState = ref.watch(sentryScenarioProvider);
    final q = _searchQuery.trim().toLowerCase();
    final filtered = sysState.auditLogs.where((log) {
      if (_roleFilter != 'all' && log.actorRole != _roleFilter) {
        return false;
      }
      if (q.isEmpty) {
        return true;
      }
      return log.action.toLowerCase().contains(q) ||
          log.actorUserCode.toLowerCase().contains(q) ||
          log.resourceType.toLowerCase().contains(q) ||
          log.resourceId.toLowerCase().contains(q) ||
          log.summary.toLowerCase().contains(q);
    }).toList();

    return ScreenScaffold(
      children: [
        const PageIntro(
          title: 'Audit log',
          subtitle:
              'Immutable security & operational trail (password resets, Lot B1 manual overrides, guest decisions, exports, and device alerts).',
        ),
        const SizedBox(height: 18),
        SentryCard(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              LayoutBuilder(
                builder: (context, constraints) {
                  final wide = constraints.maxWidth >= 720;
                  final searchBox = SizedBox(
                    width: wide ? 320 : double.infinity,
                    child: TextField(
                      key: const Key('audit_search_field'),
                      decoration: const InputDecoration(
                        labelText: 'Search action, actor, resource, or summary',
                        prefixIcon: Icon(Icons.search_rounded),
                        isDense: true,
                      ),
                      onChanged: (v) => setState(() {
                        _searchQuery = v;
                        _mockPage = 0;
                      }),
                    ),
                  );
                  final chips = Wrap(
                    alignment: WrapAlignment.end,
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final role in const [
                        'all',
                        'administrator',
                        'guard',
                      ])
                        FilterChip(
                          key: Key('audit_role_filter_$role'),
                          label: Text(role == 'all' ? 'All roles' : role),
                          selected: _roleFilter == role,
                          onSelected: (_) => setState(() {
                            _roleFilter = role;
                            _mockPage = 0;
                          }),
                        ),
                    ],
                  );
                  if (!wide) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        searchBox,
                        const SizedBox(height: 12),
                        Align(alignment: Alignment.centerRight, child: chips),
                      ],
                    );
                  }
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      searchBox,
                      const SizedBox(width: 14),
                      Expanded(
                        child: Align(
                          alignment: Alignment.centerRight,
                          child: chips,
                        ),
                      ),
                    ],
                  );
                },
              ),
              const SizedBox(height: 16),
              if (filtered.isEmpty)
                const EmptyState(
                  showBrandLogo: true,
                  icon: Icons.fact_check_outlined,
                  title: 'No matching audit entries',
                  message:
                      'Audit entries appear automatically as operators act on campus resources.',
                )
              else
                Builder(builder: (context) {
                  final total = filtered.length;
                  final totalPages =
                      total == 0 ? 1 : (total + _pageSize - 1) ~/ _pageSize;
                  final safePage = _mockPage.clamp(0, totalPages - 1);
                  final pageLogs = filtered
                      .skip(safePage * _pageSize)
                      .take(_pageSize)
                      .toList();
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var i = 0; i < pageLogs.length; i++) ...[
                        if (i > 0) Divider(color: p.line, height: 1),
                        _buildLogRow(context, p, pageLogs[i]),
                      ],
                      const SizedBox(height: 12),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          Text(
                            '${safePage * _pageSize + 1}–${((safePage + 1) * _pageSize).clamp(0, total)} of $total · Page ${safePage + 1} of $totalPages',
                            style: SentryTheme.mono(
                                fontSize: 12, color: p.muted),
                          ),
                          const SizedBox(width: 6),
                          IconButton(
                            tooltip: 'Previous page',
                            onPressed: safePage == 0
                                ? null
                                : () =>
                                    setState(() => _mockPage = safePage - 1),
                            icon: const Icon(Icons.chevron_left),
                          ),
                          IconButton(
                            tooltip: 'Next page',
                            onPressed: (safePage + 1) >= totalPages
                                ? null
                                : () =>
                                    setState(() => _mockPage = safePage + 1),
                            icon: const Icon(Icons.chevron_right),
                          ),
                        ],
                      ),
                    ],
                  );
                }),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildLogRow(
    BuildContext context,
    SentryPalette p,
    AuditLogDto log,
  ) {
    final prettyAction = log.action.replaceAll('_', ' ');
    return SentryRowTile(
      title: log.summary,
      subtitle:
          '${log.actorUserCode} (${log.actorRole}) · ${ManilaTime.formatDateTime(log.occurredAtUtc)}',
      badges: [
        StatusPill(
          label: prettyAction,
          tone: PillTone.info,
        ),
      ],
      onTap: () {
        showDetailsSheet<void>(
          context,
          frosted: true,
          title: prettyAction,
          subtitle: ManilaTime.formatDateTime(log.occurredAtUtc),
          builder: (ctx) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              KeyValueRow(
                  label: 'Actor',
                  value: '${log.actorUserCode} (${log.actorRole})',
                  mono: true),
              KeyValueRow(
                  label: 'Resource',
                  value: '${log.resourceType} · ${log.resourceId}',
                  mono: true),
              KeyValueRow(label: 'Summary', value: log.summary),
              const Divider(height: 22),
              KeyValueRow(label: 'Audit ID', value: log.auditId, mono: true),
              KeyValueRow(
                  label: 'Request ID', value: log.requestId, mono: true),
              KeyValueRow(
                  label: 'Actor UUID', value: log.actorUserId, mono: true),
            ],
          ),
        );
      },
    );
  }
}

typedef _AuditFilter = ({
  String? target,
  String? result,
  String? role,
  String query,
  int offset
});
final _facets = FutureProvider.autoDispose(
    (ref) => ref.watch(adminAuditSettingsRepositoryProvider).getAuditFacets());
final _entries = FutureProvider.autoDispose.family((ref, _AuditFilter f) => ref
    .watch(adminAuditSettingsRepositoryProvider)
    .listAudit(
        targetType: f.target,
        result: f.result,
        actorRole: f.role,
        q: f.query,
        limit: 50,
        offset: f.offset));

class _LiveAudit extends ConsumerStatefulWidget {
  const _LiveAudit();
  @override
  ConsumerState<_LiveAudit> createState() => _LiveAuditState();
}

class _LiveAuditState extends ConsumerState<_LiveAudit> {
  String? target, result, role;
  String query = '';
  int offset = 0;
  void filter(VoidCallback update) => setState(() {
        update();
        offset = 0;
      });
  @override
  Widget build(BuildContext context) {
    final facets = ref.watch(_facets);
    final args = (
      target: target,
      result: result,
      role: role,
      query: query,
      offset: offset
    );
    final entries = ref.watch(_entries(args));
    return ScreenScaffold(
      children: [
        const PageIntro(
          title: 'Audit log',
          subtitle: 'Security and administrative activity.',
        ),
        const SizedBox(height: 18),
        SentryCard(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                key: const Key('audit_search_field'),
                decoration: const InputDecoration(
                  labelText: 'Search audit log',
                  hintText: 'Press Enter to search',
                  prefixIcon: Icon(Icons.search_rounded),
                ),
                onSubmitted: (v) => filter(() => query = v.trim()),
                onChanged: (v) {
                  if (v.isEmpty && query.isNotEmpty) {
                    filter(() => query = '');
                  }
                },
              ),
              const SizedBox(height: 12),
              Align(
                alignment: Alignment.centerRight,
                child: Wrap(
                  alignment: WrapAlignment.end,
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final r in [null, 'administrator', 'guard'])
                      FilterChip(
                        key: Key('audit_role_filter_${r ?? 'all'}'),
                        label: Text(r ?? 'All roles'),
                        selected: role == r,
                        onSelected: (_) => filter(() => role = r),
                      ),
                    for (final t
                        in facets.valueOrNull?.data?.targetTypes ?? <String>[])
                      FilterChip(
                        label: Text(StatusPill.humanize(t)),
                        selected: target == t,
                        onSelected: (v) => filter(() => target = v ? t : null),
                      ),
                    for (final r
                        in facets.valueOrNull?.data?.results ?? <String>[])
                      FilterChip(
                        label: Text(StatusPill.humanize(r)),
                        selected: result == r,
                        onSelected: (v) => filter(() => result = v ? r : null),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              entries.when(
                loading: () => const LinearProgressIndicator(),
                error: (_, __) => Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: () => ref.invalidate(_entries(args)),
                    child: const Text('Retry audit log'),
                  ),
                ),
                data: (response) {
                  if (!response.ok) {
                    return EmptyState(
                      icon: Icons.history,
                      title: 'Audit log unavailable',
                      message:
                          response.error?.message ?? 'Check the connection.',
                      action: OutlinedButton(
                        onPressed: () {
                          ref.invalidate(_entries(args));
                          ref.invalidate(_facets);
                        },
                        child: const Text('Retry'),
                      ),
                    );
                  }
                  final rows = response.data?.items ?? [];
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      recordList(
                        rows.map(
                          (entry) => SentryRowTile(
                            title: StatusPill.humanize(entry.action),
                            subtitle: entry.createdAtUtc == null
                                ? entry.actor
                                : ManilaTime.formatDateTime(
                                    entry.createdAtUtc!),
                            badges: [
                              if (entry.result != null &&
                                  entry.result!.trim().isNotEmpty)
                                StatusPill(
                                  label: StatusPill.humanize(entry.result),
                                  tone: PillTone.neutral,
                                ),
                            ],
                            onTap: () {
                              final repo = ref
                                  .read(adminAuditSettingsRepositoryProvider);
                              showRecordInspector(
                                context,
                                title: StatusPill.humanize(entry.action),
                                load: () => repo.getAuditDetail(entry.auditId),
                                content: (ctx, d) => Column(
                                  children: [
                                    KeyValueRow(
                                      label: 'Operator',
                                      value: d.actor ?? 'Unknown',
                                    ),
                                    KeyValueRow(
                                      label: 'Resource',
                                      value: d.targetType,
                                    ),
                                    KeyValueRow(
                                      label: 'Resource ID',
                                      value: d.targetId,
                                      mono: true,
                                    ),
                                    KeyValueRow(
                                      label: 'Result',
                                      value: d.result ?? 'Unknown',
                                    ),
                                    KeyValueRow(
                                      label: 'Audit ID',
                                      value: d.auditId,
                                      mono: true,
                                    ),
                                  ],
                                ),
                              );
                            },
                          ),
                        ),
                        empty: 'No matching audit entries',
                      ),
                      if (offset > 0 || rows.length == 50) ...[
                        const SizedBox(height: 12),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            OutlinedButton(
                              onPressed: offset == 0
                                  ? null
                                  : () => setState(() => offset -= 50),
                              child: const Text('Previous'),
                            ),
                            const SizedBox(width: 8),
                            OutlinedButton(
                              onPressed: rows.length < 50
                                  ? null
                                  : () => setState(() => offset += 50),
                              child: const Text('Next'),
                            ),
                          ],
                        ),
                      ],
                    ],
                  );
                },
              ),
            ],
          ),
        ),
      ],
    );
  }
}
