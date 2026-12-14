import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:treehole/api/core/api_exception.dart';
import 'package:treehole/api/files/file.api.dart';
import 'package:treehole/api/posts/posts.api.dart';
import 'package:treehole/models/files/upload_result.model.dart';

import '../support/api_mock.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'reply retry reuses request key and changing content allocates a new key',
    () async {
      final keys = <String?>[];
      ApiMock.install(
        MockClient((request) async {
          expect(request.headers['authorization'], 'Bearer 7.secret');
          expect(request.body, isNot(contains('session_')));
          keys.add(request.headers['x-publish-id']);
          return http.Response(
            '{"message":"blocked","code":"CONTENT_REJECTED"}',
            403,
          );
        }),
      );
      for (final text in ['first', 'first', 'edited']) {
        await expectLater(
          PostsApi.createComment(postId: 1, content: text),
          throwsA(isA<ApiException>()),
        );
      }
      expect(keys[0], isNotNull);
      expect(keys[0], keys[1]);
      expect(keys[2], isNot(keys[0]));
    },
  );
  test(
    'upload authenticates with headers and surfaces the account ban message',
    () async {
      final dir = await Directory.systemTemp.createTemp('publication_safety');
      try {
        final file = await File(
          '${dir.path}/image.jpg',
        ).writeAsBytes([1, 2, 3]);
        ApiMock.install(
          MockClient((request) async {
            expect(request.headers['authorization'], 'Bearer 7.secret');
            expect(request.headers['x-publish-id'], isNotEmpty);
            return http.Response(
              '{"message":"account banned","code":"ACCOUNT_BANNED"}',
              403,
            );
          }),
        );
        await expectLater(
          FileApi.uploadFile(PostUploadType.image, file),
          throwsA(
            isA<ApiException>().having(
              (e) => e.message,
              'message',
              'account banned',
            ),
          ),
        );
      } finally {
        await dir.delete(recursive: true);
      }
    },
  );
}
