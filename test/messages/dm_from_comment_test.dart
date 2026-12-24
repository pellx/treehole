import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:treehole/api/core/api_client.dart' show Json;
import 'package:treehole/models/account/session.model.dart';
import 'package:treehole/pages/messages/dm_chat_page.dart';
import 'package:treehole/services/messages/dm.service.dart';
import 'package:treehole/storage/credential.storage.dart';
import 'package:treehole/theme/common/app_colors.dart';

import '../support/api_mock.dart';

http.Response _response(Json data, [int status = 200]) =>
    http.Response.bytes(utf8.encode(jsonEncode(data)), status);

http.Response _resolved(int peer, {int id = 0, int owner = 4}) => _response({
  'user_id': owner,
  'conversation': {
    'id': id,
    'peer_user_id': peer,
    'peer': {'user_id': peer, 'user_display_id': '同名用户'},
  },
});

void _mock(FutureOr<http.Response> Function(String path, Json body) handle) {
  ApiMock.install(
    MockClient((request) async {
      expect(request.method, 'POST');
      final parts = request.url.path.split('/messages/v1/');
      expect(parts, hasLength(2));
      return handle(parts.last, jsonDecode(request.body) as Json);
    }),
  );
}

class _DraftApi extends Fake implements DmService {
  final sends = <Json>[];

  @override
  int get sessionId => 7;

  @override
  Future<Json> request(String path, {Json? body}) async {
    expect(path, 'send');
    sends.add(body!);
    throw const DmException('稍后重试');
  }
}

Future<void> _openDraft(
  WidgetTester tester,
  _DraftApi api, {
  required bool fromAuthor,
  bool canSend = true,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(extensions: [AppColors.light]),
      home: DmChatPage(
        api: api,
        conversationId: 0,
        userId: 4,
        peerId: 20,
        fromAuthor: fromAuthor,
        initialConversation: {
          'id': 0,
          'peer_user_id': 20,
          'peer': {'user_id': 20, 'user_display_id': '同名用户'},
          'status': 'pending',
          'can_send': canSend,
          'remaining': 1,
        },
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late DmService api;
  final rejected = throwsA(isA<DmException>());
  setUpAll(() async {
    FlutterSecureStorage.setMockInitialValues({});
    await CredentialStorage.init();
  });
  setUp(() async {
    await CredentialStorage.select(Session(4, 7, 'a', 'a', DateTime.utc(2030)));
    api = (await DmService.openLocal())!;
  });
  tearDown(() async {
    api.close();
    await CredentialStorage.select(null);
  });

  testWidgets('署名入口显示已解析的昵称，沿用禁发权限', (tester) async {
    final draft = _DraftApi();
    await _openDraft(tester, draft, fromAuthor: true, canSend: false);
    expect(find.text('同名用户'), findsOneWidget);
    final input = tester.widget<TextField>(find.byKey(const Key('chat-input')));
    expect(input.enabled, isFalse);
    expect(draft.sends, isEmpty);
  });

  for (final author in [true, false]) {
    testWidgets('资料和额度保留，首发与失败重试目标一致，署名入口=$author', (tester) async {
      final draft = _DraftApi();
      await _openDraft(tester, draft, fromAuthor: author);
      expect(find.text('同名用户'), findsOneWidget);
      expect(find.text('对方回复前还可发送 1 条消息'), findsOneWidget);
      expect(draft.sends, isEmpty);
      await tester.enterText(find.byKey(const Key('chat-input')), '你好');
      await tester.pump();
      await tester.tap(find.byKey(const Key('chat-send')));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.error_outline));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 2));
      expect(draft.sends, hasLength(2));
      // 仅署名入口让 DmService 将零会话 ID 替换成原始来源。
      expect(
        draft.sends.first['target'],
        author ? {'conversation_id': 0} : {'peer_user_id': 20},
      );
      expect(draft.sends.last, draft.sends.first);
    });
  }

  test('同名回复分别按回复 ID 解析，首发仅携带对应回复来源', () async {
    final calls = <String>[];
    final targets = <dynamic>[];
    _mock((path, body) {
      calls.add(path);
      if (path == 'send') {
        targets.add(body['target']);
        return _response({'conversation_id': 8});
      }
      expect(body, {'comment_id': calls.length == 1 ? 91 : 92});
      return _resolved(body['comment_id'] == 91 ? 20 : 21);
    });
    for (final id in [91, 92]) {
      final result = await api.fromComment(id);
      expect(result['conversation']['id'], 0);
      expect(result['conversation']['peer_user_id'], id == 91 ? 20 : 21);
      await api.sendText(0, '你好', 'first-$id');
    }
    expect(calls, [
      'conversations/from-comment',
      'send',
      'conversations/from-comment',
      'send',
    ]);
    expect(targets, [
      {'source_comment_id': 91},
      {'source_comment_id': 92},
    ]);
  });

  test('已有会话仅使用服务器返回的会话 ID，不沿用上一条来源草稿', () async {
    final targets = <dynamic>[];
    _mock((path, body) {
      if (path == 'conversations/from-post') return _resolved(20);
      if (path == 'conversations/from-comment') return _resolved(21, id: 8);
      targets.add(body['target']);
      return _response({'conversation_id': 8});
    });
    await api.fromPost(55);
    final result = await api.fromComment(91);
    await api.sendText(result['conversation']['id'] as int, '继续', 'next');
    await expectLater(api.sendText(0, '无草稿', 'invalid'), rejected);
    expect(targets, [
      {'conversation_id': 8},
    ]);
  });

  test('解析迟到不能覆盖后来选定的回复，查询用户资料也不改变来源', () async {
    final started = Completer<void>();
    final resume = Completer<void>();
    _mock((path, body) async {
      if (body['comment_id'] == 91) {
        started.complete();
        await resume.future;
        return _resolved(20);
      }
      if (path == 'conversations') return _resolved(22);
      if (path == 'send') {
        expect(body['target'], {'source_comment_id': 92});
        return _response({'conversation_id': 8});
      }
      return _resolved(21);
    });
    final first = api.fromComment(91);
    await started.future;
    await api.fromComment(92);
    resume.complete();
    await expectLater(first, rejected);
    await api.lookupPeer(22);
    await api.sendText(0, '你好', 'first');
  });

  test('解析失败、会话缺失或账号不符均清除旧草稿，不能退回按用户发送', () async {
    final sends = <Json>[];
    _mock((path, body) {
      if (path == 'send') sends.add(body);
      return switch (body['comment_id']) {
        91 => _response({'message': '不可用'}, 404),
        92 => _response({'user_id': 4}),
        93 => _resolved(20, owner: 5),
        _ => _resolved(20),
      };
    });
    for (final id in [91, 92, 93]) {
      await api.startChat(20);
      await expectLater(api.fromComment(id), rejected);
      await expectLater(api.sendText(0, '取消', 'invalid'), rejected);
    }
    expect(sends, isEmpty);
  });

  test('首发失败保留回复来源和消息 ID，成功后改用真实会话 ID', () async {
    final sends = <Json>[];
    _mock((path, body) {
      if (path == 'conversations/from-comment') return _resolved(20);
      sends.add(body);
      if (sends.length == 1) return _response({}, 503);
      return _response({'conversation_id': 8});
    });
    await api.fromComment(91);
    await expectLater(api.sendText(0, '你好', 'first'), rejected);
    final sent = await api.sendText(0, '你好', 'first');
    await api.sendText(sent['conversation_id'] as int, '继续', 'next');
    expect(sends.first['client_message_id'], 'first');
    expect(sends.first['target'], {'source_comment_id': 91});
    expect(sends[1], sends.first);
    expect(sends.last['target'], {'conversation_id': 8});
  });

  test('同一账号重新登录后拒绝旧登录的解析结果与首发', () async {
    final started = Completer<void>();
    final resume = Completer<void>();
    _mock((path, body) async {
      started.complete();
      await resume.future;
      return _resolved(20);
    });
    final pending = api.fromComment(91);
    await started.future;
    await CredentialStorage.select(Session(4, 8, 'b', 'b', DateTime.utc(2030)));
    resume.complete();
    await expectLater(pending, rejected);
    await expectLater(api.sendText(0, '取消', 'invalid'), rejected);
  });
}
