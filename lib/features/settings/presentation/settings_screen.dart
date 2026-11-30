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
        else ...[
          LayoutBuilder(
            builder: (context, constraints) {
              final authCard = SentryCard(
                key: const Key('settings_auth_policy_card'),
                padding: const EdgeInsets.all(22),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const SectionHeader(
                      title: 'Authentication & lockout',
                      subtitle: 'Enforced by FastAPI backend auth service.',
                    ),
                    const SizedBox(height: 12),
                    KeyValueRow(
                      label: 'Access session TTL',
                      value: '${settings.accessSessionMinutes} minutes',
                      mono: true,
                    ),
                    KeyValueRow(
                      label: 'Refresh session TTL',
                      value: '${settings.refreshSessionHours} hours',
                      mono: true,
                    ),
                    KeyValueRow(
                      label: 'Lockout policy',
                      value:
                          '${settings.maxLoginAttempts} attempts -> ${settings.lockoutMinutes} min lockout',
                      mono: true,
                    ),
                    KeyValueRow(
                      label: 'General password TTL',
                      value: '${settings.generalPasswordExpiryHours} hours',
                      mono: true,
                    ),
                  ],
                ),
              );
              final runtimeCard = SentryCard(
                key: const Key('settings_runtime_card'),
                padding: const EdgeInsets.all(22),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SectionHeader(
                      title: 'Contract, JWT & database',
                      subtitle: 'Phase 4 OpenAPI server runtime inspection.',
                      trailing: StatusPill(
                        label: settings.databaseConnected
                            ? 'DB Connected (${settings.databaseLatencyMs} ms)'
                            : 'DB Disconnected',
                        tone: settings.databaseConnected
                            ? PillTone.ok
                            : PillTone.err,
                        monospace: true,
                      ),
                    ),
                    const SizedBox(height: 12),
                    KeyValueRow(
                      label: 'Contract version',
                      value: settings.contractVersion,
                      mono: true,
                    ),
                    KeyValueRow(
                      label: 'JWT signing key',
                      value: settings.signingKeyStatus,
                      mono: true,
                    ),
                    KeyValueRow(
                      label: 'Allowed CORS origins',
                      value: settings.corsOrigins.isEmpty
                          ? 'None configured'
                          : settings.corsOrigins.join(' · '),
                      mono: true,
                    ),
                  ],
                ),
              );

              if (constraints.maxWidth < 980) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    authCard,
                    const SizedBox(height: 16),
                    runtimeCard,
                  ],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: authCard),
                  const SizedBox(width: 16),
                  Expanded(child: runtimeCard),
                ],
              );
            },
          ),
        ],
      ],
    );
  }
}
