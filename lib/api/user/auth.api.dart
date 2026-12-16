import '../../models/account/device_fingerprint.model.dart';
import '../../models/account/session.model.dart';
import '../core/api_client.dart';

typedef RecoveryProfile = ({
  int id,
  String name,
  String? avatar,
  DateTime created,
});
typedef RecoveryCandidate = ({
  String ref,
  String label,
  RecoveryProfile? profile,
});
typedef RecoveryOptions = ({
  bool preview,
  bool direct,
  List<RecoveryCandidate> candidates,
});

abstract final class AuthApi {
  static Future<RecoveryOptions> recoverable(String flowId) async {
    final data = await ApiClient.post('/user/v1/auth/recoverable', {
      'flow_id': flowId,
    });
    return (
      preview: data['preview_only'] as bool,
      direct: data['direct_bind'] == true,
      candidates: (data['candidates'] as List)
          .map(
            (row) => (
              ref: row['ref'] as String,
              label: row['label'] as String,
              profile: row['profile'] == null
                  ? null
                  : _profile(row['profile'] as Map<String, dynamic>),
            ),
          )
          .toList(),
    );
  }

  static Future<RecoveryProfile> recoveryProfile(
    String flowId,
    String candidate,
    String code,
  ) async {
    final data = await ApiClient.post('/user/v1/auth/recovery-profile', {
      'flow_id': flowId,
      'candidate': candidate,
      'recovery_code': code,
    });
    return _profile(data);
  }

  static RecoveryProfile _profile(Map<String, dynamic> data) {
    return (
      id: data['user_id'] as int,
      name: (data['user_display_id'] as String?) ?? '未设置昵称',
      avatar: data['avatar_url'] as String?,
      created: DateTime.parse(data['created_at'] as String).toLocal(),
    );
  }

  static Future<Session> bind(
    String flowId,
    String candidate,
    String? code,
  ) async => Session.fromJson(
    await ApiClient.post('/user/v1/auth/bind', {
      'flow_id': flowId,
      'candidate': candidate,
      if (code != null) 'recovery_code': code,
    }),
  );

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
