import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:uuid/uuid.dart';
import 'api_config.dart';
import 'api_exception.dart';
import 'auth_interceptor.dart';
import 'test_access.dart';

typedef Json = Map<String, dynamic>;

abstract final class ApiClient {
  static final dio = Dio(
    BaseOptions(
      baseUrl: ApiConfig.base,
      connectTimeout: ApiConfig.timeout,
      sendTimeout: ApiConfig.timeout,
      receiveTimeout: ApiConfig.timeout,
      followRedirects: false,
    ),
  )..interceptors.add(InterceptorsWrapper(onRequest: TestAccess.authorize));
  static AuthInterceptor? auth;
  static final _keys = <String, String>{};

  static Future<T> _send<T>(
    String method,
    String path, {
    Object? Function()? body,
    Json? query,
    bool signed = false,
    int? sessionId,
    String? publishHash,
    Duration? timeout,
  }) async {
    if (!path.startsWith('/') || path.startsWith('//')) {
      throw ArgumentError.value(path);
    }
    Future<T> attempt(Access? access) async {
      final headers = <String, String>{};
      if (access != null) {
        headers['Authorization'] = 'Bearer ${access.id}.${access.secret}';
      }
      if (publishHash != null) {
        final scope = '${access?.id}:$path:$publishHash';
        if (_keys.length >= 100 && !_keys.containsKey(scope)) {
          _keys.remove(_keys.keys.first);
        }
        headers['x-publish-id'] = _keys.putIfAbsent(
          scope,
          () => const Uuid().v4(),
        );
      }
      try {
        final response = await dio.request<Object?>(
          path,
          data: body?.call(),
          queryParameters: query,
          options: Options(
            method: method,
            responseType: T == Uint8List ? ResponseType.bytes : null,
            headers: headers,
            receiveTimeout: timeout,
          ),
        );
        final data = response.data;
        if (data is! T) {
          throw const ApiException('响应格式错误', code: 'INVALID_RESPONSE');
        }
        return data;
      } on DioException catch (e) {
        throw ApiException.fromDio(e);
      }
    }

    if (!signed) return attempt(null);
    final guard = auth;
    if (guard == null) throw const ApiException.signedOut();
    return guard.run(attempt, expectedId: sessionId);
  }

  static Future<Json> get(
    String path, {
    Json? query,
    bool signed = false,
    int? sessionId,
  }) => _send('GET', path, query: query, signed: signed, sessionId: sessionId);
  static Future<List<dynamic>> list(String path, {Json? query}) =>
      _send('GET', path, query: query);
  static Future<Json> post(
    String path,
    Json data, {
    bool signed = false,
    bool publish = false,
    int? sessionId,
  }) => _send(
    'POST',
    path,
    body: () => data,
    signed: signed || publish,
    sessionId: sessionId,
    publishHash: publish
        ? sha256.convert(utf8.encode(jsonEncode(data))).toString()
        : null,
  );

  static Future<Uint8List> privateImage(int sessionId, String id) =>
      _send<Uint8List>(
        'GET',
        '/messages/v1/images/${Uri.encodeComponent(id)}',
        signed: true,
        sessionId: sessionId,
      );
  static Future<Json> upload(
    String path,
    File file, {
    String? type,
    int? sessionId,
    String? publishKey,
  }) async {
    try {
      final bytes = await file.readAsBytes();
      return await _send<Json>(
        'POST',
        path,
        signed: true,
        sessionId: sessionId,
        timeout: const Duration(seconds: 90),
        publishHash: publishKey ?? '$type:${sha256.convert(bytes)}',
        body: () => FormData.fromMap({
          if (type != null) 'type': type,
          'file': MultipartFile.fromBytes(
            bytes,
            filename: file.uri.pathSegments.last,
          ),
        }),
      );
    } on FileSystemException {
      throw const ApiException('无法读取文件');
    }
  }

  static Future<void> download(String url, File file, Duration timeout) async {
    try {
      await dio.download(
        url,
        file.path,
        options: Options(receiveTimeout: timeout, followRedirects: true),
      );
    } on DioException catch (e) {
      throw ApiException.fromDio(e);
    }
    if (await file.length() == 0) throw const ApiException('文件为空');
  }

  static Future<Uint8List> bytes(String url) async {
    try {
      final response = await dio.get<List<int>>(
        url,
        options: Options(
          responseType: ResponseType.bytes,
          followRedirects: true,
        ),
      );
      return Uint8List.fromList(response.data!);
    } on DioException catch (e) {
      throw ApiException.fromDio(e);
    }
  }
}
