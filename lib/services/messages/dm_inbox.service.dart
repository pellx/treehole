import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../storage/credential.storage.dart';
import 'dm.service.dart';
import 'dm_notification.service.dart';

typedef _FetchUnread = Future<Map<String, dynamic>?> Function(int);

class DmInboxService {
  static final unread = ValueNotifier<int>(0);
  static final hasUnread = ValueNotifier<bool>(false);
  static int? visibleConversationId;
  static int _generation = 0;
  static bool _busy = false;
  static _FetchUnread? _pending;

  /// 账号变化时同步清空。旧请求不能阻塞新账号，也不能在切回后覆盖新结果。
  static void reset() {
    _generation++;
    _busy = false;
    _pending = null;
    visibleConversationId = null;
    unread.value = 0;
    hasUnread.value = false;
    unawaited(DmNotificationService.clear());
  }

  static Future<void> refresh({DmService? api}) => refreshWith((sid) async {
    // 收件箱已有当前会话的接口，复用它并由页面管理生命周期。
    final source = api ?? await DmService.open();
    try {
      if (source.sessionId != sid) return null;
      return await source.unread();
    } finally {
      if (api == null) source.close();
    }
  });

  @visibleForTesting
  static Future<void> refreshWith(
    Future<Map<String, dynamic>?> Function(int) fetch,
  ) async {
    if (_busy) {
      // 合并为最后一次刷新，旧页面的接口可能已关闭。
      _pending = fetch;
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
        final pending = _pending;
        _pending = null;
        if (pending != null) unawaited(refreshWith(pending));
      }
    }
  }
}
