import 'dart:io';

import 'package:app_settings/app_settings.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../../storage/credential.storage.dart';
import '../../storage/notification.storage.dart';
import 'dm.service.dart';

class DmNotificationService {
  static final _plugin = FlutterLocalNotificationsPlugin();
  static Future<void>? _initializing;
  static final _versions = <int, int>{};
  static int _epoch = 0;
  static Future<void> _clearing = Future.value();
  static VoidCallback? onOpenMessages;
  @visibleForTesting
  static Future<void> Function()? debugCancelAll;
  @visibleForTesting
  static Future<bool?> Function()? debugPermissionStatus;
  @visibleForTesting
  static Future<void> Function()? debugOpenSettings;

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

  static Future<void> openSystemNotificationSettings() async {
    if (debugOpenSettings != null) return debugOpenSettings!();
    if (!_supported) return;
    await AppSettings.openAppSettings(type: AppSettingsType.notification);
  }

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
    if (Platform.isAndroid) {
      return _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >()
          ?.requestNotificationsPermission();
    }
    return _plugin
        .resolvePlatformSpecificImplementation<
          IOSFlutterLocalNotificationsPlugin
        >()
        ?.requestPermissions(alert: true, sound: true, badge: true);
  }

  static Future<bool> show(int sessionId, int conversationId) async {
    if (!_supported || CredentialStorage.current?.id != sessionId) return false;
    final version = (_versions[conversationId] ?? 0) + 1;
    _versions[conversationId] = version;
    final epoch = _epoch;
    DmService? api;
    try {
      await initialize();
      if (epoch != _epoch || CredentialStorage.current?.id != sessionId) {
        return false;
      }
      api = await DmService.open();
      if (api.sessionId != sessionId) return false;
      final data = await api.unread(conversationId);
      // 等待旧账号的 cancelAll 完成后再展示新通知。
      await _clearing;
      if (epoch != _epoch ||
          _versions[conversationId] != version ||
          CredentialStorage.current?.id != sessionId) {
        return false;
      }
      final count = data['unread_count'] as int;
      if (count <= 0 || data['muted'] == true || data['blocked'] == true) {
        await cancel(conversationId);
        return false;
      }
      await _plugin.show(
        conversationId & 0x7fffffff,
        '树通 · 新私信',
        '你收到了$count条私信，点击查看',
        const NotificationDetails(
          android: AndroidNotificationDetails(
            'private_messages',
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
      return true;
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
