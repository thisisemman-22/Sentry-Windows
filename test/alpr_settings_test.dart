import 'package:flutter_test/flutter_test.dart';
import 'package:campus_parking_desktop/features/settings/models/alpr_settings.dart';

void main() {
  group('AlprSettings', () {
    test('uses the handoff defaults and emits service YAML keys', () {
      const settings = AlprSettings();

      expect(settings.isValid, isTrue);
      expect(
        settings.toLocalYaml(),
        'detection:\n'
        '  conf_threshold: 0.25\n'
        '  ocr_conf_threshold: 0.48\n'
        '  min_reads: 3\n'
        '  cooldown_sec: 90\n'
        'api:\n'
        '  timeout_sec: 5',
      );
    });

    test('accepts inclusive proposed validation boundaries', () {
      const settings = AlprSettings(
        detectionConfidence: 0,
        ocrConfidence: 1,
        minReads: 1,
        cooldownSeconds: 300,
        timeoutSeconds: 10,
      );

      expect(settings.isValid, isTrue);
    });

    test('rejects values outside proposed validation ranges', () {
      expect(const AlprSettings(detectionConfidence: -0.01).isValid, isFalse);
      expect(const AlprSettings(ocrConfidence: 1.01).isValid, isFalse);
      expect(const AlprSettings(minReads: 0).isValid, isFalse);
      expect(const AlprSettings(cooldownSeconds: 301).isValid, isFalse);
      expect(const AlprSettings(timeoutSeconds: 0).isValid, isFalse);
    });
  });
}
