// Run from flutter/treehole: flutter test --no-pub test/visual/account_gallery.dart -r expanded
import 'dart:async';
// ignore: depend_on_referenced_packages
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
// ignore: depend_on_referenced_packages
import 'package:webview_flutter_platform_interface/webview_flutter_platform_interface.dart';
import 'package:treehole/pages/account/register_page.dart';
import 'package:treehole/pages/account/captcha_view.dart';
import 'package:treehole/pages/account/device_binding_page.dart';
import 'package:treehole/pages/account/switch_account_page.dart';
import 'package:treehole/pages/account/user_page.dart';
import 'package:treehole/pages/account/user_profile_page.dart';
import 'package:treehole/pages/settings/user_settings_page.dart';
import 'package:treehole/app.dart';
import 'package:treehole/models/version_info.model.dart';
import 'package:treehole/storage/version.storage.dart';
import 'package:treehole/pages/settings/settings_page.dart';
import 'package:treehole/pages/settings/system_settings_page.dart';
import 'package:treehole/pages/settings/timezone_settings_page.dart';
import 'package:treehole/pages/settings/color_mode_page.dart';
import 'package:treehole/pages/settings/privacy_policy_page.dart';
import 'package:treehole/pages/settings/notification_settings_page.dart';
import 'package:treehole/pages/settings/version_page.dart';
import 'package:treehole/pages/settings/version_detail_page.dart';
import 'package:treehole/storage/credential.storage.dart';
import 'package:treehole/storage/account.storage.dart';
import 'package:treehole/theme/common/app_colors.dart';
import '../support/api_mock.dart';

class _Web extends WebViewPlatform {
  @override
  PlatformWebViewController createPlatformWebViewController(
    PlatformWebViewControllerCreationParams params,
  ) => _Controller();
  @override
  PlatformNavigationDelegate createPlatformNavigationDelegate(
    PlatformNavigationDelegateCreationParams params,
  ) => _Navigation();
  @override
  PlatformWebViewWidget createPlatformWebViewWidget(
    PlatformWebViewWidgetCreationParams params,
  ) => _View(params);
}

class _Controller extends Fake
    with MockPlatformInterfaceMixin
    implements PlatformWebViewController {
  static late JavaScriptChannelParams channel;
  @override
  Future<void> addJavaScriptChannel(JavaScriptChannelParams params) async {
    if (params.name == 'CaptchaChannel') channel = params;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => Future<void>.value();
}

class _Navigation extends Fake
    with MockPlatformInterfaceMixin
    implements PlatformNavigationDelegate {
  @override
  dynamic noSuchMethod(Invocation invocation) => Future<void>.value();
}

class _View extends PlatformWebViewWidget {
  _View(super.params) : super.implementation();
  @override
  Widget build(BuildContext context) =>
      const Center(child: Text('人机验证 · 模拟组件', style: TextStyle(fontSize: 14)));
}

class Scenario {
  int count = 0;
  bool preview = false, direct = true, registered = false;
  String? failure;
  String? pause;
  Completer<void> release = Completer<void>();
  final calls = <String>[];
  final names = ['春日来信', '月光下散步的人', '树影', '小雨', '把云朵装进口袋的旅行者'];
  Future<http.Response> handle(http.Request req) async {
    final path = req.url.path.split('/').last;
    calls.add(path);
    if (path == pause) await release.future;
    http.Response reply(Object data, [int status = 200]) =>
        http.Response.bytes(utf8.encode(jsonEncode(data)), status);
    final data = req.bodyBytes.isEmpty
        ? {}
        : jsonDecode(utf8.decode(req.bodyBytes));
    if (path == 'complete' && failure == 'conflict') {
      return reply({
        'message': '该手机号已绑定其他账号',
        'code': 'ACCOUNT_ALREADY_EXISTS',
      }, 409);
    }
    if (failure == path) {
      return reply({'message': '网络连接失败'}, 503);
    }
    if (path == 'versions') {
      return reply([]);
    }
    if (path == 'start') {
      return reply({'flow_id': 'test-flow'});
    }
    if (path == 'send') {
      return reply({'sent': true, 'cooldown_seconds': 60});
    }
    if (path == 'verify') {
      if (data['code'] == '000000') {
        return reply({'message': 'SMS_CODE_INVALID'}, 400);
      }
      if (data['code'] == '111111') {
        return reply({'message': 'SMS_CODE_EXPIRED'}, 400);
      }
      if (data['code'] == '222222') {
        return reply({'message': 'PHONE_AUTH_FLOW_EXPIRED'}, 400);
      }
      return reply({'status': 'verified', 'registered': registered});
    }
    if (path == 'complete') {
      return reply({'status': 'new_phone_required', 'flow_id': 'next-flow'});
    }
    Map<String, dynamic> profile(int i) => {
      'user_id': 1107 + i,
      'user_display_id': names[i],
      'avatar_url': null,
      'created_at': '202${i + 1}-04-17T08:00:00Z',
    };
    if (path == 'recoverable') {
      return reply({
        'preview_only': preview,
        'direct_bind': direct && !preview,
        'candidates': [
          for (int i = 0; i < count; i++)
            {
              'ref': 'ref$i',
              'label': '${names[i][0]}＊＊',
              if (direct || preview) 'profile': profile(i),
            },
        ],
      });
    }
    if (path == 'recovery-profile') {
      if (data['recovery_code'] == 'a' * 32) {
        return reply({'message': 'RECOVERY_CODE_INVALID'}, 400);
      }
      return reply(profile(0));
    }
    if (path == 'register') {
      if (data['user_display_id'] == '模拟审核拒绝') {
        return reply({'message': '用户名审核未通过: 昵称内容不合规'}, 400);
      }
      return reply({'message': 'NAME_TAKEN'}, 409);
    }
    if (path == 'bind' || path == 'login') {
      return reply({'message': '网络连接失败'}, 503);
    }
    if (path == 'bindings') {
      return reply({
        'bindings': [
          for (int i = 0; i < count; i++)
            {
              'binding_id': i + 1,
              'device_id': i + 10,
              'device_name': ['我的手机', '备用手机', '平板电脑', '工作设备', '旅行时使用的备用设备'][i],
              'is_current': i == 0,
              'platform': i == 1 ? 'ios' : 'android',
              'last_seen_at': '2026-12-15T02:18:00Z',
              'status': 'active',
            },
        ],
      });
    }
    if (path == 'accounts') {
      return reply({
        'users': [
          for (int i = 0; i < count; i++) {...profile(i), 'is_current': i == 0},
        ],
      });
    }
    if (path == 'rename' || path == 'unbind') {
      return reply({'is_current': false});
    }
    throw StateError('Unexpected endpoint $path');
  }
}

final output = Directory('../screenshot');
final boundary = GlobalKey();
Future<void> loadFont(String family, String path) async {
  final bytes = File(path).readAsBytesSync();
  await (FontLoader(
    family,
  )..addFont(Future.value(ByteData.sublistView(bytes)))).load();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory temp;
  setUpAll(() async {
    temp = await Directory.systemTemp.createTemp('treehole-ui-');
    Hive.init(temp.path);
    for (final name in ['account', 'custom_colors', 'settings', 'versions']) {
      await Hive.openBox(name);
    }
    CredentialStorage.installationId = '22222222-2222-4222-8222-222222222222';
    WebViewPlatform.instance = _Web();
    await loadFont(
      'ReviewCN',
      Platform.environment['TREEHOLE_REVIEW_FONT'] ??
          'C:/Windows/Fonts/msyh.ttc',
    );
    final flutter =
        Platform.environment['FLUTTER_ROOT'] ?? 'C:/Program Files/flutter';
    final fonts = '$flutter/bin/cache/artifacts/material_fonts';
    await loadFont('MaterialIcons', '$fonts/materialicons-regular.otf');
    await loadFont('Roboto', '$fonts/roboto-regular.ttf');
  });
  tearDownAll(() async {
    await Hive.close();
    await temp.delete(recursive: true);
  });
  for (final dark in [false, true]) {
    final mode = dark ? 'dark' : 'light';
    Future<void> run(
      WidgetTester t,
      Future<void> Function(Review r) work,
    ) async {
      t.view.devicePixelRatio = 3;
      t.view.physicalSize = const Size(1080, 2376);
      addTearDown(t.view.reset);
      final r = Review(t, mode, dark);
      await work(r);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 5));
    }

    testWidgets(
      'nickname bounds $mode',
      (t) => run(t, (r) async {
        await r.lookup(Scenario()..count = 0);
        expect(find.text('注册新账号的昵称'), findsOneWidget);
        for (final input in ['   ', 'X' * 101]) {
          await r.type(input);
          expect(
            t.widget<ElevatedButton>(find.byType(ElevatedButton)).onPressed,
            isNull,
          );
          expect(
            find.text(input.trim().isEmpty ? '昵称不能全是空格' : '昵称不能超过 100 个字符'),
            findsOneWidget,
          );
        }
        await r.type('X' * 100);
        expect(
          t.widget<ElevatedButton>(find.byType(ElevatedButton)).onPressed,
          isNotNull,
        );
        expect(find.text('昵称不能超过 100 个字符'), findsNothing);
        expect(r.s.calls, isNot(contains('register')));
        await r.type('模拟重名');
        await r.click('完成注册');
        expect(find.text('昵称已被占用'), findsOneWidget);
        await r.type('模拟审核拒绝');
        expect(find.text('昵称已被占用'), findsNothing);
        await r.click('完成注册');
        expect(find.text('用户名审核未通过: 昵称内容不合规'), findsOneWidget);
        await r.type('修改后的昵称');
        expect(find.textContaining('用户名审核未通过'), findsNothing);
        expect(r.s.calls.where((v) => v == 'register'), hasLength(2));
      }),
    );

    testWidgets(
      'login $mode',
      (t) => run(t, login),
      timeout: const Timeout(Duration(minutes: 4)),
    );
    testWidgets(
      'recovery $mode',
      (t) => run(t, recovery),
      timeout: const Timeout(Duration(minutes: 4)),
    );
    testWidgets('change $mode', (t) => run(t, change));
    testWidgets('devices $mode', (t) => run(t, devices));
    testWidgets('switch $mode', (t) => run(t, switching));
    testWidgets('settings $mode', (t) => run(t, settings));
    testWidgets('versions $mode', (t) => run(t, versions));
    testWidgets('extra $mode', (t) => run(t, extra));
    testWidgets('variants $mode', (t) => run(t, variants));
    testWidgets('profile $mode', (t) => run(t, profile));
  }
}

class Review {
  Review(this.t, this.mode, this.dark);
  final WidgetTester t;
  final String mode;
  final bool dark;
  late Scenario s;
  Future<void> tick([int ms = 480]) async {
    await t.pump();
    await t.pump(Duration(milliseconds: ms));
    await t.pump();
  }

  Future<void> open(Widget page, {Scenario? scenario}) async {
    s = scenario ?? Scenario();
    ApiMock.install(MockClient(s.handle));
    final palette = dark ? AppColors.dark : AppColors.light;
    final colors = palette.common;
    final theme = ThemeData(
      brightness: dark ? Brightness.dark : Brightness.light,
      platform: TargetPlatform.android,
      fontFamily: 'Roboto',
      fontFamilyFallback: const ['ReviewCN'],
      scaffoldBackgroundColor: colors.background,
      colorScheme: (dark ? const ColorScheme.dark() : const ColorScheme.light())
          .copyWith(
            primary: colors.green,
            onPrimary: dark ? Colors.black : Colors.white,
            surface: colors.surface,
            onSurface: colors.onSurface,
          ),
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: colors.green,
        selectionColor: colors.green.withValues(alpha: .3),
        selectionHandleColor: colors.green,
      ),
      extensions: [palette],
    );
    await t.pumpWidget(
      RepaintBoundary(
        key: boundary,
        child: MaterialApp(
          key: UniqueKey(),
          debugShowCheckedModeBanner: false,
          theme: theme,
          locale: const Locale('zh', 'CN'),
          supportedLocales: const [Locale('zh', 'CN')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              padding: const EdgeInsets.only(top: 36, bottom: 12),
              viewPadding: const EdgeInsets.only(top: 36, bottom: 12),
            ),
            child: child!,
          ),
          home: page,
        ),
      ),
    );
    await t.runAsync(
      () => precacheImage(
        const AssetImage('assets/420px-Transparent_Akkarin.jpg'),
        t.element(find.byType(Scaffold).first),
      ),
    );
    await tick();
  }

  Future<void> snap(String name) async {
    await t.pump();
    final render =
        boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final file = File('${output.path}/$mode/$name.png');
    final success = await t.runAsync(() async {
      final image = await render.toImage(pixelRatio: 3);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      file.parent.createSync(recursive: true);
      file.writeAsBytesSync(bytes!.buffer.asUint8List());
      return true;
    });
    expect(success, isTrue);
    debugPrint('PNG $mode/$name');
  }

  Future<void> tap(Finder f) async {
    await t.ensureVisible(f);
    await tick(100);
    await t.tap(f);
    await tick();
  }

  Future<void> click(String label) => tap(find.text(label));
  Future<void> type(String value) async {
    await t.enterText(find.byType(TextField).last, value);
    await tick(160);
  }

  Future<void> start({bool change = false, Scenario? scenario}) async {
    await open(RegisterPage(changePhone: change), scenario: scenario);
    await pass();
  }

  Future<void> pass() async {
    final captcha = t.widget<CaptchaView>(find.byType(CaptchaView));
    String? id;
    unawaited(
      captcha.verifyHandler('offline-fixture').then((v) {
        id = v;
      }),
    );
    await tick();
    expect(id, isNotNull, reason: s.calls.toString());
    captcha.onVerified(id!);
    await tick();
  }

  Future<void> send() async {
    await type('10000000001');
    await click('发送验证码');
  }

  Future<void> verify([String code = '123456']) async {
    await type(code);
    await click('验证并继续');
  }

  Future<void> lookup(Scenario scenario) async {
    await start(scenario: scenario);
    await send();
    await verify();
  }
}

Future<void> login(Review r) async {
  await r.open(const RegisterPage());
  await r.snap('01-人机验证占位');
  await r.pass();
  expect(find.text('+86'), findsOneWidget);
  expect(find.byIcon(Icons.expand_more), findsNothing);
  await r.snap('02-手机号空白');
  await r.type('10000');
  expect(
    r.t.widget<ElevatedButton>(find.byType(ElevatedButton)).onPressed,
    isNull,
  );
  await r.snap('03-手机号未填满');
  await r.type('10000000001');
  await r.snap('04-手机号完整');
  r.s.pause = 'send';
  await r.click('发送验证码');
  await r.snap('05-短信发送中');
  r.s.release.complete();
  await r.tick();
  expect(r.t.widget<TextField>(find.byType(TextField).first).readOnly, isTrue);
  await r.snap('06-短信倒计时');
  await r.type('12');
  await r.snap('07-验证码输入中');
  await r.verify('000000');
  expect(find.textContaining('验证码错误'), findsOneWidget);
  await r.snap('08-验证码错误');
  await r.verify('111111');
  await r.snap('09-验证码过期');
  await r.tick(61000);
  await r.snap('10-可重新发送');
  await r.click('重新发送');
  expect(r.s.calls.where((p) => p == 'send'), hasLength(2));
  await r.type('123456');
  await r.snap('11-验证码已填');
  r.s.failure = 'recoverable';
  await r.click('验证并继续');
  await r.snap('12-查询失败可重试');
  r.s.failure = null;
  expect(find.text('注册新账号的昵称'), findsNothing);
  expect(find.text('完成注册'), findsNothing);
  await r.click('重试查询');
  expect(find.text('完成注册'), findsOneWidget);
  await r.snap('13-无候选注册');
  await r.type('春日来信');
  await r.snap('14-昵称已填');
  await r.click('完成注册');
  expect(find.text('昵称已被占用'), findsOneWidget);
  await r.snap('15-昵称冲突');
  await r.start(scenario: Scenario()..failure = 'send');
  await r.send();
  await r.snap('16-发送失败');
  await r.start();
  await r.send();
  await r.verify('222222');
  expect(find.byType(CaptchaView), findsOneWidget);
  await r.snap('17-流程过期');
  await r.start(
    scenario: Scenario()
      ..registered = true
      ..pause = 'login',
  );
  await r.send();
  await r.verify();
  expect(r.s.calls.last, 'login');
  expect(r.s.calls, isNot(contains('recoverable')));
  await r.snap('18-登录提交中');
  r.s.release.complete();
  await r.tick();
  await r.snap('19-登录失败');
}

Future<void> recovery(Review r) async {
  await r.lookup(Scenario()..count = 1);
  expect(find.text('待绑定'), findsOneWidget);
  await r.snap('20-单账号自动选中');
  await r.lookup(Scenario()..count = 2);
  expect(find.text('待绑定'), findsNothing);
  expect(find.byType(TextField), findsNothing);
  await r.snap('21-多账号未选择');
  await r.click('春日来信');
  await r.snap('22-选中第一项');
  await r.click('月光下散步的人');
  await r.snap('23-选中第二项');
  await r.tap(
    find.descendant(
      of: find.byKey(const Key('register-entry')),
      matching: find.byType(TextButton),
    ),
  );
  expect(find.textContaining('该手机号无绑定账号'), findsNothing);
  await r.snap('24-放弃找回另行注册');
  await r.type('云间漫步');
  await r.snap('25-另行注册昵称已填');
  await r.click('完成注册');
  await r.snap('26-另行注册昵称冲突');
  await r.click('返回绑定旧账号');
  expect(find.text('（月光下散步的人）'), findsOneWidget);
  r.s.pause = 'bind';
  await r.click('绑定此账号');
  expect(r.s.calls.where((v) => v == 'bind'), hasLength(1));
  await r.snap('27-绑定中');
  r.s.release.complete();
  await r.tick();
  await r.snap('28-绑定失败');
  await r.lookup(
    Scenario()
      ..count = 2
      ..preview = true,
  );
  await r.click('春日来信');
  expect(
    r.t.widget<ElevatedButton>(find.byType(ElevatedButton)).onPressed,
    isNull,
  );
  await r.snap('29-测试号只读预览');
  await r.lookup(Scenario()..count = 5);
  final list = find.byKey(const Key('recovery-candidates'));
  final title = find.text('登录/注册');
  final subtitle = find.textContaining('此界面仅在手机号无绑定时出现', findRichText: true);
  final top = r.t.getRect(title);
  final description = r.t.getRect(subtitle);
  final first = r.t.getRect(find.text('春日来信'));
  await r.snap('30-长列表顶部');
  await r.t.drag(list, const Offset(0, -470));
  await r.tick();
  await r.click('把云朵装进口袋的旅行者');
  await r.t.drag(list, const Offset(0, -580));
  await r.tick();
  expect(r.t.getRect(title), top);
  expect(r.t.getRect(subtitle), description);
  expect(
    r.t.getRect(find.text('把云朵装进口袋的旅行者').first).top,
    greaterThan(first.top),
  );
  expect(find.text('春日来信').hitTestable(), findsNothing);
  await r.snap('31-长昵称与列表底部');
  await r.lookup(
    Scenario()
      ..count = 1
      ..direct = false,
  );
  await r.snap('32-待核验脱敏账号');
  await r.type('a' * 32);
  await r.snap('33-找回码已填');
  await r.click('查看旧账号');
  await r.snap('34-无效找回码');
  await r.type('b' * 32);
  await r.click('查看旧账号');
  expect(find.text('ID: 1107'), findsOneWidget);
  await r.snap('35-核验后确认绑定');
  await r.lookup(
    Scenario()
      ..count = 2
      ..direct = false,
  );
  await r.snap('36-多账号脱敏列表');
  await r.click('月＊＊');
  await r.snap('37-选中脱敏账号');
}

Future<void> change(Review r) async {
  await r.start(change: true);
  await r.snap('40-换绑验证原号');
  await r.type('10000000001');
  await r.snap('41-原号已填');
  await r.click('发送验证码');
  await r.snap('42-原号验证码');
  await r.verify('000000');
  await r.snap('43-原号验证码错误');
  await r.verify();
  expect(find.text('验证新手机号'), findsOneWidget);
  await r.snap('44-换绑输入新号');
  await r.type('10000000002');
  await r.snap('45-新号已填');
  await r.click('发送验证码');
  await r.snap('46-新号验证码');
  await r.verify('000000');
  await r.snap('47-新号验证码错误');
  await r.type('123456');
  await r.snap('48-换绑待确认');
}

Future<void> devices(Review r) async {
  await r.open(
    const DeviceBindingPage(),
    scenario: Scenario()..pause = 'bindings',
  );
  await r.snap('50-设备加载中');
  r.s.release.complete();
  await r.tick();
  await r.snap('51-设备为空');
  await r.open(
    const DeviceBindingPage(),
    scenario: Scenario()..failure = 'bindings',
  );
  await r.snap('52-设备查询失败');
  r.s.failure = null;
  r.s.count = 1;
  await r.tap(find.textContaining('点击重试'));
  await r.snap('53-仅当前设备');
  await r.open(const DeviceBindingPage(), scenario: Scenario()..count = 3);
  await r.snap('54-多台设备');
  await r.tap(find.byIcon(Icons.edit_outlined).first);
  await r.snap('55-编辑设备名');
  await r.type('我的主力手机');
  await r.snap('56-设备名已改');
  await r.tap(find.byIcon(Icons.check).first);
  expect(r.s.calls, contains('rename'));
  await r.tap(find.byIcon(Icons.delete_outline).first);
  await r.snap('57-解绑本机确认');
  await r.click('取消');
  expect(r.s.calls, isNot(contains('unbind')));
  await r.tap(find.byIcon(Icons.delete_outline).last);
  await r.snap('58-解绑其他设备确认');
  r.s.count = 2;
  await r.click('确认');
  expect(r.s.calls, contains('unbind'));
  await r.snap('59-解绑后列表');
}

Future<void> switching(Review r) async {
  await r.open(const SwitchAccountPage());
  await r.snap('60-切换账号空列表');
  await r.open(
    const SwitchAccountPage(),
    scenario: Scenario()..failure = 'accounts',
  );
  await r.snap('61-切换账号加载失败');
  r.s.failure = null;
  r.s.count = 1;
  await r.tap(find.textContaining('点击重试'));
  await r.snap('62-单个已登录账号');
  await r.open(const SwitchAccountPage(), scenario: Scenario()..count = 3);
  await r.snap('63-多账号切换');
  await r.click('月光下散步的人');
  await r.snap('64-切换账号确认');
  await r.click('取消');
  expect(find.byType(SwitchAccountPage), findsOneWidget);
  await r.click('登录其他账户');
  await r.snap('65-登录其他账户');
}

Future<void> profile(Review r) async {
  await r.t.runAsync(() async {
    await AccountStorage.clearAccount();
  });
  await r.open(const UserPage());
  await r.snap('70-我的未登录');
  await r.t.runAsync(() async {
    await AccountStorage.saveDisplayName('春日来信');
    await AccountStorage.setRegistered(true);
  });
  await r.open(const UserPage());
  await r.snap('71-我的已登录');
  await r.click('点击修改昵称');
  await r.snap('72-编辑昵称');
  await r.type('一朵会下雨的云');
  await r.snap('73-新昵称已输入');
  await r.open(const UserPage());
  await r.click('退出登录');
  await r.snap('74-退出登录确认');
  await r.click('取消');
  expect(find.text('退出登录'), findsOneWidget);
  await r.open(const UserProfilePage(name: '春日来信', userId: '1107'));
  await r.snap('75-个人资料');
  await r.tap(find.byIcon(Icons.copy_outlined));
  await r.snap('76-复制用户编号');
  await r.tick(2000);
  await r.open(const UserProfilePage(name: '', userId: ''));
  await r.snap('77-个人资料缺省');
  await r.open(const UserProfilePage(name: '把云朵装进口袋的旅行者', userId: '12345678'));
  await r.snap('78-个人资料长昵称');
  await r.open(const UserSettingsPage());
  await r.snap('79-用户设置');
}

Future<void> settings(Review r) async {
  await r.open(const SettingsPage());
  await r.snap('80-设置');
  await r.click('清空数据');
  await r.snap('81-清空数据确认');
  await r.click('取消');
  if (find.text('调试模式').evaluate().isNotEmpty) {
    await r.click('调试模式');
    await r.snap('82-调试模式开启');
  }
  await r.open(const NotificationSettingsPage());
  await r.snap('83-消息提醒设置');
  await r.open(const SystemSettingsPage());
  await r.snap('84-系统设置');
  await r.open(const TimezoneSettingsPage());
  await r.snap('85-时区列表');
  await r.t.drag(find.byType(ListView).first, const Offset(0, -650));
  await r.tick();
  await r.snap('86-时区列表底部');
  await r.open(const PrivacyPolicyPage());
  await r.snap('87-安全与隐私');
  await r.t.runAsync(() async {
    TreeholeApp.setThemeMode(ThemeMode.system);
  });
  await r.open(const ColorModePage());
  await r.snap('88-颜色跟随系统');
  await r.t.runAsync(() async {
    TreeholeApp.setThemeMode(r.dark ? ThemeMode.dark : ThemeMode.light);
  });
  await r.open(const ColorModePage());
  await r.snap('89-颜色手动设置');
  await r.click(r.dark ? '深色模式' : '浅色模式');
  await r.snap('90-颜色选择弹层');
}

Future<void> versions(Review r) async {
  await r.t.runAsync(() async {
    await Hive.box('versions').clear();
  });
  await r.open(const VersionPage(), scenario: Scenario()..pause = 'versions');
  await r.snap('91-版本加载中');
  r.s.release.complete();
  await r.tick();
  await r.snap('92-版本列表加载失败');
  const v = VersionInfo(
    id: 2,
    versionNumber: '1.2.0',
    platform: 'android',
    title: '账号与设备管理',
    log: '支持手机号登录与旧账号找回。\n优化设备管理与切换体验。',
    description: '测试版本',
    downloadUrl: '',
    releaseDate: '2026-12-15',
  );
  await r.t.runAsync(() async {
    await VersionStorage.saveVersions([
      v,
      const VersionInfo(
        id: 1,
        versionNumber: '1.1.0',
        platform: 'android',
        title: '体验优化',
        log: '优化应用界面',
        description: '测试版本',
        downloadUrl: '',
        releaseDate: '2026-11-01',
      ),
    ]);
  });
  await r.open(const VersionPage());
  await r.snap('93-版本列表');
  await r.open(const VersionDetailPage(version: v));
  await r.snap('94-版本详情');
}

Future<void> extra(Review r) async {
  await r.start(scenario: Scenario()..pause = 'recoverable');
  await r.send();
  await r.verify();
  await r.snap('38-查询候选中');
  r.s.release.complete();
  await r.tick();
  r.s.pause = 'register';
  r.s.release = Completer<void>();
  await r.type('新的名字');
  await r.click('完成注册');
  await r.snap('39-提交注册中');
  r.s.release.complete();
  await r.tick();
  await r.open(
    const DeviceBindingPage(),
    scenario: Scenario()
      ..count = 3
      ..failure = 'unbind',
  );
  await r.tap(find.byIcon(Icons.delete_outline).last);
  await r.click('确认');
  await r.snap('95-解绑失败提示');
  await r.tick(3500);
  await r.open(const SwitchAccountPage(), scenario: Scenario()..count = 5);
  await r.snap('96-切换账号长列表');
  await r.t.runAsync(() async {
    await AccountStorage.setRegistered(true);
  });
  await r.open(const UserPage());
  await r.click('点击修改昵称');
  await r.type('测试中的昵称');
  await r.click('保存');
  await r.snap('97-昵称保存会话失效');
}

Future<void> variants(Review r) async {
  await r.open(const RegisterPage(), scenario: Scenario()..failure = 'start');
  _Controller.channel.onMessageReceived(
    const JavaScriptMessage(message: '{"status":"error","message":"验证失败，请重试"}'),
  );
  await r.tick();
  expect(find.byIcon(Icons.refresh), findsOneWidget);
  await r.snap('00-人机验证失败');
  await r.tap(find.byIcon(Icons.refresh));
  expect(find.byIcon(Icons.refresh), findsNothing);
  await r.open(const RegisterPage(changePhone: true));
  await r.snap('49-换绑人机验证占位');
  await r.pass();
  await r.send();
  await r.verify();
  r.s.failure = 'conflict';
  await r.type('10000000002');
  await r.click('发送验证码');
  await r.verify();
  expect(find.textContaining('该手机号已绑定其他账号'), findsOneWidget);
  await r.snap('98-新号已绑定其他账号');
  await r.lookup(Scenario()..count = 2);
  await r.tap(
    find.descendant(
      of: find.byKey(const Key('register-entry')),
      matching: find.byType(TextButton),
    ),
  );
  await r.type('春日来信');
  r.s.pause = 'register';
  await r.click('完成注册');
  await r.snap('99-另行注册提交中');
  r.s.release.complete();
  await r.tick();
  await r.open(const DeviceBindingPage(), scenario: Scenario()..count = 2);
  await r.tap(find.byIcon(Icons.edit_outlined).last);
  await r.type('');
  await r.snap('66-设备名清空');
  await r.tap(find.byIcon(Icons.check));
  expect(r.s.calls, isNot(contains('rename')));
  await r.open(
    const DeviceBindingPage(),
    scenario: Scenario()
      ..count = 2
      ..failure = 'rename',
  );
  await r.tap(find.byIcon(Icons.edit_outlined).last);
  await r.type('新的设备名称');
  await r.tap(find.byIcon(Icons.check));
  await r.snap('67-设备重命名失败');
  await r.tick(3500);
  await r.open(const DeviceBindingPage(), scenario: Scenario()..count = 5);
  await r.snap('68-设备长列表');
  await r.open(const SwitchAccountPage(), scenario: Scenario()..count = 3);
  await r.click('树影');
  await r.snap('69-确认切换其他账号');
  await r.click('取消');
}
