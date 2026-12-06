import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:treehole/services/api.dart';
import 'package:treehole/services/device_credential_store.dart';
import 'package:treehole/services/phone_account_store.dart';
import 'package:treehole/services/phone_auth_service.dart';
import 'package:treehole/services/session_service.dart';
import 'package:treehole/services/storage.dart';
import 'package:treehole_sdk/treehole_sdk.dart';

/// 短信认证 v2 的三条验收链路（单元层面，传输层换成 MockClient）：
///   1. 旧用户升级后认领原账号
///   2. Session 过期后自动续签
///   3. 同机切换账号后会话互不影响
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final deviceSecret = 'a' * 64;
  final legacySessionSecret = 'c' * 64;
  const legacyToken = 'legacy-token';
  const base = 'https://tree.leisure.xin/node/';

  late Directory tmpDir;
  late List<String> paths;
  late List<Map<String, dynamic>> bodies;

  void useClient(
    Future<Map<String, Object?>> Function(
      String path,
      Map<String, dynamic> body,
    )
    respond, {
    void Function(http.Request)? inspect,
  }) {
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
        inspect?.call(request);
        final path = request.url.path.replaceFirst('/node/', '');
        final body = request.body.isEmpty
            ? <String, dynamic>{}
            : jsonDecode(request.body) as Map<String, dynamic>;
        paths.add(path);
        bodies.add(body);
        final result = await respond(path, body);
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
    required int userId,
    required int sessionId,
    required String sessionSecret,
    required String refreshToken,
    int expiresIn = 1800,
  }) => {
    'user_id': userId,
    'session_id': sessionId,
    'session_secret': sessionSecret,
    'refresh_token': refreshToken,
    'expires_in': expiresIn,
  };

  Future<PhoneAccount> seedAccount({
    required int userId,
    required int sessionId,
    required String sessionSecret,
    required String refreshToken,
    Duration expiresIn = const Duration(minutes: 30),
    String? displayName,
    bool makeCurrent = true,
  }) async {
    final account = PhoneAccount(
      userId: userId,
      sessionId: sessionId,
      sessionSecret: sessionSecret,
      refreshToken: refreshToken,
      expiresAt: DateTime.now().add(expiresIn),
      displayName: displayName,
      lastUsedAt: DateTime.now(),
    );
    await PhoneAccountStore.save(account);
    if (makeCurrent) await PhoneAccountStore.setCurrent(userId);
    return account;
  }

  setUpAll(() async {
    tmpDir = await Directory.systemTemp.createTemp('session_service_test');
    Hive.init(tmpDir.path);
    await PostStorage.init();
    SessionService.debugSkipRealtime = true;
  });

  tearDownAll(() async {
    await Hive.close();
    if (await tmpDir.exists()) await tmpDir.delete(recursive: true);
    ApiService.debugHttpClient = http.Client();
  });

  setUp(() {
    paths = [];
    bodies = [];
    FlutterSecureStorage.setMockInitialValues({
      'device_id': '7',
      'device_secret': deviceSecret,
      'user_external_token': legacyToken,
      'session_id': '3',
      'session_secret': legacySessionSecret,
    });
    // 同步昵称走 ApiService 自己的客户端
    ApiService.debugHttpClient = MockClient(
      (request) async => http.Response(
        jsonEncode({'user_display_id': '旧账号'}),
        200,
        headers: const {'content-type': 'application/json; charset=utf-8'},
      ),
    );
  });

  test('旧注册标志被清理，认领所需的旧凭据保留', () async {
    await PostStorage.setRegistered(true);
    expect(await SessionService.instance.ensureSession(), isFalse);
    expect(PostStorage.isRegistered(), isFalse);
    expect(await DeviceCredentialStore.getLegacySessionId(), 3);
    expect(await DeviceCredentialStore.getUserExternalToken(), legacyToken);
  });

  test('每个账号只读取和清除自己的发帖草稿', () async {
    await PostStorage.savePostDraft(1, {'content': 'A 的草稿'});
    await PostStorage.savePostDraft(2, {'content': 'B 的草稿'});
    expect(PostStorage.getPostDraft(1)?['content'], 'A 的草稿');
    expect(PostStorage.getPostDraft(2)?['content'], 'B 的草稿');
    await PostStorage.clearPostDraft(1);
    expect(PostStorage.getPostDraft(1), isNull);
    expect(PostStorage.getPostDraft(2)?['content'], 'B 的草稿');
    await PostStorage.clearPostDraft(2);
  });

  test('同一帖子下的评论草稿按账号隔离', () async {
    await PostStorage.saveCommentDraft(1, 55, '账号一');
    await PostStorage.saveCommentDraft(2, 55, '账号二');
    expect(PostStorage.getCommentDraft(1, 55), '账号一');
    expect(PostStorage.getCommentDraft(2, 55), '账号二');
    await PostStorage.clearCommentDraft(1, 55);
    expect(PostStorage.getCommentDraft(1, 55), isNull);
    expect(PostStorage.getCommentDraft(2, 55), '账号二');
    await PostStorage.clearCommentDraft(2, 55);
  });

  test('旧会话迟到的拒绝不影响已续签的凭据或其他账号', () async {
    final original = await seedAccount(
      userId: 1,
      sessionId: 101,
      sessionSecret: 'old-access',
      refreshToken: 'old-refresh',
    );
    final replacement = original.copyWith(
      sessionSecret: 'fresh-access',
      refreshToken: 'fresh-refresh',
    );
    await PhoneAccountStore.save(replacement);
    await seedAccount(
      userId: 2,
      sessionId: 201,
      sessionSecret: 'other-access',
      refreshToken: 'other-refresh',
    );
    final service = SessionService.instance;
    useClient(
      (path, body) async => sessionJson(
        userId: 1,
        sessionId: 101,
        sessionSecret: 'renewed-access',
        refreshToken: 'renewed-refresh',
      ),
    );
    await service.invalidate(original);
    expect(await service.ensureSession(), isTrue);
    expect(await service.switchToAccount(1), isTrue);
    expect(paths, isEmpty);
    await service.switchToAccount(2);
    await service.invalidate(replacement);
    expect(await service.ensureSession(), isTrue);
    expect(paths, isEmpty);
    expect(await service.switchToAccount(1), isTrue);
    expect(bodies.single, {'refresh_token': 'fresh-refresh'});
  });

  group('旧用户升级后认领原账号', () {
    test('凭旧 Session 认领：保留原 user_id，旧凭据不再提交', () async {
      useClient(
        (path, body) async => switch (path) {
          'user/phone-auth/v2/verify' => {
            'status': 'registration_required',
            'can_bind': true,
            'saved_account': {'user_display_id': '旧账号'},
            'expires_in': 300,
          },
          'user/phone-auth/v2/complete' => sessionJson(
            userId: 42,
            sessionId: 120,
            sessionSecret: 'session-120',
            refreshToken: '120.refresh',
          ),
          _ => throw StateError('Unexpected route $path'),
        },
      );

      final result = await PhoneAuthService.verifyCode(
        flowId: 'flow-1',
        code: '123456',
      );
      expect(result?.status, 'registration_required');
      expect(result?.canBind, isTrue);
      expect(result?.savedDisplayName, '旧账号');

      final session = await PhoneAuthService.claim('flow-1');
      expect(session, isNotNull);
      expect(bodies[1]['action'], 'bind');
      expect(bodies[1]['legacy_session'], {
        'session_id': 3,
        'session_secret': legacySessionSecret,
      });

      await SessionService.instance.adoptPhoneSession(
        session!,
        claimedLegacy: true,
      );

      // 昵称同步独立于登录完成，这里单独等待资料同步。
      await SessionService.instance.syncProfile();
      // 原账号的 user_id 原样保留
      final current = await PhoneAccountStore.current();
      expect(current?.userId, 42);
      expect(current?.sessionId, 120);
      expect(current?.refreshToken, '120.refresh');
      expect(current?.displayName, '旧账号');
      expect(PostStorage.isRegistered(), isTrue);

      // 旧凭据已清掉，之后的验证请求不再带
      expect(await DeviceCredentialStore.getLegacySessionId(), isNull);
      expect(await DeviceCredentialStore.getLegacySessionSecret(), isNull);
      expect(await DeviceCredentialStore.getUserExternalToken(), isNull);

      await PhoneAuthService.verifyCode(flowId: 'flow-2', code: '654321');
      expect(bodies.last.containsKey('legacy_session'), isFalse);
      expect(bodies.last.containsKey('saved_account'), isFalse);
    });

    test('升级后未认领前：旧凭据保留在本地，当前视为未登录', () async {
      expect(await SessionService.instance.ensureSession(), isFalse);
      expect(await SessionService.instance.freshSession(), isNull);
      expect(await DeviceCredentialStore.getLegacySessionId(), 3);
      expect(await DeviceCredentialStore.getUserExternalToken(), legacyToken);
      expect(await DeviceCredentialStore.hasActiveSession(), isFalse);
      expect(paths, isEmpty);
    });
  });

  test('A 续签期间切到 B：A 的凭据更新，但当前账号仍是 B', () async {
    await seedAccount(
      userId: 1,
      sessionId: 101,
      sessionSecret: 'a',
      refreshToken: 'old-a',
      expiresIn: const Duration(minutes: 1),
    );
    await seedAccount(
      userId: 2,
      sessionId: 201,
      sessionSecret: 'b',
      refreshToken: 'old-b',
      makeCurrent: false,
    );
    final started = Completer<void>();
    final reply = Completer<Map<String, Object?>>();
    useClient((path, body) {
      started.complete();
      return reply.future;
    });
    final service = SessionService.instance;
    final request = service.freshAccount(expectedUserId: 1);
    await started.future;
    final switched = service.switchToAccount(2);
    // Wait for the switch to take effect before allowing A's response to arrive.
    while ((await PhoneAccountStore.current())?.userId != 2) {
      await Future<void>.delayed(Duration.zero);
    }
    reply.complete(
      sessionJson(
        userId: 1,
        sessionId: 101,
        sessionSecret: 'a-next',
        refreshToken: 'new-a',
      ),
    );
    expect(await switched, isTrue);
    expect(await request, isNull);
    expect((await PhoneAccountStore.current())?.userId, 2);
    expect((await PhoneAccountStore.byUserId(1))?.refreshToken, 'new-a');
  });

  test('换绑期间先收到 A 的会话失效通知，不会注销 B', () async {
    await seedAccount(
      userId: 1,
      sessionId: 101,
      sessionSecret: 'a',
      refreshToken: 'a0',
    );
    await seedAccount(
      userId: 2,
      sessionId: 201,
      sessionSecret: 'b',
      refreshToken: 'b0',
      makeCurrent: false,
    );
    final service = SessionService.instance;
    expect(
      await service.changePhone((userId) async {
        expect(userId, 1);
        await service.handleSessionInvalidatedFromWs(101);
        expect((await PhoneAccountStore.current())?.userId, 1);
        return true;
      }),
      isTrue,
    );
    expect(await PhoneAccountStore.byUserId(1), isNull);
    expect((await PhoneAccountStore.current())?.userId, 2);
    expect(paths, isEmpty);
  });

  test('A 的资料响应晚于切号，不会覆盖 B 的展示昵称', () async {
    await seedAccount(
      userId: 1,
      sessionId: 101,
      sessionSecret: 'a',
      refreshToken: 'a0',
    );
    await seedAccount(
      userId: 2,
      sessionId: 201,
      sessionSecret: 'b',
      refreshToken: 'b0',
      makeCurrent: false,
      displayName: '账号B',
    );
    final started = Completer<void>();
    final reply = Completer<http.Response>();
    ApiService.debugHttpClient = MockClient((request) {
      started.complete();
      return reply.future;
    });
    final sync = SessionService.instance.syncProfile();
    await started.future;
    await PhoneAccountStore.setCurrent(2);
    await PostStorage.saveDisplayName('账号B');
    reply.complete(
      http.Response.bytes(
        utf8.encode(jsonEncode({'user_display_id': '账号A'})),
        200,
        headers: const {'content-type': 'application/json; charset=utf-8'},
      ),
    );
    await sync;
    expect((await PhoneAccountStore.byUserId(1))?.displayName, '账号A');
    expect((await PhoneAccountStore.current())?.displayName, '账号B');
  });

  test('503 切号失败时保留当前账号和目标账号', () async {
    await seedAccount(
      userId: 1,
      sessionId: 101,
      sessionSecret: 'a',
      refreshToken: 'a0',
    );
    await seedAccount(
      userId: 2,
      sessionId: 201,
      sessionSecret: 'b',
      refreshToken: 'b0',
      expiresIn: const Duration(minutes: -1),
      makeCurrent: false,
    );
    useClient((_, _) async => {'__status': 503});
    expect(await SessionService.instance.switchToAccount(2), isFalse);
    expect((await PhoneAccountStore.current())?.userId, 1);
    expect((await PhoneAccountStore.byUserId(2))?.refreshToken, 'b0');
  });

  test('退出等待正在进行的续签，并使用轮换后的凭据注销', () async {
    await seedAccount(
      userId: 1,
      sessionId: 101,
      sessionSecret: 'a',
      refreshToken: 'a0',
      expiresIn: const Duration(minutes: 1),
    );
    final started = Completer<void>();
    final reply = Completer<Map<String, Object?>>();
    useClient(
      (path, _) async {
        if (path.endsWith('/refresh')) {
          started.complete();
          return reply.future;
        }
        expect(path, 'user/phone-auth/v2/devices/revoke');
        return {'success': true};
      },
      inspect: (request) {
        if (request.url.path.endsWith('/revoke')) {
          expect(request.headers['x-session-secret'], 'a-next');
        }
      },
    );
    final refresh = SessionService.instance.freshAccount();
    await started.future;
    final logout = SessionService.instance.logout();
    expect(await SessionService.instance.freshAccount(), isNull);
    reply.complete(
      sessionJson(
        userId: 1,
        sessionId: 101,
        sessionSecret: 'a-next',
        refreshToken: 'a1',
      ),
    );
    expect(await refresh, isNull);
    await logout;
    expect(paths, hasLength(2));
    expect(await PhoneAccountStore.current(), isNull);
  });

  test('同机重登不等待资料，旧会话失效不移除新会话', () async {
    await seedAccount(
      userId: 1,
      sessionId: 101,
      sessionSecret: 'old',
      refreshToken: 'old-refresh',
    );
    final profile = Completer<http.Response>();
    ApiService.debugHttpClient = MockClient((_) => profile.future);
    final sessions = SessionService.instance;
    await sessions.runPhoneSignIn(() async {
      await sessions.handleSessionInvalidatedFromWs(101);
      expect(await PhoneAccountStore.current(), isNull);
      await sessions.adoptPhoneSession(
        TreeholePhoneSession.fromJson(
          sessionJson(
            userId: 1,
            sessionId: 102,
            sessionSecret: 'new',
            refreshToken: 'new-refresh',
          ),
        ),
      );
      expect((await PhoneAccountStore.current())?.sessionId, 102);
      await sessions.handleSessionInvalidatedFromWs(101);
      expect((await PhoneAccountStore.current())?.sessionId, 102);
    });
    profile.complete(http.Response('{}', 503));
  });

  test('离线退出仅清理本机，同时报告远端未确认', () async {
    await seedAccount(
      userId: 1,
      sessionId: 101,
      sessionSecret: 'old',
      refreshToken: 'old-refresh',
    );
    useClient((_, _) async => {'__status': 503});
    final sessions = SessionService.instance;
    expect(
      await sessions.logout(expectedUserId: 2),
      LocalLogoutResult.unchanged,
    );
    expect(
      await sessions.logout(expectedUserId: 1),
      LocalLogoutResult.localOnly,
    );
    expect(await PhoneAccountStore.current(), isNull);
  });

  test('迟到的资料响应保留已经保存的新昵称', () async {
    final account = await seedAccount(
      userId: 1,
      sessionId: 101,
      sessionSecret: 'a',
      refreshToken: 'a0',
      displayName: '旧昵称',
    );
    final started = Completer<void>();
    final reply = Completer<http.Response>();
    ApiService.debugHttpClient = MockClient((_) {
      started.complete();
      return reply.future;
    });
    final sync = SessionService.instance.syncProfile();
    await started.future;
    await PhoneAccountStore.updateDisplayName(
      account,
      '新昵称',
      updateActiveDisplay: () => PostStorage.saveDisplayName('新昵称'),
    );
    reply.complete(
      http.Response.bytes(
        utf8.encode(jsonEncode({'user_display_id': '旧昵称'})),
        200,
      ),
    );
    await sync;
    expect((await PhoneAccountStore.current())?.displayName, '新昵称');
    expect(PostStorage.getDisplayName(), '新昵称');
  });

  test('退出后回到最近主动切换过的账号', () async {
    for (final id in [1, 2, 3]) {
      await seedAccount(
        userId: id,
        sessionId: id * 100,
        sessionSecret: 'access-$id',
        refreshToken: 'refresh-$id',
      );
    }
    useClient((_, _) async => {'success': true});
    expect(await SessionService.instance.switchToAccount(1), isTrue);
    expect(await SessionService.instance.switchToAccount(3), isTrue);
    await SessionService.instance.logout();
    expect((await PhoneAccountStore.current())?.userId, 1);
  });

  group('Session 过期后自动续签', () {
    test('临近到期：同一账号只续签一次，新 Session 与令牌一起保存', () async {
      await seedAccount(
        userId: 1,
        sessionId: 101,
        sessionSecret: 'session-101',
        refreshToken: '101.refresh',
        expiresIn: const Duration(minutes: 1),
      );
      var refreshCalls = 0;
      useClient((path, body) async {
        if (path != 'user/phone-auth/v2/refresh') {
          throw StateError('Unexpected route $path');
        }
        refreshCalls++;
        await Future<void>.delayed(const Duration(milliseconds: 20));
        return sessionJson(
          userId: 1,
          sessionId: 102,
          sessionSecret: 'session-102',
          refreshToken: '102.refresh',
        );
      });

      final results = await Future.wait<Object?>([
        SessionService.instance.ensureSession(),
        SessionService.instance.ensureSession(),
        SessionService.instance.freshSession(),
      ]);
      expect(results[0], isTrue);
      expect(results[1], isTrue);
      expect((results[2] as TreeholeSession).id, 102);

      expect(refreshCalls, 1);
      expect(bodies.single, {'refresh_token': '101.refresh'});

      final after = await PhoneAccountStore.current();
      expect(after?.sessionId, 102);
      expect(after?.sessionSecret, 'session-102');
      expect(after?.refreshToken, '102.refresh');
      expect(
        after!.expiresAt.isAfter(
          DateTime.now().add(const Duration(minutes: 25)),
        ),
        isTrue,
      );
      expect(after.refreshUncertain, isFalse);

      // 新的续期令牌没有临近到期：不再发请求
      await SessionService.instance.ensureSession();
      expect(refreshCalls, 1);
    });

    test('已过期：续签后继续使用', () async {
      await seedAccount(
        userId: 1,
        sessionId: 101,
        sessionSecret: 'session-101',
        refreshToken: '101.refresh',
        expiresIn: const Duration(minutes: -5),
      );
      useClient(
        (path, body) async => sessionJson(
          userId: 1,
          sessionId: 103,
          sessionSecret: 'session-103',
          refreshToken: '103.refresh',
        ),
      );

      final session = await SessionService.instance.freshSession();
      expect(session?.id, 103);
      expect(session?.secret, 'session-103');
    });

    test('PHONE_SESSION_INVALID：移除该账号，需重新短信登录', () async {
      await seedAccount(
        userId: 1,
        sessionId: 101,
        sessionSecret: 'session-101',
        refreshToken: '101.refresh',
        expiresIn: const Duration(minutes: -5),
      );
      useClient(
        (path, body) async => {
          '__status': 401,
          'code': 'PHONE_SESSION_INVALID',
          'message': '登录已失效',
        },
      );

      expect(await SessionService.instance.ensureSession(), isFalse);
      expect(await PhoneAccountStore.current(), isNull);
      expect(await PhoneAccountStore.accounts(), isEmpty);
      expect(PostStorage.isRegistered(), isFalse);
    });

    test('续签结果不确定：Session 未过期时保留账号且不再重放', () async {
      await seedAccount(
        userId: 1,
        sessionId: 101,
        sessionSecret: 'session-101',
        refreshToken: '101.refresh',
        expiresIn: const Duration(minutes: 1),
      );
      useClient((path, body) async => throw http.ClientException('offline'));

      expect(await SessionService.instance.ensureSession(), isTrue);
      final account = await PhoneAccountStore.current();
      expect(account?.refreshUncertain, isTrue);
      expect(account?.sessionId, 101);

      // 不再自动重放（重放已轮换的令牌会撤销登录）
      expect(await SessionService.instance.ensureSession(), isTrue);
      expect(paths.length, 1);
    });

    test('续签结果不确定且 Session 已过期：保留账号，停止自动重放', () async {
      await seedAccount(
        userId: 1,
        sessionId: 101,
        sessionSecret: 'session-101',
        refreshToken: '101.refresh',
        expiresIn: const Duration(minutes: -5),
      );
      useClient((path, body) async => throw http.ClientException('offline'));

      expect(await SessionService.instance.ensureSession(), isFalse);
      expect((await PhoneAccountStore.current())?.refreshUncertain, isTrue);
      expect(await SessionService.instance.ensureSession(), isFalse);
      expect(paths, hasLength(1));
    });

    for (final status in [502, 504]) {
      test('$status 续签结果不确定，停止自动重放', () async {
        await seedAccount(
          userId: 1,
          sessionId: 101,
          sessionSecret: 'test-session',
          refreshToken: 'test-refresh',
          expiresIn: const Duration(minutes: -1),
        );
        useClient((_, _) async => {'__status': status});
        expect(await SessionService.instance.ensureSession(), isFalse);
        expect((await PhoneAccountStore.current())?.refreshUncertain, isTrue);
        expect(await SessionService.instance.ensureSession(), isFalse);
        expect(paths, hasLength(1));
      });
    }

    test('503 保留账号，服务恢复后可以续签', () async {
      await seedAccount(
        userId: 1,
        sessionId: 101,
        sessionSecret: 'old-session',
        refreshToken: 'old-refresh',
        expiresIn: const Duration(minutes: -5),
      );
      useClient((path, body) async {
        if (paths.length == 1) return {'__status': 503};
        return sessionJson(
          userId: 1,
          sessionId: 101,
          sessionSecret: 'new-session',
          refreshToken: 'new-refresh',
        );
      });
      expect(await SessionService.instance.ensureSession(), isFalse);
      expect((await PhoneAccountStore.current())?.refreshUncertain, isFalse);
      expect(await SessionService.instance.ensureSession(), isTrue);
      expect((await PhoneAccountStore.current())?.refreshToken, 'new-refresh');
    });

    test('SESSION_REFRESH_TOO_SOON：Session 未过期时继续用', () async {
      await seedAccount(
        userId: 1,
        sessionId: 101,
        sessionSecret: 'session-101',
        refreshToken: '101.refresh',
        expiresIn: const Duration(minutes: 1),
      );
      useClient(
        (path, body) async => {
          '__status': 409,
          'code': 'SESSION_REFRESH_TOO_SOON',
          'message': '续签过于频繁',
        },
      );

      expect(await SessionService.instance.ensureSession(), isTrue);
      expect((await PhoneAccountStore.current())?.sessionId, 101);
    });
  });

  group('同机切换账号后会话互不影响', () {
    test('切换只换当前账号；续签只写回被续签的账号', () async {
      await seedAccount(
        userId: 1,
        sessionId: 101,
        sessionSecret: 'session-101',
        refreshToken: '101.refresh',
        displayName: '账号一',
      );
      await seedAccount(
        userId: 2,
        sessionId: 201,
        sessionSecret: 'session-201',
        refreshToken: '201.refresh',
        expiresIn: const Duration(minutes: 1),
        displayName: '账号二',
      );
      await PhoneAccountStore.setCurrent(1);

      var refreshCalls = 0;
      useClient((path, body) async {
        refreshCalls++;
        return sessionJson(
          userId: 2,
          sessionId: 202,
          sessionSecret: 'session-202',
          refreshToken: '202.refresh',
        );
      });

      // 账号一有效：直接切换，不发请求
      expect(await SessionService.instance.switchToAccount(1), isTrue);
      expect(refreshCalls, 0);
      expect((await SessionService.instance.freshSession())?.id, 101);

      // 切到账号二：只续签账号二
      expect(await SessionService.instance.switchToAccount(2), isTrue);
      expect(refreshCalls, 1);
      expect(bodies.single, {'refresh_token': '201.refresh'});
      expect((await SessionService.instance.freshSession())?.id, 202);

      final one = await PhoneAccountStore.byUserId(1);
      expect(one?.sessionId, 101);
      expect(one?.sessionSecret, 'session-101');
      expect(one?.refreshToken, '101.refresh');

      final two = await PhoneAccountStore.byUserId(2);
      expect(two?.sessionId, 202);
      expect(two?.refreshToken, '202.refresh');
      expect(two?.displayName, '账号二');

      // 切回账号一：账号二的新会话原样保留
      expect(await SessionService.instance.switchToAccount(1), isTrue);
      expect(refreshCalls, 1);
      expect((await PhoneAccountStore.current())?.userId, 1);
      expect((await PhoneAccountStore.byUserId(2))?.sessionId, 202);
      expect(await DeviceCredentialStore.getAccountKey(), 'user:1');
    });

    test('退出当前账号：注销的是它的 Session，本机回到另一个账号', () async {
      await seedAccount(
        userId: 1,
        sessionId: 101,
        sessionSecret: 'session-101',
        refreshToken: '101.refresh',
      );
      await seedAccount(
        userId: 2,
        sessionId: 201,
        sessionSecret: 'session-201',
        refreshToken: '201.refresh',
        makeCurrent: false,
      );
      await PhoneAccountStore.setCurrent(2);

      useClient((path, body) async {
        if (path != 'user/phone-auth/v2/devices/revoke') {
          throw StateError('Unexpected route $path');
        }
        return {'success': true};
      });

      await SessionService.instance.logout();

      expect(bodies.single, {'id': 201});
      expect(await PhoneAccountStore.byUserId(2), isNull);
      final current = await PhoneAccountStore.current();
      expect(current?.userId, 1);
      expect(current?.sessionId, 101);
      expect(PostStorage.isRegistered(), isTrue);
    });

    test('退出所有设备：当前账号被移除', () async {
      await seedAccount(
        userId: 1,
        sessionId: 101,
        sessionSecret: 'session-101',
        refreshToken: '101.refresh',
      );
      useClient((path, body) async {
        if (path != 'user/phone-auth/v2/devices/revoke-all') {
          throw StateError('Unexpected route $path');
        }
        return {'success': true};
      });

      expect(await SessionService.instance.revokeAllDevices(), isTrue);
      expect(await PhoneAccountStore.accounts(), isEmpty);
      expect(PostStorage.isRegistered(), isFalse);
    });

    test('退出所有设备期间切号，迟到的通知只清理原账号', () async {
      await seedAccount(
        userId: 1,
        sessionId: 101,
        sessionSecret: 'a-session',
        refreshToken: 'a-refresh',
      );
      await seedAccount(
        userId: 2,
        sessionId: 201,
        sessionSecret: 'b-session',
        refreshToken: 'b-refresh',
        makeCurrent: false,
      );
      final requestStarted = Completer<void>();
      final response = Completer<Map<String, Object?>>();
      useClient((path, body) {
        requestStarted.complete();
        return response.future;
      });
      final service = SessionService.instance;
      final pending = service.revokeAllDevices(expectedUserId: 1);
      await requestStarted.future;
      expect(await service.switchToAccount(2), isTrue);
      await service.handleSessionInvalidatedFromWs(101);
      response.complete({'__status': 503});
      expect(await pending, isFalse);
      expect(await PhoneAccountStore.byUserId(1), isNull);
      expect((await PhoneAccountStore.current())?.userId, 2);
      expect(await service.revokeAllDevices(expectedUserId: 1), isFalse);
    });

    test('退出指定设备：不是本机会话时当前账号不变', () async {
      await seedAccount(
        userId: 1,
        sessionId: 101,
        sessionSecret: 'session-101',
        refreshToken: '101.refresh',
      );
      useClient((path, body) async {
        if (path != 'user/phone-auth/v2/devices/revoke') {
          throw StateError('Unexpected route $path');
        }
        return {'success': true};
      });

      expect(await SessionService.instance.revokeDevice(999), isTrue);
      expect(bodies.single, {'id': 999});
      expect((await PhoneAccountStore.current())?.userId, 1);
    });
  });
}
