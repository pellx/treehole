import '../messages/push.service.dart';
import 'dart:async';

import '../../api/core/api_client.dart';
import '../../api/core/api_exception.dart';
import '../../api/core/auth_interceptor.dart';
import '../../api/user/session.api.dart';
import '../../models/account/session.model.dart';
import '../../storage/account.storage.dart';
import '../../storage/avatar.storage.dart';
import '../../storage/credential.storage.dart';
import '../realtime.service.dart';
import 'account_display.dart';
import 'device_fingerprint.service.dart';

class SessionService {
  static final instance = SessionService._();
  SessionService._();
  Session? get current => CredentialStorage.current;
  final _socket = RealtimeService.instance;
  final _refreshes = <int, Future<Session>>{};
  Timer? _timer;
  int? _validated;
  Future<void> init() async {
    await CredentialStorage.init();
    if (current == null) await AccountStorage.saveDisplayName('');
    await AccountStorage.setRegistered(current != null);
    ApiClient.auth = AuthInterceptor(
      () async {
        final s = current;
        if (s == null) return null;
        final active = _expiresSoon(s) ? await _renew(s) : s;
        return (id: active.id, secret: active.secret);
      },
      (access) async {
        final s = current;
        if (s == null || s.id != access.id) {
          throw const ApiException.signedOut();
        }
        final active = s.secret == access.secret ? await _renew(s) : s;
        return (id: active.id, secret: active.secret);
      },
    );
    void revoked() {
      final s = current;
      if (s != null) unawaited(_clear(s.id));
    }

    _socket.bindHandlers(
      bindingUnbound: (_) => revoked(),
      sessionInvalidated: revoked,
    );
  }

  void invalidate() => _validated = null;
  bool _expiresSoon(Session s) =>
      s.expiresAt.difference(DateTime.now()).inSeconds < 60;
  void _connect(Session s) {
    if (current != s) return;
    _socket.connect(sessionId: s.id, sessionSecret: s.secret);
    _timer?.cancel();
    _timer = Timer(
      s.expiresAt.difference(DateTime.now()) - const Duration(seconds: 45),
      () => unawaited(ensureSession()),
    );
  }

  Future<Session> _exchange(Session s) async {
    final updated = await SessionApi.refresh(
      s.refreshToken,
      await DeviceFingerprintService.collect(),
    );
    if (updated.id != s.id || updated.userId != s.userId) {
      throw const ApiException.signedOut();
    }
    return updated;
  }

  Future<Session> _renew(Session s) => _refreshes.putIfAbsent(s.id, () async {
    try {
      final updated = await _exchange(s);
      if (current != s) throw const ApiException.signedOut();
      await CredentialStorage.select(updated);
      if (current != updated) throw const ApiException.signedOut();
      _validated = s.id;
      _connect(updated);
      return updated;
    } on ApiException catch (e) {
      if (e.status == 401 && current == s) await _clear(s.id);
      rethrow;
    } finally {
      _refreshes.remove(s.id);
    }
  });
  Future<bool> ensureSession() async {
    final s = current;
    if (s == null) return false;
    try {
      if (_expiresSoon(s)) {
        await _renew(s);
      } else if (_validated != s.id &&
          await SessionApi.validate() != s.userId) {
        await _clear(s.id);
        return false;
      }
      if (current?.id != s.id) return false;
      _validated = s.id;
      _connect(current!);
      return true;
    } catch (_) {
      if (current == s && _expiresSoon(s)) {
        _timer?.cancel();
        _timer = Timer(
          const Duration(seconds: 30),
          () => unawaited(ensureSession()),
        );
      }
      return false;
    }
  }

  Future<void> activate(Session s) async {
    final old = current?.id;
    if (old != null && old != s.id) await PushService.unbind(old);
    _socket.disconnect();
    _timer?.cancel();
    await CredentialStorage.select(s);
    _validated = s.id;
    await AccountStorage.saveDisplayName('');
    await AccountStorage.setRegistered(true);
    try {
      await AvatarStorage.clear();
    } catch (_) {
      /* A missing cache must not block a session change. */
    }
    _connect(s);
    notifyAccountDisplayChanged();
  }

  Future<void> switchAccount(int userId) async {
    final s = CredentialStorage.saved(userId);
    final previous = current?.id;
    if (s == null) throw const ApiException.signedOut();
    final next = await _exchange(s);
    if (current?.id != previous) throw const ApiException.signedOut();
    await activate(next);
  }

  Future<void> _clear(int id) async {
    final s = current;
    if (s == null || s.id != id) return;
    _timer?.cancel();
    invalidate();
    _socket.disconnect();
    await CredentialStorage.select(null, remove: s.userId);
    await AccountStorage.setRegistered(false);
    await AccountStorage.saveDisplayName('');
    try {
      await AvatarStorage.clear();
    } catch (_) {
      /* A missing cache must not block a session change. */
    }
    notifyAccountDisplayChanged();
  }

  Future<void> logout() async {
    final id = current?.id;
    if (id == null) return;
    try {
      await PushService.unbind(id);
      await SessionApi.logout(id);
    } on ApiException {
      /* Always sign out locally. */
    } finally {
      await _clear(id);
    }
  }

  Future<void> forgetCurrent() async {
    final id = current?.id;
    if (id != null) {
      await PushService.unbind(id);
      await _clear(id);
    }
  }
}
