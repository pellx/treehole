import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:treehole/pages/post/post_create_page.dart';
import 'package:treehole/theme/app_colors.dart';
import 'package:treehole/services/phone_account_store.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:hive/hive.dart';
import 'package:treehole/services/storage.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:treehole/services/api.dart';
import 'package:treehole/services/session_service.dart';
import 'package:treehole/models/upload_result.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SessionService.debugSkipRealtime = true;
  tearDown(() {
    ApiService.debugHttpClient = http.Client();
  });
  test(
    'reply retry reuses request key and changing content allocates a new key',
    () async {
      final keys = <String?>[];
      ApiService.debugHttpClient = MockClient((request) async {
        keys.add(request.headers['x-publish-id']);
        return http.Response(
          '{"message":"blocked","code":"CONTENT_REJECTED"}',
          403,
        );
      });
      for (final text in ['first', 'first', 'edited']) {
        await ApiService.createComment(
          postId: 1,
          content: text,
          sessionId: 7,
          sessionSecret: 'secret',
        );
      }
      expect(keys[0], isNotNull);
      expect(keys[0], keys[1]);
      expect(keys[2], isNot(keys[0]));
    },
  );
  test(
    'reply retries survive credential changes, and success ends the attempt',
    () async {
      final keys = <String?>[];
      ApiService.debugHttpClient = MockClient((request) async {
        keys.add(request.headers['x-publish-id']);
        if (keys.length == 1) throw http.ClientException('response lost');
        return http.Response(
          '{"id":30,"post_id":42,"content":"same reply"}',
          200,
        );
      });
      for (final id in [7, 8, 8]) {
        final result = await ApiService.createComment(
          userId: 10,
          postId: 42,
          content: 'same reply',
          sessionId: id,
          sessionSecret: 'access-$id',
        );
        expect(result == null, keys.length == 1);
      }
      expect(keys[0], isNotNull);
      expect(keys[1], keys[0]);
      expect(keys[2], isNot(keys[0]));
    },
  );

  test(
    'upload authenticates with headers and surfaces the account ban message',
    () async {
      // 短信认证 v2：当前账号的 Session 与续期令牌
      final now = DateTime.now();
      FlutterSecureStorage.setMockInitialValues({
        'phone_accounts': jsonEncode({
          '7': {
            'user_id': 7,
            'session_id': 7,
            'session_secret': 'secret',
            'refresh_token': '7.refresh',
            'expires_at': now
                .add(const Duration(minutes: 30))
                .toUtc()
                .toIso8601String(),
            'last_used_at': now.toUtc().toIso8601String(),
          },
        }),
        'current_user_id': '7',
      });
      final dir = await Directory.systemTemp.createTemp('publication_safety');
      try {
        final file = await File(
          '${dir.path}/image.jpg',
        ).writeAsBytes([1, 2, 3]);
        ApiService.debugHttpClient = MockClient((request) async {
          expect(request.headers['x-session-id'], '7');
          expect(request.headers['x-session-secret'], 'secret');
          expect(request.headers['x-publish-id'], isNotEmpty);
          return http.Response(
            '{"message":"account banned","code":"ACCOUNT_BANNED"}',
            403,
          );
        });
        expect(await ApiService.uploadFile(PostUploadType.image, file), isNull);
        expect(ApiService.lastError, 'account banned');
      } finally {
        await dir.delete(recursive: true);
      }
    },
  );
  test(
    'a stored attempt is reused after reopening Hive and cleared on acknowledgment',
    () async {
      final dir = await Directory.systemTemp.createTemp('publish_retry');
      Hive.init(dir.path);
      try {
        await PostStorage.init();
        final requests = <String?>[];
        ApiService.debugHttpClient = MockClient((request) async {
          requests.add(request.headers['x-publish-id']);
          if (requests.length < 3) return http.Response('{}', 503);
          return http.Response('{"id":30,"post_id":42,"content":"reply"}', 201);
        });
        Future<void> publish(int userId) async {
          await ApiService.createComment(
            userId: userId,
            postId: 42,
            content: 'reply',
            sessionId: 7,
            sessionSecret: 'local-test-access',
          );
        }

        await publish(10);
        final storage = Hive.box('post_draft');
        final key = storage.keys.singleWhere(
          (key) => '$key'.startsWith('publish:'),
        );
        const savedId = '706513c9-a600-4d25-88c0-27b9ca0069b8';
        await storage.put(key, savedId);
        await Hive.close();
        await PostStorage.init();
        await publish(20);
        await publish(10);
        await publish(10);
        expect(requests, hasLength(4));
        expect(requests[1], isNot(savedId));
        expect(requests[2], savedId);
        expect(requests[3], isNot(savedId));
        expect(Hive.box('post_draft').containsKey(key), isFalse);
      } finally {
        await Hive.close();
        await dir.delete(recursive: true);
      }
    },
  );
  testWidgets('removing a failed draft upload preserves the successful image', (
    tester,
  ) async {
    late Directory dir;
    late File dropped;
    final uploads = Completer<void>();
    var uploadCount = 0;
    Map<String, dynamic>? published;
    await tester.runAsync(() async {
      dir = await Directory.systemTemp.createTemp('post_upload_retry');
      Hive.init(dir.path);
      await PostStorage.init();
      FlutterSecureStorage.setMockInitialValues({});
      await PhoneAccountStore.save(
        PhoneAccount(
          userId: 1,
          sessionId: 7,
          sessionSecret: 'test-access',
          refreshToken: 'test-refresh',
          expiresAt: DateTime.now().add(const Duration(hours: 1)),
          lastUsedAt: DateTime.now(),
        ),
      );
      await PhoneAccountStore.setCurrent(1);
      final kept = await File('${dir.path}/keep.png').writeAsBytes([1]);
      dropped = await File('${dir.path}/drop.png').writeAsBytes([2]);
      await PostStorage.savePostDraft(1, {
        'title': 'upload retry',
        'images': [
          for (final file in [kept, dropped])
            {'path': file.path, 'name': file.uri.pathSegments.last, 'bytes': 1},
        ],
      });
      ApiService.debugHttpClient = MockClient((request) async {
        if (request.headers['content-type']!.startsWith('multipart/')) {
          if (++uploadCount == 2) uploads.complete();
          return request.body.contains('drop.png')
              ? http.Response('{}', 503)
              : http.Response(
                  '{"originalName":"keep.png","filename":"approved.png"}',
                  200,
                );
        }
        published = jsonDecode(request.body) as Map<String, dynamic>;
        return http.Response('{}', 503);
      });
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(extensions: const [AppColors.light]),
          home: const PostCreatePage(),
        ),
      );
      for (var frame = 0; frame < 100 && !uploads.isCompleted; frame++) {
        await tester.pump();
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(uploadCount, 2);
    });
    addTearDown(() async {
      await Hive.close();
      await dir.delete(recursive: true);
    });
    await tester.pumpAndSettle();
    final publish = find.widgetWithText(ElevatedButton, '发布');
    expect(tester.widget<ElevatedButton>(publish).onPressed, isNull);
    final failedImage = find.byWidgetPredicate(
      (widget) =>
          widget is Image &&
          widget.image is FileImage &&
          (widget.image as FileImage).file.path == dropped.path,
    );
    final thumb = find
        .ancestor(of: failedImage, matching: find.byType(Stack))
        .first;
    await tester.tap(
      find.descendant(of: thumb, matching: find.byIcon(Icons.close)),
    );
    await tester.pumpAndSettle();
    final submit =
        tester.widget<ElevatedButton>(publish).onPressed!
            as Future<void> Function();
    await tester.runAsync(submit);
    expect(published?['uploaded'], [
      {'type': 'image', 'original': 'keep.png', 'filename': 'approved.png'},
    ]);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'post submission freezes the draft and blocks exit until acknowledgment',
    (tester) async {
      late Directory dir;
      await tester.runAsync(() async {
        dir = await Directory.systemTemp.createTemp('post_editor');
        Hive.init(dir.path);
        await PostStorage.init();
        FlutterSecureStorage.setMockInitialValues({});
        await PhoneAccountStore.save(
          PhoneAccount(
            userId: 1,
            sessionId: 7,
            sessionSecret: 'test-access',
            refreshToken: 'test-refresh',
            expiresAt: DateTime.now().add(const Duration(hours: 1)),
            lastUsedAt: DateTime.now(),
          ),
        );
        await PhoneAccountStore.setCurrent(1);
        await PostStorage.setRegistered(true);
      });
      addTearDown(() async {
        await Hive.close();
        await dir.delete(recursive: true);
      });
      bool? result;
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(extensions: const [AppColors.light]),
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () async {
                  result = await Navigator.of(context).push<bool>(
                    MaterialPageRoute(builder: (_) => const PostCreatePage()),
                  );
                },
                child: const Text('open editor'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open editor'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'submitted title');
      await tester.pumpAndSettle();
      final submit =
          tester
                  .widget<ElevatedButton>(
                    find.widgetWithText(ElevatedButton, '发布'),
                  )
                  .onPressed!
              as Future<void> Function();
      late Future<void> submission;
      late Completer<http.Response> response;
      await tester.runAsync(() async {
        final sent = Completer<void>();
        response = Completer<http.Response>();
        ApiService.debugHttpClient = MockClient((request) {
          sent.complete();
          final payload = jsonDecode(request.body);
          expect(payload['title'], 'submitted title');
          expect(PostStorage.getPostDraft(1)?['title'], payload['title']);
          return response.future;
        });
        submission = submit();
        await sent.future.timeout(const Duration(seconds: 5));
      });
      await tester.pump();
      expect(
        tester.widget<TextField>(find.byType(TextField).first).readOnly,
        isTrue,
      );
      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(find.byType(PostCreatePage), findsOneWidget);
      expect(find.text('暂存'), findsNothing);
      await tester.runAsync(() async {
        response.complete(
          http.Response('{"id":7,"title":"submitted title"}', 201),
        );
        await submission;
      });
      await tester.pumpAndSettle();
      expect(result, isTrue);
      expect(PostStorage.getPostDraft(1), isNull);
    },
  );
}
