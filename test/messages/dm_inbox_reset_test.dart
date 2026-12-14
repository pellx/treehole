import 'package:flutter_test/flutter_test.dart';
import 'package:treehole/services/messages/dm_inbox.service.dart';

void main() {
  test('reset clears the unread badge without a network request', () {
    DmInboxService.unread.value = 5;
    DmInboxService.hasUnread.value = true;

    DmInboxService.reset();

    expect(DmInboxService.unread.value, 0);
    expect(DmInboxService.hasUnread.value, isFalse);
  });
}
