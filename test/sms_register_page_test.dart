import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:treehole/pages/account/captcha_prompt.dart';
import 'package:treehole/pages/account/sms_register_page.dart';
import 'package:treehole/services/phone_account_store.dart';
import 'package:treehole/services/phone_auth_service.dart';
import 'package:treehole/theme/app_colors.dart';
import 'package:treehole_sdk/treehole_sdk.dart';

/// 手机号页在短信认证 v2 下的页面状态：
/// 发送验证码 → 验证 → registration_required（默认优先绑定原账号，小字进入注册新账号），
/// 以及换绑手机号（先旧号、再 nextFlow 验证新号）。
///
/// 走真实 SDK 客户端，只把传输层换成 MockClient；收尾请求返回业务错误，
/// 避免在测试里落盘凭据与建立实时连接。
void main() {
  final deviceSecret = 'b' * 64;
  final legacySessionSecret = 'd' * 64;
  const legacyToken = 'token-for-test';

  late List<String> paths;
  late List<Map<String, dynamic>> bodies;

  /// 手机号页 pop(true) 的结果
  late ValueNotifier<bool?> popResult;

  void useClient(
    FutureOr<Map<String, Object?>> Function(
      String path,
      Map<String, dynamic> body,
    )
    respond,
  ) {
    PhoneAuthService.debugClient = TreeholeClient(
      baseUri: Uri.parse('https://tree.leisure.xin/node/'),
      sessionProvider: () async => TreeholeSession(id: 7, secret: deviceSecret),
      httpClient: MockClient((request) async {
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

  /// 页面压在首页之上，便于观察 pop(true)
  Future<ValueNotifier<bool?>> pumpPage(
    WidgetTester tester, {
    bool changePhone = false,
    String flowId = 'flow-1',
    Future<String?> Function(BuildContext) requestCaptcha = showCaptchaPrompt,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: const [AppColors.light]),
        home: Builder(
          builder: (ctx) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () async {
                  popResult.value = await Navigator.of(ctx).push<bool>(
                    MaterialPageRoute(
                      builder: (_) => SmsRegisterPage(
                        flowId: flowId,
                        changePhone: changePhone,
                        changeUserId: changePhone ? 42 : null,
                        requestCaptcha: requestCaptcha,
                      ),
                    ),
                  );
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    return popResult;
  }

  setUp(() {
    paths = [];
    bodies = [];
    popResult = ValueNotifier<bool?>(null);
    FlutterSecureStorage.setMockInitialValues({
      'device_id': '7',
      'device_secret': deviceSecret,
      'user_external_token': legacyToken,
      'session_id': '3',
      'session_secret': legacySessionSecret,
    });
  });

  Future<void> saveAccount(int userId) async {
    await PhoneAccountStore.save(
      PhoneAccount(
        userId: userId,
        sessionId: userId,
        sessionSecret: deviceSecret,
        refreshToken: 'fixture-$userId',
        expiresAt: DateTime.now().add(const Duration(minutes: 30)),
        lastUsedAt: DateTime.now(),
      ),
    );
  }

  testWidgets('正式发码无场景；重发被限流仍保留已绑定号码和验证码', (tester) async {
    int sends = 0;
    useClient(
      (path, body) => switch (path) {
        'user/phone-auth/v2/send' => {
          'sent': ++sends == 1,
          'cooldown_seconds': 1,
        },
        'user/phone-auth/v2/verify' => {
          'status': 'registration_required',
          'can_bind': false,
        },
        _ => throw StateError('Unexpected route $path'),
      },
    );
    await pumpPage(tester);
    final phone = find.byType(TextField).first;
    await tester.enterText(phone, '13800138000');
    await tester.pump();
    await tester.tap(find.text('发送验证码'));
    await tester.pumpAndSettle();
    expect(find.text('注册/登录'), findsOneWidget);
    expect(find.textContaining('请输入名字'), findsNothing);
    expect(tester.widget<TextField>(phone).readOnly, isTrue);
    expect(find.text('更换号码'), findsOneWidget);
    final code = find.byType(TextField).at(1);
    await tester.enterText(code, '123456');
    await tester.pump(const Duration(seconds: 2));
    await tester.tap(find.text('重新发送'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(code).controller!.text, '123456');
    expect(tester.widget<TextField>(phone).readOnly, isTrue);
    await tester.tap(find.text('验证'));
    await tester.pumpAndSettle();
    expect(find.text('注册'), findsOneWidget);
    expect(find.textContaining('请输入名字'), findsOneWidget);
  });

  testWidgets('已确认发送的冷却响应恢复验证码输入', (tester) async {
    useClient((path, body) {
      expect(path, 'user/phone-auth/v2/send');
      return {'sent': false, 'cooldown_seconds': 30, 'can_verify': true};
    });
    await pumpPage(tester);
    await tester.enterText(find.byType(TextField).first, '13800138000');
    await tester.pump();
    await tester.tap(find.text('发送验证码'));
    await tester.pumpAndSettle();
    expect(find.text('请输入验证码'), findsOneWidget);
    expect(find.text('注册/登录'), findsOneWidget);
    expect(
      tester.widget<TextField>(find.byType(TextField).first).readOnly,
      isTrue,
    );
  });

  testWidgets('等待认领响应时阻止返回，失败后允许退出', (tester) async {
    final response = Completer<Map<String, Object?>>();
    useClient(
      (path, body) => switch (path) {
        'user/phone-auth/v2/send' => {'sent': true, 'cooldown_seconds': 60},
        'user/phone-auth/v2/verify' => {
          'status': 'registration_required',
          'can_bind': true,
          'saved_account': {'user_display_id': '旧账号', 'user_id': 42},
        },
        'user/phone-auth/v2/complete' => response.future,
        _ => throw StateError('Unexpected route $path'),
      },
    );
    await pumpPage(tester);
    await tester.enterText(find.byType(TextField).first, '13800138000');
    await tester.pump();
    await tester.tap(find.text('发送验证码'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(1), '123456');
    await tester.pump();
    await tester.tap(find.text('验证'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('绑定此账号'));
    await tester.pump();
    expect(paths.last, 'user/phone-auth/v2/complete');
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(find.byType(SmsRegisterPage), findsOneWidget);
    expect(
      tester
          .widget<IconButton>(
            find.widgetWithIcon(IconButton, Icons.arrow_back_ios_new),
          )
          .onPressed,
      isNull,
    );
    response.complete({'__status': 503, 'message': 'test unavailable'});
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(SmsRegisterPage), findsNothing);
  });

  testWidgets('未注册手机号：出现原账号卡片，绑定与注册两条收尾各自请求', (tester) async {
    useClient(
      (path, body) => switch (path) {
        'user/phone-auth/v2/send' => {
          'sent': true,
          'cooldown_seconds': 60,
          'scene': 'register',
        },
        'user/phone-auth/v2/verify' => {
          'status': 'registration_required',
          'can_bind': true,
          'saved_account': {
            'user_display_id': '旧账号',
            'user_id': 42,
            'avatar_url': null,
            'created_at': '2024-01-02T12:00:00.000Z',
          },
          'expires_in': 300,
        },
        'user/phone-auth/v2/complete' => {
          '__status': 400,
          'code': body['action'] == 'register'
              ? 'NAME_TAKEN'
              : 'ACCOUNT_ALREADY_EXISTS',
          'message': '操作失败',
        },
        _ => throw StateError('Unexpected route $path'),
      },
    );

    await pumpPage(tester);
    expect(find.text('注册/登录'), findsOneWidget);
    expect(find.text('发送验证码'), findsOneWidget);
    expect(find.text('请输入验证码'), findsNothing);
    final backPosition = tester.getTopLeft(
      find.byIcon(Icons.arrow_back_ios_new),
    );
    final titlePosition = tester.getTopLeft(find.text('注册/登录'));

    await tester.enterText(find.byType(TextField).first, '13800138000');
    await tester.pump();
    await tester.tap(find.text('发送验证码'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(bodies.first, {'flow_id': 'flow-1', 'phone': '13800138000'});
    // 发送成功即识别为未注册：标题、介绍、验证码和昵称框同时切换
    expect(find.text('注册'), findsOneWidget);
    expect(find.text('注册/登录'), findsNothing);
    expect(find.text('请输入验证码'), findsOneWidget);
    expect(find.text('请输入名字（每14天可更改一次）'), findsOneWidget);
    expect(
      tester.widget<TextField>(find.byType(TextField).at(1)).keyboardType,
      TextInputType.number,
    );
    expect(
      tester.widget<TextField>(find.byType(TextField).at(2)).keyboardType,
      TextInputType.text,
    );
    expect(find.text('该手机号未注册，请输入验证码并设置昵称完成注册'), findsOneWidget);
    expect(find.text('验证'), findsOneWidget);
    expect(find.textContaining('绑定原账号'), findsNothing);

    await tester.enterText(find.byType(TextField).at(1), '123456');
    await tester.enterText(find.byType(TextField).at(2), '预备昵称');
    await tester.pump();
    await tester.tap(find.text('验证'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    // verify 带上本机旧凭据
    expect(bodies[1]['flow_id'], 'flow-1');
    expect(bodies[1]['code'], '123456');
    expect(bodies[1]['legacy_session'], {
      'session_id': 3,
      'session_secret': legacySessionSecret,
    });
    // 默认优先绑定原账号：输入区换成原账号卡片（头像、昵称、ID、创建日期）
    // 返回按钮与标题保持在验证码页的原始位置
    final currentBackPosition = tester.getTopLeft(
      find.byIcon(Icons.arrow_back_ios_new),
    );
    expect(currentBackPosition.dx, closeTo(backPosition.dx, 0.5));
    expect(currentBackPosition.dy, closeTo(backPosition.dy, 0.5));
    final currentTitlePosition = tester.getTopLeft(find.text('注册'));
    expect(currentTitlePosition.dx, closeTo(titlePosition.dx, 0.5));
    expect(currentTitlePosition.dy, closeTo(titlePosition.dy, 0.5));
    expect(find.text('绑定此账号'), findsOneWidget);
    expect(find.text('（旧账号）'), findsOneWidget);
    expect(find.text('注册新账号'), findsOneWidget);
    expect(find.text('注册新账号将不会关联原账号历史数据'), findsOneWidget);
    expect(find.text('验证并注册'), findsNothing);
    expect(find.byType(TextField), findsNothing);
    expect(find.text('旧账号'), findsOneWidget);
    expect(find.text('待绑定'), findsOneWidget);
    expect(find.text('ID: 42'), findsOneWidget);
    expect(find.text('创建于 2024-01-02'), findsOneWidget);
    expect(find.textContaining('绑定会保留原账号的帖子和私信'), findsOneWidget);
    final intro = tester.widget<Text>(find.textContaining('绑定会保留原账号的帖子和私信'));
    final emphasis = (intro.textSpan! as TextSpan).children!.last as TextSpan;
    expect(emphasis.style?.fontWeight, FontWeight.w600);
    expect(emphasis.style?.color, AppColors.light.smsPage.subtitleEmphasis);

    final card = tester.widget<Container>(
      find.byKey(const Key('saved-account-card')),
    );
    final cardDecoration = card.decoration! as BoxDecoration;
    expect(cardDecoration.color, AppColors.light.smsPage.savedCardBg);
    expect(AppColors.dark.smsPage.savedTitle, const Color(0xFFFFFFFF));
    expect(AppColors.dark.smsPage.savedCardBg, const Color(0xFF2C2D2C));
    expect(AppColors.dark.smsPage.savedCardBorder, const Color(0x14FFFFFF));
    expect(AppColors.dark.smsPage.savedMeta, const Color(0xFF8C928F));

    // 标签与昵称顶部对齐；按钮和底部入口使用参考稿字号
    expect(
      tester.getCenter(find.text('待绑定')).dy,
      closeTo(tester.getCenter(find.text('旧账号')).dy, 2),
    );
    expect(tester.widget<Text>(find.text('待绑定')).style?.fontSize, 12);
    expect(tester.widget<Text>(find.text('旧账号')).style?.fontSize, 17);
    expect(tester.widget<Text>(find.text('绑定此账号')).style?.fontSize, 16);
    expect(
      tester.widget<Text>(find.text('绑定此账号')).style?.fontWeight,
      FontWeight.w600,
    );
    expect(tester.widget<Text>(find.text('（旧账号）')).style?.fontSize, 14);
    final bindPrimaryButton = tester.widget<ElevatedButton>(
      find.ancestor(
        of: find.text('绑定此账号'),
        matching: find.byType(ElevatedButton),
      ),
    );
    final bindPrimarySize = tester.getSize(find.byWidget(bindPrimaryButton));
    final introStyle = intro.textSpan?.style;
    expect(
      tester.widget<Scaffold>(find.byType(Scaffold).last).backgroundColor,
      AppColors.light.smsPage.pageBg,
    );
    final registerButton = tester.widget<TextButton>(
      find.ancestor(of: find.text('注册新账号'), matching: find.byType(TextButton)),
    );
    expect(registerButton.style?.textStyle?.resolve({})?.fontSize, 15);

    // 「注册新账号」在灰色提示上面
    expect(
      tester.getCenter(find.text('注册新账号')).dy,
      lessThan(
        tester
            .getCenter(find.byKey(const Key('register-new-account-disclaimer')))
            .dy,
      ),
    );

    // 点底部小字才进入注册流程：只出现昵称输入与注册按钮
    await tester.tap(find.text('注册新账号'));
    await tester.pump();
    expect(find.text('请输入名字（每14天可更改一次）'), findsOneWidget);
    expect(find.byType(TextField), findsOneWidget);
    expect(find.text('验证并注册'), findsOneWidget);
    expect(find.text('注册新账号将不会关联原账号历史数据'), findsNothing);
    expect(find.text('返回绑定原账号'), findsOneWidget);
    final registerIntro = tester.widget<Text>(
      find.textContaining('绑定会保留原账号的帖子和私信'),
    );
    expect(registerIntro.textSpan?.style, introStyle);
    expect(
      tester.widget<Scaffold>(find.byType(Scaffold).last).backgroundColor,
      AppColors.light.smsPage.pageBg,
    );
    expect(tester.widget<Text>(find.text('验证并注册')).style?.fontSize, 16);
    expect(
      tester.widget<Text>(find.text('验证并注册')).style?.fontWeight,
      FontWeight.w600,
    );

    // 未填昵称时主按钮不可用
    await tester.enterText(find.byType(TextField), '');
    await tester.pump();
    final disabled = tester.widget<ElevatedButton>(
      find.ancestor(
        of: find.text('验证并注册'),
        matching: find.byType(ElevatedButton),
      ),
    );
    expect(disabled.onPressed, isNull);
    expect(tester.getSize(find.byWidget(disabled)), bindPrimarySize);
    expect(
      disabled.style?.shape?.resolve({}),
      bindPrimaryButton.style?.shape?.resolve({}),
    );

    // 唤出输入法：输入滚动区避开键盘，底部入口保持原位
    final entryBeforeKeyboard = tester.getRect(
      find.byKey(const Key('register-entry')),
    );
    const fakeKeyboardHeight = 300.0;
    final logicalKeyboardHeight =
        fakeKeyboardHeight / tester.view.devicePixelRatio;
    addTearDown(tester.view.resetViewInsets);
    tester.view.viewInsets = const FakeViewPadding(bottom: fakeKeyboardHeight);
    await tester.pump();
    expect(
      tester.getRect(find.byKey(const Key('register-entry'))),
      entryBeforeKeyboard,
    );
    final keyboardListPadding =
        tester.widget<ListView>(find.byType(ListView)).padding as EdgeInsets;
    expect(keyboardListPadding.bottom, logicalKeyboardHeight);
    tester.view.resetViewInsets();
    await tester.pump();
    final restoredListPadding =
        tester.widget<ListView>(find.byType(ListView)).padding as EdgeInsets;
    expect(restoredListPadding.bottom, 0);
    expect(
      tester.getRect(find.byKey(const Key('register-entry'))),
      entryBeforeKeyboard,
    );

    await tester.enterText(find.byType(TextField), '新名字');
    await tester.pump();
    await tester.tap(find.text('验证并注册'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(bodies[2], {
      'flow_id': 'flow-1',
      'action': 'register',
      'user_display_id': '新名字',
    });
    expect(find.text('用户名被占用'), findsOneWidget);

    await tester.tap(find.text('返回绑定原账号'));
    await tester.pump();
    await tester.tap(find.text('绑定此账号'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(bodies[3], {
      'flow_id': 'flow-1',
      'action': 'bind',
      'legacy_session': {
        'session_id': 3,
        'session_secret': legacySessionSecret,
      },
      'saved_account': {
        'user_token': legacyToken,
        'device_id': 7,
        'device_secret': deviceSecret,
      },
    });
    expect(find.text('该手机号已绑定其他账号'), findsOneWidget);
    expect(find.byType(Dialog), findsNothing);
    expect(paths, [
      'user/phone-auth/v2/send',
      'user/phone-auth/v2/verify',
      'user/phone-auth/v2/complete',
      'user/phone-auth/v2/complete',
    ]);

    // 卸载页面：冷却计时器随 dispose 取消
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('原账号凭据已失效：提示无法绑定', (tester) async {
    useClient(
      (path, body) => switch (path) {
        'user/phone-auth/v2/send' => {
          'sent': true,
          'cooldown_seconds': 60,
          'scene': 'register',
        },
        'user/phone-auth/v2/verify' => {
          'status': 'registration_required',
          'can_bind': true,
          'saved_account': {'user_display_id': '旧账号'},
          'expires_in': 300,
        },
        'user/phone-auth/v2/complete' => {
          '__status': 400,
          'code': 'SAVED_ACCOUNT_PROOF_REQUIRED',
          'message': '缺少原账号凭据',
        },
        _ => throw StateError('Unexpected route $path'),
      },
    );

    await pumpPage(tester);
    await tester.enterText(find.byType(TextField).first, '13800138000');
    await tester.pump();
    await tester.tap(find.text('发送验证码'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.enterText(find.byType(TextField).at(1), '123456');
    await tester.enterText(find.byType(TextField).at(2), '预备昵称');
    await tester.pump();
    await tester.tap(find.text('验证'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.text('绑定此账号'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('本机原账号凭据已失效，无法绑定'), findsOneWidget);

    // 卸载页面：冷却计时器随 dispose 取消
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('验证码错误：原位展示原因，不进入注册步骤', (tester) async {
    useClient(
      (path, body) => switch (path) {
        'user/phone-auth/v2/send' => {
          'sent': true,
          'cooldown_seconds': 60,
          'scene': 'login',
        },
        'user/phone-auth/v2/verify' => {
          '__status': 400,
          'code': 'SMS_CODE_INVALID',
          'message': '验证码错误',
        },
        _ => throw StateError('Unexpected route $path'),
      },
    );

    await pumpPage(tester);
    await tester.enterText(find.byType(TextField).first, '13800138000');
    await tester.pump();
    await tester.tap(find.text('发送验证码'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('登录'), findsOneWidget);
    expect(find.text('该手机号已注册，请输入验证码登录'), findsOneWidget);
    expect(find.text('请输入名字（每14天可更改一次）'), findsNothing);

    await tester.enterText(find.byType(TextField).at(1), '000000');
    await tester.pump();
    await tester.tap(find.text('验证并登录'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('验证码错误'), findsOneWidget);
    expect(find.text('验证并登录'), findsOneWidget);
    expect(find.text('请输入名字（每14天可更改一次）'), findsNothing);

    // 卸载页面：冷却计时器随 dispose 取消
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('不可绑定时：只有注册新账号一条路径', (tester) async {
    useClient(
      (path, body) => switch (path) {
        'user/phone-auth/v2/send' => {
          'sent': true,
          'cooldown_seconds': 60,
          'scene': 'register',
        },
        'user/phone-auth/v2/verify' => {
          'status': 'registration_required',
          'can_bind': false,
          'expires_in': 300,
        },
        _ => throw StateError('Unexpected route $path'),
      },
    );

    await pumpPage(tester);
    await tester.enterText(find.byType(TextField).first, '13800138000');
    await tester.pump();
    await tester.tap(find.text('发送验证码'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    await tester.enterText(find.byType(TextField).at(1), '123456');
    await tester.enterText(find.byType(TextField).at(2), '预备昵称');
    await tester.pump();
    await tester.tap(find.text('验证'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('请输入名字（每14天可更改一次）'), findsOneWidget);
    expect(find.textContaining('绑定原账号'), findsNothing);
    expect(find.text('该手机号未注册，请输入验证码并设置昵称完成注册'), findsOneWidget);

    // 卸载页面：冷却计时器随 dispose 取消
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('换绑手机号：新号发码后可更正号码并继续使用 nextFlow', (tester) async {
    useClient(
      (path, body) => switch (path) {
        'user/phone-auth/v2/send' => {
          'sent': true,
          'cooldown_seconds': 60,
          'scene': 'bind',
        },
        'user/phone-auth/v2/verify' =>
          body['flow_id'] == 'flow-1'
              ? {
                  'status': 'new_phone_required',
                  'flow_id': 'flow-2',
                  'expires_in': 600,
                }
              : {'status': 'phone_changed'},
        _ => throw StateError('Unexpected route $path'),
      },
    );

    final result = await pumpPage(tester, changePhone: true);
    expect(find.text('换绑手机号'), findsOneWidget);
    expect(find.text('请先验证当前绑定的手机号'), findsOneWidget);

    await tester.enterText(find.byType(TextField).first, '13800138000');
    await tester.pump();
    await tester.tap(find.text('发送验证码'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('验证并继续'), findsOneWidget);

    await tester.enterText(find.byType(TextField).at(1), '111111');
    await tester.pump();
    await tester.tap(find.text('验证并继续'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(bodies[1], {'flow_id': 'flow-1', 'code': '111111'});
    expect(find.text('旧手机号已验证，请验证要换绑的新手机号'), findsOneWidget);
    expect(find.text('发送验证码'), findsOneWidget);
    expect(find.text('请输入验证码'), findsNothing);

    // 新手机号用返回的 nextFlow 继续
    await tester.enterText(find.byType(TextField).first, '13900139000');
    await tester.pump();
    await tester.tap(find.text('发送验证码'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(bodies[2], {'flow_id': 'flow-2', 'phone': '13900139000'});
    expect(find.text('验证并更换'), findsOneWidget);
    await tester.tap(find.text('更换号码'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, '13700137000');
    await tester.pump();
    await tester.tap(find.text('发送验证码'));
    await tester.pumpAndSettle();
    expect(bodies[3], {'flow_id': 'flow-2', 'phone': '13700137000'});

    await tester.enterText(find.byType(TextField).at(1), '222222');
    await tester.pump();
    await tester.tap(find.text('验证并更换'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(bodies[4], {'flow_id': 'flow-2', 'code': '222222'});
    // 成功后回到唤起页，由它引导用新手机号重新登录
    await tester.pumpAndSettle();
    expect(find.byType(SmsRegisterPage), findsNothing);
    expect(result.value, isTrue);

    // 卸载页面：冷却计时器随 dispose 取消
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('换绑重新人机验证期间切号，不以备用账号开启换绑', (tester) async {
    await tester.runAsync(() async {
      await saveAccount(42);
      await saveAccount(43);
      await PhoneAccountStore.setCurrent(42);
    });
    final captcha = Completer<String?>();
    var captchaOpened = false;
    useClient(
      (path, body) => switch (path) {
        'user/phone-auth/v2/send' => {
          '__status': 409,
          'message': 'PHONE_AUTH_STATE_CHANGED',
        },
        _ => throw StateError('Unexpected route $path'),
      },
    );
    await pumpPage(
      tester,
      changePhone: true,
      requestCaptcha: (_) {
        captchaOpened = true;
        return captcha.future;
      },
    );
    await tester.enterText(find.byType(TextField).first, '13800138000');
    await tester.pump();
    await tester.tap(find.text('发送验证码'));
    await tester.pump();
    expect(captchaOpened, isTrue);
    await tester.runAsync(() => PhoneAccountStore.setCurrent(43));
    captcha.complete('captcha');
    await tester.pumpAndSettle();

    expect(paths, ['user/phone-auth/v2/send']);
    expect(find.text('发起换绑的账号已变更或登录已失效，请返回后重试'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('取消新号阶段人机验证后，重开旧号流程不会发送新号码', (tester) async {
    var captchaRequests = 0;
    await tester.runAsync(() async {
      await saveAccount(42);
      await PhoneAccountStore.setCurrent(42);
    });
    useClient(
      (path, body) => switch (path) {
        'user/phone-auth/v2/send' => {'sent': true, 'cooldown_seconds': 60},
        'user/phone-auth/v2/verify' when body['flow_id'] == 'flow-1' => {
          'status': 'new_phone_required',
          'flow_id': 'flow-2',
          'expires_in': 600,
        },
        'user/phone-auth/v2/verify' => {
          '__status': 409,
          'message': 'PHONE_AUTH_STATE_CHANGED',
        },
        'user/phone-auth/v2/phone/change/start' => {
          'flow_id': 'flow-3',
          'expires_in': 600,
        },
        _ => throw StateError('Unexpected route $path'),
      },
    );
    await pumpPage(
      tester,
      changePhone: true,
      requestCaptcha: (_) async => ++captchaRequests == 1 ? null : 'captcha',
    );
    final phone = find.byType(TextField).first;
    Future<void> sendAndVerify(String number, String button) async {
      await tester.enterText(phone, number);
      await tester.pump();
      await tester.tap(find.text('发送验证码'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).at(1), '123456');
      await tester.pump();
      await tester.tap(find.text(button));
      await tester.pumpAndSettle();
    }

    await sendAndVerify('13800138000', '验证并继续');
    await sendAndVerify('13900139000', '验证并更换');
    expect(captchaRequests, 1);
    expect(tester.widget<TextField>(phone).controller!.text, isEmpty);
    await tester.tap(find.text('发送验证码'));
    await tester.pumpAndSettle();
    expect(captchaRequests, 1);
    await tester.enterText(phone, '13800138000');
    await tester.pump();
    await tester.tap(find.text('发送验证码'));
    await tester.pumpAndSettle();
    expect(captchaRequests, 2);
    expect(paths[paths.length - 2], 'user/phone-auth/v2/phone/change/start');
    expect(bodies.last, {'flow_id': 'flow-3', 'phone': '13800138000'});
    await tester.pumpWidget(const SizedBox());
  });
}
