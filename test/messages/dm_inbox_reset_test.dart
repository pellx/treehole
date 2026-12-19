import 'dart:async';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:treehole/models/account/session.model.dart';
import 'package:treehole/services/messages/dm_inbox.service.dart';
import 'package:treehole/services/messages/dm_notification.service.dart';
import 'package:treehole/storage/credential.storage.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final a = Session(1, 7, 'a', 'a', DateTime.utc(2030));
  final b = Session(2, 8, 'b', 'b', DateTime.utc(2030));
  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});
    await CredentialStorage.init();
    await CredentialStorage.select(a);
    CredentialStorage.owner.addListener(DmInboxService.reset);
  });
  tearDown(() async {
    CredentialStorage.owner.removeListener(DmInboxService.reset);
    DmNotificationService.onOpenMessages = null;
    DmNotificationService.debugCancelAll = null;
    DmInboxService.reset();
    await CredentialStorage.select(null);
  });

  test('reset clears the unread badge without a network request', () {
    DmInboxService.unread.value = 5;
    DmInboxService.hasUnread.value = true;

    DmInboxService.reset();

    expect(DmInboxService.unread.value, 0);
    expect(DmInboxService.hasUnread.value, isFalse);
  });

  test('同账号续期保留角标，直接切号和退出立即重置并清除系统通知', () async {
    var clears = 0;
    DmNotificationService.debugCancelAll = () async {
      clears++;
    };
    DmInboxService.unread.value = 5;
    DmInboxService.hasUnread.value = true;
    DmInboxService.visibleConversationId = 12;
    await CredentialStorage.select(
      Session(1, 7, 'renewed', 'a', DateTime.utc(2031)),
    );
    expect(DmInboxService.unread.value, 5);
    expect(DmInboxService.hasUnread.value, isTrue);
    expect(clears, 0);

    final switching = CredentialStorage.select(b);
    expect(DmInboxService.unread.value, 0);
    expect(DmInboxService.hasUnread.value, isFalse);
    expect(DmInboxService.visibleConversationId, isNull);
    await switching;
    expect(clears, 1);
    await DmInboxService.refreshWith((_) async => throw StateError('offline'));
    expect(DmInboxService.unread.value, 0);
    DmInboxService.unread.value = 3;
    await CredentialStorage.select(null);
    expect(DmInboxService.unread.value, 0);
    expect(clears, 2);
  });

  test('刷新中多次请求只保留最新接口，不复用已关闭页面的接口', () async {
    final first = Completer<Map<String, dynamic>>();
    final calls = <String>[];
    final request = DmInboxService.refreshWith((_) {
      calls.add('first');
      return first.future;
    });
    for (final name in ['skipped', 'latest']) {
      await DmInboxService.refreshWith((_) async {
        calls.add(name);
        return {'unread_count': 3};
      });
    }
    expect(calls, ['first']);
    first.completeError(StateError('page disposed'));
    await request;
    await pumpEventQueue();
    expect(calls, ['first', 'latest']);
    expect(DmInboxService.unread.value, 3);
  });

  test('旧请求不会阻塞新账号，切回原会话后迟到的结果也不会覆盖新角标', () async {
    final old = Completer<Map<String, dynamic>>();
    final request = DmInboxService.refreshWith((_) => old.future);
    var staleCalls = 0;
    await DmInboxService.refreshWith((_) async {
      staleCalls++;
      return {'unread_count': 10};
    });
    await CredentialStorage.select(b);
    await DmInboxService.refreshWith((id) async => {'unread_count': id});
    expect(DmInboxService.unread.value, b.id);
    await CredentialStorage.select(a);
    await DmInboxService.refreshWith((_) async => {'unread_count': 2});
    old.complete({'unread_count': 9});
    await request;
    expect(staleCalls, 0);
    expect(DmInboxService.unread.value, 2);
    expect(DmInboxService.hasUnread.value, isTrue);
  });

  test('本地通知只允许当前会话跳转，切号清理期间也忽略旧通知', () async {
    var opens = 0;
    DmNotificationService.onOpenMessages = () => opens++;
    void tap(String? payload) => DmNotificationService.handleResponse(
      NotificationResponse(
        notificationResponseType: NotificationResponseType.selectedNotification,
        payload: payload,
      ),
    );
    final clearing = Completer<void>();
    DmNotificationService.debugCancelAll = () => clearing.future;
    try {
      tap('dm:${a.id}');
      expect(opens, 1);
      await CredentialStorage.select(b);
      tap('dm:${a.id}');
      tap(null);
      expect(opens, 1);
      tap('dm:${b.id}');
      expect(opens, 2);
      await CredentialStorage.select(null);
      tap('dm:${b.id}');
      expect(opens, 2);
    } finally {
      clearing.complete();
    }
  });
}
