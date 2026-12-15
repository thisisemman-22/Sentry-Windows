import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../app/providers.dart';
import '../../../core/theme/sentry_colors.dart';
import '../../../core/theme/sentry_theme.dart';
import '../../../core/widgets/ui/record_inspector.dart';
import '../../../core/widgets/ui/sentry_ui.dart';
import '../../../shared/models/contract_1_1_0_models.dart';
import '../../../shared/models/spec_2026_models.dart';
import '../models/service_settings_models.dart';
import '../state/service_settings_controller.dart';

/// Admin-only `Settings` screen with inline tabs for System & Display,
/// AI Occupancy (`occupancy`), ALPR (`alpr`), and Facial Recognition (`face`)
/// backed by Contract 1.2.1 (`GET/PATCH /api/v1/admin/settings` & `/reset`).
class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  int _tab = 0;

  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      ref.read(serviceSettingsControllerProvider.notifier).load(silent: true);
    });
  }

  @override
  Widget build(BuildContext context) {
    final profile = ref.watch(authControllerProvider).profile;
    final isAdmin = profile?.role.isAdmin ?? false;
    if (!isAdmin) {
      return const ScreenScaffold(
        children: [
          PageIntro(
            title: 'Settings',
            subtitle: 'Access policies and AI service configuration.',
          ),
          SizedBox(height: 18),
          RoleRestrictedPanel(
            featureName: 'Backend System Settings',
            minimumRole: 'administrator',
          ),
        ],
      );
    }

    final ops = ref.watch(desktopOpsControllerProvider);
    final settings = ops.backendSettings;
    final svcState = ref.watch(serviceSettingsControllerProvider);
    final isReal = ref.watch(appConfigProvider).isReal;

    return ScreenScaffold(
      children: [
        PageIntro(
          title: 'Settings',
          subtitle: 'System policies and AI detection configuration.',
          actions: [
            if (isReal) ...[
              TextButton.icon(
                icon: const Icon(Icons.mail_outline_rounded),
                label: const Text('Email config'),
                onPressed: () {
                  final repo = ref.read(adminMonitoringRepositoryProvider);
                  showRecordInspector<AdminSystemEmailConfigDto>(
                    context,
                    title: 'System email configuration',
                    load: repo.getSystemEmailConfig,
                    content: (ctx, cfg) => Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        KeyValueRow(label: 'Provider', value: cfg.provider),
                        KeyValueRow(
                          label: 'From email',
                          value: cfg.fromEmail,
                          mono: true,
                        ),
                        KeyValueRow(
                          label: 'Allowed recipients',
                          value: cfg.allowedRecipients.isEmpty
                              ? 'None configured'
                              : cfg.allowedRecipients.join(', '),
                        ),
                        if (cfg.note != null && cfg.note!.isNotEmpty)
                          KeyValueRow(label: 'Note', value: cfg.note!),
                      ],
                    ),
                  );
                },
              ),
              TextButton.icon(
                icon: const Icon(Icons.history),
                label: const Text('Change history'),
                onPressed: () {
                  final repo = ref.read(adminAuditSettingsRepositoryProvider);
                  showRecordInspector(
                    context,
                    title: 'Settings history',
                    load: repo.getSettingsHistory,
                    content: (ctx, data) => recordList(
                      data.versions.map(
                        (v) => SentryRowTile(
                          title: 'Version ${v['version'] ?? '—'}',
                          subtitle:
                              (v['reason'] ?? v['summary'])?.toString(),
                        ),
                      ),
                      empty: 'No settings changes recorded.',
                    ),
                  );
                },
              ),
              OutlinedButton.icon(
                icon: const Icon(Icons.tune_rounded, size: 17),
                label: const Text('Edit display settings'),
                onPressed: () => _openDisplaySettingsDialog(context, ref),
              ),
            ],
            OutlinedButton.icon(
              key: const Key('settings_refresh_btn'),
              onPressed: () {
                ref
                    .read(desktopOpsControllerProvider.notifier)
                    .refreshRealOpsSnapshot();
                ref.read(serviceSettingsControllerProvider.notifier).load();
              },
              icon: const Icon(Icons.refresh_rounded, size: 17),
              label: const Text('Sync Settings'),
            ),
          ],
        ),
        const SizedBox(height: 14),
        SegmentTabs(
          keyPrefix: 'settings_tab',
          labels: const [
            'System & Display',
            'AI Occupancy',
            'ALPR',
            'Facial Recognition',
          ],
          icons: const [
            Icons.settings_outlined,
            Icons.local_parking_outlined,
            Icons.document_scanner_outlined,
            Icons.face_retouching_natural_outlined,
          ],
          selected: _tab,
          onChanged: (i) => setState(() => _tab = i),
        ),
        const SizedBox(height: 18),
        if (_tab == 0) _buildSystemTab(context, settings),
        if (_tab == 1)
          _ServiceSettingsGroupView(
            group: 'occupancy',
            title: 'AI Occupancy service settings',
            subtitle:
                'Lot thresholds (B1–B4), YOLOX-L confidence, smoothing, cutover flags, and write-only RTSP camera URLs.',
            guardrailNote:
                'Slot polygons, truth-check overrides, and empty-reference refreshes talk directly to the Occupancy edge service (not the central backend).',
            state: svcState,
            isReal: isReal,
          ),
        if (_tab == 2)
          _ServiceSettingsGroupView(
            group: 'alpr',
            title: 'ALPR service settings',
            subtitle:
                'Plate detection, OCR confidence, confirmation score, cooldown, timeout, and heartbeat interval.',
            guardrailNote:
                'Plate-format rules, observation retries, camera reconnect backoff, and device credentials remain deployment- or code-controlled.',
            state: svcState,
            isReal: isReal,
          ),
        if (_tab == 3)
          _ServiceSettingsGroupView(
            group: 'face',
            title: 'Facial Recognition service settings',
            subtitle:
                '512-D cosine similarity thresholds, YOLOv11-face quality gates, registration pose budgets, and heartbeat interval.',
            guardrailNote:
                'Match scores use L2-normalized cosine similarity (-1.0 to +1.0, never percentages). Liveness, mock mode, RA 10173 consent, and model weights are intentionally excluded from Settings.',
            state: svcState,
            isReal: isReal,
          ),
      ],
    );
  }

  Widget _buildSystemTab(
    BuildContext context,
    BackendSystemSettingsDto? settings,
  ) {
    if (settings == null) {
      return SentryCard(
        child: EmptyState(
          showBrandLogo: true,
          icon: Icons.settings_ethernet_outlined,
          title: 'Backend settings unavailable',
          message: 'Waiting for system configuration from the server.',
          action: OutlinedButton.icon(
            onPressed: () {
              ref
                  .read(desktopOpsControllerProvider.notifier)
                  .refreshRealOpsSnapshot();
            },
            icon: const Icon(Icons.refresh_rounded, size: 17),
            label: const Text('Retry'),
          ),
        ),
      );
    }

    return SentryCard(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SectionHeader(
            title: 'Runtime & access policy',
            subtitle: 'Click any row to inspect configuration details.',
          ),
          const SizedBox(height: 12),
          SentryRowTile(
            key: const Key('settings_auth_policy_card'),
            title: 'Sign-in policy',
            subtitle: 'Session and lockout limits',
            badges: [
              StatusPill(
                label: '${settings.accessSessionMinutes}m session',
                tone: PillTone.neutral,
                monospace: true,
              ),
            ],
            onTap: () => showDetailsSheet<void>(
              context,
              title: 'Sign-in policy',
              builder: (_) => Column(
                children: [
                  KeyValueRow(
                    label: 'Access session',
                    value: '${settings.accessSessionMinutes} minutes',
                  ),
                  KeyValueRow(
                    label: 'Refresh session',
                    value: '${settings.refreshSessionHours} hours',
                  ),
                  KeyValueRow(
                    label: 'Lockout',
                    value:
                        '${settings.maxLoginAttempts} attempts · ${settings.lockoutMinutes} minutes',
                  ),
                  KeyValueRow(
                    label: 'First-login password',
                    value: '${settings.generalPasswordExpiryHours} hours',
                  ),
                ],
              ),
            ),
          ),
          const Divider(height: 1),
          SentryRowTile(
            key: const Key('settings_runtime_card'),
            title: 'Service configuration',
            subtitle: settings.databaseConnected
                ? 'Database connected'
                : 'Database disconnected',
            badges: [
              StatusPill(
                label: settings.databaseConnected ? 'Connected' : 'Offline',
                tone: settings.databaseConnected ? PillTone.ok : PillTone.err,
              ),
            ],
            onTap: () => showDetailsSheet<void>(
              context,
              title: 'Service configuration',
              builder: (_) => Column(
                children: [
                  KeyValueRow(
                    label: 'API version',
                    value: settings.contractVersion,
                    mono: true,
                  ),
                  KeyValueRow(
                    label: 'Signing key',
                    value: settings.signingKeyStatus,
                  ),
                  KeyValueRow(
                    label: 'Database latency',
                    value: '${settings.databaseLatencyMs} ms',
                  ),
                  KeyValueRow(
                    label: 'Allowed origins',
                    value: settings.corsOrigins.isEmpty
                        ? 'None configured'
                        : settings.corsOrigins.join(', '),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _openDisplaySettingsDialog(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final repo = ref.read(adminAuditSettingsRepositoryProvider);
    final res = await repo.getSettings();
    if (!context.mounted) return;
    if (!res.ok || res.data == null) {
      showSentryToast(
        context,
        res.error?.message ?? 'Unable to load display settings',
        tone: PillTone.err,
      );
      return;
    }

    final data = res.data!;
    final version = (data['version'] as num?)?.toInt() ?? 0;
    final doc = (data['document'] as Map?)?.cast<String, dynamic>() ?? const {};
    final display =
        (doc['display'] as Map?)?.cast<String, dynamic>() ?? const {};
    var campusName = display['campus_name']?.toString() ?? '';
    var refresh =
        (display['dashboard_refresh_seconds'] as num?)?.toInt() ?? 15;
    var timezone = display['timezone']?.toString() ?? 'Asia/Manila';
    var defaultLot = display['default_map_lot']?.toString() ?? 'B1';
    var busy = false;
    String? error;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) => AlertDialog(
          title: const Text('Display settings'),
          content: SizedBox(
            width: 420,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextFormField(
                    initialValue: campusName,
                    decoration: const InputDecoration(labelText: 'Campus name'),
                    onChanged: (v) => campusName = v,
                  ),
                  const SizedBox(height: 12),
                  Text('Dashboard refresh: ${refresh}s'),
                  Slider(
                    value: refresh.clamp(5, 300).toDouble(),
                    min: 5,
                    max: 300,
                    divisions: 59,
                    label: '${refresh}s',
                    onChanged: (v) => update(() => refresh = v.round()),
                  ),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    initialValue: const [
                      'Asia/Manila',
                      'UTC',
                    ].contains(timezone)
                        ? timezone
                        : 'Asia/Manila',
                    decoration: const InputDecoration(labelText: 'Timezone'),
                    items: const [
                      DropdownMenuItem(
                        value: 'Asia/Manila',
                        child: Text('Asia/Manila'),
                      ),
                      DropdownMenuItem(value: 'UTC', child: Text('UTC')),
                    ],
                    onChanged: (v) => timezone = v ?? 'Asia/Manila',
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue: const ['B1', 'B2', 'B3', 'B4', 'B5']
                            .contains(defaultLot)
                        ? defaultLot
                        : 'B1',
                    decoration:
                        const InputDecoration(labelText: 'Default map lot'),
                    items: [
                      for (final lot in ['B1', 'B2', 'B3', 'B4', 'B5'])
                        DropdownMenuItem(value: lot, child: Text(lot)),
                    ],
                    onChanged: (v) => defaultLot = v ?? 'B1',
                  ),
                  if (error != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      error!,
                      style: TextStyle(color: Theme.of(ctx).colorScheme.error),
                    ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: busy ? null : () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: busy
                  ? null
                  : () async {
                      if (campusName.trim().isEmpty) {
                        update(() => error = 'Campus name is required.');
                        return;
                      }
                      update(() {
                        busy = true;
                        error = null;
                      });
                      final saveRes = await repo.saveSettings(
                        AdminSettingsSaveRequest(
                          version: version,
                          changeId: generateSettingsChangeId(),
                          changes: {
                            'display': {
                              'campus_name': campusName.trim(),
                              'dashboard_refresh_seconds': refresh,
                              'timezone': timezone,
                              'default_map_lot': defaultLot,
                            },
                          },
                        ),
                      );
                      if (!ctx.mounted) return;
                      if (saveRes.ok) {
                        ref
                            .read(desktopOpsControllerProvider.notifier)
                            .refreshRealOpsSnapshot();
                        Navigator.pop(ctx);
                        if (context.mounted) {
                          showSentryToast(
                            context,
                            'Display settings updated',
                            tone: PillTone.ok,
                          );
                        }
                      } else {
                        update(() {
                          busy = false;
                          error = saveRes.error?.message ??
                              'Unable to save display settings';
                        });
                      }
                    },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
  }
}

class _ServiceSettingsGroupView extends ConsumerStatefulWidget {
  final String group;
  final String title;
  final String subtitle;
  final String guardrailNote;
  final ServiceSettingsState state;
  final bool isReal;

  const _ServiceSettingsGroupView({
    required this.group,
    required this.title,
    required this.subtitle,
    required this.guardrailNote,
    required this.state,
    required this.isReal,
  });

  @override
  ConsumerState<_ServiceSettingsGroupView> createState() =>
      _ServiceSettingsGroupViewState();
}

class _ServiceSettingsGroupViewState
    extends ConsumerState<_ServiceSettingsGroupView> {
  bool _addingPreset = false;
  late final TextEditingController _presetNameCtrl = TextEditingController();
  late final TextEditingController _presetDescCtrl = TextEditingController();

  @override
  void dispose() {
    _presetNameCtrl.dispose();
    _presetDescCtrl.dispose();
    super.dispose();
  }

  Future<void> _saveCustomPreset(ServiceSettingsController ctrl) async {
    final name = _presetNameCtrl.text.trim();
    if (name.isEmpty) return;
    await ctrl.addCustomPreset(
      group: widget.group,
      name: name,
      description: _presetDescCtrl.text.trim(),
    );
    if (!mounted) return;
    _presetNameCtrl.clear();
    _presetDescCtrl.clear();
    setState(() => _addingPreset = false);
  }

  @override
  Widget build(BuildContext context) {
    final p = SentryPalette.of(context);
    final ctrl = ref.read(serviceSettingsControllerProvider.notifier);
    final state = widget.state;
    final group = widget.group;
    final items = state.snapshot.itemsFor(group);
    final presets = state.presetsFor(group);
    final hasUnsaved = state.hasUnsavedForGroup(group);
    final groupRestartKeys = state.restartRequiredKeys
        .where((k) => k.startsWith('$group.'))
        .toList(growable: false);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SentryCard(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              LayoutBuilder(
                builder: (context, constraints) {
                  final compact = constraints.maxWidth < 760;
                  final heading = Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            widget.title,
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          Tooltip(
                            key: Key('settings_group_help_$group'),
                            message:
                                '${widget.subtitle}\n\n${widget.guardrailNote}',
                            waitDuration: const Duration(milliseconds: 150),
                            child: Icon(
                              Icons.help_outline_rounded,
                              size: 17,
                              color: p.muted,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        widget.subtitle,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  );
                  final actions = Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      StatusPill(
                        label: widget.isReal
                            ? 'v${state.snapshot.version}'
                            : 'Demo · v${state.snapshot.version}',
                        tone: PillTone.neutral,
                        monospace: true,
                      ),
                      OutlinedButton.icon(
                        key: Key('settings_reset_${group}_btn'),
                        onPressed: state.saving
                            ? null
                            : () => ctrl.resetGroup(group),
                        icon: const Icon(Icons.restart_alt_rounded, size: 17),
                        label: const Text('Reset defaults'),
                      ),
                      if (hasUnsaved)
                        TextButton(
                          onPressed: state.saving
                              ? null
                              : () => ctrl.discardGroupChanges(group),
                          child: const Text('Discard'),
                        ),
                      FilledButton.icon(
                        key: Key('settings_save_${group}_btn'),
                        onPressed: (!hasUnsaved || state.saving)
                            ? null
                            : () => ctrl.saveGroup(group),
                        icon: const Icon(Icons.save_outlined, size: 17),
                        label: Text(state.saving ? 'Saving…' : 'Save changes'),
                      ),
                    ],
                  );
                  if (compact) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        heading,
                        const SizedBox(height: 12),
                        actions,
                      ],
                    );
                  }
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: heading),
                      const SizedBox(width: 16),
                      actions,
                    ],
                  );
                },
              ),
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: p.subtle,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: p.line),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Wrap(
                          spacing: 6,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              'Model presets',
                              style: Theme.of(context).textTheme.titleSmall,
                            ),
                            Tooltip(
                              message:
                                  'Presets stage non-secret values into this tab; click Save changes to apply. RTSP camera URLs are never overwritten.',
                              waitDuration: const Duration(milliseconds: 150),
                              child: Icon(
                                Icons.help_outline_rounded,
                                size: 16,
                                color: p.muted,
                              ),
                            ),
                          ],
                        ),
                        OutlinedButton.icon(
                          key: Key('settings_add_preset_${group}_btn'),
                          onPressed: () =>
                              setState(() => _addingPreset = !_addingPreset),
                          icon: Icon(
                            _addingPreset
                                ? Icons.close_rounded
                                : Icons.add_rounded,
                            size: 16,
                          ),
                          label: Text(_addingPreset ? 'Close' : 'Add preset'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final preset in presets)
                          Tooltip(
                            message: preset.description,
                            waitDuration: const Duration(milliseconds: 150),
                            child: InputChip(
                              key: Key('settings_preset_${preset.id}'),
                              label: Text(preset.name),
                              selected: state.isPresetActive(preset),
                              onPressed: () => ctrl.applyPreset(preset),
                              onDeleted: preset.builtIn
                                  ? null
                                  : () => ctrl.deleteCustomPreset(preset.id),
                            ),
                          ),
                      ],
                    ),
                    if (_addingPreset) ...[
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          SizedBox(
                            width: 220,
                            child: TextField(
                              key: Key('settings_preset_name_${group}_input'),
                              controller: _presetNameCtrl,
                              decoration: const InputDecoration(
                                labelText: 'Preset name',
                                hintText: 'e.g. Rainy Night Gate',
                                isDense: true,
                              ),
                              onSubmitted: (_) => _saveCustomPreset(ctrl),
                            ),
                          ),
                          SizedBox(
                            width: 260,
                            child: TextField(
                              controller: _presetDescCtrl,
                              decoration: const InputDecoration(
                                labelText: 'Short note (optional)',
                                isDense: true,
                              ),
                              onSubmitted: (_) => _saveCustomPreset(ctrl),
                            ),
                          ),
                          FilledButton(
                            key: Key('settings_preset_save_${group}_btn'),
                            onPressed: () => _saveCustomPreset(ctrl),
                            child: const Text('Save preset'),
                          ),
                          TextButton(
                            onPressed: () {
                              _presetNameCtrl.clear();
                              _presetDescCtrl.clear();
                              setState(() => _addingPreset = false);
                            },
                            child: const Text('Cancel'),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              if (state.errorMessage != null) ...[
                const SizedBox(height: 12),
                Callout(
                  tone: PillTone.err,
                  icon: Icons.error_outline_rounded,
                  title: state.errorCode ?? 'Settings error',
                  message: state.errorMessage!,
                ),
              ],
              if (state.noticeMessage != null) ...[
                const SizedBox(height: 12),
                Callout(
                  tone: PillTone.ok,
                  icon: Icons.check_circle_outline_rounded,
                  title: 'Settings synced',
                  message: state.noticeMessage!,
                ),
              ],
              if (groupRestartKeys.isNotEmpty) ...[
                const SizedBox(height: 12),
                Callout(
                  tone: PillTone.warn,
                  icon: Icons.power_settings_new_rounded,
                  title: 'Service restart required to apply',
                  message:
                      'Updated keys requiring ${group.toUpperCase()} service restart: ${groupRestartKeys.join(', ')}',
                ),
              ],
              const SizedBox(height: 14),
              if (items.isEmpty)
                const EmptyState(
                  icon: Icons.tune_rounded,
                  title: 'No settings loaded',
                  message: 'Click Sync Settings to load service settings.',
                )
              else
                for (var i = 0; i < items.length; i++) ...[
                  if (i > 0) const Divider(height: 20),
                  _SettingRow(
                    item: items[i],
                    effectiveValue: state.effectiveValue(items[i]),
                    isDirty: state.pending.containsKey(items[i].key),
                    onChanged: (val) => ctrl.setPendingValue(items[i].key, val),
                  ),
                ],
            ],
          ),
        ),
      ],
    );
  }
}

class _SettingRow extends StatefulWidget {
  final ServiceSettingItem item;
  final dynamic effectiveValue;
  final bool isDirty;
  final ValueChanged<dynamic> onChanged;

  const _SettingRow({
    required this.item,
    required this.effectiveValue,
    required this.isDirty,
    required this.onChanged,
  });

  @override
  State<_SettingRow> createState() => _SettingRowState();
}

class _SettingRowState extends State<_SettingRow> {
  bool _editingRtsp = false;
  late final TextEditingController _rtspCtrl = TextEditingController();
  late final TextEditingController _numCtrl = TextEditingController();
  late final FocusNode _numFocus = FocusNode();
  String? _inputError;

  @override
  void initState() {
    super.initState();
    _syncNumController();
    _numFocus.addListener(() {
      if (!_numFocus.hasFocus) {
        _commitInput();
      }
    });
  }

  @override
  void didUpdateWidget(covariant _SettingRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_numFocus.hasFocus &&
        (oldWidget.effectiveValue != widget.effectiveValue ||
            oldWidget.item.key != widget.item.key)) {
      _syncNumController();
      _inputError = null;
    }
  }

  @override
  void dispose() {
    _rtspCtrl.dispose();
    _numCtrl.dispose();
    _numFocus.dispose();
    super.dispose();
  }

  double get _minVal => (widget.item.bounds.min ?? 0).toDouble();
  double get _maxVal => (widget.item.bounds.max ?? 1).toDouble();

  double get _clampedNumValue {
    final val = widget.effectiveValue;
    final raw = val is num
        ? val.toDouble()
        : (widget.item.defaultValue as num?)?.toDouble() ?? _minVal;
    return raw.clamp(_minVal, _maxVal);
  }

  String _formatNum(double v) {
    if (widget.item.type == 'int') return v.round().toString();
    return v.toStringAsFixed(2);
  }

  void _syncNumController() {
    if (widget.item.type != 'int' && widget.item.type != 'float') return;
    final formatted = _formatNum(_clampedNumValue);
    if (_numCtrl.text != formatted) {
      _numCtrl.text = formatted;
    }
  }

  void _onNumberTextChanged(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      setState(() => _inputError = 'Enter a number');
      return;
    }
    final parsed = widget.item.type == 'int'
        ? int.tryParse(trimmed)?.toDouble()
        : double.tryParse(trimmed);
    if (parsed == null) {
      setState(() => _inputError = 'Invalid');
      return;
    }
    if (parsed < _minVal - 1e-9 || parsed > _maxVal + 1e-9) {
      setState(
        () => _inputError = '${_formatNum(_minVal)}–${_formatNum(_maxVal)}',
      );
      return;
    }
    setState(() => _inputError = null);
    if (widget.item.type == 'int') {
      widget.onChanged(parsed.round());
    } else {
      widget.onChanged(double.parse(parsed.toStringAsFixed(2)));
    }
  }

  void _commitInput() {
    if (widget.item.type != 'int' && widget.item.type != 'float') return;
    final trimmed = _numCtrl.text.trim();
    final parsed = widget.item.type == 'int'
        ? int.tryParse(trimmed)?.toDouble()
        : double.tryParse(trimmed);
    if (parsed == null) {
      _syncNumController();
      if (mounted) setState(() => _inputError = null);
      return;
    }
    final clamped = parsed.clamp(_minVal, _maxVal);
    if (widget.item.type == 'int') {
      final intVal = clamped.round();
      widget.onChanged(intVal);
      _numCtrl.text = intVal.toString();
    } else {
      final doubleVal = double.parse(clamped.toStringAsFixed(2));
      widget.onChanged(doubleVal);
      _numCtrl.text = doubleVal.toStringAsFixed(2);
    }
    if (mounted) setState(() => _inputError = null);
  }

  String _tooltipText(ServiceSettingItem item) {
    final lines = <String>[item.description];
    if (item.type == 'int' || item.type == 'float') {
      final minStr = item.bounds.min != null
          ? _formatNum(item.bounds.min!.toDouble())
          : '—';
      final maxStr = item.bounds.max != null
          ? _formatNum(item.bounds.max!.toDouble())
          : '—';
      final defStr = item.defaultValue is num
          ? _formatNum((item.defaultValue as num).toDouble())
          : (item.bounds.nullable ? 'null (uses global)' : '—');
      lines.add('Range: $minStr to $maxStr · Default: $defStr');
    } else if (item.type == 'bool') {
      lines.add('Default: ${item.defaultValue == true ? 'Enabled' : 'Disabled'}');
    }
    if (item.rule != null && item.rule!.isNotEmpty) {
      lines.add('Rule: ${item.rule}');
    }
    return lines.join('\n');
  }

  @override
  Widget build(BuildContext context) {
    final p = SentryPalette.of(context);
    final item = widget.item;
    final val = widget.effectiveValue;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              _humanTitle(item.key),
              style: Theme.of(context).textTheme.titleSmall,
            ),
            Tooltip(
              key: Key('setting_help_${item.key}'),
              message: _tooltipText(item),
              waitDuration: const Duration(milliseconds: 150),
              child: Icon(
                Icons.help_outline_rounded,
                size: 16,
                color: p.muted,
              ),
            ),
            Text(
              item.key,
              style: SentryTheme.mono(fontSize: 11.5, color: p.muted),
            ),
            StatusPill(
              label: item.isLive ? 'Live' : 'Restart',
              tone: item.isLive ? PillTone.ok : PillTone.warn,
            ),
            if (widget.isDirty)
              const StatusPill(label: 'Unsaved', tone: PillTone.info),
          ],
        ),
        const SizedBox(height: 8),
        if (item.isSecret)
          _buildRtspEditor(context, p, val)
        else if (item.type == 'bool')
          Row(
            children: [
              Switch(
                key: Key('setting_switch_${item.key}'),
                value: val == true,
                onChanged: widget.onChanged,
              ),
              const SizedBox(width: 8),
              Text(
                val == true ? 'Enabled' : 'Disabled',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            ],
          )
        else
          _buildSliderEditor(context, p, item, val),
      ],
    );
  }

  Widget _buildSliderEditor(
    BuildContext context,
    SentryPalette p,
    ServiceSettingItem item,
    dynamic val,
  ) {
    final minVal = _minVal;
    final maxVal = _maxVal;
    final isNullOverride = item.bounds.nullable && val == null;
    final numValue = _clampedNumValue;
    final step = item.bounds.step?.toDouble() ??
        (item.type == 'int' ? 1.0 : ((maxVal - minVal) / 100));
    final rawDivs = step > 0 ? ((maxVal - minVal) / step).round() : 100;
    final divisions = rawDivs.clamp(1, 200);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (item.bounds.nullable)
          Row(
            children: [
              Switch(
                value: !isNullOverride,
                onChanged: (enabled) {
                  widget.onChanged(enabled ? minVal : null);
                },
              ),
              const SizedBox(width: 6),
              Text(
                isNullOverride
                    ? 'Using global default'
                    : 'Custom lot override active',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        if (!isNullOverride)
          Row(
            children: [
              Text(
                _formatNum(minVal),
                style: SentryTheme.mono(fontSize: 11, color: p.muted),
              ),
              Expanded(
                child: Slider(
                  key: Key('setting_slider_${item.key}'),
                  value: numValue,
                  min: minVal,
                  max: maxVal,
                  divisions: divisions,
                  label: _formatNum(numValue),
                  onChanged: (next) {
                    setState(() => _inputError = null);
                    if (item.type == 'int') {
                      final rounded = next.round();
                      _numCtrl.text = rounded.toString();
                      widget.onChanged(rounded);
                    } else {
                      final rounded = double.parse(next.toStringAsFixed(2));
                      _numCtrl.text = rounded.toStringAsFixed(2);
                      widget.onChanged(rounded);
                    }
                  },
                ),
              ),
              Text(
                _formatNum(maxVal),
                style: SentryTheme.mono(fontSize: 11, color: p.muted),
              ),
              const SizedBox(width: 12),
              SizedBox(
                width: 88,
                child: TextField(
                  key: Key('setting_input_${item.key}'),
                  controller: _numCtrl,
                  focusNode: _numFocus,
                  textAlign: TextAlign.right,
                  style: SentryTheme.mono(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                  keyboardType: TextInputType.numberWithOptions(
                    decimal: item.type != 'int',
                  ),
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(
                      item.type == 'int'
                          ? RegExp(r'[0-9]')
                          : RegExp(r'[0-9.]'),
                    ),
                  ],
                  decoration: InputDecoration(
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    errorText: _inputError,
                    errorStyle: const TextStyle(fontSize: 10, height: 0.9),
                  ),
                  onChanged: _onNumberTextChanged,
                  onSubmitted: (_) => _commitInput(),
                ),
              ),
            ],
          ),
      ],
    );
  }

  Widget _buildRtspEditor(
    BuildContext context,
    SentryPalette p,
    dynamic val,
  ) {
    final display = (val == null || val.toString().isEmpty)
        ? 'Not configured'
        : val.toString();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 10,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: p.subtle,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: p.line),
              ),
              child: Text(
                display,
                style: SentryTheme.mono(fontSize: 12),
              ),
            ),
            OutlinedButton.icon(
              onPressed: () => setState(() => _editingRtsp = !_editingRtsp),
              icon: Icon(
                _editingRtsp ? Icons.close_rounded : Icons.edit_outlined,
                size: 16,
              ),
              label: Text(_editingRtsp ? 'Cancel' : 'Replace URL'),
            ),
            if (val != null && val.toString().isNotEmpty)
              TextButton(
                onPressed: () {
                  _rtspCtrl.clear();
                  setState(() => _editingRtsp = false);
                  widget.onChanged('');
                },
                child: const Text('Clear'),
              ),
          ],
        ),
        if (_editingRtsp) ...[
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _rtspCtrl,
                  decoration: const InputDecoration(
                    labelText: 'New stream URL (write-only; never send ***)',
                    hintText: 'rtsp://user:pass@192.0.2.10:554/stream1',
                  ),
                  onChanged: (txt) => widget.onChanged(txt),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }

  static String _humanTitle(String key) {
    final parts = key.split('.');
    final tail = (parts.length > 1 ? parts.sublist(1).join(' · ') : key)
        .replaceAll('_', ' ')
        .trim();
    if (tail.isEmpty) return key;
    return tail[0].toUpperCase() + tail.substring(1);
  }
}
