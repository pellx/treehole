import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:treehole/api/user/auth.api.dart';
import 'package:treehole/api/core/api_exception.dart';
import 'package:treehole/pages/account/account_recovery_page.dart';
import 'package:treehole/services/account/phone_auth.service.dart';
import 'package:treehole/theme/common/app_colors.dart';

class _Flow extends PhoneAuthService {
  String? chosen;
  @override
  Future<RecoveryProfile> recoveryProfile(String candidate, String code) async {
    expect(candidate, 'two');
    return (id: 32, name: '乙的昵称', avatar: null, created: DateTime(2021, 3, 4));
  }

  String? registered;

  @override
  Future<void> recover(String candidate, String? code) async {
    chosen = candidate;
    throw const ApiException('invalid', code: 'RECOVERY_CODE_INVALID');
  }

  @override
  Future<void> submit(String code, String name) async {
    registered = name;
    throw const ApiException('taken', code: 'NAME_TAKEN');
  }
}

void main() {
  Future<_Flow> open(
    WidgetTester tester, {
    bool direct = false,
    bool preview = false,
    bool single = false,
    bool longList = false,
  }) async {
    final flow = _Flow();
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 792);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(
          extensions: [preview ? AppColors.dark : AppColors.light],
        ),
        home: AccountRecoveryPage(
          options: (
            preview: preview,
            direct: direct,
            candidates: [
              (
                ref: 'one',
                label: '甲＊＊',
                profile: preview || direct
                    ? (
                        id: 31,
                        name: '甲的完整昵称',
                        avatar: null,
                        created: DateTime(2020, 1, 5),
                      )
                    : null,
              ),
              if (!single) (ref: 'two', label: '乙＊＊', profile: null),
              if (longList)
                for (var i = 3; i <= 7; i++)
                  (
                    ref: 'account-$i',
                    label: '账号$i',
                    profile: (
                      id: i,
                      name: '把云朵装进口袋的旅行者$i',
                      avatar: null,
                      created: DateTime(2021, 4, 17),
                    ),
                  ),
            ],
          ),
          flow: flow,
          onRestart: () => fail('unexpected restart'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return flow;
  }

  testWidgets('长列表滑到底部后标题、说明和操作区保持原位', (tester) async {
    final flow = await open(tester, direct: true, longList: true);
    final fixed = [
      find.text('登录/注册'),
      find.textContaining('绑定旧账号以恢复帖子和私信'),
      find.byType(ElevatedButton),
      find.byKey(const Key('register-entry')),
    ];
    final before = fixed.map(tester.getRect).toList();
    final list = find.byKey(const Key('recovery-candidates'));
    await tester.drag(list, const Offset(0, -1500));
    await tester.pumpAndSettle();
    final last = find.text('把云朵装进口袋的旅行者7');
    expect(last.hitTestable(), findsOneWidget);
    expect(find.text('甲的完整昵称').hitTestable(), findsNothing);
    await tester.tap(last);
    await tester.pumpAndSettle();
    expect(fixed.map(tester.getRect).toList(), before);
    await tester.tap(find.byType(ElevatedButton));
    await tester.pumpAndSettle();
    expect(flow.chosen, 'account-7');
  });

  testWidgets('直绑模式先展示完整资料，选择后可直接提交', (tester) async {
    final flow = await open(tester, direct: true);
    expect(find.byType(TextField), findsNothing);
    expect(find.textContaining('找回码'), findsNothing);
    expect(find.text('ID: 31'), findsOneWidget);
    expect(
      tester.widget<ElevatedButton>(find.byType(ElevatedButton)).onPressed,
      isNull,
    );
    await tester.tap(find.text('甲的完整昵称'));
    await tester.pumpAndSettle();
    expect(flow.chosen, isNull);
    await tester.ensureVisible(find.text('绑定此账号'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('绑定此账号'));
    await tester.pumpAndSettle();
    expect(flow.chosen, 'one');
    expect(flow.registered, isNull);
  });

  testWidgets('测试号只预览，切换注册保留选择，键盘不顶起底栏', (tester) async {
    final flow = await open(tester, preview: true);
    expect(find.byType(TextField), findsNothing);
    expect(find.text('甲的完整昵称'), findsOneWidget);
    expect(find.text('ID: 31'), findsOneWidget);
    expect(find.text('注册于 2020-01-05'), findsOneWidget);
    const hint = '该手机号无绑定账号，但您似乎曾经注册过';
    expect(find.textContaining(hint), findsOneWidget);
    expect(find.textContaining('绑定旧账号以恢复帖子和私信'), findsOneWidget);
    final card = tester.widget<Container>(
      find.byKey(const Key('saved-account-card')),
    );
    expect((card.decoration! as BoxDecoration).color, const Color(0xFF2C2D2C));
    await tester.tap(find.text('乙＊＊'));
    await tester.pumpAndSettle();
    expect(find.text('（乙＊＊）'), findsOneWidget);
    expect(
      tester.widget<ElevatedButton>(find.byType(ElevatedButton)).onPressed,
      isNull,
    );
    await tester.tap(
      find.descendant(
        of: find.byKey(const Key('register-entry')),
        matching: find.byType(TextButton),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('返回绑定旧账号'), findsOneWidget);
    expect(find.textContaining(hint), findsNothing);
    expect(find.textContaining('注册新账号后手机号将绑定'), findsOneWidget);
    expect(find.textContaining('绑定旧账号以恢复帖子和私信'), findsNothing);
    final footer = find.byKey(const Key('register-entry'));
    final position = tester.getRect(footer);
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await tester.pumpAndSettle();
    expect(tester.getRect(footer), position);
    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '新名字');
    await tester.pump();
    await tester.tap(find.text('完成注册'));
    await tester.pumpAndSettle();
    expect(flow.registered, '新名字');
    expect(find.text('昵称已被占用'), findsOneWidget);
    await tester.tap(find.text('返回绑定旧账号'));
    await tester.pumpAndSettle();
    expect(find.textContaining(hint), findsOneWidget);
    expect(find.text('（乙＊＊）'), findsOneWidget);
    expect(flow.chosen, isNull);
  });

  testWidgets('另行注册拒绝纯空白和超长昵称，修正后恢复按钮', (tester) async {
    final flow = await open(tester, direct: true, single: true);
    await tester.tap(find.text('注册新账号/账号不属于您'));
    await tester.pumpAndSettle();
    final input = find.byType(TextField);
    bool enabled() =>
        tester.widget<ElevatedButton>(find.byType(ElevatedButton)).onPressed !=
        null;
    for (final value in ['   ', 'X' * 101, '🌳' * 101]) {
      await tester.enterText(input, value);
      await tester.pump();
      expect(enabled(), isFalse);
      expect(
        find.text(value.trim().isEmpty ? '昵称不能全是空格' : '昵称不能超过 100 个字符'),
        findsOneWidget,
      );
    }
    await tester.enterText(input, '🌳' * 100);
    await tester.pump();
    expect(enabled(), isTrue);
    expect(find.text('昵称不能超过 100 个字符'), findsNothing);
    expect(flow.registered, isNull);
  });

  testWidgets('单个候选默认选中，缺少找回码不能提交', (tester) async {
    await open(tester, single: true);
    expect(find.text('待绑定'), findsOneWidget);
    expect(find.text('（甲＊＊）'), findsOneWidget);
    expect(
      tester.widget<ElevatedButton>(find.byType(ElevatedButton)).onPressed,
      isNull,
    );
  });

  testWidgets('多候选切换清空找回码，仅传递当前候选引用', (tester) async {
    final flow = await open(tester);
    expect(find.text('待绑定'), findsNothing);
    await tester.tap(find.text('甲＊＊'));
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'a' * 32);
    await tester.pump();
    await tester.tap(find.text('乙＊＊'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      isEmpty,
    );
    await tester.enterText(find.byType(TextField), 'b' * 32);
    await tester.pump();
    await tester.ensureVisible(find.text('查看旧账号'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('查看旧账号'));
    await tester.pumpAndSettle();
    expect(flow.chosen, isNull);
    expect(find.text('乙的昵称'), findsOneWidget);
    expect(find.text('ID: 32'), findsOneWidget);
    expect(find.text('注册于 2021-03-04'), findsOneWidget);
    await tester.ensureVisible(find.text('绑定此账号'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('绑定此账号'));
    await tester.pumpAndSettle();
    expect(flow.chosen, 'two');
    expect(flow.registered, isNull);
    expect(find.textContaining('找回码无效'), findsOneWidget);
  });
}
