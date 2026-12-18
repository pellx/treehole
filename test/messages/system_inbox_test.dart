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
    expect(tester.widget<Badge>(find.byType(Badge)).isLabelVisible, isTrue);
    api.readGate!.complete();
    await tester.pumpAndSettle();
    expect(tester.widget<Badge>(find.byType(Badge)).isLabelVisible, isFalse);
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
    expect(tester.widget<Badge>(find.byType(Badge)).isLabelVisible, isFalse);
    api.listGate!.complete();
    await tester.pumpAndSettle();
    expect(find.text(api.title), findsOneWidget);
    expect(tester.widget<Badge>(find.byType(Badge)).isLabelVisible, isFalse);
    await tester.tap(find.text(api.title));
    await tester.pumpAndSettle();
    expect(api.reads, ['8/read']);
  });

  testWidgets('reopening shares a pending read and allows retry after failure', (
    tester,
  ) async {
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
    expect(tester.widget<Badge>(find.byType(Badge)).isLabelVisible, isTrue);
    api.readGate = null;
    await tester.tap(find.text(api.title));
    await tester.pumpAndSettle();
    expect(api.reads, ['8/read', '8/read']);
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
