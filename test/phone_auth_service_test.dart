import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:treehole/services/api.dart';
import 'package:treehole/services/phone_account_store.dart';
import 'package:treehole/services/phone_auth_service.dart';
import 'package:treehole_sdk/treehole_sdk.dart';

/// 短信认证 v2（/user/phone-auth/v2）经 SDK 发出的请求与错误映射。
///
/// 走真实的 TreeholeClient，只把传输层换成 MockClient。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // 服务端要求旧凭据的 secret 为 64 位十六进制
  final deviceSecret = 'a' * 64;
  final legacySessionSecret = 'c' * 64;
  const legacyToken = 'legacy-token';
  const base = 'https://tree.leisure.xin/node/';

  final uuidV4 = RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
  );

  late List<String> paths;
  late List<Map<String, dynamic>> bodies;
  late List<Map<String, String>> headers;

  void useClient(
    Map<String, Object?> Function(String path, Map<String, dynamic> body)
        respond,
  ) {
    PhoneAuthService.debugClient = TreeholeClient(
      baseUri: Uri.parse(base),
      // 与生产一致：带登录态的请求读当前账号的 Session
      sessionProvider: () async {
        final account = await PhoneAccountStore.current();
        return account == null
            ? null
            : TreeholeSession(
                id: account.sessionId,
                secret: account.sessionSecret,
              );
      },
      httpClient: MockClient((request) async {
        final path = request.url.path.replaceFirst('/node/', '');
        final body = request.body.isEmpty
            ? <String, dynamic>{}
            : jsonDecode(request.body) as Map<String, dynamic>;
        paths.add(path);
        bodies.add(body);
        headers.add(request.headers);
        final result = respond(path, body);
        final status = result['__status'] as int? ?? 200;
        final payload = Map<String, Object?>.from(result)..remove('__status');
        return http.Response.bytes(
          utf8.encode(jsonEncode(payload)),
          status,
          headers: const {'content-type': 'application/json; charset=utf-8'},
        );
      }),
    );
  }

  Map<String, Object?> sessionJson({
    int userId = 42,
    int sessionId = 20,
    String sessionSecret = 'session-secret',
    String refreshToken = 'refresh-token-20',
    int expiresIn = 1800,
  }) =>
      {
        'user_id': userId,
        'session_id': sessionId,
        'session_secret': sessionSecret,
        'refresh_token': refreshToken,
        'expires_in': expiresIn,
      };

  Future<void> seedAccount() async {
    await PhoneAccountStore.save(PhoneAccount(
      userId: 42,
      sessionId: 20,
      sessionSecret: 'session-secret',
      refreshToken: 'refresh-token-20',
      expiresAt: DateTime.now().add(const Duration(minutes: 30)),
      lastUsedAt: DateTime.now(),
    ));
    await PhoneAccountStore.setCurrent(42);
  }

  setUp(() {
    paths = [];
    bodies = [];
    headers = [];
    FlutterSecureStorage.setMockInitialValues({
      'device_id': '7',
      'device_secret': deviceSecret,
      'user_external_token': legacyToken,
      'session_id': '3',
      'session_secret': legacySessionSecret,
    });
  });

  test('人机验证 → 发送验证码 → 验证通过：带本次安装的 UUID 与旧账号凭据',
      () async {
    useClient((path, body) => switch (path) {
          'user/phone-auth/v2/start' => {
              'flow_id': 'flow-1',
              'expires_in': 600,
            },
          'user/phone-auth/v2/send' => {'sent': true, 'cooldown_seconds': 60},
          'user/phone-auth/v2/verify' => {
              'status': 'authenticated',
              ...sessionJson(),
            },
          _ => throw StateError('Unexpected route $path'),
        });

    final flow = await PhoneAuthService.start('captcha-param');
    expect(flow?.id, 'flow-1');
    expect(bodies.first['captcha_verify_param'], 'captcha-param');
    expect(bodies.first['installation_id'], matches(uuidV4));
    final installationId = bodies.first['installation_id'];

    final sms = await PhoneAuthService.sendCode('flow-1', '13800138000');
    expect(sms?.sent, isTrue);
    expect(bodies[1], {'flow_id': 'flow-1', 'phone': '13800138000'});

    final result = await PhoneAuthService.verifyCode(
      flowId: 'flow-1',
      code: '123456',
    );
    expect(result?.status, 'authenticated');
    expect(result?.session?.userId, 42);
    expect(result?.session?.session.id, 20);
    expect(result?.session?.session.secret, 'session-secret');
    expect(result?.session?.refreshToken, 'refresh-token-20');
    expect(
      result?.session?.expiresAt.isAfter(
          DateTime.now().add(const Duration(minutes: 25))),
      isTrue,
    );

    // verify 带上本机旧 Session 与旧账号凭据，供服务端判断能否认领原账号
    expect(bodies[2]['flow_id'], 'flow-1');
    expect(bodies[2]['code'], '123456');
    expect(bodies[2]['legacy_session'],
        {'session_id': 3, 'session_secret': legacySessionSecret});
    expect(bodies[2]['saved_account'], {
      'user_token': legacyToken,
      'device_id': 7,
      'device_secret': deviceSecret,
    });
    expect(paths, [
      'user/phone-auth/v2/start',
      'user/phone-auth/v2/send',
      'user/phone-auth/v2/verify',
    ]);
    expect(ApiService.lastError, isNull);

    // installation_id 持久保存：再次开启流程用同一个
    await PhoneAuthService.start('captcha-param-2');
    expect(bodies[3]['installation_id'], installationId);
  });

  test('registration_required：注册新账号，或认领本机原账号', () async {
    useClient((path, body) => switch (path) {
          'user/phone-auth/v2/verify' => {
              'status': 'registration_required',
              'can_bind': true,
              'saved_account': {'user_display_id': '旧账号'},
              'expires_in': 300,
            },
          'user/phone-auth/v2/complete' => sessionJson(sessionId: 22),
          _ => throw StateError('Unexpected route $path'),
        });

    final result =
        await PhoneAuthService.verifyCode(flowId: 'flow-1', code: '123456');
    expect(result?.status, 'registration_required');
    expect(result?.canBind, isTrue);
    expect(result?.savedDisplayName, '旧账号');
    expect(result?.session, isNull);

    final registered =
        await PhoneAuthService.register('flow-1', '新名字');
    expect(registered?.session.id, 22);
    expect(bodies[1], {
      'flow_id': 'flow-1',
      'action': 'register',
      'user_display_id': '新名字',
    });

    final claimed = await PhoneAuthService.claim('flow-1');
    expect(claimed?.session.id, 22);
    expect(claimed?.userId, 42);
    expect(bodies[2], {
      'flow_id': 'flow-1',
      'action': 'bind',
      'legacy_session': {'session_id': 3, 'session_secret': legacySessionSecret},
      'saved_account': {
        'user_token': legacyToken,
        'device_id': 7,
        'device_secret': deviceSecret,
      },
    });
  });

  test('续签：refresh_token 换回新的 Session 与新的续期令牌', () async {
    useClient((path, body) => switch (path) {
          'user/phone-auth/v2/refresh' => sessionJson(
              sessionId: 25,
              sessionSecret: 'session-secret-25',
              refreshToken: 'refresh-token-25',
            ),
          _ => throw StateError('Unexpected route $path'),
        });

    final refreshed = await PhoneAuthService.refresh('refresh-token-20');
    expect(bodies.single, {'refresh_token': 'refresh-token-20'});
    expect(refreshed?.session.id, 25);
    expect(refreshed?.session.secret, 'session-secret-25');
    expect(refreshed?.refreshToken, 'refresh-token-25');
  });

  test('设备管理：列表 / 退出指定设备 / 退出所有设备 / 换绑手机号', () async {
    await seedAccount();
    useClient((path, body) => switch (path) {
          'user/phone-auth/v2/devices' => {
              'devices': [
                {
                  'id': 20,
                  'device_name': 'Pixel 9',
                  'last_seen_at': '2026-12-05T10:00:00.000Z',
                },
                {
                  'id': 21,
                  'device_name': null,
                  'last_seen_at': '2026-12-04T08:30:00.000Z',
                },
              ],
            },
          'user/phone-auth/v2/devices/revoke' => {'success': true},
          'user/phone-auth/v2/devices/revoke-all' => {'success': true},
          'user/phone-auth/v2/phone/change/start' => {
              'flow_id': 'flow-change',
              'expires_in': 600,
            },
          _ => throw StateError('Unexpected route $path'),
        });

    final devices = await PhoneAuthService.listSessions();
    expect(devices?.length, 2);
    expect(devices?[0]['id'], 20);
    expect(devices?[0]['device_name'], 'Pixel 9');
    expect(devices?[1]['device_name'], isNull);

    expect(await PhoneAuthService.revokeSession(21), isTrue);
    expect(bodies[1], {'id': 21});

    expect(await PhoneAuthService.revokeAllSessions(), isTrue);
    expect(bodies[2], isEmpty);

    final flow = await PhoneAuthService.startPhoneChange('captcha-param');
    expect(flow?.id, 'flow-change');
    expect(bodies[3], {'captcha_verify_param': 'captcha-param'});

    // 这四个请求都带当前账号的 Session
    expect(paths, [
      'user/phone-auth/v2/devices',
      'user/phone-auth/v2/devices/revoke',
      'user/phone-auth/v2/devices/revoke-all',
      'user/phone-auth/v2/phone/change/start',
    ]);
    for (final h in headers) {
      expect(h['x-session-id'], '20');
      expect(h['x-session-secret'], 'session-secret');
    }
  });

  test('换绑：验证旧手机号后返回 nextFlow，验证新手机号后完成', () async {
    await seedAccount();
    useClient((path, body) => switch (path) {
          'user/phone-auth/v2/verify' => body['flow_id'] == 'flow-old'
              ? {
                  'status': 'new_phone_required',
                  'flow_id': 'flow-new',
                  'expires_in': 600,
                }
              : {'status': 'phone_changed'},
          _ => throw StateError('Unexpected route $path'),
        });

    final old = await PhoneAuthService.verifyCode(
      flowId: 'flow-old',
      code: '111111',
    );
    expect(old?.status, 'new_phone_required');
    expect(old?.nextFlow?.id, 'flow-new');

    final changed = await PhoneAuthService.verifyCode(
      flowId: 'flow-new',
      code: '222222',
    );
    expect(changed?.status, 'phone_changed');
  });

  test('业务错误：lastError 取服务端 code，其次 message', () async {
    useClient((path, body) => {
          '__status': 401,
          'code': 'PHONE_SESSION_INVALID',
          'message': '登录已失效',
        });
    final refreshed = await PhoneAuthService.refresh('refresh-token-20');
    expect(refreshed, isNull);
    expect(ApiService.lastError, 'PHONE_SESSION_INVALID');

    useClient((path, body) => {
          '__status': 400,
          'message': ['code must be longer than or equal to 4 characters'],
        });
    final result =
        await PhoneAuthService.verifyCode(flowId: 'flow-1', code: '1');
    expect(result, isNull);
    expect(ApiService.lastError,
        'code must be longer than or equal to 4 characters');

    useClient((path, body) => {
          '__status': 500,
          'message': 'Internal server error',
        });
    final flow = await PhoneAuthService.start('captcha-param');
    expect(flow, isNull);
    expect(ApiService.lastError, 'Internal server error');
  });

  test('旧凭据格式不合法时不随请求提交', () async {
    FlutterSecureStorage.setMockInitialValues({
      'device_id': '7',
      'device_secret': 'not-a-hex-secret',
      'user_external_token': legacyToken,
      'session_id': '3',
      'session_secret': 'not-a-hex-secret',
    });
    useClient((path, body) => {
          'status': 'registration_required',
          'can_bind': false,
          'expires_in': 300,
        });

    await PhoneAuthService.verifyCode(flowId: 'flow-1', code: '123456');
    expect(bodies.single.containsKey('legacy_session'), isFalse);
    expect(bodies.single.containsKey('saved_account'), isFalse);
  });

  test('没有旧凭据时不能认领原账号，也不发请求', () async {
    FlutterSecureStorage.setMockInitialValues({});
    useClient((path, body) => throw StateError('Unexpected route $path'));

    final proof = await PhoneAuthService.legacyProof();
    expect(proof.session, isNull);
    expect(proof.saved, isNull);

    final claimed = await PhoneAuthService.claim('flow-1');
    expect(claimed, isNull);
    expect(ApiService.lastError, PhoneAuthService.proofRequired);
    expect(paths, isEmpty);
  });

  test('只有旧 Session 时也用它认领', () async {
    FlutterSecureStorage.setMockInitialValues({
      'session_id': '3',
      'session_secret': legacySessionSecret,
    });
    useClient((path, body) => switch (path) {
          'user/phone-auth/v2/complete' => sessionJson(),
          _ => throw StateError('Unexpected route $path'),
        });

    final claimed = await PhoneAuthService.claim('flow-1');
    expect(claimed?.userId, 42);
    expect(bodies.single['legacy_session'],
        {'session_id': 3, 'session_secret': legacySessionSecret});
    expect(bodies.single.containsKey('saved_account'), isFalse);
  });
}
