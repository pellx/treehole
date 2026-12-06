import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:hive/hive.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:treehole/services/phone_account_store.dart';
import 'package:treehole/services/session_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:treehole/services/dm_inbox.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('reset clears the unread badge without a network request', () {
    DmInbox.unread.value = 5;
    DmInbox.hasUnread.value = true;

    DmInbox.reset();

    expect(DmInbox.unread.value, 0);
    expect(DmInbox.hasUnread.value, isFalse);
  });
  test(
    'a failed refresh clears the previous account badge only after a switch',
    () async {
      final dir = await Directory.systemTemp.createTemp('unread_owner');
      Hive.init(dir.path);
      FlutterSecureStorage.setMockInitialValues({});
      SessionService.debugSkipRealtime = true;
      DmInbox.reset();
      try {
        for (final id in [1, 2]) {
          await PhoneAccountStore.save(
            PhoneAccount(
              userId: id,
              sessionId: id,
              sessionSecret: 'test-access-$id',
              refreshToken: 'test-refresh-$id',
              expiresAt: DateTime.now().add(const Duration(hours: 1)),
              lastUsedAt: DateTime.now(),
            ),
          );
        }
        await PhoneAccountStore.setCurrent(1);
        var requests = 0;
        await http.runWithClient(
          () async {
            await DmInbox.refresh();
            expect(DmInbox.unread.value, 5);
            await DmInbox.refresh();
            expect(DmInbox.unread.value, 5);
            await PhoneAccountStore.setCurrent(2);
            await DmInbox.refresh();
            expect(DmInbox.unread.value, 0);
            expect(DmInbox.hasUnread.value, isFalse);
            expect(requests, 3);
          },
          () => MockClient((_) async {
            requests++;
            return requests == 1
                ? http.Response('{"unread_count":5}', 200)
                : http.Response('{}', 503);
          }),
        );
      } finally {
        DmInbox.reset();
        await Hive.close();
        await dir.delete(recursive: true);
      }
    },
  );
}
