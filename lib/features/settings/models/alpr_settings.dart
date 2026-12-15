class AlprSettings {
  final double detectionConfidence;
  final double ocrConfidence;
  final int minReads;
  final int cooldownSeconds;
  final int timeoutSeconds;

  const AlprSettings({
    this.detectionConfidence = 0.25,
    this.ocrConfidence = 0.48,
    this.minReads = 3,
    this.cooldownSeconds = 90,
    this.timeoutSeconds = 5,
  });

  bool get isValid {
    return detectionConfidence >= 0.0 &&
        detectionConfidence <= 1.0 &&
        ocrConfidence >= 0.0 &&
        ocrConfidence <= 1.0 &&
        minReads >= 1 &&
        minReads <= 10 &&
        cooldownSeconds >= 0 &&
        cooldownSeconds <= 300 &&
        timeoutSeconds >= 1 &&
        timeoutSeconds <= 10;
  }

  /// Serializes the desktop handoff values using the ALPR service's YAML keys.
  /// The desktop app does not deliver this file to the service.
  String toLocalYaml() => '''detection:
  conf_threshold: $detectionConfidence
  ocr_conf_threshold: $ocrConfidence
  min_reads: $minReads
  cooldown_sec: $cooldownSeconds
api:
  timeout_sec: $timeoutSeconds''';

  AlprSettings copyWith({
    double? detectionConfidence,
    double? ocrConfidence,
    int? minReads,
    int? cooldownSeconds,
    int? timeoutSeconds,
  }) {
    return AlprSettings(
      detectionConfidence: detectionConfidence ?? this.detectionConfidence,
      ocrConfidence: ocrConfidence ?? this.ocrConfidence,
      minReads: minReads ?? this.minReads,
      cooldownSeconds: cooldownSeconds ?? this.cooldownSeconds,
      timeoutSeconds: timeoutSeconds ?? this.timeoutSeconds,
    );
  }
}
