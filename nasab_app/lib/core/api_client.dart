import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';

import 'api_exception.dart';
import 'token_store.dart';

class ApiResponse {
  const ApiResponse(this.status, this.data);
  final int status;
  final dynamic data;

  Map<String, dynamic> get json => (data as Map).cast<String, dynamic>();
}

/// Thin JSON client over Dio: bearer token, Arabic error mapping, and a
/// single 401 hook that signs the user out.
class ApiClient {
  ApiClient({required Dio dio, required TokenStore tokens, void Function()? onUnauthorized})
      : _dio = dio,
        _tokens = tokens,
        _onUnauthorized = onUnauthorized {
    _dio.options
      ..responseType = ResponseType.json
      ..headers['Accept'] = 'application/json'
      // We map every status ourselves.
      ..validateStatus = (_) => true;
  }

  final Dio _dio;
  final TokenStore _tokens;
  void Function()? _onUnauthorized;

  set onUnauthorized(void Function()? cb) => _onUnauthorized = cb;

  String get baseUrl => _dio.options.baseUrl;

  Future<ApiResponse> get(String path, {Map<String, dynamic>? query, Map<String, String>? headers}) =>
      _send('GET', path, query: query, headers: headers);

  /// [key] makes the write safe to send again: the server applies one key at
  /// most once and repeats its answer (see `Idempotency` in the backend).
  Future<ApiResponse> post(String path, {Object? data, String? key}) => _send('POST', path, data: data, key: key);

  Future<ApiResponse> put(String path, {Object? data, String? key}) => _send('PUT', path, data: data, key: key);

  Future<ApiResponse> delete(String path, {Object? data, String? key}) => _send('DELETE', path, data: data, key: key);

  /// The bytes of a file (a source picture or a recording).
  Future<Uint8List> download(String path, {Map<String, dynamic>? query}) async =>
      Uint8List.fromList((await _send('GET', path, query: query, bytes: true)).data as List<int>);

  Future<ApiResponse> _send(
    String method,
    String path, {
    Object? data,
    Map<String, dynamic>? query,
    Map<String, String>? headers,
    void Function(int, int)? onSendProgress,
    String? key,
    bool bytes = false,
  }) async {
    final token = await _tokens.read();
    final Response<dynamic> res;
    try {
      res = await _dio.request<dynamic>(
        path,
        data: data,
        queryParameters: query,
        onSendProgress: onSendProgress,
        options: Options(
          method: method,
          responseType: bytes ? ResponseType.bytes : null,
          // A keyed write that gets no answer is kept on the device and sent
          // again, so nobody has to watch a dead connection for a minute.
          receiveTimeout: key == null || data is FormData ? null : const Duration(seconds: 20),
          // A line that died in the middle of a file must not hold it forever.
          sendTimeout: data is FormData ? const Duration(minutes: 10) : null,
          headers: {
            if (token != null) 'Authorization': 'Bearer $token',
            'Idempotency-Key': ?key,
            ...?headers,
          },
        ),
      );
    } on DioException catch (e) {
      if (e.response != null) return _handle(e.response!);
      throw const ApiException(0, ApiException.connection);
    }
    return _handle(res);
  }

  /// Multipart upload with progress (narrations).
  Future<ApiResponse> upload(
    String path,
    FormData form, {
    void Function(int sent, int total)? onProgress,
    String? key,
  }) => _send('POST', path, data: form, onSendProgress: onProgress, key: key);

  Future<ApiResponse> _handle(Response<dynamic> res) async {
    final status = res.statusCode ?? 0;
    // The API always answers in JSON. A page in its place is a Wi-Fi sign-in
    // page, and 502-504 is a gateway whose server is down: not reached.
    final file = res.requestOptions.responseType == ResponseType.bytes;
    final ok = status >= 200 && status < 400;
    final page = ok &&
        (file
            ? (res.headers.value(Headers.contentTypeHeader) ?? '').contains('text/html')
            : res.data is String && (res.data as String).trim().isNotEmpty);
    if (page || (status >= 502 && status <= 504)) throw const ApiException(0, ApiException.connection);
    if (ok) return ApiResponse(status, res.data);

    final data = file ? _decode(res.data) : res.data;
    final body = data is Map ? data.cast<String, dynamic>() : null;
    if (status == 401) {
      await _tokens.clear();
      _onUnauthorized?.call();
    }
    final errors = <String, List<String>>{};
    final raw = body?['errors'];
    if (raw is Map) {
      raw.forEach((k, v) => errors['$k'] = [for (final m in (v as List)) '$m']);
    }
    throw ApiException(
      status,
      (body?['message'] as String?) ?? ApiException.generic,
      fieldErrors: errors,
      body: body,
    );
  }

  /// The JSON of an error that answers a request for a file.
  static dynamic _decode(dynamic bytes) {
    try {
      return jsonDecode(utf8.decode(bytes as List<int>));
    } catch (_) {
      return null;
    }
  }
}
