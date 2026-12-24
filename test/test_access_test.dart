import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:treehole/api/core/api_client.dart';
import 'package:treehole/api/core/test_access.dart';

void main() {
  test('only exact HTTPS test origin is trusted', () {
    expect(
      TestAccess.trusted(Uri.parse('${TestAccess.origin}:443/node/posts')),
      isTrue,
    );
    for (final url in [
      'https://tree.leisure.xin',
      'http://test-tree.leisure.xin',
      'https://test-tree.leisure.xin:929',
      'https://test-tree.leisure.xin.evil.invalid',
      'https://user@test-tree.leisure.xin',
      'https://test-tree.leisure.xin@evil.invalid',
      'https://localhost',
    ]) {
      expect(TestAccess.trusted(Uri.parse(url)), isFalse, reason: url);
    }
  });

  test(
    'media redirects are disabled only for the active test origin',
    () async {
      final requests = <RequestOptions>[];
      final capture = InterceptorsWrapper(
        onRequest: (options, handler) {
          requests.add(options);
          handler.resolve(Response(requestOptions: options, data: <int>[1]));
        },
      );
      ApiClient.dio.interceptors.add(capture);
      addTearDown(() => ApiClient.dio.interceptors.remove(capture));
      await ApiClient.bytes('${TestAccess.origin}/resources/media/upload/a.png');
      await ApiClient.bytes('https://tree.leisure.xin/resources/media/upload/a.png');
      expect(requests.first.followRedirects, !TestAccess.enabled);
      expect(requests.last.followRedirects, isTrue);
      expect(requests.last.headers.containsKey(TestAccess.header), isFalse);
    },
  );
}
