import '../../models/account/device_fingerprint.model.dart';
import '../../models/account/session.model.dart';
import '../core/api_client.dart';

abstract final class AuthApi {
  static Future<String> start({
    required String captcha,
    required String installationId,
    required DeviceFingerprint fingerprint,
  }) async {
    final data = await ApiClient.post('/user/v1/auth/start', {
      'captcha_verify_param': captcha,
      'installation_id': installationId,
      'device_finger_print': fingerprint.toJson(),
    });
    return data['flow_id'] as String;
  }

  static Future<Session> login(String flowId) async => Session.fromJson(
    await ApiClient.post('/user/v1/auth/login', {'flow_id': flowId}),
  );
  static Future<Session> register(String flowId, String name) async =>
      Session.fromJson(
        await ApiClient.post('/user/v1/auth/register', {
          'flow_id': flowId,
          'user_display_id': name,
        }),
      );
}
