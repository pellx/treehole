import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:treehole/pages/messages/system_inbox_page.dart';
import 'package:treehole/services/account_display.dart';
import 'package:treehole/services/dm_api.dart';
import 'package:treehole/services/message_cache.dart';
import 'package:treehole/services/session_service.dart';
import 'package:treehole/theme/app_colors.dart';
import 'package:treehole/widgets/dm_account_view.dart';

class InboxFake implements DmApi {
  final reads = <String>[];
  final bool paged;
  InboxFake({this.paged = false});

  @override
  String get accountKey => 'user:1';
  @override
  int get sessionId => 12;
  @override
  Future<Map<String, dynamic>> systemRequest(
    String path, {
    Map<String, dynamic>? body,
  }) async {
    if (body != null) {
      reads.add(path);
      return {'success': true};
    }
    final older = path.contains('before_id=');
    return {
      'items': [
        {
          'id': older ? 7 : 8,
          'title': older ? '较早的审核结果' : '审核结果通知',
          'content': '提交的帖子未能发布：测试原因',
          'is_read': reads.isNotEmpty,
          'created_at': '2026-09-28T00:00:00Z',
        },
      ],
      'next_before_id': paged && !older ? 8 : null,
    };
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  void selectAccount(int userId) {
    final now = DateTime.now();
    FlutterSecureStorage.setMockInitialValues({
      'current_user_id': '$userId',
      'phone_accounts': jsonEncode({
        for (final id in [1, 2])
          '$id': {
            'user_id': id,
            'session_id': id,
            'session_secret': 'session-$id',
            'refresh_token': 'refresh-$id',
            'expires_at': now.add(const Duration(hours: 1)).toIso8601String(),
            'last_used_at': now.toIso8601String(),
          },
      }),
    });
  }

  late Directory cacheDirectory;
  setUpAll(() async {
    cacheDirectory = await Directory.systemTemp.createTemp('system_inbox');
    Hive.init(cacheDirectory.path);
    selectAccount(1);
    await MessageCache.open('user:1');
    SessionService.debugSkipRealtime = true;
  });
  setUp(() => selectAccount(1));
  tearDownAll(() async {
    SessionService.debugSkipRealtime = false;
    await Hive.close();
    await cacheDirectory.delete(recursive: true);
  });

  testWidgets(
    'system pagination retains recent items and switching hides open details',
    (tester) async {
      final api = InboxFake(paged: true);
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(extensions: const [AppColors.light]),
          home: DmAccountView(
            accountKey: api.accountKey,
            child: SystemInboxPage(
              api: api,
              category: 'moderation',
              title: '审核与举报',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('查看更多'));
      await tester.pumpAndSettle();
      expect(find.text('审核结果通知'), findsOneWidget);
      expect(find.text('较早的审核结果'), findsOneWidget);
      await tester.tap(find.text('审核结果通知'));
      await tester.pumpAndSettle();
      expect(find.byType(SelectableText), findsOneWidget);
      selectAccount(2);
      notifyAccountDisplayChanged();
      await tester.pumpAndSettle();
      expect(find.byType(SelectableText), findsNothing);
      expect(find.text('当前账号已变化或不可用，请返回消息页'), findsOneWidget);
    },
  );

  testWidgets('system list remains unread until a message is opened', (
    tester,
  ) async {
    final api = InboxFake();
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: const [AppColors.light]),
        home: SystemInboxPage(api: api, category: 'moderation', title: '审核与举报'),
      ),
    );
    expect(find.text('暂无审核与举报'), findsNothing);
    await tester.pumpAndSettle();
    expect(api.reads, isEmpty);
    expect(find.text('审核结果通知'), findsOneWidget);
    await tester.tap(find.text('审核结果通知'));
    await tester.pumpAndSettle();
    expect(api.reads, ['8/read']);
    expect(find.byType(SelectableText), findsOneWidget);
    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();
    expect(tester.widget<Badge>(find.byType(Badge)).isLabelVisible, isFalse);
  });

  testWidgets('prefetched replies are visible on the first frame', (
    tester,
  ) async {
    final api = InboxFake();
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: const [AppColors.light]),
        home: SystemInboxPage(
          api: api,
          category: 'reply',
          title: '帖子回复',
          initialData: const {
            'items': [
              {'id': 3, 'title': '新回复', 'content': '立即显示', 'is_read': false},
            ],
            'next_before_id': null,
          },
        ),
      ),
    );
    expect(find.text('新回复'), findsOneWidget);
    expect(find.text('暂无帖子回复'), findsNothing);
  });
}
