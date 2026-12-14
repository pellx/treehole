import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:http/http.dart' as http;
import 'package:treehole/api/core/api_client.dart';
import 'package:treehole/api/core/auth_interceptor.dart';

/// Exercise Dio's actual serializer, including multipart boundaries.
class ApiMock implements HttpClientAdapter {
  final http.Client client;
  ApiMock(this.client);
  static void install(
    http.Client client, {
    int id = 7,
    String secret = 'secret',
  }) {
    ApiClient.dio.httpClientAdapter = ApiMock(client);
    ApiClient.auth = AuthInterceptor(
      () async => (id: id, secret: secret),
      (_) => throw StateError('Unexpected refresh'),
    );
  }

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? stream,
    Future<void>? cancel,
  ) async {
    final req = http.Request(options.method, options.uri);
    options.headers.forEach((k, v) => req.headers[k] = v.toString());
    if (stream != null) req.bodyBytes = await stream.expand((b) => b).toList();
    final res = await client.send(req);
    return ResponseBody.fromBytes(
      await res.stream.toBytes(),
      res.statusCode,
      headers: {
        'content-type': ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) => client.close();
}

set mockClient(http.Client client) => ApiMock.install(client);
