import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:treehole/api/core/api_client.dart';
import 'package:treehole/api/core/api_exception.dart';
import 'package:treehole/api/core/auth_interceptor.dart';
import 'package:treehole/api/user/auth.api.dart';
import 'package:treehole/api/user/phone.api.dart';
import 'package:treehole/api/user/session.api.dart';
import 'package:treehole/models/account/device_fingerprint.model.dart';

import '../support/api_mock.dart';

void main() {
  test(
    'verified flow issues a session directly and refresh keeps the long credential',
    () async {
      final fp = DeviceFingerprint.unknown();
      final paths = <String>[];
      ApiMock.install(
        MockClient((r) async {
          expect(r.headers['authorization'], isNull);
          final body = jsonDecode(r.body);
          paths.add(r.url.path);
          final reply = switch (r.url.path) {
            '/node/user/v1/auth/start' => {
              'flow_id': 'flow',
              'expires_in': 600,
            },
            '/node/user/v1/phone/sms/send' => {
              'sent': true,
              'cooldown_seconds': 60,
            },
            '/node/user/v1/phone/sms/verify' => {
              'status': 'verified',
              'registered': false,
            },
            '/node/user/v1/auth/register' => {
              'session_id': 2,
              'session_secret': 'first',
              'user_id': 5,
              'refresh_token': '2.refresh',
              'expires_in': 1800,
            },
            '/node/user/v1/session/refresh' => {
              'session_id': 2,
              'session_secret': 'next',
              'user_id': 5,
              'expires_in': 1800,
            },
            _ => throw StateError('Unexpected route'),
          };
          if (r.url.path.endsWith('/send')) {
            expect(body, {'flow_id': 'flow', 'phone': '13800138000'});
          }
          if (r.url.path.endsWith('/refresh')) {
            expect(body, {
              'device_finger_print': fp.toJson(),
              'refresh_token': '2.refresh',
            });
          }
          return http.Response(jsonEncode(reply), 200);
        }),
      );
      final id = await AuthApi.start(
        captcha: 'test',
        installationId: 'installation',
        fingerprint: fp,
      );
      expect(
        (await PhoneApi.sendSms(
          flowId: id,
          phone: '13800138000',
        )).cooldownSeconds,
        60,
      );
      expect(await PhoneApi.verifySms(flowId: id, code: '1234'), isFalse);
      final s = await AuthApi.register(id, 'test');
      final updated = await SessionApi.refresh(s.refreshToken, fp);
      expect(updated.secret, 'next');
      expect(updated.refreshToken, s.refreshToken);
      expect(paths.length, 5);
    },
  );

  test('concurrent 401s share a refresh and retry once', () async {
    var access = (id: 1, secret: 'old');
    int refreshes = 0;
    final auth = AuthInterceptor(() async => access, (_) async {
      refreshes++;
      await Future<void>.delayed(Duration.zero);
      return access = (id: 1, secret: 'new');
    });
    Future<String> send(Access a) async {
      if (a.secret == 'old') throw const ApiException.signedOut();
      return a.secret;
    }

    expect(await Future.wait([auth.run(send), auth.run(send)]), ['new', 'new']);
    expect(refreshes, 1);
  });
  test('do not replay a failed write across accounts', () async {
    var access = (id: 1, secret: 'old');
    final auth = AuthInterceptor(() async => access, (_) async => access);
    var calls = 0;
    await expectLater(
      auth.run<void>((a) async {
        calls++;
        access = (id: 2, secret: 'new');
        throw const ApiException.signedOut();
      }),
      throwsA(isA<ApiException>()),
    );
    expect(calls, 1);
  });
  test('do not refresh on OTP errors or retry endlessly', () async {
    var calls = 0;
    ApiMock.install(
      MockClient((r) async {
        calls++;
        return http.Response('{"message":"PHONE_AUTH_FLOW_EXPIRED"}', 401);
      }),
    );
    await expectLater(
      PhoneApi.verifySms(flowId: 'test', code: '1234'),
      throwsA(
        isA<ApiException>().having(
          (e) => e.code,
          'code',
          'PHONE_AUTH_FLOW_EXPIRED',
        ),
      ),
    );
    expect(calls, 1);
    var renewals = 0;
    ApiClient.auth = AuthInterceptor(() async => (id: 1, secret: 's'), (
      s,
    ) async {
      renewals++;
      return s;
    });
    ApiClient.dio.httpClientAdapter = ApiMock(
      MockClient(
        (r) async => http.Response('{"message":"SESSION_INVALID"}', 401),
      ),
    );
    await expectLater(SessionApi.validate(), throwsA(isA<ApiException>()));
    expect(renewals, 1);
  });
}
