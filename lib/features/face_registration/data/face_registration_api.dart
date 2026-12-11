import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';

import 'face_registration_config.dart';
import 'face_registration_models.dart';

/// Thin client for the Face Service Registration API (`:8767`).
///
/// Separate from the SENTRY Backend [ApiClient]: different host, different
/// credential (`Authorization: Bearer <REGISTRATION_API_KEY>`), and raw face
/// frames must never travel through the Backend.
///
/// - Every response is parsed as `{ok, data, error}`.
/// - No logging interceptor is installed, so neither the key nor frame
///   payloads are ever written to logs.
/// - Frame bytes are base64-encoded only for the duration of a request and are
///   not retained by this class.
class FaceRegistrationApi {
  static const String _base = '/api/v1/registration';

  final Dio _dio;

  FaceRegistrationApi({required FaceRegistrationConfig config, Dio? dio})
      : _dio = dio ?? Dio() {
    final timeout = Duration(milliseconds: config.timeoutMs);
    _dio.options
      ..baseUrl = config.baseUrl.trim()
      ..connectTimeout = timeout
      ..sendTimeout = timeout
      ..receiveTimeout = timeout
      ..responseType = ResponseType.json
      ..contentType = Headers.jsonContentType
      // Accept every status so non-2xx envelopes can be parsed below.
      ..validateStatus = ((_) => true)
      ..headers['Authorization'] = 'Bearer ${config.apiKey.trim()}';
  }

  /// `GET /api/v1/registration/health`
  Future<FaceApiResult<FaceHealthData>> health() =>
      _send('GET', '$_base/health', null, FaceHealthData.fromJson);

  /// `POST /api/v1/registration/start`
  Future<FaceApiResult<FaceStartData>> start(FaceStartRequest request) =>
      _send('POST', '$_base/start', request.toJson(), FaceStartData.fromJson);

  /// `POST /api/v1/registration/frame` — one JPEG frame (raw base64).
  Future<FaceApiResult<FaceFrameData>> frame({
    required String registrationId,
    required Uint8List jpegBytes,
  }) =>
      _send(
        'POST',
        '$_base/frame',
        {
          'registration_id': registrationId,
          'image_base64': base64Encode(jpegBytes),
        },
        FaceFrameData.fromJson,
      );

  /// `POST /api/v1/registration/finalize`
  Future<FaceApiResult<FaceFinalizeData>> finalize(String registrationId) =>
      _send('POST', '$_base/finalize', {'registration_id': registrationId},
          FaceFinalizeData.fromJson);

  /// `POST /api/v1/registration/verify` — fresh frontal probe frames.
  Future<FaceApiResult<FaceVerifyData>> verify({
    required String registrationId,
    required List<Uint8List> probeJpegs,
  }) =>
      _send(
        'POST',
        '$_base/verify',
        {
          'registration_id': registrationId,
          'probe_images_base64': [for (final b in probeJpegs) base64Encode(b)],
        },
        FaceVerifyData.fromJson,
      );

  /// `POST /api/v1/registration/cancel`
  Future<FaceApiResult<FaceCancelData>> cancel(String registrationId) =>
      _send('POST', '$_base/cancel', {'registration_id': registrationId},
          FaceCancelData.fromJson);

  /// Non-forced: requests already in flight (e.g. a `/cancel` sent while the
  /// screen is being disposed) are allowed to finish; new requests are refused.
  void close() => _dio.close();

  Future<FaceApiResult<T>> _send<T>(
    String method,
    String path,
    Map<String, dynamic>? body,
    T Function(Object? data) parser,
  ) async {
    Response<dynamic> response;
    try {
      response = await _dio.request<dynamic>(
        path,
        data: body,
        options: Options(method: method),
      );
    } on DioException catch (e) {
      return FaceApiResult.failure(FaceServiceError(
        httpStatus: null,
        code: FaceServiceError.networkUnreachable,
        // Deliberately not e.toString(): keep request options/headers out.
        message: e.type.name,
        kind: FaceServiceErrorKind.network,
      ));
    }
    return parseEnvelope(response.statusCode, response.data, parser);
  }

  /// Parses a Face Service `{ok, data, error}` envelope. Exposed for tests.
  static FaceApiResult<T> parseEnvelope<T>(
    int? status,
    Object? body,
    T Function(Object? data) parser,
  ) {
    Object? decoded = body;
    if (decoded is String && decoded.trim().isNotEmpty) {
      try {
        decoded = jsonDecode(decoded);
      } on FormatException {
        decoded = null;
      }
    }

    if (decoded is! Map || !decoded.containsKey('ok')) {
      final ok2xx = status != null && status >= 200 && status < 300;
      final code = ok2xx
          ? FaceServiceError.responseInvalid
          : FaceServiceError.defaultCodeFor(status);
      return FaceApiResult.failure(FaceServiceError(
        httpStatus: status,
        code: code,
        message: ok2xx ? 'missing {ok, data, error} envelope' : 'HTTP $status',
        kind: ok2xx
            ? FaceServiceErrorKind.malformed
            : FaceServiceError.classify(code, status),
      ));
    }

    final env = Map<String, dynamic>.from(decoded);
    final ok = env['ok'] == true;
    final httpOk = status == null || (status >= 200 && status < 300);

    if (ok && httpOk) {
      final data = env['data'];
      if (data is! Map) {
        return FaceApiResult.failure(
          FaceServiceError(
            httpStatus: status,
            code: FaceServiceError.responseInvalid,
            message: 'envelope ok=true but data is missing',
            kind: FaceServiceErrorKind.malformed,
          ),
          raw: env,
        );
      }
      return FaceApiResult.success(parser(data), httpStatus: status, raw: env);
    }

    final err = env['error'] is Map
        ? Map<String, dynamic>.from(env['error'] as Map)
        : const <String, dynamic>{};
    final code =
        err['code']?.toString() ?? FaceServiceError.defaultCodeFor(status);
    final message = err['message']?.toString() ?? 'Request failed';
    return FaceApiResult.failure(
      FaceServiceError(
        httpStatus: status,
        code: code,
        message: message,
        kind: FaceServiceError.classify(code, status),
      ),
      raw: env,
    );
  }
}
