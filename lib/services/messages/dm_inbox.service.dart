import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../storage/credential.storage.dart';
import 'dm.service.dart';
import 'dm_notification.service.dart';

class DmInboxService {
  static final unread = ValueNotifier<int>(0);
  static final hasUnread = ValueNotifier<bool>(false);
  static int? visibleConversationId;
  static int _generation = 0;
  static bool _busy = false;
  static bool _pending = false;

  /// 账号变化时同步清空。旧请求不能阻塞新账号，也不能在切回后覆盖新结果。
  static void reset() {
    _generation++;
    _busy = _pending = false;
    visibleConversationId = null;
    unread.value = 0;
    hasUnread.value = false;
    unawaited(DmNotificationService.clear());
  }

  static Future<void> refresh() => refreshWith((sid) async {
    final api = await DmService.open();
    try {
      if (api.sessionId != sid) return null;
      return await api.unread();
    } finally {
      api.close();
    }
  });

  @visibleForTesting
  static Future<void> refreshWith(
    Future<Map<String, dynamic>?> Function(int) fetch,
  ) async {
    if (_busy) {
      _pending = true;
      return;
    }
    final sid = CredentialStorage.current?.id;
    if (sid == null) {
      unread.value = 0;
      hasUnread.value = false;
      return;
    }
    final generation = _generation;
    _busy = true;
    try {
      final data = await fetch(sid);
      if (generation == _generation &&
          CredentialStorage.current?.id == sid &&
          data != null) {
        unread.value = data['unread_count'] as int;
        hasUnread.value =
            (data['total_unread_count'] as int? ?? unread.value) > 0;
      }
    } catch (_) {
      // Keep the last confirmed count during a temporary network failure.
    } finally {
      if (generation == _generation) {
        _busy = false;
        if (_pending) {
          _pending = false;
          unawaited(refreshWith(fetch));
        }
      }
    }
  }
}
