import '../core/api_client.dart';
import '../core/api_exception.dart';

typedef SmsSendResult = ({bool sent, int cooldownSeconds});

abstract final class PhoneApi {
  static Future<SmsSendResult> sendSms({
    required String flowId,
    required String phone,
  }) async {
    final r = await ApiClient.post('/user/v1/phone/sms/send', {
      'flow_id': flowId,
      'phone': phone,
    });
    return (
      sent: r['sent'] as bool,
      cooldownSeconds: r['cooldown_seconds'] as int,
    );
  }

  static Future<bool> verifySms({
    required String flowId,
    required String code,
  }) async {
    final r = await ApiClient.post('/user/v1/phone/sms/verify', {
      'flow_id': flowId,
      'code': code,
    });
    if (r['status'] != 'verified') throw const ApiException('验证码校验失败');
    return r['registered'] as bool;
  }

  static Future<String> startChange(String captcha) async =>
      (await ApiClient.post('/user/v1/phone/change/start', {
            'captcha_verify_param': captcha,
          }, signed: true))['flow_id']
          as String;

  /// Returns the next flow for the new number, or null once all sessions are revoked.
  static Future<String?> completeChange(String flowId) async {
    final r = await ApiClient.post('/user/v1/phone/change/complete', {
      'flow_id': flowId,
    }, signed: true);
    return switch (r['status']) {
      'phone_changed' => null,
      'new_phone_required' => r['flow_id'] as String,
      _ => throw const ApiException('换绑状态异常'),
    };
  }
}
