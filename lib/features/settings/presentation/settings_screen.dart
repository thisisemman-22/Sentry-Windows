import '../../../core/widgets/ui/record_inspector.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../app/providers.dart';
import '../../../core/widgets/ui/sentry_ui.dart';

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
            if (ref.watch(appConfigProvider).isReal)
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
                      label: settings.databaseConnected ? 'Connected' : 'Offline',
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
      ],
    );
  }
}
