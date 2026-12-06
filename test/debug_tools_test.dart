import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:treehole/services/device_credential_store.dart';
import 'package:treehole/services/phone_account_store.dart';
import 'package:treehole/services/session_service.dart';
import 'package:treehole/services/storage.dart';
import 'package:treehole/services/test_api.dart';

/// 联调工具：测试后端造数接口（/test/*）与调试面板用到的本机操作。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final deviceSecret = 'a' * 64;
  final legacySessionSecret = 'c' * 64;
  const legacyToken = 'legacy-user-token';

  late Directory tmpDir;
  late List<http.Request> requests;

  void useClient(
    Map<String, Object?> Function(String path, Map<String, dynamic> body)
        respond,
  ) {
    TestApi.debugClient = MockClient((request) async {
      final path = request.url.path.replaceFirst('/node/', '');
      final body = request.body.isEmpty
          ? <String, dynamic>{}
          : jsonDecode(request.body) as Map<String, dynamic>;
      requests.add(request);
      final result = respond(path, body);
      final status = result['__status'] as int? ?? 200;
      final payload = Map<String, Object?>.from(result)..remove('__status');
      return http.Response.bytes(
        utf8.encode(jsonEncode(payload)),
        status,
        headers: const {'content-type': 'application/json; charset=utf-8'},
      );
    });
  }

  setUpAll(() async {
    tmpDir = await Directory.systemTemp.createTemp('debug_tools_test');
    Hive.init(tmpDir.path);
    await PostStorage.init();
    SessionService.debugSkipRealtime = true;
  });

  tearDownAll(() async {
    await Hive.close();
    if (await tmpDir.exists()) await tmpDir.delete(recursive: true);
    TestApi.debugClient = http.Client();
  });

  setUp(() {
    requests = [];
    FlutterSecureStorage.setMockInitialValues({
      'device_id': '7',
      'device_secret': deviceSecret,
      'user_external_token': legacyToken,
      'session_id': '3',
      'session_secret': legacySessionSecret,
    });
  });

  group('测试后端接口', () {
    test('读取配置、释放手机号、过期与注销会话', () async {
      useClient((path, body) => switch (path) {
            'test/info' => {
                'test_mode': true,
                'phone_prefix': '19999',
                'sms_code': '123456',
                'captcha_token': 'treehole-test-captcha',
              },
            'test/phone/release' => {'released': true, 'user_id': 42},
            'test/session/expire' => {'expired': true},
            'test/session/revoke' => {'revoked': true, 'user_id': 42},
            _ => throw StateError('Unexpected route $path'),
          });

      final info = await TestApi.info();
      expect(info?['phone_prefix'], '19999');
      expect(requests.first.method, 'GET');

      expect(await TestApi.releasePhone('19999000001'), isTrue);
      expect(jsonDecode(requests[1].body), {'phone': '19999000001'});

      expect(await TestApi.expireSession(120), isTrue);
      expect(jsonDecode(requests[2].body), {'session_id': 120});

      expect(await TestApi.revokeSession(120), isTrue);
      expect(jsonDecode(requests[3].body), {'session_id': 120});
      expect(TestApi.lastError, isNull);
    });

    test('后端未开启测试模式：404 给出明确原因', () async {
      useClient((path, body) => {
            '__status': 404,
            'message': 'Cannot POST /node/test/phone/release',
          });

      expect(await TestApi.releasePhone('19999000001'), isFalse);
      expect(TestApi.lastError, contains('未开启测试模式'));
    });

    test('造旧账号并导入本机：旧凭据写入安全存储', () async {
      useClient((path, body) => {
            'user_id': 50,
            'user_display_id': '旧用户1234',
            'user_token': 'legacy-token-50',
            'device_id': 9,
            'device_secret': deviceSecret,
            'session_id': 301,
            'session_secret': legacySessionSecret,
          });

      final creds = await TestApi.createLegacyAccount(displayName: '旧用户');
      expect(creds?['user_id'], 50);
      expect(jsonDecode(requests.single.body), {'user_display_id': '旧用户'});

      await TestApi.importLegacyCredentials(creds!);
      expect(await DeviceCredentialStore.getLegacySessionId(), 301);
      expect(
        await DeviceCredentialStore.getLegacySessionSecret(),
        legacySessionSecret,
      );
      expect(await DeviceCredentialStore.getDeviceId(), 9);
      expect(await DeviceCredentialStore.getDeviceSecret(), deviceSecret);
      expect(
        await DeviceCredentialStore.getUserExternalToken(),
        'legacy-token-50',
      );
    });
  });

  group('调试面板的本机操作', () {
    Future<void> seedAccount() async {
      await PhoneAccountStore.save(PhoneAccount(
        userId: 42,
        sessionId: 120,
        sessionSecret: 'session-secret',
        refreshToken: 'refresh-token',
        expiresAt: DateTime.now().add(const Duration(minutes: 30)),
        lastUsedAt: DateTime.now(),
      ));
      await PhoneAccountStore.setCurrent(42);
      await PostStorage.setRegistered(true);
    }

    test('清空本机账号：账号与登录态清掉，旧凭据保留', () async {
      await seedAccount();

      await SessionService.instance
          .debugClearLocal(keepLegacyCredentials: true);

      expect(await PhoneAccountStore.accounts(), isEmpty);
      expect(await PhoneAccountStore.current(), isNull);
      expect(PostStorage.isRegistered(), isFalse);
      expect(await DeviceCredentialStore.getLegacySessionId(), 3);
      expect(await DeviceCredentialStore.getUserExternalToken(), legacyToken);
      expect(await DeviceCredentialStore.getDeviceSecret(), deviceSecret);
    });

    test('模拟卸载重装：旧凭据与安装 ID 一并清掉', () async {
      await seedAccount();
      final before = await PhoneAccountStore.installationId();

      await SessionService.instance.debugClearLocal();

      expect(await PhoneAccountStore.accounts(), isEmpty);
      expect(await DeviceCredentialStore.getLegacySessionId(), isNull);
      expect(await DeviceCredentialStore.getUserExternalToken(), isNull);
      expect(await DeviceCredentialStore.getDeviceSecret(), isNull);
      expect(await PhoneAccountStore.installationId(), isNot(before));
    });

    test('改 Session 到期时间：只动本机，其他字段不变', () async {
      await seedAccount();

      final ok = await SessionService.instance
          .debugSetSessionExpiry(DateTime.now().subtract(const Duration(minutes: 1)));

      expect(ok, isTrue);
      final account = await PhoneAccountStore.current();
      expect(account?.expiresAt.isBefore(DateTime.now()), isTrue);
      expect(account?.sessionId, 120);
      expect(account?.refreshToken, 'refresh-token');
    });

    test('没有当前账号时返回 false', () async {
      expect(
        await SessionService.instance.debugSetSessionExpiry(DateTime.now()),
        isFalse,
      );
    });
  });
}
