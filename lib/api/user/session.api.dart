import '../../models/account/device_fingerprint.model.dart';
import '../../models/account/session.model.dart';
import '../core/api_client.dart';

abstract final class SessionApi {
  static Future<Session> refresh(
    String refreshToken,
    DeviceFingerprint fingerprint,
  ) async => Session.fromJson(
    await ApiClient.post('/user/v1/session/refresh', {
      'refresh_token': refreshToken,
      'device_finger_print': fingerprint.toJson(),
    }),
    refreshToken: refreshToken,
  );
  static Future<int> validate() async =>
      (await ApiClient.get(
            '/user/v1/session/validate',
            signed: true,
          ))['user_id']
          as int;
  static Future<void> logout(int id) async {
    await ApiClient.post(
      '/user/v1/session/logout',
      {},
      signed: true,
      sessionId: id,
    );
  }
}
