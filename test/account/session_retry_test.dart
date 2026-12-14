import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:treehole/api/core/api_client.dart';
import 'package:treehole/api/core/auth_interceptor.dart';
import 'package:treehole/api/user/device.api.dart';
import 'package:treehole/api/user/phone.api.dart';
import 'package:treehole/api/user/profile.api.dart';

import '../support/api_mock.dart';

void main() {
  test(
    'retry rebuilds multipart with new secret and the original publish key',
    () async {
      final dir = await Directory.systemTemp.createTemp('retry');
      addTearDown(() => dir.delete(recursive: true));
      final file = await File('${dir.path}/small.jpg').writeAsBytes([1, 2, 3]);
      final keys = <String?>[];
      var current = (id: 7, secret: 'before');
      ApiMock.install(
        MockClient((r) async {
          expect(r.headers['authorization'], 'Bearer 7.${current.secret}');
          expect(String.fromCharCodes(r.bodyBytes), contains('name="file"'));
          keys.add(r.headers['x-publish-id']);
          return keys.length == 1
              ? http.Response('{"message":"SESSION_INVALID"}', 401)
              : http.Response('{"avatar_url":"ok"}', 200);
        }),
      );
      ApiClient.auth = AuthInterceptor(
        () async => current,
        (_) async => current = (id: 7, secret: 'after'),
      );
      expect(await ProfileApi.uploadAvatar(file), 'ok');
      expect(keys, hasLength(2));
      expect(keys.first, isNotNull);
      expect(keys.first, keys.last);
    },
  );
  test(
    'phone change returns a new flow before invalidating all sessions',
    () async {
      ApiMock.install(
        MockClient((r) async {
          expect(r.headers['authorization'], 'Bearer 7.secret');
          final id = jsonDecode(r.body)['flow_id'];
          return http.Response(
            id == 'old'
                ? '{"status":"new_phone_required","flow_id":"new"}'
                : '{"status":"phone_changed"}',
            200,
          );
        }),
      );
      expect(await PhoneApi.completeChange('old'), 'new');
      expect(await PhoneApi.completeChange('new'), isNull);
    },
  );
  test('bindings and immediate unbind use the binding ID', () async {
    ApiMock.install(
      MockClient((r) async {
        if (r.method == 'GET') {
          return http.Response(
            '{"bindings":[{"binding_id":4,"device_id":1,"is_current":true,"status":"active","platform":"ios"}]}',
            200,
          );
        }
        expect(r.url.path, '/node/user/v1/device/unbind');
        expect(jsonDecode(r.body), {'binding_id': 4});
        return http.Response('{"success":true,"is_current":true}', 200);
      }),
    );
    final row = (await DeviceApi.bindings()).single;
    expect(row.platform, 'ios');
    expect(await DeviceApi.unbind(row.id), isTrue);
  });
}
