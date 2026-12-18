import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:profitnet/core/location/location_service.dart';
import 'package:profitnet/core/platform/link_opener.dart';

/// [LocationService] returning a canned result.
final class FakeLocationService implements LocationService {
  FakeLocationService(this.result);

  LocationResult result;

  /// Thrown instead of answering, although the contract says "never
  /// throws"; for robustness tests.
  Object? error;
  int calls = 0;
  int settingsOpened = 0;

  @override
  Future<LocationResult> currentLocation() async {
    calls++;
    if (error != null) {
      Error.throwWithStackTrace(error!, StackTrace.current);
    }
    return result;
  }

  @override
  Future<bool> openAppSettings() async {
    settingsOpened++;
    return true;
  }
}

/// What a [ScriptedHttpAdapter] answers to one request.
final class ScriptedResponse {
  const ScriptedResponse(
    this.status, [
    this.body,
    this.headers = const <String, List<String>>{},
  ]);

  final int status;
  final Object? body;

  /// Extra response headers, e.g. `Retry-After`.
  final Map<String, List<String>> headers;
}

/// HTTP adapter that records requests and answers from a callback, so the
/// whole Dio pipeline (interceptors included) runs without a network.
final class ScriptedHttpAdapter implements HttpClientAdapter {
  ScriptedHttpAdapter(this._respond);

  final Future<ScriptedResponse> Function(RequestOptions options) _respond;

  /// Every request seen, in order.
  final List<RequestOptions> requests = <RequestOptions>[];

  /// The `Authorization` header of each request at the time it was sent
  /// (the options object itself is reused, and mutated, by retries).
  final List<String?> authorizations = <String?>[];

  /// The `Idempotency-Key` header of each request at the time it was sent.
  final List<String?> idempotencyKeys = <String?>[];

  Iterable<RequestOptions> requestsTo(String path) =>
      requests.where((RequestOptions request) => request.path == path);

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    authorizations.add(options.headers['Authorization'] as String?);
    idempotencyKeys.add(options.headers['Idempotency-Key'] as String?);
    final ScriptedResponse response = await _respond(options);
    return ResponseBody.fromString(
      response.body == null ? '' : jsonEncode(response.body),
      response.status,
      headers: <String, List<String>>{
        ...response.headers,
        Headers.contentTypeHeader: <String>[
          response.status >= 400
              ? 'application/problem+json'
              : Headers.jsonContentType,
        ],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

/// Records the links the app asked to open instead of leaving the app.
final class FakeLinkOpener implements LinkOpener {
  final List<String> opened = <String>[];

  @override
  Future<bool> open(String url) async {
    opened.add(url);
    return true;
  }
}
