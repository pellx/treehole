import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:web_socket/io_web_socket.dart';

import 'api_config.dart';

abstract final class TestAccess {
  static const origin = 'https://test-tree.leisure.xin';
  static const enabled = kDebugMode && ApiConfig.origin == origin;
  static const header = 'X-Treehole-Test-Key';
  static String? _key;

  static Future<void> init() async {
    if (!enabled || !Platform.isAndroid) return;
    final root = (await getApplicationSupportDirectory()).parent;
    final file = File('${root.path}/no_backup/.treehole-test.key');
    try {
      final key = (await file.readAsString()).trim();
      if (RegExp(r'^[!-~]+$').hasMatch(key)) _key = key;
    } on FileSystemException {
      debugPrint('树洞测试版尚未配置测试访问密钥');
    }
  }

  static bool trusted(Uri uri) =>
      uri.scheme == 'https' &&
      uri.host == 'test-tree.leisure.xin' &&
      uri.port == 443 &&
      uri.userInfo.isEmpty;

  static void authorize(
    RequestOptions request,
    RequestInterceptorHandler next,
  ) {
    if (enabled && trusted(request.uri)) {
      request.followRedirects = false;
      if (_key != null) request.headers[header] = _key;
    }
    next.next(request);
  }

  static Future<IOWebSocket> connect(
    Uri uri, {
    Iterable<String>? protocols,
    Map<String, String>? headers,
  }) async {
    if (!enabled ||
        uri.scheme != 'wss' ||
        !trusted(uri.replace(scheme: 'https'))) {
      throw const WebSocketException('测试连接地址无效');
    }
    final socket = await WebSocket.connect(
      uri.toString(),
      protocols: protocols,
      customClient: _HandshakeClient(),
      headers: {...?headers, if (_key != null) header: _key!},
    );
    return IOWebSocket.fromWebSocket(socket);
  }
}

// Reject redirects before dart:io can forward the custom handshake header.
class _HandshakeClient implements HttpClient {
  static final _client = HttpClient();

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async {
    if (!TestAccess.trusted(url)) throw const WebSocketException('测试握手地址无效');
    final request = await _client.openUrl(method, url);
    return request..followRedirects = false;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
