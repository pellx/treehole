import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:treehole/models/account/session.model.dart';
import 'package:treehole/models/messages/notification_preferences.model.dart';
import 'package:treehole/pages/messages/messages_page.dart';
import 'package:treehole/pages/settings/notification_settings_page.dart';
import 'package:treehole/services/messages/dm.service.dart';
import 'package:treehole/services/messages/dm_notification.service.dart';
import 'package:treehole/storage/credential.storage.dart';
import 'package:treehole/theme/common/app_colors.dart';
import 'package:treehole/theme/messages/messages_theme.dart';
import 'package:treehole/widgets/app_app_bar.dart';

class _EmptyInbox implements DmService {
  @override
  int get sessionId => 7;
  @override
  Future<Map<String, dynamic>> request(
    String path, {
    Map<String, dynamic>? body,
  }) async => {
    'user_id': 1,
    'items': <Map<String, dynamic>>[],
    'counts': <String, dynamic>{},
  };
  @override
  void close() {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});
    await CredentialStorage.init();
    await CredentialStorage.select(
      Session(1, 7, 'mock', 'mock', DateTime.utc(2030)),
    );
    DmNotificationService.debugNotificationRequest = (id, path, {body}) async =>
        {for (final option in ReminderOption.values) option.field: true};
  });
  tearDown(() async {
    await CredentialStorage.select(null);
    DmNotificationService.debugPermissionStatus = null;
    DmNotificationService.debugOpenSettings = null;
    DmNotificationService.debugNotificationRequest = null;
  });
  testWidgets('铃铛先打开消息提醒设置，系统权限更新后返回显示实心铃铛', (tester) async {
    var enabled = false;
    var opens = 0;
    DmNotificationService.debugPermissionStatus = () async => enabled;
    DmNotificationService.debugOpenSettings = () async {
      opens++;
      enabled = true;
    };
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: const [AppColors.light]),
        home: MessagesPage(api: _EmptyInbox(), active: false),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.notifications_off_outlined), findsOneWidget);
    await tester.tap(find.byTooltip('消息设置'));
    await tester.pumpAndSettle();
    expect(find.byType(NotificationSettingsPage), findsOneWidget);
    expect(find.text('消息提醒设置'), findsOneWidget);
    expect(find.text('未开启'), findsOneWidget);
    expect(opens, 0);
    await tester.tap(find.text('系统通知设置'));
    await tester.pumpAndSettle();
    expect(opens, 1);
    expect(find.text('已开启'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.notifications_rounded), findsOneWidget);
    expect(find.byIcon(Icons.notifications_off_outlined), findsNothing);
  });
  testWidgets(
    'messages root has only title, clear unread and reply-style actions sheet',
    (tester) async {
      tester.view.physicalSize = const Size(320, 780);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      DmNotificationService.debugPermissionStatus = () async => false;
      DmNotificationService.debugOpenSettings = () async {};
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(extensions: const [AppColors.light]),
          home: MessagesPage(api: _EmptyInbox(), active: false),
        ),
      );
      expect(find.text('消息'), findsOneWidget);
      final header = tester.widget<AppAppBar>(find.byType(AppAppBar));
      expect(header.backgroundColor, MessagesTheme.headerBackgroundLight);
      final bar = tester.getRect(find.byType(AppAppBar));
      expect(bar.height, 44);
      expect(tester.getCenter(find.text('消息')).dy, closeTo(bar.center.dy, 1));
      expect(find.byIcon(Icons.done_all), findsOneWidget);
      expect(find.byIcon(Icons.cleaning_services_outlined), findsNothing);
      expect(find.byIcon(Icons.more_horiz_rounded), findsOneWidget);
      expect(find.byTooltip('一键已读'), findsOneWidget);
      expect(find.byTooltip('更多消息操作'), findsOneWidget);
      expect(find.byTooltip('消息设置'), findsOneWidget);
      expect(find.byIcon(Icons.notifications_off_outlined), findsOneWidget);
      IconButton button(String key) =>
          tester.widget<IconButton>(find.byKey(Key(key)));
      expect(button('read-all').onPressed, isNull);
      expect(button('inbox-more').onPressed, isNotNull);
      expect(button('inbox-bell').onPressed, isNotNull);
      await tester.pumpAndSettle();
      expect(button('read-all').onPressed, isNull);

      expect(find.byIcon(Icons.arrow_back), findsNothing);
      expect(find.byIcon(Icons.arrow_back_ios), findsNothing);
      await tester.tap(find.byTooltip('更多消息操作'));
      await tester.pumpAndSettle();
      expect(find.text('发起私信'), findsOneWidget);
      expect(find.text('刷新消息'), findsOneWidget);
      expect(find.text('通知权限'), findsNothing);
      expect(find.text('搜索消息'), findsOneWidget);
      await tester.tap(find.text('消息设置'));
      await tester.pumpAndSettle();
      expect(find.byType(NotificationSettingsPage), findsOneWidget);
      expect(find.text('消息提醒设置'), findsOneWidget);
    },
  );
}
