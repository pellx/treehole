import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:treehole/pages/messages/system_inbox_page.dart';
import 'package:treehole/services/messages/dm.service.dart';
import 'package:treehole/theme/common/app_colors.dart';

class InboxFake implements DmService {
  final reads = <String>[];
  Completer<void>? readGate;
  Completer<void>? listGate;
  bool isRead = false;
  String title = '审核结果通知';
  @override
  int get sessionId => 12;
  @override
  Future<Map<String, dynamic>> systemRequest(
    String path, {
    Map<String, dynamic>? body,
  }) async {
    if (body != null) {
      reads.add(path);
      await readGate?.future;
      isRead = true;
      return {'success': true};
    }
    final snapshot = isRead;
    await listGate?.future;
    return {
      'items': [
        {
          'id': 8,
          'title': title,
          'content': '提交的帖子未能发布：测试原因',
          'is_read': snapshot,
          'created_at': '2026-09-28T00:00:00Z',
        },
      ],
      'next_before_id': null,
    };
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  void expectUnread(WidgetTester tester, bool unread) {
    final row = find.byKey(const Key('notice-moderation-8'));
    expect(row, findsOneWidget);
    final dot = find.descendant(of: row, matching: find.byType(Badge));
    expect(dot, unread ? findsOneWidget : findsNothing);
    if (unread) expect(tester.widget<Badge>(dot).isLabelVisible, isTrue);
    final readAll = find.byKey(const Key('notice-read-all-moderation'));
    expect(
      tester.widget<IconButton>(readAll).onPressed,
      unread ? isNotNull : isNull,
    );
  }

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
    expect(find.text('暂无通知'), findsNothing);
    await tester.pumpAndSettle();
    expect(find.text('通知'), findsOneWidget);
    expectUnread(tester, true);
    expect(api.reads, isEmpty);
    expect(find.text('审核结果通知'), findsOneWidget);
    await tester.tap(find.text('审核结果通知'));
    await tester.pumpAndSettle();
    expect(api.reads, ['8/read']);
    expect(find.byType(SelectableText), findsOneWidget);
    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();
    expectUnread(tester, false);
  });

  Future<InboxFake> openWithPendingRead(WidgetTester tester) async {
    final api = InboxFake()..readGate = Completer<void>();
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: const [AppColors.light]),
        home: SystemInboxPage(api: api, category: 'moderation', title: '审核与举报'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text(api.title));
    await tester.pumpAndSettle();
    expect(api.reads, ['8/read']);
    return api;
  }

  testWidgets('late read clears only the badge after returning to the list', (
    tester,
  ) async {
    final api = await openWithPendingRead(tester);
    api.title = '更新后的审核结果';
    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();
    expect(find.text(api.title), findsOneWidget);
    expectUnread(tester, true);
    api.readGate!.complete();
    await tester.pumpAndSettle();
    expectUnread(tester, false);
    expect(find.text(api.title), findsOneWidget);
    expect(api.reads, ['8/read']);
  });

  testWidgets('an older list response cannot restore the unread badge', (
    tester,
  ) async {
    final api = await openWithPendingRead(tester);
    api.listGate = Completer<void>();
    api.title = '更新后的审核结果';
    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();
    expect(find.text(api.title), findsNothing);
    api.readGate!.complete();
    await tester.pumpAndSettle();
    expectUnread(tester, false);
    api.listGate!.complete();
    await tester.pumpAndSettle();
    expect(find.text(api.title), findsOneWidget);
    expectUnread(tester, false);
    await tester.tap(find.text(api.title));
    await tester.pumpAndSettle();
    expect(api.reads, ['8/read']);
  });

  testWidgets(
    'reopening shares a pending read and allows retry after failure',
    (tester) async {
      final api = await openWithPendingRead(tester);
      await tester.tap(find.byIcon(Icons.arrow_back));
      await tester.pumpAndSettle();
      await tester.tap(find.text(api.title));
      await tester.pumpAndSettle();
      expect(api.reads, ['8/read']);
      await tester.tap(find.byIcon(Icons.arrow_back));
      await tester.pumpAndSettle();
      api.readGate!.completeError(const DmException('网络异常'));
      await tester.pumpAndSettle();
      expectUnread(tester, true);
      api.readGate = null;
      await tester.tap(find.text(api.title));
      await tester.pumpAndSettle();
      expect(api.reads, ['8/read', '8/read']);
      await tester.tap(find.byIcon(Icons.arrow_back));
      await tester.pumpAndSettle();
      expectUnread(tester, false);
    },
  );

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
              {
                'id': 3,
                'post_id': 57,
                'title': '新回复',
                'content': '立即显示',
                'is_read': false,
              },
            ],
            'next_before_id': null,
          },
        ),
      ),
    );
    expect(find.text('有人匿名回复你的帖子'), findsOneWidget);
    expect(find.text('立即显示'), findsOneWidget);
    expect(find.text('暂无回复通知'), findsNothing);
  });
}
