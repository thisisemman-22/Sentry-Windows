import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../app/providers.dart';
import '../../../core/network/api_envelope.dart';
import '../models/service_settings_models.dart';

class ServiceSettingsState {
  final ServiceSettingsSnapshot snapshot;
  final Map<String, dynamic> pending;
  final List<ServiceSettingPreset> customPresets;
  final bool loading;
  final bool saving;
  final String? errorCode;
  final String? errorMessage;
  final String? noticeMessage;
  final List<String> restartRequiredKeys;
  final String? activeChangeId;

  const ServiceSettingsState({
    required this.snapshot,
    this.pending = const {},
    this.customPresets = const [],
    this.loading = false,
    this.saving = false,
    this.errorCode,
    this.errorMessage,
    this.noticeMessage,
    this.restartRequiredKeys = const [],
    this.activeChangeId,
  });

  bool get hasUnsavedChanges => pending.isNotEmpty;

  bool hasUnsavedForGroup(String group) =>
      pending.keys.any((k) => k.startsWith('$group.'));

  dynamic effectiveValue(ServiceSettingItem item) {
    if (pending.containsKey(item.key)) return pending[item.key];
    return item.value;
  }

  List<ServiceSettingPreset> presetsFor(String group) => [
        ...builtInServiceSettingsPresets(group),
        ...customPresets.where((p) => p.group == group),
      ];

  bool isPresetActive(ServiceSettingPreset preset) {
    if (preset.values.isEmpty) return false;
    for (final entry in preset.values.entries) {
      final item = snapshot.findByKey(entry.key);
      if (item == null) return false;
      final current = effectiveValue(item);
      final target = entry.value;
      if (current is num && target is num) {
        if ((current.toDouble() - target.toDouble()).abs() > 1e-6) {
          return false;
        }
      } else if (current != target) {
        return false;
      }
    }
    return true;
  }

  ServiceSettingsState copyWith({
    ServiceSettingsSnapshot? snapshot,
    Map<String, dynamic>? pending,
    List<ServiceSettingPreset>? customPresets,
    bool? loading,
    bool? saving,
    String? errorCode,
    bool clearError = false,
    String? errorMessage,
    String? noticeMessage,
    bool clearNotice = false,
    List<String>? restartRequiredKeys,
    String? activeChangeId,
    bool clearChangeId = false,
  }) {
    return ServiceSettingsState(
      snapshot: snapshot ?? this.snapshot,
      pending: pending ?? this.pending,
      customPresets: customPresets ?? this.customPresets,
      loading: loading ?? this.loading,
      saving: saving ?? this.saving,
      errorCode: clearError ? null : (errorCode ?? this.errorCode),
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      noticeMessage: clearNotice ? null : (noticeMessage ?? this.noticeMessage),
      restartRequiredKeys: restartRequiredKeys ?? this.restartRequiredKeys,
      activeChangeId:
          clearChangeId ? null : (activeChangeId ?? this.activeChangeId),
    );
  }
}

final serviceSettingsControllerProvider =
    StateNotifierProvider<ServiceSettingsController, ServiceSettingsState>(
  (ref) => ServiceSettingsController(ref),
);

class ServiceSettingsController extends StateNotifier<ServiceSettingsState> {
  static const String _customPresetsPrefKey =
      'sentry_service_settings_custom_presets_v1';
  final Ref _ref;

  ServiceSettingsController(this._ref)
      : super(ServiceSettingsState(snapshot: defaultServiceSettingsSnapshot()));

  Future<List<ServiceSettingPreset>> _readCustomPresets() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_customPresetsPrefKey);
      if (raw == null || raw.trim().isEmpty) return state.customPresets;
      final decoded = jsonDecode(raw);
      if (decoded is! List) return state.customPresets;
      return [
        for (final entry in decoded)
          if (entry is Map)
            ServiceSettingPreset.fromJson(Map<String, dynamic>.from(entry)),
      ];
    } catch (_) {
      return state.customPresets;
    }
  }

  Future<void> _writeCustomPresets(List<ServiceSettingPreset> presets) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _customPresetsPrefKey,
        jsonEncode([for (final p in presets) p.toJson()]),
      );
    } catch (_) {
      // Safe no-op when SharedPreferences plugin isn't registered in tests.
    }
  }

  Future<void> load({bool silent = false}) async {
    final loadedPresets = await _readCustomPresets();
    if (!mounted) return;

    if (!_ref.read(appConfigProvider).isReal) {
      state = ServiceSettingsState(
        snapshot: state.snapshot.groups.isEmpty
            ? defaultServiceSettingsSnapshot()
            : state.snapshot,
        pending: state.pending,
        customPresets: loadedPresets,
        noticeMessage: silent ? state.noticeMessage : null,
        restartRequiredKeys: state.restartRequiredKeys,
      );
      return;
    }

    state = state.copyWith(
      loading: true,
      customPresets: loadedPresets,
      clearError: true,
    );
    final repo = _ref.read(adminAuditSettingsRepositoryProvider);
    final res = await repo.getServiceSettings();
    if (!mounted) return;

    if (!res.ok || res.data == null) {
      state = ServiceSettingsState(
        snapshot: state.snapshot,
        pending: state.pending,
        customPresets: loadedPresets,
        loading: false,
        errorCode: _extractDetailCode(res.error) ?? res.error?.code,
        errorMessage: res.error?.message ?? 'Unable to load service settings.',
        restartRequiredKeys: state.restartRequiredKeys,
      );
      return;
    }

    state = ServiceSettingsState(
      snapshot: res.data!,
      pending: const {},
      customPresets: loadedPresets,
      loading: false,
      restartRequiredKeys: state.restartRequiredKeys,
    );
  }

  void setPendingValue(String key, dynamic value) {
    final item = state.snapshot.findByKey(key);
    final nextPending = Map<String, dynamic>.from(state.pending);
    if (item != null && !item.isSecret && item.value == value) {
      nextPending.remove(key);
    } else {
      nextPending[key] = value;
    }
    state = ServiceSettingsState(
      snapshot: state.snapshot,
      pending: nextPending,
      customPresets: state.customPresets,
      loading: state.loading,
      saving: state.saving,
      noticeMessage: state.noticeMessage,
      restartRequiredKeys: state.restartRequiredKeys,
    );
  }

  void applyPreset(ServiceSettingPreset preset) {
    final nextPending = Map<String, dynamic>.from(state.pending);
    for (final entry in preset.values.entries) {
      final item = state.snapshot.findByKey(entry.key);
      if (item == null || item.isSecret) continue;
      final target = entry.value;
      final matchesSaved = (item.value is num && target is num)
          ? (item.value.toDouble() - target.toDouble()).abs() <= 1e-6
          : item.value == target;
      if (matchesSaved) {
        nextPending.remove(entry.key);
      } else {
        nextPending[entry.key] = target;
      }
    }
    state = ServiceSettingsState(
      snapshot: state.snapshot,
      pending: nextPending,
      customPresets: state.customPresets,
      loading: state.loading,
      saving: state.saving,
      noticeMessage:
          'Preset "${preset.name}" staged. Review and click Save changes.',
      restartRequiredKeys: state.restartRequiredKeys,
    );
  }

  Future<void> addCustomPreset({
    required String group,
    required String name,
    String description = '',
  }) async {
    final trimmedName = name.trim();
    if (trimmedName.isEmpty) return;

    final values = <String, dynamic>{};
    for (final item in state.snapshot.itemsFor(group)) {
      if (item.isSecret) continue;
      values[item.key] = state.effectiveValue(item);
    }

    final preset = ServiceSettingPreset(
      id: generateSettingsChangeId(),
      group: group,
      name: trimmedName,
      description: description.trim().isEmpty
          ? 'Custom $group preset ($trimmedName)'
          : description.trim(),
      values: values,
      builtIn: false,
    );
    final nextPresets = [...state.customPresets, preset];
    state = ServiceSettingsState(
      snapshot: state.snapshot,
      pending: state.pending,
      customPresets: nextPresets,
      loading: state.loading,
      saving: state.saving,
      noticeMessage: 'Saved custom preset "$trimmedName".',
      restartRequiredKeys: state.restartRequiredKeys,
    );
    await _writeCustomPresets(nextPresets);
  }

  Future<void> deleteCustomPreset(String presetId) async {
    final nextPresets = state.customPresets
        .where((p) => p.id != presetId)
        .toList(growable: false);
    state = ServiceSettingsState(
      snapshot: state.snapshot,
      pending: state.pending,
      customPresets: nextPresets,
      loading: state.loading,
      saving: state.saving,
      noticeMessage: 'Removed custom preset.',
      restartRequiredKeys: state.restartRequiredKeys,
    );
    await _writeCustomPresets(nextPresets);
  }

  void discardGroupChanges(String group) {
    final next = Map<String, dynamic>.from(state.pending)
      ..removeWhere((k, _) => k.startsWith('$group.'));
    state = ServiceSettingsState(
      snapshot: state.snapshot,
      pending: next,
      customPresets: state.customPresets,
      loading: state.loading,
      saving: state.saving,
      restartRequiredKeys: state.restartRequiredKeys,
    );
  }

  Future<void> saveGroup(String group) async {
    final groupValues = <String, dynamic>{
      for (final e in state.pending.entries)
        if (e.key.startsWith('$group.')) e.key: e.value,
    };
    if (groupValues.isEmpty) return;

    final validationError =
        validateServiceSettingsPatch(groupValues, state.snapshot);
    if (validationError != null) {
      state = ServiceSettingsState(
        snapshot: state.snapshot,
        pending: state.pending,
        customPresets: state.customPresets,
        errorCode: validationError.code,
        errorMessage: validationError.message,
        restartRequiredKeys: state.restartRequiredKeys,
      );
      return;
    }

    final changeId = state.activeChangeId ?? generateSettingsChangeId();
    state = ServiceSettingsState(
      snapshot: state.snapshot,
      pending: state.pending,
      customPresets: state.customPresets,
      saving: true,
      activeChangeId: changeId,
      restartRequiredKeys: state.restartRequiredKeys,
    );

    if (!_ref.read(appConfigProvider).isReal) {
      _applyDemoPatch(groupValues);
      return;
    }

    final repo = _ref.read(adminAuditSettingsRepositoryProvider);
    final res = await repo.patchServiceSettings(
      values: groupValues,
      expectedVersion: state.snapshot.version,
      changeId: changeId,
    );
    if (!mounted) return;

    if (!res.ok || res.data == null) {
      final detailCode = _extractDetailCode(res.error) ?? res.error?.code;
      if (detailCode == 'SETTINGS_VERSION_STALE') {
        final fresh = await repo.getServiceSettings();
        if (!mounted) return;
        state = ServiceSettingsState(
          snapshot:
              fresh.ok && fresh.data != null ? fresh.data! : state.snapshot,
          pending: state.pending,
          customPresets: state.customPresets,
          errorCode: 'SETTINGS_VERSION_STALE',
          errorMessage:
              'Settings were updated by another administrator. Reloaded latest version (${fresh.data?.version ?? state.snapshot.version}); review and save again.',
          restartRequiredKeys: state.restartRequiredKeys,
        );
        return;
      }

      state = ServiceSettingsState(
        snapshot: state.snapshot,
        pending: state.pending,
        customPresets: state.customPresets,
        errorCode: detailCode,
        errorMessage: res.error?.message ?? 'Failed to save $group settings.',
        activeChangeId: changeId,
        restartRequiredKeys: state.restartRequiredKeys,
      );
      return;
    }

    final updated = res.data!;
    final remainingPending = Map<String, dynamic>.from(state.pending)
      ..removeWhere((k, _) => groupValues.containsKey(k));
    state = ServiceSettingsState(
      snapshot: updated,
      pending: remainingPending,
      customPresets: state.customPresets,
      noticeMessage: updated.changedKeys.isEmpty
          ? 'No effective changes saved.'
          : 'Saved ${updated.changedKeys.length} setting(s) (version ${updated.version}).',
      restartRequiredKeys: updated.restartRequiredKeys,
    );
  }

  Future<void> resetGroup(String group) async {
    final changeId = generateSettingsChangeId();
    state = ServiceSettingsState(
      snapshot: state.snapshot,
      pending: state.pending,
      customPresets: state.customPresets,
      saving: true,
      activeChangeId: changeId,
      restartRequiredKeys: state.restartRequiredKeys,
    );

    if (!_ref.read(appConfigProvider).isReal) {
      final defaults = defaultServiceSettingsSnapshot().itemsFor(group);
      final nextGroups = Map<String, List<ServiceSettingItem>>.from(
        state.snapshot.groups,
      )..[group] = defaults;
      final remainingPending = Map<String, dynamic>.from(state.pending)
        ..removeWhere((k, _) => k.startsWith('$group.'));
      final restartKeys = defaults
          .where((i) => i.requiresRestart)
          .map((i) => i.key)
          .toList(growable: false);
      state = ServiceSettingsState(
        snapshot: state.snapshot.copyWith(
          version: state.snapshot.version + 1,
          groups: nextGroups,
        ),
        pending: remainingPending,
        customPresets: state.customPresets,
        noticeMessage:
            'Reset $group settings to defaults (Demo v${state.snapshot.version + 1}).',
        restartRequiredKeys: restartKeys,
      );
      return;
    }

    final repo = _ref.read(adminAuditSettingsRepositoryProvider);
    final res = await repo.resetServiceSettings(
      group: group,
      expectedVersion: state.snapshot.version,
      changeId: changeId,
    );
    if (!mounted) return;

    if (!res.ok || res.data == null) {
      final detailCode = _extractDetailCode(res.error) ?? res.error?.code;
      state = ServiceSettingsState(
        snapshot: state.snapshot,
        pending: state.pending,
        customPresets: state.customPresets,
        errorCode: detailCode,
        errorMessage: res.error?.message ?? 'Failed to reset $group settings.',
        restartRequiredKeys: state.restartRequiredKeys,
      );
      return;
    }

    final updated = res.data!;
    final remainingPending = Map<String, dynamic>.from(state.pending)
      ..removeWhere((k, _) => k.startsWith('$group.'));
    state = ServiceSettingsState(
      snapshot: updated,
      pending: remainingPending,
      customPresets: state.customPresets,
      noticeMessage:
          'Reset $group settings to defaults (version ${updated.version}).',
      restartRequiredKeys: updated.restartRequiredKeys,
    );
  }

  void _applyDemoPatch(Map<String, dynamic> patch) {
    final nextGroups = <String, List<ServiceSettingItem>>{};
    final changed = <String>[];
    final restartNeeded = <String>[];

    for (final entry in state.snapshot.groups.entries) {
      nextGroups[entry.key] = [
        for (final item in entry.value)
          if (!patch.containsKey(item.key))
            item
          else
            () {
              final raw = patch[item.key];
              changed.add(item.key);
              if (item.requiresRestart) restartNeeded.add(item.key);
              if (item.isSecret) {
                final clear = raw?.toString().trim() ?? '';
                if (clear.isEmpty) {
                  return item.copyWith(
                    value: null,
                    isSet: false,
                    isDefault: true,
                  );
                }
                return item.copyWith(
                  value: maskRtspUrl(clear),
                  isSet: true,
                  isDefault: false,
                );
              }
              final isDef = raw == item.defaultValue;
              return item.copyWith(
                value: raw,
                isSet: !isDef,
                isDefault: isDef,
              );
            }(),
      ];
    }

    final nextVer =
        changed.isEmpty ? state.snapshot.version : state.snapshot.version + 1;
    final remainingPending = Map<String, dynamic>.from(state.pending)
      ..removeWhere((k, _) => patch.containsKey(k));
    state = ServiceSettingsState(
      snapshot: state.snapshot.copyWith(
        version: nextVer,
        etag: '"s$nextVer-demo"',
        groups: nextGroups,
        changedKeys: changed,
        restartRequiredKeys: restartNeeded,
      ),
      pending: remainingPending,
      customPresets: state.customPresets,
      noticeMessage:
          'Saved ${changed.length} setting(s) (Demo v$nextVer).',
      restartRequiredKeys: restartNeeded,
    );
  }

  static String? _extractDetailCode(ApiError? error) {
    if (error == null) return null;
    final Object? details = error.details;
    if (details is List && details.isNotEmpty) {
      final first = details.first;
      if (first is Map && first['code'] != null) {
        return first['code'].toString();
      }
    }
    if (details is Map) {
      if (details['code'] != null) return details['code'].toString();
      final nested = details['details'];
      if (nested is List && nested.isNotEmpty && nested.first is Map) {
        return (nested.first as Map)['code']?.toString();
      }
    }
    return null;
  }
}
