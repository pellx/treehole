import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:treehole/api/core/api_exception.dart';
import 'package:treehole/api/messages/dm.api.dart';
import 'package:treehole/api/messages/system.api.dart';

import '../support/api_mock.dart';

void main() {
  test('私信与系统消息沿用各自的路由和会话鉴权', () async {
    final sent = <String>[];
    ApiMock.install(
      MockClient((request) async {
        expect(request.headers['authorization'], 'Bearer 7.secret');
        sent.add('${request.method} ${request.url.path}');
        return http.Response('{}', 200);
      }),
    );
    await DmApi.request(7, 'conversations');
    await SystemApi.request(7, '9/read', body: {});
    expect(sent, [
      'GET /node/messages/v1/conversations',
      'POST /node/messages/v1/system/9/read',
    ]);
  });

  test('切换账号后旧会话的请求在发出前被拦截', () async {
    var calls = 0;
    ApiMock.install(
      MockClient((_) async {
        calls++;
        return http.Response('{}', 200);
      }),
      id: 8,
    );
    final expired = throwsA(
      isA<ApiException>().having((e) => e.status, 'status', 401),
    );
    await expectLater(DmApi.request(7, 'unread'), expired);
    await expectLater(SystemApi.request(7, 'summary'), expired);
    expect(calls, 0);
  });
}
