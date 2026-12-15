import 'package:campus_parking_desktop/app/app.dart';
import 'package:campus_parking_desktop/app/providers.dart';
import 'package:campus_parking_desktop/features/settings/models/service_settings_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('Contract 1.2.1 ServiceSettingsSnapshot & validation', () {
    test('default catalog contains all 6 alpr, 15 face, and 28 occupancy keys',
        () {
      final snap = defaultServiceSettingsSnapshot();
      expect(snap.itemsFor('alpr').length, 6);
      expect(snap.itemsFor('face').length, 15);
      expect(snap.itemsFor('occupancy').length, 28);
    });

    test('all built-in presets validate cleanly and exclude secret RTSP keys',
        () {
      final snap = defaultServiceSettingsSnapshot();
      for (final group in const ['occupancy', 'alpr', 'face']) {
        final presets = builtInServiceSettingsPresets(group);
        expect(presets.length, 3);
        for (final preset in presets) {
          expect(preset.group, group);
          expect(
            preset.values.keys.any((k) => k.startsWith('occupancy.rtsp_url.')),
            isFalse,
          );
          final err = validateServiceSettingsPatch(preset.values, snap);
          expect(err, isNull, reason: 'Preset ${preset.id} failed validation');
        }
      }
    });

    test('refuses masked RTSP value with SETTING_MASKED_VALUE', () {
      final snap = defaultServiceSettingsSnapshot();
      final err = validateServiceSettingsPatch(
        {'occupancy.rtsp_url.cam-area-b1-01': 'rtsp://***@192.0.2.10'},
        snap,
      );
      expect(err?.code, 'SETTING_MASKED_VALUE');
    });

    test('masks credentials in RTSP URLs', () {
      expect(
        maskRtspUrl('rtsp://viewer:S3cret@192.0.2.10:554/stream1'),
        'rtsp://***@192.0.2.10',
      );
      expect(
        maskRtspUrl('rtsp://192.0.2.10:554/stream1'),
        'rtsp://192.0.2.10',
      );
    });

    test('enforces cross-field face rules', () {
      final snap = defaultServiceSettingsSnapshot();

      final acceptErr = validateServiceSettingsPatch(
        {'face.policy.accept_threshold': 0.40},
        snap,
      );
      expect(acceptErr?.code, 'FACE_ACCEPT_NOT_ABOVE_REJECT');

      final exposureOk = validateServiceSettingsPatch(
        {
          'face.quality.exposure_mean_min': 90,
          'face.quality.exposure_mean_max': 180,
        },
        snap,
      );
      expect(exposureOk, isNull);

      final badExposure = validateServiceSettingsPatch(
        {
          'face.quality.exposure_mean_min': 220,
        },
        snap,
      );
      expect(badExposure?.code, 'SETTING_OUT_OF_BOUNDS');

      final framesErr = validateServiceSettingsPatch(
        {
          'face.policy.frame_budget': 2,
          'face.policy.min_consistent_frames': 3,
        },
        snap,
      );
      expect(framesErr?.code, 'FACE_CONSISTENT_FRAMES_OVER_BUDGET');

      final poseErr = validateServiceSettingsPatch(
        {
          'face.registration.min_samples_per_pose_bin': 10,
          'face.registration.max_samples_per_pose_bin': 5,
        },
        snap,
      );
      expect(poseErr?.code, 'FACE_POSE_SAMPLES_RANGE_INVALID');
    });
  });

  group('SettingsScreen presets, slider + numeric input sync, and tooltips',
      () {
    testWidgets(
        'supports applying/adding/deleting presets, synced slider & number input, and hover tooltips',
        (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = const Size(1920, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            devModeUnlockedProvider.overrideWith((ref) => true),
          ],
          child: const SentryDesktopApp(),
        ),
      );
      await tester.pump();

      await tester.tap(find.text('Administrator'));
      await tester.pump();
      await tester.tap(find.byKey(const Key('login_submit_button')));
      await tester.pump();

      await tester.tap(find.byKey(const Key('nav_tab_settings')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      // Switch to ALPR tab (index 2).
      await tester.tap(find.byKey(const Key('settings_tab_2')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      // 4. Verify hover tooltip contains the setting's description.
      final helpTooltip = tester.widget<Tooltip>(
        find.byKey(const Key('setting_help_alpr.detection.conf_threshold')),
      );
      expect(
        helpTooltip.message,
        contains('Plate detection confidence cutoff.'),
      );

      // 1. Clicking a built-in preset stages changes & enables Save changes.
      final saveBtnBefore = tester.widget<FilledButton>(
        find.byKey(const Key('settings_save_alpr_btn')),
      );
      expect(saveBtnBefore.onPressed, isNull);

      await tester.tap(
        find.byKey(const Key('settings_preset_alpr_strict_precision')),
      );
      await tester.pump();

      final saveBtnAfter = tester.widget<FilledButton>(
        find.byKey(const Key('settings_save_alpr_btn')),
      );
      expect(saveBtnAfter.onPressed, isNotNull);

      final sliderAfterPreset = tester.widget<Slider>(
        find.byKey(const Key('setting_slider_alpr.detection.conf_threshold')),
      );
      expect(sliderAfterPreset.value, closeTo(0.40, 0.001));

      // 3a. Editing number input updates Slider immediately.
      final inputFinder = find.byKey(
        const Key('setting_input_alpr.detection.conf_threshold'),
      );
      await tester.enterText(inputFinder, '0.72');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();

      final sliderAfterInput = tester.widget<Slider>(
        find.byKey(const Key('setting_slider_alpr.detection.conf_threshold')),
      );
      expect(sliderAfterInput.value, closeTo(0.72, 0.001));

      // 3b. Moving Slider updates the number input text.
      final sliderWidget = tester.widget<Slider>(
        find.byKey(const Key('setting_slider_alpr.detection.conf_threshold')),
      );
      sliderWidget.onChanged!(0.55);
      await tester.pump();

      final inputWidget = tester.widget<TextField>(inputFinder);
      expect(inputWidget.controller?.text, '0.55');

      // 2. Create and delete a custom preset inline.
      await tester.tap(find.byKey(const Key('settings_add_preset_alpr_btn')));
      await tester.pump();

      await tester.enterText(
        find.byKey(const Key('settings_preset_name_alpr_input')),
        'Rainy Gate',
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('settings_preset_save_alpr_btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('Rainy Gate'), findsOneWidget);

      // Delete custom preset via InputChip's delete icon.
      final chip = tester.widget<InputChip>(
        find.widgetWithText(InputChip, 'Rainy Gate'),
      );
      expect(chip.onDeleted, isNotNull);
      chip.onDeleted!.call();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('Rainy Gate'), findsNothing);
    });
  });
}
