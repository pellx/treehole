import 'api_exception.dart';

typedef Access = ({int id, String secret});

/// Re-read the session after a rejection. Concurrent requests share one refresh.
/// Retrying is limited to explicit SessionGuard failures before business logic.
class AuthInterceptor {
  final Future<Access?> Function() current;
  final Future<Access> Function(Access) renew;
  final _pending = <Access, Future<Access>>{};
  AuthInterceptor(this.current, this.renew);

  Future<T> run<T>(Future<T> Function(Access) send, {int? expectedId}) async {
    final access = await current();
    if (access == null || (expectedId != null && access.id != expectedId)) {
      throw const ApiException.signedOut();
    }
    try {
      return await send(access);
    } on ApiException catch (e) {
      if (e.status != 401 || e.code != 'SESSION_INVALID') rethrow;
      final latest = await current();
      if (latest == null || latest.id != access.id) {
        throw const ApiException.signedOut();
      }
      final next = latest != access
          ? latest
          : await _pending.putIfAbsent(
              access,
              () => renew(access).whenComplete(() {
                _pending.remove(access);
              }),
            );
      if (next.id != access.id || await current() != next) {
        throw const ApiException.signedOut();
      }
      return send(next);
    }
  }
}
