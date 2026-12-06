import 'package:flutter/foundation.dart';
import 'device_credential_store.dart';
import 'dm_api.dart';

class DmInbox {
  static final unread = ValueNotifier<int>(0);
  static final hasUnread = ValueNotifier<bool>(false);
  static int? visibleConversationId;
  static bool _busy = false;
  static bool _pending = false;
  static String? _owner;

  /// 清空角标（退出登录或被踢下线），不触发网络请求。
  static void reset() {
    _owner = null;
    unread.value = 0;
    hasUnread.value = false;
  }

  static Future<void> refresh() async {
    final String? accountKey;
    try {
      accountKey = await DeviceCredentialStore.getAccountKey();
    } catch (_) {
      return;
    }
    if (_owner != accountKey || accountKey == null) {
      reset();
      _owner = accountKey;
    }
    if (accountKey == null) return;
    if (_busy) {
      _pending = true;
      return;
    }
    _busy = true;
    DmApi? api;
    try {
      api = await DmApi.open();
      if (api.accountKey != accountKey) return;
      final data = await api.request('unread');
      if (await DeviceCredentialStore.getAccountKey() == accountKey &&
          _owner == accountKey) {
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
