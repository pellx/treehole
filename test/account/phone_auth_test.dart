import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:treehole/api/core/api_exception.dart';
import 'package:treehole/models/account/session.model.dart';
import 'package:treehole/services/account/phone_auth.service.dart';
import 'package:treehole/storage/credential.storage.dart';

import '../support/api_mock.dart';

void main() {
  const id = '11111111-1111-4111-8111-111111111111';
  const installation = '22222222-2222-4222-8222-222222222222';
  const phone = '13800138000';
  late PhoneAuthService flow;
  final sessions = <Session>[];
  final calls = <String>[];
  var registered = false;
  var direct = false;
  var hasCandidates = true;

  setUp(() {
    CredentialStorage.installationId = installation;
    sessions.clear();
    calls.clear();
    registered = false;
    direct = false;
    hasCandidates = true;
    flow = PhoneAuthService(
      activate: (s) async {
        sessions.add(s);
      },
    );
    ApiMock.install(
      MockClient((request) async {
        expect(request.method, 'POST');
        expect(request.headers['authorization'], isNull);
        final body = jsonDecode(utf8.decode(request.bodyBytes));
        final path = request.url.path;
        calls.add(path);
        http.Response reply(Map<String, Object> data, [int status = 200]) =>
            http.Response.bytes(utf8.encode(jsonEncode(data)), status);
        if (path == '/node/user/v1/auth/start') {
          expect(body['installation_id'], installation);
          expect(body['device_finger_print'], isA<Map>());
          expect(body['captcha_verify_param'], 'captcha');
          return reply({'flow_id': id, 'expires_in': 600});
        }
        expect(body['flow_id'], id);
        if (path == '/node/user/v1/phone/sms/send') {
          expect(body['phone'], phone);
          return reply({'sent': true, 'cooldown_seconds': 60});
        }
        if (path == '/node/user/v1/phone/sms/verify') {
          if (body['code'] != '123456') {
            return reply({'message': 'SMS_CODE_INVALID'}, 400);
          }
          return reply({'status': 'verified', 'registered': registered});
        }
        if (path == '/node/user/v1/auth/recoverable') {
          return reply({
            'preview_only': false,
            'direct_bind': direct,
            'candidates': !hasCandidates
                ? []
                : [
                    {
                      'ref': 'first',
                      'label': '甲＊＊',
                      'profile': {
                        'user_id': 31,
                        'user_display_id': '甲的昵称',
                        'avatar_url': null,
                        'created_at': '2020-01-05T12:00:00Z',
                      },
                    },
                    {'ref': 'second', 'label': '乙＊＊'},
                  ],
          });
        }
        if (path == '/node/user/v1/auth/recovery-profile') {
          expect(body['candidate'], 'second');
          expect(body['recovery_code'], 'mock-code');
          return reply({
            'user_id': 1,
            'user_display_id': '乙的昵称',
            'avatar_url': 'https://example.org/user-icon/mock.webp',
            'created_at': '2021-03-04T12:00:00Z',
          });
        }
        if (path == '/node/user/v1/auth/bind') {
          if (direct) {
            expect(body, {'flow_id': id, 'candidate': 'first'});
          } else {
            expect(body['candidate'], 'second');
            expect(body['recovery_code'], 'mock-code');
          }
        } else if (registered) {
          expect(path, '/node/user/v1/auth/login');
          expect(body, {'flow_id': id});
        } else {
          expect(path, '/node/user/v1/auth/register');
          if (body['user_display_id'] == '重复昵称') {
            return reply({'message': 'NAME_TAKEN'}, 400);
          }
          expect(body['user_display_id'], '新昵称');
        }
        return reply({
          'status': 'authenticated',
          'user_id': 1,
          'session_id': 2,
          'session_secret': 'mock',
          'refresh_token': 'mock-refresh',
          'expires_in': 1800,
        });
      }),
    );
  });

  Future<void> start() async {
    expect(flow.step, PhoneStep.captcha);
    await flow.start('captcha');
    expect(flow.step, PhoneStep.phone);
    expect((await flow.send(phone)).cooldownSeconds, 60);
    expect(flow.step, PhoneStep.code);
  }

  test('直绑只发送已验证流程和候选引用', () async {
    direct = true;
    await start();
    await flow.submit('123456', '');
    final options = await flow.findAccounts();
    expect(options.direct, isTrue);
    await flow.recover(options.candidates.first.ref, null);
    expect(flow.step, PhoneStep.done);
    expect(sessions, hasLength(1));
    expect(calls, isNot(contains('/node/user/v1/auth/recovery-profile')));
  });

  test('找回旧账号只使用短信验证后的候选和找回码，不注册新用户', () async {
    await start();
    expect(() => flow.findAccounts(), throwsStateError);
    await flow.submit('123456', '');
    final choices = await flow.findAccounts();
    expect(choices.candidates.first.profile?.name, '甲的昵称');
    expect(choices.candidates.last.profile, isNull);
    expect(choices.candidates.last.label, '乙＊＊');
    final profile = await flow.recoveryProfile('second', 'mock-code');
    expect(profile.id, 1);
    expect(profile.name, '乙的昵称');
    expect(profile.avatar, endsWith('/user-icon/mock.webp'));
    expect(profile.created.toUtc(), DateTime.utc(2021, 3, 4, 12));
    expect(flow.step, PhoneStep.name);
    expect(sessions, isEmpty);
    await flow.recover(choices.candidates.last.ref, 'mock-code');
    expect(flow.step, PhoneStep.done);
    expect(sessions.single.userId, 1);
    expect(calls, isNot(contains('/node/user/v1/auth/register')));
  });

  test('没有可恢复账号时直接设置昵称注册，无需再次验证', () async {
    hasCandidates = false;
    await start();
    await flow.submit('123456', '');
    expect((await flow.findAccounts()).candidates, isEmpty);
    expect(flow.step, PhoneStep.name);
    await flow.submit('', '新昵称');
    expect(flow.step, PhoneStep.done);
    expect(calls.where((path) => path.endsWith('/verify')), hasLength(1));
    expect(calls.last, '/node/user/v1/auth/register');
    expect(sessions, hasLength(1));
  });

  test('新用户短信校验后再选昵称，昵称冲突复用已验证流程', () async {
    await start();
    await flow.submit('123456', '');
    expect(flow.step, PhoneStep.name);
    expect(flow.canResend, isFalse);
    expect(sessions, isEmpty);
    await expectLater(
      flow.submit('', '重复昵称'),
      throwsA(isA<ApiException>().having((e) => e.code, 'code', 'NAME_TAKEN')),
    );
    expect(flow.step, PhoneStep.name);
    expect(sessions, isEmpty);
    await flow.submit('', '新昵称');
    expect(calls.where((p) => p.endsWith('/verify')), hasLength(1));
    expect(calls.where((p) => p.endsWith('/register')), hasLength(2));
    expect(flow.step, PhoneStep.done);
    expect(sessions.single.refreshToken, 'mock-refresh');
  });

  test('错误验证码可重试，已注册手机号直接登录', () async {
    registered = true;
    await start();
    await expectLater(
      flow.submit('000000', ''),
      throwsA(
        isA<ApiException>().having((e) => e.code, 'code', 'SMS_CODE_INVALID'),
      ),
    );
    expect(flow.step, PhoneStep.code);
    expect(sessions, isEmpty);
    await flow.submit('123456', '');
    expect(flow.step, PhoneStep.done);
    expect(calls.last, '/node/user/v1/auth/login');
    expect(calls, isNot(contains('/node/user/v1/auth/recoverable')));
    expect(sessions.single.userId, 1);
  });
}
