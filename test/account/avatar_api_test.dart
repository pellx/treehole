import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:treehole/api/core/api_exception.dart';
import 'package:treehole/api/user/profile.api.dart';
import 'package:treehole/models/account/user_profile.model.dart';

import '../support/api_mock.dart';

void main() {
  late Directory temporary;
  late File file;
  setUp(() async {
    temporary = await Directory.systemTemp.createTemp('avatar-api-');
    file = await File(
      '${temporary.path}/avatar.png',
    ).writeAsBytes([137, 80, 78, 71]);
  });
  tearDown(() async {
    await temporary.delete(recursive: true);
  });

  test(
    'sends multipart avatar with session headers and reads approved URL',
    () async {
      mockClient = MockClient((request) async {
        expect(request.url.path, '/node/user/v1/profile/avatar');
        expect(request.headers['authorization'], 'Bearer 7.secret');
        expect(
          request.headers['content-type'],
          startsWith('multipart/form-data'),
        );
        expect(
          String.fromCharCodes(request.bodyBytes),
          contains('name="file"'),
        );
        return http.Response(
          '{"avatar_url":"https://example.com/user-icon/approved.webp"}',
          200,
        );
      });
      expect(
        await ProfileApi.uploadAvatar(file),
        'https://example.com/user-icon/approved.webp',
      );
    },
  );

  test('does not return an avatar URL when review rejects the image', () async {
    mockClient = MockClient(
      (_) async => http.Response('{"message":"moderation rejected"}', 400),
    );
    await expectLater(
      ProfileApi.uploadAvatar(file),
      throwsA(
        isA<ApiException>().having(
          (e) => e.message,
          'message',
          'moderation rejected',
        ),
      ),
    );
  });

  test(
    'profile parses the approved URL and supports accounts without avatars',
    () {
      expect(
        UserProfileResult.fromJson({'user_display_id': 'test'}).avatarUrl,
        isNull,
      );
      expect(
        UserProfileResult.fromJson({
          'user_display_id': 'test',
          'avatar_url': 'https://example.com/user-icon/a.webp',
        }).avatarUrl,
        'https://example.com/user-icon/a.webp',
      );
    },
  );
}
