import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../app/providers.dart';
import '../../../core/widgets/ui/record_inspector.dart';
import '../../../core/widgets/ui/sentry_ui.dart';
import '../../../shared/models/contract_1_1_0_models.dart';
import '../../../shared/models/parking_models.dart';
import '../models/alpr_settings.dart';

/// Admin-only read-only `Settings` screen showing backend authentication,
/// JWT key status, CORS, OpenAPI contract version, and DB connectivity.
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(authControllerProvider).profile;
    final isAdmin = profile?.role.isAdmin ?? false;
    if (!isAdmin) {
      return const ScreenScaffold(
        children: [
          PageIntro(
            title: 'Settings',
            subtitle: 'Read-only FastAPI configuration and database telemetry.',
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

    return ScreenScaffold(
      children: [
        PageIntro(
          title: 'Settings',
          subtitle: 'Access policies and service configuration.',
          actions: [
            if (ref.watch(appConfigProvider).isReal) ...[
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
                  }),
              TextButton.icon(
                  icon: const Icon(Icons.history),
                  label: const Text('Change history'),
                  onPressed: () {
                    final repo = ref.read(adminAuditSettingsRepositoryProvider);
                    showRecordInspector(context,
                        title: 'Settings history',
                        load: repo.getSettingsHistory,
                        content: (ctx, data) => recordList(
                            data.versions.map((v) => SentryRowTile(
                                title: 'Version ${v['version'] ?? '—'}',
                                subtitle:
                                    (v['reason'] ?? v['summary'])?.toString())),
                            empty: 'No settings changes recorded.'));
                  }),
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
              },
              icon: const Icon(Icons.refresh_rounded, size: 17),
              label: const Text('Sync Settings'),
            ),
          ],
        ),
        const SizedBox(height: 18),
        if (settings == null)
          SentryCard(
            child: EmptyState(
              showBrandLogo: true,
              icon: Icons.settings_ethernet_outlined,
              title: 'Backend settings unavailable',
              message:
                  'Waiting for FastAPI system configuration telemetry in production mode.',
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
          )
        else
          SentryCard(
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
                      label:
                          settings.databaseConnected ? 'Connected' : 'Offline',
                      tone: settings.databaseConnected
                          ? PillTone.ok
                          : PillTone.err,
                    ),
                  ],
                  onTap: () => showDetailsSheet<void>(
                    context,
                    title: 'Service configuration',
                    builder: (_) => Column(
                      children: [
                        KeyValueRow(
                          label: 'Contract version',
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
          ),
        const SizedBox(height: 18),
        _buildAlprHandoffCard(context),
        const SizedBox(height: 18),
        _buildOutsideEditorCard(),
      ],
    );
  }

  Widget _buildAlprHandoffCard(BuildContext context) {
    const settings = AlprSettings();
    return SentryCard(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeader(
            title: 'ALPR service settings',
            subtitle:
                'Proposed desktop handoff · local YAML · restart required',
            trailing: OutlinedButton.icon(
              key: const Key('settings_alpr_prepare_button'),
              onPressed: () => _openAlprHandoffDialog(context),
              icon: const Icon(Icons.tune_rounded, size: 17),
              label: const Text('Prepare config'),
            ),
          ),
          const SizedBox(height: 14),
          Callout(
            tone: PillTone.warn,
            icon: Icons.sync_problem_rounded,
            title: 'Desktop edits are not delivered to the ALPR service',
            message:
                'The service reads local config.yaml at startup. Merge generated keys into that file and restart the service; backend config pull/push is not implemented.',
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              _AlprValueChip(
                label: 'Plate detection confidence',
                value: settings.detectionConfidence.toStringAsFixed(2),
                range: '0.00–1.00',
              ),
              _AlprValueChip(
                label: 'OCR confidence',
                value: settings.ocrConfidence.toStringAsFixed(2),
                range: '0.00–1.00',
              ),
              _AlprValueChip(
                label: 'Plate confirmation score',
                value: '${settings.minReads}',
                range: '1–10',
              ),
              _AlprValueChip(
                label: 'Duplicate plate cooldown',
                value: '${settings.cooldownSeconds}s',
                range: '0–300 seconds',
              ),
              _AlprValueChip(
                label: 'Backend request timeout',
                value: '${settings.timeoutSeconds}s',
                range: '1–10 seconds',
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            'Defaults shown until the ALPR service config is connected to this app. Confirmation score is weighted and may be lower than the number of OCR reads.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }

  Widget _buildOutsideEditorCard() {
    return SentryCard(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: const [
          SectionHeader(
            title: 'Settings outside the admin editor',
            subtitle: 'Code- or deployment-controlled; not editable here.',
          ),
          SizedBox(height: 10),
          _HandoffSettingRow(
            setting: 'Plate-format rules',
            behavior:
                'Philippine plate patterns, normalization, and character corrections are defined in code.',
            owner: 'ALPR development',
          ),
          _HandoffSettingRow(
            setting: 'SENTRY observation retries',
            behavior:
                'Retries use 1, 2, and 4 seconds of backoff within the known receipt window. Uncertain registrations are reconciled with the original observation.',
            owner: 'ALPR development',
          ),
          _HandoffSettingRow(
            setting: 'SENTRY registration freshness',
            behavior:
                'api.max_registration_age_sec defaults to 10 seconds and is read from local YAML at startup.',
            owner: 'Deployment',
          ),
          _HandoffSettingRow(
            setting: 'Camera reconnect',
            behavior: 'Failed connections back off from 2 to 30 seconds.',
            owner: 'ALPR development',
          ),
          _HandoffSettingRow(
            setting: 'Credentials and device identity',
            behavior:
                'Camera passwords, SENTRY keys, backend endpoints, registered producer/checkpoint/lane IDs, lane direction, and car-only eligibility are deployment-controlled.',
            owner: 'Deployment',
            isLast: true,
          ),
        ],
      ),
    );
  }

  Future<void> _openAlprHandoffDialog(BuildContext context) async {
    final initial = const AlprSettings();
    final detectionController = TextEditingController(
      text: initial.detectionConfidence.toStringAsFixed(2),
    );
    final ocrController = TextEditingController(
      text: initial.ocrConfidence.toStringAsFixed(2),
    );
    final minReadsController =
        TextEditingController(text: '${initial.minReads}');
    final cooldownController =
        TextEditingController(text: '${initial.cooldownSeconds}');
    final timeoutController =
        TextEditingController(text: '${initial.timeoutSeconds}');

    AlprSettings? currentSettings() {
      final detection = double.tryParse(detectionController.text.trim());
      final ocr = double.tryParse(ocrController.text.trim());
      final reads = int.tryParse(minReadsController.text.trim());
      final cooldown = int.tryParse(cooldownController.text.trim());
      final timeout = int.tryParse(timeoutController.text.trim());
      if (detection == null ||
          ocr == null ||
          reads == null ||
          cooldown == null ||
          timeout == null) {
        return null;
      }
      final parsed = AlprSettings(
        detectionConfidence: detection,
        ocrConfidence: ocr,
        minReads: reads,
        cooldownSeconds: cooldown,
        timeoutSeconds: timeout,
      );
      return parsed.isValid ? parsed : null;
    }

    try {
      await showDialog<void>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, update) {
            final settings = currentSettings();
            return AlertDialog(
              title: const Text('Prepare ALPR config.yaml'),
              content: SizedBox(
                width: 460,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Callout(
                        tone: PillTone.warn,
                        icon: Icons.info_outline_rounded,
                        title: 'Manual delivery required',
                        message:
                            'These values are not saved to the backend or applied live. Merge the generated keys into the ALPR service local config.yaml; preserve deployment-only keys, then restart that service.',
                      ),
                      const SizedBox(height: 14),
                      TextFormField(
                        key: const Key('alpr_detection_confidence_field'),
                        controller: detectionController,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: const InputDecoration(
                          labelText: 'Plate detection confidence',
                          helperText: '0.00–1.00',
                        ),
                        onChanged: (_) => update(() {}),
                      ),
                      const SizedBox(height: 10),
                      TextFormField(
                        key: const Key('alpr_ocr_confidence_field'),
                        controller: ocrController,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: const InputDecoration(
                          labelText: 'OCR confidence',
                          helperText: '0.00–1.00',
                        ),
                        onChanged: (_) => update(() {}),
                      ),
                      const SizedBox(height: 10),
                      TextFormField(
                        key: const Key('alpr_min_reads_field'),
                        controller: minReadsController,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Plate confirmation score',
                          helperText: '1–10 · weighted score',
                        ),
                        onChanged: (_) => update(() {}),
                      ),
                      const SizedBox(height: 10),
                      TextFormField(
                        key: const Key('alpr_cooldown_field'),
                        controller: cooldownController,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Duplicate plate cooldown (seconds)',
                          helperText: '0–300 seconds',
                        ),
                        onChanged: (_) => update(() {}),
                      ),
                      const SizedBox(height: 10),
                      TextFormField(
                        key: const Key('alpr_timeout_field'),
                        controller: timeoutController,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Backend request timeout (seconds)',
                          helperText: '1–10 seconds',
                        ),
                        onChanged: (_) => update(() {}),
                      ),
                      if (settings == null) ...[
                        const SizedBox(height: 10),
                        const Text(
                          'Enter values within the proposed ranges to copy the config.',
                          style: TextStyle(color: Colors.red),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () {
                    detectionController.text =
                        initial.detectionConfidence.toStringAsFixed(2);
                    ocrController.text =
                        initial.ocrConfidence.toStringAsFixed(2);
                    minReadsController.text = '${initial.minReads}';
                    cooldownController.text = '${initial.cooldownSeconds}';
                    timeoutController.text = '${initial.timeoutSeconds}';
                    update(() {});
                  },
                  child: const Text('Reset defaults'),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Close'),
                ),
                FilledButton.icon(
                  key: const Key('alpr_copy_config_button'),
                  onPressed: settings == null
                      ? null
                      : () async {
                          await Clipboard.setData(
                            ClipboardData(text: settings.toLocalYaml()),
                          );
                          if (ctx.mounted) {
                            showSentryToast(
                              ctx,
                              'ALPR YAML copied. Paste into local config.yaml and restart the service.',
                              tone: PillTone.ok,
                            );
                          }
                        },
                  icon: const Icon(Icons.copy_rounded, size: 17),
                  label: const Text('Copy YAML'),
                ),
              ],
            );
          },
        ),
      );
    } finally {
      detectionController.dispose();
      ocrController.dispose();
      minReadsController.dispose();
      cooldownController.dispose();
      timeoutController.dispose();
    }
  }

  Future<void> _openDisplaySettingsDialog(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final repo = ref.read(adminAuditSettingsRepositoryProvider);
    final res = await repo.getSettings();
    if (!context.mounted) {
      return;
    }
    if (!res.ok || res.data == null) {
      showSentryToast(
        context,
        res.error?.message ?? 'Display settings unavailable',
        tone: PillTone.err,
      );
      return;
    }

    final raw = res.data!;
    final document = raw['document'] is Map
        ? Map<String, dynamic>.from(raw['document'] as Map)
        : <String, dynamic>{};
    final display = document['display'] is Map
        ? Map<String, dynamic>.from(document['display'] as Map)
        : <String, dynamic>{};
    final version = (raw['version'] as num?)?.toInt() ??
        (document['version'] as num?)?.toInt() ??
        1;
    final timezone = display['timezone']?.toString() ?? 'Asia/Manila';

    var campusName =
        display['campus_name']?.toString() ?? 'BatStateU Alangilan';
    var refreshSecondsText =
        (display['dashboard_refresh_seconds'] as num?)?.toInt().toString() ??
            '15';
    final rawLot = display['default_map_lot']?.toString();
    var defaultLot =
        kCampusParkingLots.any((l) => l.lotCode == rawLot) ? rawLot : null;
    var busy = false;
    String? error;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) {
          final parsedRefresh = int.tryParse(refreshSecondsText.trim());
          final valid = !busy &&
              campusName.trim().isNotEmpty &&
              parsedRefresh != null &&
              parsedRefresh >= 1;
          return AlertDialog(
            title: const Text('Edit display settings'),
            content: SizedBox(
              width: 400,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextFormField(
                    initialValue: campusName,
                    decoration: const InputDecoration(labelText: 'Campus name'),
                    onChanged: (v) => update(() => campusName = v),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    initialValue: refreshSecondsText,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Dashboard refresh interval (seconds)',
                    ),
                    onChanged: (v) => update(() => refreshSecondsText = v),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String?>(
                    initialValue: defaultLot,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Default parking map lot',
                    ),
                    items: [
                      const DropdownMenuItem<String?>(
                        value: null,
                        child: Text('Automatic default'),
                      ),
                      for (final lot in kCampusParkingLots)
                        DropdownMenuItem<String?>(
                          value: lot.lotCode,
                          child: Text('${lot.lotCode} · ${lot.defaultName}'),
                        ),
                    ],
                    onChanged: (v) => update(() => defaultLot = v),
                  ),
                  if (error != null) ...[
                    const SizedBox(height: 10),
                    Text(error!),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: busy ? null : () => Navigator.pop(ctx),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: !valid
                    ? null
                    : () async {
                        update(() {
                          busy = true;
                          error = null;
                        });
                        final saveRes = await repo.saveSettings(
                          AdminSettingsSaveRequest(
                            version: version,
                            changeId: _newUuidV4(),
                            changes: {
                              'display': {
                                'campus_name': campusName.trim(),
                                'dashboard_refresh_seconds': parsedRefresh,
                                'timezone': timezone,
                                'default_map_lot': defaultLot,
                              },
                            },
                          ),
                        );
                        if (!ctx.mounted) {
                          return;
                        }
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
          );
        },
      ),
    );
  }

  static String _newUuidV4() {
    final rng = Random();
    final b = List<int>.generate(16, (_) => rng.nextInt(256));
    b[6] = (b[6] & 0x0f) | 0x40;
    b[8] = (b[8] & 0x3f) | 0x80;
    String hex(int n) => n.toRadixString(16).padLeft(2, '0');
    return '${hex(b[0])}${hex(b[1])}${hex(b[2])}${hex(b[3])}-'
        '${hex(b[4])}${hex(b[5])}-'
        '${hex(b[6])}${hex(b[7])}-'
        '${hex(b[8])}${hex(b[9])}-'
        '${b.sublist(10).map(hex).join()}';
  }
}

class _AlprValueChip extends StatelessWidget {
  final String label;
  final String value;
  final String range;

  const _AlprValueChip({
    required this.label,
    required this.value,
    required this.range,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      constraints: const BoxConstraints(minWidth: 170, maxWidth: 260),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        border: Border.all(color: theme.dividerColor),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: theme.textTheme.bodySmall),
          const SizedBox(height: 4),
          Text(value, style: theme.textTheme.titleMedium),
          Text('Allowed: $range', style: theme.textTheme.bodySmall),
        ],
      ),
    );
  }
}

class _HandoffSettingRow extends StatelessWidget {
  final String setting;
  final String behavior;
  final String owner;
  final bool isLast;

  const _HandoffSettingRow({
    required this.setting,
    required this.behavior,
    required this.owner,
    this.isLast = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(setting, style: theme.textTheme.titleSmall),
              StatusPill(label: owner, tone: PillTone.neutral),
            ],
          ),
          const SizedBox(height: 5),
          Text(behavior, style: theme.textTheme.bodyMedium),
          if (!isLast) const Divider(height: 24),
        ],
      ),
    );
  }
}
