import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:treehole/api/core/api_exception.dart';
import 'package:treehole/models/account/session.model.dart';
import 'package:treehole/models/messages/notification_preferences.model.dart';
import 'package:treehole/pages/settings/notification_settings_page.dart';
import 'package:treehole/pages/settings/settings_page.dart';
import 'package:treehole/services/messages/dm_notification.service.dart';
import 'package:treehole/storage/credential.storage.dart';
import 'package:treehole/storage/notification.storage.dart';
import 'package:treehole/theme/common/app_colors.dart';

typedef _Json = Map<String, dynamic>;

_Json _defaults() => {
  'enabled': true,
  'direct': true,
  'requests': false,
  'accept_requests': true,
  'replies': true,
  'announcements': true,
  'moderation': true,
  'security': true,
};

_Json _snapshot(
  int id, {
  String category = 'announcement',
  int count = 1,
  bool read = false,
  bool silent = false,
}) => {
  'counts': {category: count},
  'system_messages': [
    {'id': id, 'category': category, 'is_read': read, 'is_silent': silent},
  ],
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final a = Session(1, 7, 'mock', 'mock', DateTime.utc(2030));
  final b = Session(2, 8, 'mock', 'mock', DateTime.utc(2030));
  late _Json prefs;
  late List<_Json> patches;
  late bool permission;

  Future<_Json> respond(int sessionId, String path, {_Json? body}) async {
    if (path != 'notification-preferences') throw StateError(path);
    if (body != null) {
      patches.add(body);
      prefs.addAll(body);
    }
    return {...prefs};
  }

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});
    await CredentialStorage.init();
    await CredentialStorage.select(a);
    prefs = _defaults();
    patches = [];
    permission = true;
    DmNotificationService.debugPermissionStatus = () async => permission;
    DmNotificationService.debugNotificationRequest = respond;
  });

  tearDown(() async {
    await CredentialStorage.select(null);
    DmNotificationService.debugPermissionStatus = null;
    DmNotificationService.debugNotificationRequest = null;
    DmNotificationService.debugOpenSettings = null;
    DmNotificationService.debugSystemSnapshot = null;
    DmNotificationService.debugShowNotification = null;
  });

  test('账号缓存跨重启隔离，安装级权限提示不随账号切换', () async {
    final temp = await Directory.systemTemp.createTemp('treehole-reminders-');
    addTearDown(() async {
      await Hive.close();
      await temp.delete(recursive: true);
    });
    Hive.init(temp.path);
    expect(await NotificationStorage.consumeStartupReminder(), isTrue);
    final off = NotificationPreferences.fromJson({...prefs, 'enabled': false});
    await NotificationStorage.save(a.userId, off);
    await NotificationStorage.save(
      b.userId,
      NotificationPreferences.fromJson(prefs),
    );
    await Hive.close();
    Hive.init(temp.path);
    expect((await NotificationStorage.read(a.userId))!.enabled, isFalse);
    expect((await NotificationStorage.read(b.userId))!.enabled, isTrue);
    expect(await NotificationStorage.read(3), isNull);
    expect(await NotificationStorage.consumeStartupReminder(), isFalse);
  });

  test('铃铛要求当前账号、系统权限、总开关及至少一个有效类别', () async {
    final bell = DmNotificationService.remindersEnabled;
    expect(bell.value, isFalse);
    await DmNotificationService.refreshReminderStatus();
    expect(bell.value, isTrue);
    permission = false;
    await DmNotificationService.refreshReminderStatus();
    expect(bell.value, isFalse);
    permission = true;
    prefs.addAll({
      'direct': false,
      'requests': true,
      'replies': false,
      'announcements': false,
      'moderation': false,
      'security': false,
    });
    await DmNotificationService.refreshReminderStatus();
    expect(bell.value, isFalse);
    await DmNotificationService.setPreference(
      a.id,
      ReminderOption.security,
      true,
    );
    expect(bell.value, isTrue);
    await DmNotificationService.setPreference(
      a.id,
      ReminderOption.enabled,
      false,
    );
    expect(bell.value, isFalse);
    await DmNotificationService.setPreference(
      a.id,
      ReminderOption.enabled,
      true,
    );
    expect(bell.value, isTrue);
    final logout = CredentialStorage.select(null);
    expect(bell.value, isFalse);
    await logout;
    expect(DmNotificationService.status.value.preferences, isNull);
  });

  test('切号和切回不等待旧响应，迟到的旧账号设置不能覆盖当前偏好', () async {
    final old = Completer<_Json>();
    DmNotificationService.debugNotificationRequest = (id, path, {body}) =>
        old.future;
    final pending = DmNotificationService.refreshReminderStatus();
    await CredentialStorage.select(b);
    DmNotificationService.debugNotificationRequest = respond;
    await DmNotificationService.refreshReminderStatus();
    expect(DmNotificationService.remindersEnabled.value, isTrue);
    final switched = CredentialStorage.select(a);
    expect(DmNotificationService.remindersEnabled.value, isFalse);
    expect(DmNotificationService.status.value.preferences, isNull);
    await switched;
    prefs['enabled'] = false;
    await DmNotificationService.refreshReminderStatus();
    old.complete(_defaults());
    await pending;
    expect(DmNotificationService.remindersEnabled.value, isFalse);
    expect(DmNotificationService.status.value.preferences!.enabled, isFalse);
  });

  test('保存只传修改字段，迟到的刷新和未确认的写入不会反转已确认设置', () async {
    await DmNotificationService.refreshReminderStatus();
    final old = Completer<_Json>();
    DmNotificationService.debugNotificationRequest = (id, path, {body}) =>
        body == null ? old.future : respond(id, path, body: body);
    final pending = DmNotificationService.refreshReminderStatus();
    await DmNotificationService.setPreference(
      a.id,
      ReminderOption.enabled,
      false,
    );
    old.complete(_defaults());
    await pending;
    expect(patches, [
      {'enabled': false},
    ]);
    expect(DmNotificationService.status.value.preferences!.enabled, isFalse);
    DmNotificationService.debugNotificationRequest = (id, path, {body}) async =>
        {...prefs};
    await DmNotificationService.setPreference(
      a.id,
      ReminderOption.enabled,
      true,
    );
    expect(DmNotificationService.status.value.error, isNotNull);
    expect(DmNotificationService.status.value.preferences!.enabled, isFalse);
    expect(DmNotificationService.remindersEnabled.value, isFalse);
  });

  test('前台私信和请求按真实未读、免打扰、拉黑、权限及分类判断', () async {
    final unread = <String, dynamic>{
      'unread_count': 2,
      'is_request': false,
      'muted': false,
      'blocked': false,
    };
    DmNotificationService.debugNotificationRequest = (id, path, {body}) async {
      if (path == 'conversations/9/unread') return unread;
      return respond(id, path, body: body);
    };
    Future<bool> show() =>
        DmNotificationService.show(a.id, 9, foreground: true);
    expect(await show(), isTrue);
    unread.remove('is_request');
    expect(await show(), isFalse);
    unread['is_request'] = false;
    for (final field in ['muted', 'blocked']) {
      unread[field] = true;
      expect(await show(), isFalse);
      unread[field] = false;
    }
    unread['unread_count'] = 0;
    expect(await show(), isFalse);
    unread['unread_count'] = 1;
    unread['is_request'] = true;
    expect(await show(), isFalse);
    prefs['requests'] = true;
    expect(await show(), isTrue);
    for (final field in ['accept_requests', 'direct', 'enabled']) {
      prefs[field] = false;
      expect(await show(), isFalse);
      prefs[field] = true;
    }
    permission = false;
    expect(await show(), isFalse);
    expect(
      await DmNotificationService.show(b.id, 9, foreground: true),
      isFalse,
    );
  });

  test('已授权且曾加载成功，服务器不再支持设置时不假保存、不提醒、不补弹', () async {
    await DmNotificationService.refreshReminderStatus();
    var snapshot = _snapshot(1);
    DmNotificationService.debugSystemSnapshot = (id) async => snapshot;
    expect(await DmNotificationService.systemReminder(a.id), isNull);
    DmNotificationService.debugNotificationRequest = (id, path, {body}) async {
      if (path.endsWith('/unread')) {
        return {'unread_count': 1, 'is_request': false};
      }
      throw const ApiException('not found', status: 404);
    };
    await DmNotificationService.setPreference(
      a.id,
      ReminderOption.enabled,
      false,
    );
    final status = DmNotificationService.status.value;
    expect(status.error, '当前服务器暂不支持消息提醒设置');
    expect(status.preferences!.enabled, isTrue);
    expect(DmNotificationService.remindersEnabled.value, isFalse);
    expect(
      await DmNotificationService.show(a.id, 9, foreground: true),
      isFalse,
    );
    snapshot = _snapshot(2);
    expect(await DmNotificationService.systemReminder(a.id), isNull);
    DmNotificationService.debugNotificationRequest = respond;
    await DmNotificationService.refreshReminderStatus();
    expect(DmNotificationService.remindersEnabled.value, isTrue);
    expect(await DmNotificationService.systemReminder(a.id), isNull);
  });

  test('后台事件在展示前复核，失去展示条件时不补弹，前台不发本机通知', () async {
    var shown = 0;
    DmNotificationService.debugShowNotification = () => shown++;
    DmNotificationService.debugNotificationRequest = (id, path, {body}) async {
      if (path.endsWith('/unread')) {
        return {'unread_count': 1, 'is_request': false};
      }
      return respond(id, path, body: body);
    };
    var allowed = true;
    final started = Completer<void>();
    final permissionResult = Completer<bool?>();
    DmNotificationService.debugPermissionStatus = () {
      if (!started.isCompleted) started.complete();
      return permissionResult.future;
    };
    Future<bool> show({bool foreground = false}) => DmNotificationService.show(
      a.id,
      9,
      foreground: foreground,
      canShowBackground: () => allowed,
    );
    final pending = show();
    await started.future;
    allowed = false;
    permissionResult.complete(true);
    expect(await pending, isFalse);
    expect(shown, 0);
    expect(await show(foreground: true), isTrue);
    expect(shown, 0);
    allowed = true;
    expect(await show(), isTrue);
    expect(shown, 1);
  });

  test('私信未读响应到达前切号再切回，同一会话也不能补弹', () async {
    final unread = Completer<_Json>();
    DmNotificationService.debugNotificationRequest = (id, path, {body}) =>
        path.endsWith('/unread')
        ? unread.future
        : respond(id, path, body: body);
    final pending = DmNotificationService.show(a.id, 9, foreground: true);
    await CredentialStorage.select(b);
    await CredentialStorage.select(a);
    await DmNotificationService.refreshReminderStatus();
    unread.complete({'unread_count': 1, 'is_request': false});
    expect(await pending, isFalse);
    expect(DmNotificationService.remindersEnabled.value, isTrue);
  });

  test('并发复核权限时，较旧的授权结果不能越过正在确认的撤权', () async {
    await DmNotificationService.refreshReminderStatus();
    final started = Completer<void>();
    final old = Completer<bool?>();
    final latest = Completer<bool?>();
    DmNotificationService.debugPermissionStatus = () {
      if (started.isCompleted) return latest.future;
      started.complete();
      return old.future;
    };
    DmNotificationService.debugNotificationRequest = (id, path, {body}) async {
      if (path.endsWith('/unread')) {
        return {'unread_count': 1, 'is_request': false};
      }
      return respond(id, path, body: body);
    };
    final attempt = DmNotificationService.show(a.id, 11, foreground: true);
    await started.future;
    final refresh = DmNotificationService.refreshReminderStatus();
    old.complete(true);
    expect(await attempt, isFalse);
    latest.complete(false);
    await refresh;
    expect(DmNotificationService.remindersEnabled.value, isFalse);
  });

  test('失败后重试不复用保存前的旧读取', () async {
    await DmNotificationService.refreshReminderStatus();
    final old = Completer<_Json>();
    DmNotificationService.debugNotificationRequest = (id, path, {body}) async {
      if (body != null) throw const ApiException('offline');
      return old.future;
    };
    final pending = DmNotificationService.refreshReminderStatus();
    await DmNotificationService.setPreference(
      a.id,
      ReminderOption.enabled,
      false,
    );
    expect(DmNotificationService.status.value.error, isNotNull);
    DmNotificationService.debugNotificationRequest = respond;
    await DmNotificationService.refreshReminderStatus();
    expect(DmNotificationService.status.value.error, isNull);
    old.complete({...prefs, 'enabled': false});
    await pending;
    expect(DmNotificationService.remindersEnabled.value, isTrue);
  });

  test('等待私信未读时切换开关或取消通知，不会补弹', () async {
    await DmNotificationService.refreshReminderStatus();
    final delayed = Completer<_Json>();
    DmNotificationService.debugNotificationRequest = (id, path, {body}) =>
        path.endsWith('/unread')
        ? delayed.future
        : respond(id, path, body: body);
    final disabled = DmNotificationService.show(a.id, 11, foreground: true);
    await DmNotificationService.setPreference(
      a.id,
      ReminderOption.enabled,
      false,
    );
    delayed.complete({'unread_count': 1, 'is_request': false});
    expect(await disabled, isFalse);
    await DmNotificationService.setPreference(
      a.id,
      ReminderOption.enabled,
      true,
    );
    final cancelled = DmNotificationService.show(a.id, 11, foreground: true);
    await DmNotificationService.cancel(11);
    expect(await cancelled, isFalse);
  });

  test('首次并发只建立一次基线，同 ID、已读、历史静默、关闭期间的公告均不重放', () async {
    final first = Completer<_Json>();
    var snapshot = _snapshot(2);
    var calls = 0;
    DmNotificationService.debugSystemSnapshot = (id) async {
      if (++calls == 1) return first.future;
      return snapshot;
    };
    Future<String?> check({bool baseline = false}) =>
        DmNotificationService.systemReminder(a.id, baseline: baseline);
    final baseline = check(baseline: true);
    final again = check(baseline: true);
    final arriving = check();
    first.complete(_snapshot(1));
    expect(await baseline, isNull);
    expect(await again, isNull);
    expect(await arriving, '收到一条新公告');
    expect(calls, 2);
    expect(await check(), isNull);
    snapshot = _snapshot(3, read: true);
    expect(await check(), isNull);
    snapshot = _snapshot(3);
    expect(await check(), isNull);
    snapshot = _snapshot(4, silent: true);
    expect(await check(), isNull);
    snapshot = _snapshot(4);
    expect(await check(), isNull);
    snapshot = _snapshot(5, count: 0);
    expect(await check(), isNull);
    snapshot = _snapshot(5);
    expect(await check(), isNull);
    prefs['announcements'] = false;
    snapshot = _snapshot(6);
    expect(await check(), isNull);
    prefs['announcements'] = true;
    expect(await check(), isNull);
    snapshot = _snapshot(7, category: 'moderation');
    expect(await check(), '收到一条新通知');
    permission = false;
    snapshot = _snapshot(8, category: 'security');
    expect(await check(), isNull);
    permission = true;
    expect(await check(), isNull);
    snapshot = _snapshot(9, category: 'reply');
    expect(await check(), '收到一条帖子回复');
  });

  test('切账号后不共享系统通知基线或等待上个账号的队列', () async {
    final old = Completer<_Json>();
    final started = Completer<void>();
    DmNotificationService.debugSystemSnapshot = (id) async {
      if (id == a.id) {
        started.complete();
        return old.future;
      }
      return _snapshot(10);
    };
    final pending = DmNotificationService.systemReminder(a.id, baseline: true);
    await started.future;
    await CredentialStorage.select(b);
    expect(await DmNotificationService.systemReminder(b.id), isNull);
    old.complete(_snapshot(200));
    expect(await pending, isNull);
    DmNotificationService.debugSystemSnapshot = (id) async => _snapshot(11);
    expect(await DmNotificationService.systemReminder(b.id), '收到一条新公告');
  });

  Future<void> page(
    WidgetTester tester, {
    bool dark = false,
    Widget? home,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 1000);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(
          brightness: dark ? Brightness.dark : Brightness.light,
          extensions: [dark ? AppColors.dark : AppColors.light],
        ),
        home: home ?? const NotificationSettingsPage(),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('我的设置和公共页共用同一总开关，系统设置只是次入口', (tester) async {
    var opened = 0;
    permission = false;
    DmNotificationService.debugOpenSettings = () async {
      opened++;
      permission = true;
    };
    await page(tester, home: const SettingsPage());
    await tester.tap(find.text('消息提醒设置'));
    await tester.pumpAndSettle();
    expect(find.byType(NotificationSettingsPage), findsOneWidget);
    expect(opened, 0);
    expect(DmNotificationService.remindersEnabled.value, isFalse);
    await tester.tap(find.text('系统通知设置'));
    await tester.pumpAndSettle();
    expect(opened, 1);
    expect(DmNotificationService.remindersEnabled.value, isTrue);
    await tester.tap(find.byKey(const Key('notify-switch')));
    await tester.pumpAndSettle();
    expect(DmNotificationService.remindersEnabled.value, isFalse);
    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();
    expect(find.byType(SettingsPage), findsOneWidget);
    await tester.tap(find.text('消息提醒设置'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<Switch>(find.byKey(const Key('notify-switch'))).value,
      isFalse,
    );
  });

  testWidgets('320dp 深色：请求接收与提醒分开，暂停保留选择，通知不再标为审核', (tester) async {
    await page(tester, dark: true);
    Switch toggle(String name) =>
        tester.widget<Switch>(find.byKey(Key('notify-$name')));
    Future<void> tap(String label) async {
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }

    expect(find.text('通知'), findsOneWidget);
    expect(find.textContaining('审核'), findsNothing);
    await tap('消息请求提醒');
    expect(toggle('requests').value, isTrue);
    await tap('接收新消息提醒');
    expect(toggle('direct').onChanged, isNull);
    expect(toggle('requests').onChanged, isNull);
    await tap('消息请求');
    await tap('不接收');
    expect(toggle('requests').value, isTrue);
    await tap('接收新消息提醒');
    expect(toggle('requests').onChanged, isNull);
    await tap('消息请求');
    await tap('接收');
    expect(toggle('requests').onChanged, isNotNull);
    await tap('私信提醒');
    expect(toggle('requests').onChanged, isNull);
    expect(patches, [
      {'requests': true},
      {'enabled': false},
      {'accept_requests': false},
      {'enabled': true},
      {'accept_requests': true},
      {'direct': false},
    ]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('旧服务器不伪装为成功，不显示虚假默认选项，支持重试', (tester) async {
    DmNotificationService.debugNotificationRequest = (id, path, {body}) async =>
        throw const ApiException('not found', status: 404);
    await page(tester);
    expect(find.text('当前服务器暂不支持消息提醒设置'), findsOneWidget);
    expect(find.byType(Switch), findsNothing);
    expect(find.text('系统通知设置'), findsOneWidget);
    expect(DmNotificationService.remindersEnabled.value, isFalse);
    DmNotificationService.debugNotificationRequest = respond;
    await tester.tap(find.text('重试'));
    await tester.pumpAndSettle();
    expect(find.text('接收新消息提醒'), findsOneWidget);
    expect(DmNotificationService.remindersEnabled.value, isTrue);
  });

  testWidgets('黑名单只列出本人拉黑的用户，取消保留，解除经服务端确认', (tester) async {
    final changes = <_Json>[];
    DmNotificationService.debugNotificationRequest = (id, path, {body}) async {
      if (path == 'conversations') {
        return {
          'user_id': a.userId,
          'items': [
            {'id': 6, 'peer_user_id': 66, 'blocked': false},
            {'id': 7, 'peer_user_id': 77, 'blocked': true, 'hidden': true},
          ],
        };
      }
      if (path == 'conversations/7/preferences') {
        changes.add(body!);
        return {'id': 7, 'blocked': false};
      }
      return respond(id, path, body: body);
    };
    await page(tester);
    await tester.tap(find.byKey(const Key('blocked-list')));
    await tester.pumpAndSettle();
    expect(find.text('用户 #66'), findsNothing);
    expect(find.text('用户 #77'), findsOneWidget);
    for (final button in ['取消', '移出']) {
      expect(changes, isEmpty);
      await tester.tap(find.text('移出黑名单'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(button));
      await tester.pumpAndSettle();
    }
    expect(changes, [
      {'blocked': false},
    ]);
    expect(find.text('黑名单里还没有人'), findsOneWidget);
  });
}
