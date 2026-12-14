import 'package:flutter/foundation.dart';

import '../../storage/credential.storage.dart';
import 'dm.service.dart';

class DmInboxService {
  static final unread = ValueNotifier<int>(0);
  static final hasUnread = ValueNotifier<bool>(false);
  static int? visibleConversationId;
  static bool _busy = false;
  static bool _pending = false;

  /// 清空角标（退出登录或被踢下线），不触发网络请求。
  static void reset() {
    unread.value = 0;
    hasUnread.value = false;
  }

  static Future<void> refresh() async {
    if (_busy) {
      _pending = true;
      return;
    }
    _busy = true;
    DmService? api;
    try {
      final sid = await CredentialStorage.getSessionId();
      if (sid == null) {
        unread.value = 0;
        hasUnread.value = false;
        return;
      }
      api = await DmService.open();
      final data = await api.unread();
      if (await CredentialStorage.getSessionId() == api.sessionId) {
        unread.value = data['unread_count'] as int;
        hasUnread.value =
            (data['total_unread_count'] as int? ?? unread.value) > 0;
      }
    } catch (_) {
      // Keep the last confirmed count during a temporary network failure.
    } finally {
      api?.close();
      _busy = false;
      if (_pending) {
        _pending = false;
        refresh();
      }
    }
  }
}
