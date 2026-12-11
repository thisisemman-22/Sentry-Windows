import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:campus_parking_desktop/features/face_registration/data/face_registration_api.dart';
import 'package:campus_parking_desktop/features/face_registration/data/face_registration_config.dart';
import 'package:campus_parking_desktop/features/face_registration/data/face_registration_models.dart';
import 'package:campus_parking_desktop/features/face_registration/state/face_registration_controller.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

/// In-memory adapter: records requests, never touches the network.
class _FakeAdapter implements HttpClientAdapter {
  final ResponseBody Function(RequestOptions o) responder;
  final List<RequestOptions> requests = [];
  _FakeAdapter(this.responder);

  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    requests.add(options);
    return responder(options);
  }

  @override
  void close({bool force = false}) {}
}

class _ThrowingAdapter implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<void>? cancelFuture) {
    throw DioException.connectionError(
      requestOptions: options,
      reason: 'refused',
    );
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _json(int status, Object body) => ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );

const _config = FaceRegistrationConfig(
  baseUrl: 'http://face.test:8767',
  apiKey: 'secret-key-123',
);

(FaceRegistrationApi, _FakeAdapter) _api(
    ResponseBody Function(RequestOptions o) responder) {
  final adapter = _FakeAdapter(responder);
  final dio = Dio()..httpClientAdapter = adapter;
  return (FaceRegistrationApi(config: _config, dio: dio), adapter);
}

Map<String, dynamic> _ok(Map<String, dynamic> data) =>
    {'ok': true, 'data': data, 'error': null};

Map<String, dynamic> _err(String code, String message) => {
      'ok': false,
      'data': null,
      'error': {'code': code, 'message': message},
    };

void main() {
  group('FaceRegistrationApi requests', () {
    test('start sends Bearer auth, JSON body and parses capture targets',
        () async {
      final (api, adapter) = _api((_) => _json(
            200,
            _ok({
              'registration_id': '8f3a',
              'enrollment_id': 'enr-1',
              'user_code': 'U001',
              'state': 'capturing',
              'min_samples': 35,
              'target_samples': 45,
              'max_samples': 70,
              'min_per_pose': 5,
              'max_per_pose': 10,
              'required_pose_bins': kFacePoseBins,
              'backend': {'state': 'processing'},
            }),
          ));

      final res = await api.start(const FaceStartRequest(
        enrollmentId: 'enr-1',
        userCode: 'U001',
        consentRef: 'consent-u001-2026',
        operatorRef: 'ict-admin-01',
      ));

      final req = adapter.requests.single;
      expect(req.method, 'POST');
      expect(req.uri.toString(), 'http://face.test:8767/api/v1/registration/start');
      expect(req.headers['Authorization'], 'Bearer secret-key-123');
      expect(req.data, {
        'enrollment_id': 'enr-1',
        'user_code': 'U001',
        'consent_ref': 'consent-u001-2026',
        'operator_ref': 'ict-admin-01',
      });
      expect(res.ok, isTrue);
      expect(res.data!.registrationId, '8f3a');
      expect(res.data!.maxSamples, 70);
      expect(res.data!.requiredPoseBins, hasLength(7));
      expect(res.rawEnvelope?['ok'], isTrue);
    });

    test('frame sends raw base64 JPEG and parses live feedback', () async {
      final (api, adapter) = _api((_) => _json(
            200,
            _ok({
              'accepted': true,
              'reason': null,
              'pose_bin': 'frontal',
              'accepted_count': 12,
              'pose_bin_counts': {'frontal': 6, 'slight_left': 6},
              'ready_to_finalize': false,
              'face_box': [180.0, 95.0, 220.0, 260.0],
              'other_face_boxes': [
                [10, 10, 40, 50]
              ],
              'closest_face_selected': true,
              'frame_size': [640, 480],
              'live_pose': {'yaw': 0.012, 'pitch': 0.541},
              'lighting': {
                'status': 'good',
                'mean_intensity': 134.2,
                'clipped_fraction': 0.0,
                'message': 'Lighting: Good (134/255)',
              },
            }),
          ));

      final bytes = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0]);
      final res = await api.frame(registrationId: '8f3a', jpegBytes: bytes);

      final body = adapter.requests.single.data as Map;
      expect(body['registration_id'], '8f3a');
      expect(body['image_base64'], base64Encode(bytes));
      expect(adapter.requests.single.uri.path, '/api/v1/registration/frame');

      final f = res.data!;
      expect(f.accepted, isTrue);
      expect(f.poseBinCounts, {'frontal': 6, 'slight_left': 6});
      expect(f.faceBox, [180.0, 95.0, 220.0, 260.0]);
      expect(f.otherFaceBoxes.single, [10.0, 10.0, 40.0, 50.0]);
      expect(f.frameSize, [640.0, 480.0]);
      expect(f.closestFaceSelected, isTrue);
      expect(f.liveYaw, closeTo(0.012, 1e-9));
      expect(f.lighting!.status, 'good');
    });

    test('verify sends two probe images; finalize/verify parse results',
        () async {
      final (api, adapter) = _api((o) => o.uri.path.endsWith('/verify')
          ? _json(
              200,
              _ok({
                'verified': true,
                'template_id': 'mock-1',
                'template_version': '1',
                'backend': {'state': 'completed'},
              }))
          : _json(
              200,
              _ok({
                'status': 'ready_for_verification',
                'samples_kept': 40,
                'outliers_dropped': 2,
              })));

      final fin = await api.finalize('8f3a');
      expect(fin.data!.status, FaceFinalizeData.readyForVerification);
      expect(fin.data!.samplesKept, 40);
      expect(fin.data!.outliersDropped, 2);

      final v = await api.verify(
        registrationId: '8f3a',
        probeJpegs: [Uint8List.fromList([1]), Uint8List.fromList([2])],
      );
      final body = adapter.requests.last.data as Map;
      expect(body['probe_images_base64'], hasLength(2));
      expect(v.data!.verified, isTrue);
      expect(v.data!.templateId, 'mock-1');
      expect(v.data!.backendState, 'completed');
    });

    test('health uses GET and cancel posts registration_id', () async {
      final (api, adapter) = _api((_) => _json(200, _ok({'min_samples': 35})));
      final h = await api.health();
      expect(adapter.requests.last.method, 'GET');
      expect(h.data!.minSamples, 35);
      await api.cancel('8f3a');
      expect(adapter.requests.last.uri.path, '/api/v1/registration/cancel');
      expect(adapter.requests.last.data, {'registration_id': '8f3a'});
    });
  });

  group('FaceRegistrationApi error mapping', () {
    Future<FaceServiceError> errorFor(ResponseBody body) async {
      final (api, _) = _api((_) => body);
      final res = await api.finalize('x');
      expect(res.ok, isFalse);
      return res.error!;
    }

    test('401 AUTHENTICATION_REQUIRED', () async {
      final e = await errorFor(
          _json(401, _err('AUTHENTICATION_REQUIRED', 'missing bearer')));
      expect(e.kind, FaceServiceErrorKind.authentication);
      expect(e.httpStatus, 401);
      expect(e.operatorMessage, contains('REGISTRATION_API_KEY'));
      expect(e.operatorMessage, isNot(contains('secret-key-123')));
    });

    test('422 REQUEST_INVALID', () async {
      final e = await errorFor(
          _json(422, _err('REQUEST_INVALID', 'unknown registration_id')));
      expect(e.kind, FaceServiceErrorKind.requestInvalid);
      expect(e.code, 'REQUEST_INVALID');
    });

    test('503 SERVICE_UNAVAILABLE and BACKEND_UNAVAILABLE', () async {
      final a =
          await errorFor(_json(503, _err('SERVICE_UNAVAILABLE', 'down')));
      final b =
          await errorFor(_json(503, _err('BACKEND_UNAVAILABLE', 'offline')));
      expect(a.kind, FaceServiceErrorKind.unavailable);
      expect(b.kind, FaceServiceErrorKind.unavailable);
      expect(b.operatorMessage, contains('refresh the enrollment state'));
    });

    test('error code wins over HTTP status; status used when body is empty',
        () async {
      final coded = await errorFor(
          _json(400, _err('BACKEND_UNAVAILABLE', 'uncertain outcome')));
      expect(coded.kind, FaceServiceErrorKind.unavailable);

      final bare = await errorFor(ResponseBody.fromString('', 503));
      expect(bare.code, 'SERVICE_UNAVAILABLE');
      expect(bare.kind, FaceServiceErrorKind.unavailable);

      final html = await errorFor(ResponseBody.fromString('<html/>', 500,
          headers: {
            Headers.contentTypeHeader: ['text/html']
          }));
      expect(html.code, 'HTTP_500');
      expect(html.kind, FaceServiceErrorKind.other);
    });

    test('ok:true without data, or 200 without envelope, is malformed',
        () async {
      final noData =
          await errorFor(_json(200, {'ok': true, 'data': null, 'error': null}));
      expect(noData.kind, FaceServiceErrorKind.malformed);
      final noEnvelope = await errorFor(_json(200, {'status': 'x'}));
      expect(noEnvelope.kind, FaceServiceErrorKind.malformed);
    });

    test('ok:false with HTTP 200 is still an error', () async {
      final e = await errorFor(_json(200, _err('REQUEST_INVALID', 'bad')));
      expect(e.kind, FaceServiceErrorKind.requestInvalid);
    });

    test('session_timeout is detected from code or message', () async {
      final e =
          await errorFor(_json(422, _err('REQUEST_INVALID', 'session_timeout')));
      expect(e.isSessionTimeout, isTrue);
      expect(e.operatorMessage, contains('120 s'));
    });

    test('network failure maps to network kind without leaking the key',
        () async {
      final dio = Dio()..httpClientAdapter = _ThrowingAdapter();
      final api = FaceRegistrationApi(config: _config, dio: dio);
      final res = await api.health();
      expect(res.error!.kind, FaceServiceErrorKind.network);
      expect(res.error.toString(), isNot(contains('secret-key-123')));
      expect(res.error!.operatorMessage, isNot(contains('secret-key-123')));
    });
  });

  group('FaceRegistrationConfig', () {
    test('redacts key and validates', () {
      expect(_config.toString(), isNot(contains('secret-key-123')));
      expect(_config.validate(), isNull);
      expect(
        const FaceRegistrationConfig(baseUrl: '', apiKey: 'k').validate(),
        contains('FACE_SERVICE_BASE_URL'),
      );
      expect(
        const FaceRegistrationConfig(baseUrl: 'http://x:8767', apiKey: ' ')
            .validate(),
        contains('REGISTRATION_API_KEY'),
      );
    });
  });

  group('close() does not abort an in-flight /cancel', () {
    test('API client: pending /cancel completes after close()', () async {
      final adapter = _HoldCancelAdapter();
      final api = FaceRegistrationApi(
          config: _config, dio: Dio()..httpClientAdapter = adapter);

      final pending = api.cancel('reg-1');
      await adapter.cancelStarted.future;
      api.close(); // what the provider's onDispose does
      expect(adapter.closedWithForce, isFalse);
      adapter.releaseCancel();

      final res = await pending;
      expect(res.ok, isTrue, reason: '${res.error}');
    });

    test('controller dispose mid-session: /cancel survives closing the client',
        () async {
      final adapter = _HoldCancelAdapter();
      final cancelResponded = Completer<int?>();
      final dio = Dio()
        ..httpClientAdapter = adapter
        ..interceptors.add(InterceptorsWrapper(onResponse: (r, h) {
          if (r.requestOptions.path.endsWith('/cancel')) {
            cancelResponded.complete(r.statusCode);
          }
          h.next(r);
        }));
      final api = FaceRegistrationApi(config: _config, dio: dio);
      final c = FaceRegistrationController(api: api, useTimer: false);

      await c.start(const FaceStartRequest(
        enrollmentId: 'enr-1',
        userCode: 'U001',
        consentRef: 'c-1',
        operatorRef: 'op-1',
      ));
      expect(c.state.sessionActive, isTrue);

      c.dispose(); // leaving the screen mid-session
      await adapter.cancelStarted.future;
      api.close(); // provider disposal right after
      adapter.releaseCancel();

      // Delivered to the client (not aborted) despite close().
      expect(
          await cancelResponded.future.timeout(const Duration(seconds: 2)), 200);
      expect(adapter.closedWithForce, isFalse);
    });
  });
}

/// Answers `/start` immediately and holds `/cancel` until released. Like a
/// real HTTP adapter, a *forced* close aborts the held request.
class _HoldCancelAdapter implements HttpClientAdapter {
  final Completer<void> cancelStarted = Completer<void>();
  final Completer<ResponseBody> _cancel = Completer<ResponseBody>();
  bool? closedWithForce;

  void releaseCancel() {
    if (!_cancel.isCompleted) {
      _cancel.complete(_json(200, _ok({})));
    }
  }

  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    if (options.uri.path.endsWith('/cancel')) {
      cancelStarted.complete();
      return _cancel.future;
    }
    return _json(200, _ok({'registration_id': 'reg-1'}));
  }

  @override
  void close({bool force = false}) {
    closedWithForce = force;
    if (force && !_cancel.isCompleted) {
      _cancel.completeError(DioException.connectionError(
        requestOptions: RequestOptions(),
        reason: 'connection force-closed',
      ));
    }
  }
}
