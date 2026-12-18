import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:treehole/pages/messages/dm_chat_page.dart';
import 'package:treehole/services/messages/dm.service.dart';
import 'package:treehole/theme/common/app_colors.dart';

class _RequestApi implements DmService {
  final String status;
  final bool requester;
  _RequestApi({required this.status, this.requester = false});

  @override
  int get sessionId => 100;

  @override
  Future<void> reconnectRealtime() async {}

  @override
  Future<Map<String, dynamic>> request(
    String path, {
    Map<String, dynamic>? body,
  }) async {
    if (path.endsWith('/read')) return {'success': true};
    return {
      'user_id': 1,
      'status': status,
      'is_requester': requester,
      'can_send': !requester,
      'remaining': requester ? 0 : null,
      'last_read_seq': 0,
      'items': <Map<String, dynamic>>[],
      'next_before_seq': null,
    };
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _ExpiryApi extends _RequestApi {
  _ExpiryApi({this.expired = false}) : super(status: 'active');

  final bool expired;
  final pending = Completer<void>();
  int calls = 0;

  @override
  Future<Map<String, dynamic>> request(
    String path, {
    Map<String, dynamic>? body,
  }) async {
    final data = await super.request(path, body: body);
    if (!path.endsWith('/messages') || ++calls > 2) return data;
    final until = DateTime.now().add(
      Duration(seconds: expired && calls == 2 ? -1 : 2),
    );
    if (calls == 2) await pending.future;
    return {
      ...data,
      'can_send': false,
      'send_disabled': true,
      'banned_until': until.toIso8601String(),
    };
  }
}

Widget _chat(_RequestApi api) => MaterialApp(
  theme: ThemeData(extensions: const [AppColors.light]),
  home: DmChatPage(api: api, conversationId: 8, peerId: 2, userId: 1),
);

void main() {
  testWidgets('reply replaces explicit acceptance', (tester) async {
    await tester.pumpWidget(_chat(_RequestApi(status: 'pending')));
    await tester.pumpAndSettle();
    expect(find.text('回复后将进入正常会话'), findsOneWidget);
    expect(find.text('同意'), findsNothing);
    expect(find.text('拒绝'), findsNothing);
    expect(tester.widget<TextField>(find.byType(TextField)).readOnly, isFalse);
  });
  testWidgets('禁言到期遇到刷新进行中，完成后仍复核发送权限', (tester) async {
    final api = _ExpiryApi();
    await tester.pumpWidget(_chat(api));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(find.byType(TextField)).readOnly, isTrue);
    await tester.tap(find.byTooltip('刷新私信'));
    await tester.pump();
    expect(api.calls, 2);
    await tester.pump(const Duration(seconds: 4));
    expect(api.calls, 2);
    api.pending.complete();
    await tester.pumpAndSettle();
    expect(api.calls, 3);
    expect(tester.widget<TextField>(find.byType(TextField)).readOnly, isFalse);
  });

  testWidgets('刷新返回已到期的禁言快照时，仍会自动复核权限', (tester) async {
    final api = _ExpiryApi(expired: true);
    await tester.pumpWidget(_chat(api));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('刷新私信'));
    api.pending.complete();
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    expect(api.calls, 3);
    expect(tester.widget<TextField>(find.byType(TextField)).readOnly, isFalse);
  });

  testWidgets('quota disables further messages', (tester) async {
    await tester.pumpWidget(
      _chat(_RequestApi(status: 'pending', requester: true)),
    );
    await tester.pumpAndSettle();
    expect(find.text('对方回复后才能继续发送'), findsOneWidget);
    expect(tester.widget<TextField>(find.byType(TextField)).readOnly, isTrue);
  });
}
