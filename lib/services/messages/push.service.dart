import 'dart:async';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import '../../api/core/api_client.dart';
import '../../storage/credential.storage.dart';
import 'dm_notification.service.dart';

abstract final class PushService {
  static const enabled = bool.fromEnvironment('PUSH_FCM');
  static bool ready = false;
  static Future<void>? _starting;
  static String? _bound;

  static Future<void> start() async {
    if (!enabled) return;
    try {
      await (_starting ??= _initialize());
      // 当前原生项目使用默认的 token 模式，未启用 FID 注册。
      // ignore: deprecated_member_use
      final token = await FirebaseMessaging.instance.getToken();
      if (token != null) await _register(token);
    } catch (_) {
      if (!ready) _starting = null;
    }
  }

  static Future<void> _initialize() async {
    if (Firebase.apps.isEmpty) {
      const apiKey = String.fromEnvironment('FIREBASE_API_KEY');
      await Firebase.initializeApp(
        options: apiKey.isEmpty
            ? null
            : const FirebaseOptions(
                apiKey: apiKey,
                appId: String.fromEnvironment('FIREBASE_APP_ID'),
                messagingSenderId: String.fromEnvironment('FIREBASE_SENDER_ID'),
                projectId: String.fromEnvironment('FIREBASE_PROJECT_ID'),
              ),
      );
    }
    final initial = await FirebaseMessaging.instance.getInitialMessage();
    FirebaseMessaging.onMessageOpenedApp.listen(_open);
    // ignore: deprecated_member_use
    FirebaseMessaging.instance.onTokenRefresh.listen(
      _register,
      onError: (_) {},
    );
    ready = true;
    if (initial != null) _open(initial);
  }

  static void _open(RemoteMessage message) {
    final user = CredentialStorage.current?.userId;
    if (user == null || message.data['user_id'] != user.toString()) return;
    DmNotificationService.onOpenMessages?.call();
  }

  static Future<void> _register(String token) async {
    final id = CredentialStorage.current?.id;
    if (id == null || _bound == '$id/$token') return;
    try {
      await ApiClient.post(
        '/push/v1/register',
        {'token': token},
        signed: true,
        sessionId: id,
      );
      if (CredentialStorage.current?.id == id) {
        _bound = '$id/$token';
      } else {
        await start();
      }
    } catch (_) {}
  }

  static Future<void> unbind(int id) async {
    if (!enabled) return;
    _bound = null;
    try {
      await ApiClient.post(
        '/push/v1/unbind',
        {},
        signed: true,
        sessionId: id,
      ).timeout(const Duration(seconds: 3));
    } catch (_) {}
  }
}
