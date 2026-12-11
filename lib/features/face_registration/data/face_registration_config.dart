/// Connection settings for the Face Service Registration API (`:8767`).
///
/// Read from `--dart-define` (or `--dart-define-from-file`) like the rest of
/// [AppConfig]:
///   - `FACE_SERVICE_BASE_URL`  e.g. `http://192.168.1.20:8767`
///   - `REGISTRATION_API_KEY`   Bearer key issued by the Face Service team
///   - `FACE_SERVICE_TIMEOUT_MS` optional, defaults to 8000
///
/// The key is never hardcoded and is redacted from [toString] so it cannot
/// leak into logs or error banners.
class FaceRegistrationConfig {
  final String baseUrl;
  final String apiKey;
  final int timeoutMs;

  const FaceRegistrationConfig({
    required this.baseUrl,
    required this.apiKey,
    this.timeoutMs = 8000,
  });

  factory FaceRegistrationConfig.fromEnvironment() {
    const baseUrl = String.fromEnvironment('FACE_SERVICE_BASE_URL');
    const apiKey = String.fromEnvironment('REGISTRATION_API_KEY');
    const timeoutMs =
        int.fromEnvironment('FACE_SERVICE_TIMEOUT_MS', defaultValue: 8000);
    return const FaceRegistrationConfig(
      baseUrl: baseUrl,
      apiKey: apiKey,
      timeoutMs: timeoutMs,
    );
  }

  /// Returns an operator-facing problem description, or `null` when usable.
  String? validate() {
    final url = baseUrl.trim();
    if (url.isEmpty || !(url.startsWith('http://') || url.startsWith('https://'))) {
      return 'FACE_SERVICE_BASE_URL is not configured. Start the app with '
          '--dart-define=FACE_SERVICE_BASE_URL=http://<face-server>:8767';
    }
    if (apiKey.trim().isEmpty) {
      return 'REGISTRATION_API_KEY is not configured. Start the app with '
          '--dart-define=REGISTRATION_API_KEY=<key>';
    }
    return null;
  }

  @override
  String toString() =>
      'FaceRegistrationConfig(baseUrl: $baseUrl, apiKey: [REDACTED], timeoutMs: $timeoutMs)';
}
