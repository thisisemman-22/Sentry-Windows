import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../app/providers.dart';
import '../../../core/motion/motion.dart';
import '../../../core/network/api_envelope.dart';
import '../../../core/theme/sentry_colors.dart';
import '../../../core/theme/sentry_theme.dart';
import '../../../core/widgets/ui/record_inspector.dart';
import '../../../core/widgets/ui/sentry_ui.dart';
import '../../../shared/models/contract_1_1_0_models.dart';
import '../../../shared/models/device_models.dart';

/// View 7: `Devices` — calm health list for cameras, RFID readers, and gate
/// controllers. Clicking any device opens its firmware, boot ID, and sequence
/// counters in a right-hand details sheet.
class DeviceMonitoringScreen extends ConsumerWidget {
  const DeviceMonitoringScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = SentryPalette.of(context);
    final sysState = ref.watch(sentryScenarioProvider);
    final isReal = ref.watch(appConfigProvider).isReal;

    return ScreenScaffold(
      children: [
        PageIntro(
          title: 'Site devices',
          subtitle:
              'Cameras, RFID readers, and gate controllers across campus. Click any device for firmware and heartbeat details.',
          actions: [
            if (isReal)
              OutlinedButton.icon(
                key: const Key('devices_refresh_btn'),
                onPressed: () {
                  ref
                      .read(sentryScenarioProvider.notifier)
                      .refreshRealSnapshot();
                },
                icon: const Icon(Icons.refresh_rounded, size: 17),
                label: const Text('Refresh'),
              ),
          ],
        ),
        const SizedBox(height: 24),

        if (sysState.devices.isEmpty)
          SentryCard(
            child: EmptyState(
              showBrandLogo: true,
              icon: Icons.router_outlined,
              title: 'No site devices loaded',
              message:
                  'Waiting for live status from cameras, RFID readers, and gate controllers.',
              action: isReal
                  ? OutlinedButton.icon(
                      key: const Key('devices_retry_button'),
                      onPressed: () {
                        ref
                            .read(sentryScenarioProvider.notifier)
                            .refreshRealSnapshot();
                      },
                      icon: const Icon(Icons.refresh_rounded, size: 18),
                      label: const Text('Retry'),
                    )
                  : null,
            ),
          )
        else
          LayoutBuilder(
            builder: (context, constraints) {
              final twoCols = constraints.maxWidth >= 900;
              if (!twoCols) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var i = 0; i < sysState.devices.length; i++) ...[
                      if (i > 0) const SizedBox(height: 12),
                      Reveal(
                        index: i + 1,
                        child: _DeviceRowCard(
                          device: sysState.devices[i],
                          palette: p,
                          onInspect: () =>
                              _showDeviceDetails(context, sysState.devices[i]),
                        ),
                      ),
                    ],
                  ],
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < sysState.devices.length; i += 2) ...[
                    if (i > 0) const SizedBox(height: 14),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Reveal(
                            index: i + 1,
                            child: _DeviceRowCard(
                              device: sysState.devices[i],
                              palette: p,
                              onInspect: () => _showDeviceDetails(
                                  context, sysState.devices[i]),
                            ),
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: i + 1 < sysState.devices.length
                              ? Reveal(
                                  index: i + 2,
                                  child: _DeviceRowCard(
                                    device: sysState.devices[i + 1],
                                    palette: p,
                                    onInspect: () => _showDeviceDetails(
                                        context, sysState.devices[i + 1]),
                                  ),
                                )
                              : const SizedBox.shrink(),
                        ),
                      ],
                    ),
                  ],
                ],
              );
            },
          ),
      ],
    );
  }

  static String _friendlyDeviceName(DeviceDto dev) {
    return dev.displayName
        .replaceAll(RegExp(r'\s*\([^)]*(?:YOLO|OCR|ArcFace)[^)]*\)'), '')
        .trim();
  }

  static String _friendlyDeviceType(String rawType) {
    return switch (rawType) {
      'rfid_reader' => 'RFID reader',
      'gate_controller' => 'Gate controller',
      'overhead_camera' => 'Overhead camera',
      'alpr_camera' => 'ALPR camera',
      'face_camera' => 'Face camera',
      _ => StatusPill.humanize(rawType),
    };
  }

  void _showDeviceDetails(BuildContext context, DeviceDto dev) {
    final status = dev.effectiveStatus();
    final errCode = dev.lastErrorCode?.trim() ?? '';
    showDetailsSheet<void>(
      context,
      title: '${dev.deviceCode} · ${_friendlyDeviceName(dev)}',
      subtitle: dev.locationLabel,
      builder: (ctx) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              StatusPill.fromDeviceStatus(status),
              if (errCode.isNotEmpty) ...[
                const SizedBox(width: 8),
                StatusPill(
                  label: errCode,
                  tone: PillTone.err,
                  monospace: true,
                ),
              ],
            ],
          ),
          const SizedBox(height: 18),
          const SectionHeader(title: 'Device summary'),
          const SizedBox(height: 8),
          KeyValueRow(label: 'Location', value: dev.locationLabel),
          KeyValueRow(
            label: 'Type',
            value: _friendlyDeviceType(dev.deviceType),
          ),
          if (dev.softwareVersion.trim().isNotEmpty)
            KeyValueRow(
              label: 'Version',
              value: dev.softwareVersion,
              mono: true,
            ),
          if (dev.uptimeSeconds > 0)
            KeyValueRow(
              label: 'Uptime',
              value: ManilaTime.formatDuration(
                Duration(seconds: dev.uptimeSeconds),
              ),
              mono: true,
            ),
          KeyValueRow(
            label: 'Last seen',
            value: ManilaTime.formatDateTime(dev.lastReceivedAtUtc),
          ),
          Consumer(
            builder: (ctx, ref, _) {
              if (!ref.watch(appConfigProvider).isReal) {
                return const SizedBox.shrink();
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SizedBox(height: 16),
                  const SectionHeader(title: 'Recent heartbeats & events'),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: () {
                      final repo = ref.read(adminMonitoringRepositoryProvider);
                      showRecordInspector<AdminSystemDeviceDto>(
                        ctx,
                        title: '${dev.producerId} · Live telemetry',
                        load: () => repo.getSystemDevice(dev.producerId),
                        content: (innerCtx, d) {
                          final rawHb = d.extra['heartbeats'];
                          final hbs = rawHb is List
                              ? rawHb
                                  .whereType<Map>()
                                  .map(Map<String, dynamic>.from)
                                  .toList()
                              : const <Map<String, dynamic>>[];
                          return recordList(
                            hbs.map(
                              (hb) => SentryRowTile(
                                title: (hb['status'] ?? 'heartbeat').toString(),
                                subtitle: [
                                  if (hb['occurred_at'] != null)
                                    hb['occurred_at'].toString(),
                                  if (hb['firmware_version'] != null)
                                    'fw ${hb['firmware_version']}',
                                  if (hb['last_error_code'] != null)
                                    hb['last_error_code'].toString(),
                                ].join(' · '),
                              ),
                            ),
                            empty: 'No recent heartbeats.',
                          );
                        },
                      );
                    },
                    icon: const Icon(Icons.sensors_rounded, size: 17),
                    label: const Text('Inspect telemetry history'),
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _DeviceRowCard extends ConsumerWidget {
  final DeviceDto device;
  final SentryPalette palette;
  final VoidCallback onInspect;

  const _DeviceRowCard({
    required this.device,
    required this.palette,
    required this.onInspect,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = device.effectiveStatus();
    final isMock = ref.watch(appConfigProvider).isMock;
    final accent = status == 'offline'
        ? palette.err
        : status == 'degraded'
            ? palette.warn
            : null;

    return SentryCard(
      key: Key('device_card_${device.deviceCode}'),
      padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 18),
      accent: accent,
      onTap: onInspect,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isNarrow = constraints.maxWidth < 680;
          final buttons = Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              OutlinedButton(
                key: Key('dev_${device.deviceCode}_online_btn'),
                onPressed: () {
                  ref
                      .read(sentryScenarioProvider.notifier)
                      .setDeviceSimulatedStatus(device.deviceCode, 'online');
                },
                child: const Text('Online'),
              ),
              OutlinedButton(
                key: Key('dev_${device.deviceCode}_degraded_btn'),
                onPressed: () {
                  ref
                      .read(sentryScenarioProvider.notifier)
                      .setDeviceSimulatedStatus(device.deviceCode, 'degraded');
                },
                child: const Text('Degraded'),
              ),
              OutlinedButton(
                key: Key('dev_${device.deviceCode}_offline_btn'),
                onPressed: () {
                  ref
                      .read(sentryScenarioProvider.notifier)
                      .setDeviceSimulatedStatus(device.deviceCode, 'offline');
                },
                child: const Text('Offline'),
              ),
            ],
          );

          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: palette.subtle,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      device.deviceCode,
                      style: SentryTheme.mono(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: palette.crimson,
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 8,
                          runSpacing: 4,
                          children: [
                            Text(
                              DeviceMonitoringScreen._friendlyDeviceName(device),
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            StatusPill.fromDeviceStatus(status),
                            if (device.lastErrorCode != null &&
                                device.lastErrorCode!.trim().isNotEmpty)
                              StatusPill(
                                label: device.lastErrorCode!.trim(),
                                tone: PillTone.err,
                                monospace: true,
                              ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${device.locationLabel} · Last seen ${ManilaTime.formatTimeOnly(device.lastReceivedAtUtc)}',
                          style: Theme.of(context).textTheme.bodySmall,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  if (!isNarrow && isMock) ...[
                    const SizedBox(width: 16),
                    buttons,
                  ],
                ],
              ),
              if (isNarrow && isMock) ...[
                const SizedBox(height: 12),
                buttons,
              ],
            ],
          );
        },
      ),
    );
  }
}
