import 'dart:io';

import 'package:app_settings/app_settings.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../../api/core/api_client.dart';
import '../../api/core/api_exception.dart';
import '../../api/messages/dm.api.dart';
import '../../debug/messages/dm_mock_data.dart';
import '../../models/messages/notification_preferences.model.dart';
import '../../storage/credential.storage.dart';
import '../../storage/notification.storage.dart';
import 'dm.service.dart';
import 'system_reminder.service.dart';

typedef ReminderStatus = ({
  int? sessionId,
  NotificationPreferences? preferences,
  bool? permission,
  bool directChannel,
  String? error,
  bool saving,
});

// 切号替换整个对象。即使快速切回同一会话，旧请求和基线也不会复用。
class _ReminderSession {
  _ReminderSession(this.userId, this.id);
  final int userId;
  final int id;
  NotificationPreferences? preferences;
  String? error;
  Future<void>? loading;
  bool saving = false;
  int revision = 0;
  Future<String?> systemQueue = Future.value();
  final cursor = SystemReminderCursor();
}

class DmNotificationService {
  static const _channelId = 'private_messages';
  static final _plugin = FlutterLocalNotificationsPlugin();
  static Future<void>? _initializing;
  static final _versions = <int, int>{};
  static int _epoch = 0;
  static Future<void> _clearing = Future.value();
  static VoidCallback? onOpenMessages;
  @visibleForTesting
  static Future<void> Function()? debugCancelAll;
  @visibleForTesting
  static VoidCallback? debugShowNotification;
  @visibleForTesting
  static Future<bool?> Function()? debugPermissionStatus;
  @visibleForTesting
  static Future<void> Function()? debugOpenSettings;
  @visibleForTesting
  static Future<Json> Function(int sessionId, String path, {Json? body})?
  debugNotificationRequest;
  @visibleForTesting
  static Future<Json> Function(int sessionId)? debugSystemSnapshot;

  static _ReminderSession? _session;
  static bool _observing = false;
  static bool? _permission;
  static bool _directChannel = true;
  static int _permissionRevision = 0;
  static int _confirmedPermissionRevision = 0;
  static bool get _canRemind =>
      _confirmedPermissionRevision == _permissionRevision && _enabled.value;
  static final _enabled = ValueNotifier(false);
  static final _status = ValueNotifier<ReminderStatus>(_snapshot());
  static ValueListenable<bool> get remindersEnabled => _enabled;
  static ValueListenable<ReminderStatus> get status => _status;
  static bool get mockMode => kDebugMode && DmMockData.instance.enabled;

  static ReminderStatus _snapshot() => (
    sessionId: _session?.id,
    preferences: _session?.preferences,
    permission: _permission,
    directChannel: _directChannel,
    error: _session?.error,
    saving: _session?.saving ?? false,
  );

  static void _publish() {
    final next = _snapshot();
    _enabled.value =
        next.permission == true &&
        next.error == null &&
        next.preferences?.hasReminders(directChannel: next.directChannel) ==
            true;
    _status.value = next;
  }

  static void _resetOwner() {
    final current = mockMode ? null : CredentialStorage.current;
    if (_session?.id == current?.id && _session?.userId == current?.userId) {
      return;
    }
    _session = current == null
        ? null
        : _ReminderSession(current.userId, current.id);
    _permissionRevision++;
    _permission = null;
    _directChannel = true;
    _publish();
  }

  static _ReminderSession? _current() {
    if (!_observing) {
      _observing = true;
      CredentialStorage.owner.addListener(_resetOwner);
      if (kDebugMode) DmMockData.instance.addListener(_resetOwner);
    }
    _resetOwner();
    return _session;
  }

  static Future<bool?> permissionEnabled() async {
    if (debugPermissionStatus != null) return debugPermissionStatus!();
    if (!_supported) return false;
    await initialize();
    if (Platform.isAndroid) {
      return _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >()
          ?.areNotificationsEnabled();
    }
    final status = await _plugin
        .resolvePlatformSpecificImplementation<
          IOSFlutterLocalNotificationsPlugin
        >()
        ?.checkPermissions();
    return status?.isEnabled == true || status?.isProvisionalEnabled == true;
  }

  static Future<void> _refreshPermission() async {
    final revision = ++_permissionRevision;
    bool? allowed;
    var directChannel = true;
    try {
      allowed = await permissionEnabled();
      if (allowed == true &&
          debugPermissionStatus == null &&
          Platform.isAndroid) {
        final channels = await _plugin
            .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin
            >()
            ?.getNotificationChannels();
        directChannel =
            channels != null &&
            !channels.any(
              (c) => c.id == _channelId && c.importance == Importance.none,
            );
      }
    } catch (_) {
      // 无法核实权限或渠道时，不把铃铛误标为已开启。
      allowed = null;
    }
    if (revision != _permissionRevision) return;
    _confirmedPermissionRevision = revision;
    _permission = allowed;
    _directChannel = directChannel;
    _publish();
  }

  static Future<void> openSystemNotificationSettings() async {
    if (debugOpenSettings != null) {
      await debugOpenSettings!();
    } else if (_supported) {
      await AppSettings.openAppSettings(type: AppSettingsType.notification);
    }
    await _refreshPermission();
  }

  static bool get canOpenSettings => _supported || debugOpenSettings != null;

  static bool get _supported =>
      !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  static Future<void> initialize() async {
    if (!_supported) return;
    return _initializing ??= _initialize();
  }

  static Future<void> _initialize() async {
    await _plugin.initialize(
      const InitializationSettings(
        android: AndroidInitializationSettings('ic_dm_notification'),
        iOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
        ),
      ),
      onDidReceiveNotificationResponse: handleResponse,
    );
    final launch = await _plugin.getNotificationAppLaunchDetails();
    if (launch?.didNotificationLaunchApp == true) {
      handleResponse(launch?.notificationResponse);
    }
  }

  // 冷启动与运行时点击都要核对会话，旧版无归属的通知不再触发跳转。
  static void handleResponse(NotificationResponse? response) {
    final id = CredentialStorage.current?.id;
    if (id == null || response?.payload != 'dm:$id') return;
    onOpenMessages?.call();
  }

  static bool get supportsNotifications => _supported;

  static Future<bool> consumeStartupReminder() =>
      NotificationStorage.consumeStartupReminder();

  static Future<bool?> requestPermission({bool once = false}) async {
    if (!_supported) return false;
    await initialize();
    if (!await NotificationStorage.beginRequest(once: once)) return null;
    try {
      if (Platform.isAndroid) {
        return await _plugin
            .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin
            >()
            ?.requestNotificationsPermission();
      }
      return await _plugin
          .resolvePlatformSpecificImplementation<
            IOSFlutterLocalNotificationsPlugin
          >()
          ?.requestPermissions(alert: true, sound: true, badge: true);
    } finally {
      await _refreshPermission();
    }
  }

  static Future<Json> _request(
    _ReminderSession session,
    String path, {
    Json? body,
  }) async {
    if (session != _current()) throw const ApiException.signedOut();
    final data = await (debugNotificationRequest ?? DmApi.request)(
      session.id,
      path,
      body: body,
    );
    if (session != _current()) throw const ApiException.signedOut();
    return data;
  }

  static Future<void> refreshReminderStatus() async {
    final session = _current();
    await Future.wait([
      _refreshPermission(),
      if (session != null && !session.saving) _load(session),
    ]);
  }

  static Future<void> _load(_ReminderSession session) {
    final pending = session.loading;
    if (pending != null) return pending;
    final next = _syncPreferences(session);
    session.loading = next;
    return next.whenComplete(() {
      if (session.loading == next) session.loading = null;
    });
  }

  static Future<void> _syncPreferences(
    _ReminderSession session, {
    ReminderOption? option,
    bool? value,
  }) async {
    final revision = ++session.revision;
    bool current() => _current() == session && session.revision == revision;
    try {
      final data = await _request(
        session,
        'notification-preferences',
        body: option == null ? null : {option.field: value},
      );
      if (!current()) return;
      final confirmed = NotificationPreferences.fromJson(data);
      if (option != null && confirmed[option] != value) {
        throw const FormatException('服务器未确认修改');
      }
      // 消息事件和恢复前台都会复核设置，无变更时避免重复刷盘和重建设置页。
      final changed = !mapEquals(
        session.preferences?.toJson(),
        confirmed.toJson(),
      );
      if (changed) session.preferences = confirmed;
      session.error = null;
      _publish();
      if (changed && debugNotificationRequest == null) {
        try {
          await NotificationStorage.save(session.userId, confirmed);
        } catch (_) {
          // 服务器已经确认，缓存故障不能回滚远端设置。
        }
      }
    } catch (error) {
      if (!current()) return;
      if (session.preferences == null && debugNotificationRequest == null) {
        try {
          session.preferences = await NotificationStorage.read(session.userId);
        } catch (_) {}
      }
      if (!current()) return;
      session.error = switch (error) {
        ApiException(status: 404 || 405) => '当前服务器暂不支持消息提醒设置',
        ApiException(status: 401) => '登录已失效，请重新登录',
        _ => option == null ? '消息提醒设置加载失败' : '未能确认修改，请刷新后重试',
      };
      _publish();
    }
  }

  static Future<void> setPreference(
    int sessionId,
    ReminderOption option,
    bool value,
  ) async {
    final session = _current();
    if (session == null ||
        session.id != sessionId ||
        session.saving ||
        session.preferences == null ||
        session.error != null) {
      return;
    }
    session.saving = true;
    // 保存前的 GET 即使还没返回，也不能让重试复用它。
    session.loading = null;
    _publish();
    try {
      await _syncPreferences(session, option: option, value: value);
    } finally {
      session.saving = false;
      if (session == _current()) _publish();
    }
  }

  static Future<bool> show(
    int sessionId,
    int conversationId, {
    bool foreground = false,
    bool Function()? canShowBackground,
  }) async {
    final session = _current();
    final debugShow = debugShowNotification;
    if (session == null ||
        session.id != sessionId ||
        (!_supported && !foreground && debugShow == null)) {
      return false;
    }
    final version = (_versions[conversationId] ?? 0) + 1;
    _versions[conversationId] = version;
    final epoch = _epoch;
    bool current() =>
        epoch == _epoch &&
        _versions[conversationId] == version &&
        session == _current();
    try {
      final data = await _unreadSnapshot(
        session,
        conversationId: conversationId,
      );
      if (!current()) return false;
      final count = data['unread_count'] as int;
      if (count <= 0 || data['muted'] == true || data['blocked'] == true) {
        await cancel(conversationId);
        return false;
      }
      // 旧接口无法区分消息请求时，不绕过请求提醒开关。
      final request = data['is_request'];
      if (request is! bool) return false;
      // 等待旧账号的 cancelAll 完成，在展示前复核权限和账号偏好。
      await _clearing;
      if (!current()) return false;
      await refreshReminderStatus();
      if (!current() ||
          session.saving ||
          !_canRemind ||
          !_directChannel ||
          session.preferences?.allowsDirect(request: request) != true) {
        return false;
      }
      // 前台只由 MainShell 弹一次浮条；后台才展示本机通知。
      if (foreground) return true;
      // 请求期间可能已恢复前台、进入该会话或由远程推送接管。
      if (canShowBackground?.call() == false) return false;
      if (debugShow != null) {
        debugShow();
        return true;
      }
      await _plugin.show(
        conversationId & 0x7fffffff,
        request ? '树通 · 消息请求' : '树通 · 新私信',
        request ? '你收到了新的消息请求，点击查看' : '你收到了$count条私信，点击查看',
        const NotificationDetails(
          android: AndroidNotificationDetails(
            _channelId,
            '私信通知',
            channelDescription: '新的私信提醒',
            importance: Importance.high,
            priority: Priority.high,
            visibility: NotificationVisibility.private,
          ),
          iOS: DarwinNotificationDetails(
            presentAlert: true,
            presentSound: true,
          ),
        ),
        payload: 'dm:$sessionId',
      );
      return current();
    } catch (_) {
      return false;
    }
  }

  static Future<Json> _unreadSnapshot(
    _ReminderSession session, {
    int? conversationId,
  }) async {
    if (conversationId == null) {
      if (debugSystemSnapshot != null) return debugSystemSnapshot!(session.id);
    } else if (debugNotificationRequest != null) {
      return _request(session, 'conversations/$conversationId/unread');
    }
    final api = await DmService.openLocal();
    try {
      if (api == null || api.sessionId != session.id || session != _current()) {
        throw const ApiException.signedOut();
      }
      // 单会话复用同步层的 after_seq，避免本机已清空的未读再次触发通知。
      if (conversationId != null) return await api.unread(conversationId);
      return await api.notificationSnapshot();
    } finally {
      api?.close();
    }
  }

  static Future<String?> systemReminder(
    int sessionId, {
    bool baseline = false,
  }) {
    final session = _current();
    if (session == null || session.id != sessionId) return Future.value();
    return session.systemQueue = session.systemQueue.then((_) async {
      if (session != _current() || baseline && session.cursor.initialized) {
        return null;
      }
      try {
        final data = await _unreadSnapshot(session);
        if (session != _current()) return null;
        final fresh = session.cursor.advance(data);
        if (fresh.isEmpty) return null;
        await refreshReminderStatus();
        if (session != _current() || session.saving || !_canRemind) {
          return null;
        }
        final allowed = fresh.where(session.preferences!.allowsSystem);
        return switch (allowed.firstOrNull) {
          'reply' => '收到一条帖子回复',
          'announcement' => '收到一条新公告',
          'moderation' => '收到一条新通知',
          'security' => '收到一条账号安全提醒',
          _ => null,
        };
      } catch (_) {
        return null;
      }
    });
  }

  // 直读账号的会话列表，包含本机从消息首页隐藏的会话。只返回本人拉黑的编号。
  static Future<List<({int conversationId, int userId})>> blockedUsers(
    int sessionId,
  ) async {
    final session = _current();
    if (session == null || session.id != sessionId) {
      throw const ApiException.signedOut();
    }
    final data = await _request(session, 'conversations');
    if (data['user_id'] != session.userId) throw const ApiException.signedOut();
    return [
      for (final row in (data['items'] as List).cast<Json>())
        if (row['blocked'] == true)
          (
            conversationId: row['id'] as int,
            userId: row['peer_user_id'] as int,
          ),
    ];
  }

  static Future<bool> unblock(int sessionId, int conversationId) async {
    final session = _current();
    if (session == null || session.id != sessionId) return false;
    DmService? api;
    try {
      final Json data;
      if (debugNotificationRequest != null) {
        data = await _request(
          session,
          'conversations/$conversationId/preferences',
          body: {'blocked': false},
        );
      } else {
        api = await DmService.openLocal();
        if (api == null ||
            api.sessionId != sessionId ||
            session != _current()) {
          return false;
        }
        data = await api.preferences(conversationId, 'blocked', false);
      }
      return session == _current() &&
          data['id'] == conversationId &&
          data['blocked'] == false;
    } catch (_) {
      return false;
    } finally {
      api?.close();
    }
  }

  static Future<void> cancel(int conversationId) async {
    _versions[conversationId] = (_versions[conversationId] ?? 0) + 1;
    if (!_supported) return;
    final epoch = _epoch;
    try {
      await initialize();
      if (epoch != _epoch) return;
      await _plugin.cancel(conversationId & 0x7fffffff);
    } catch (_) {}
  }

  static Future<void> clear() {
    _epoch++;
    _versions.clear();
    return _clearing = _clearing.then((_) async {
      try {
        if (debugCancelAll != null) {
          await debugCancelAll!();
        } else if (_supported) {
          await initialize();
          await _plugin.cancelAll();
        }
      } catch (_) {}
    });
  }
}
