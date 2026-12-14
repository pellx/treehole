import '../../api/user/auth.api.dart';
import '../../api/user/phone.api.dart';
import '../../models/account/sms_send_result.model.dart';
import '../../storage/credential.storage.dart';
import 'device_fingerprint.service.dart';
import 'session.service.dart';

enum PhoneStep { captcha, phone, code, name, done }

class PhoneAuthService {
  final bool change;
  PhoneAuthService({this.change = false});
  PhoneStep step = PhoneStep.captcha;
  late String _id;
  bool newNumber = false;
  bool _verified = false;
  bool _registered = false;

  Future<String> start(String captcha) async {
    _id = change
        ? await PhoneApi.startChange(captcha)
        : await AuthApi.start(
            captcha: captcha,
            installationId: CredentialStorage.installationId,
            fingerprint: await DeviceFingerprintService.collect(),
          );
    step = PhoneStep.phone;
    return _id;
  }

  Future<SmsSendResult> send(String number) async {
    final result = await PhoneApi.sendSms(flowId: _id, phone: number);
    if (result.sent) step = PhoneStep.code;
    return result;
  }

  bool get canResend => !_verified;
  Future<void> submit(String code, String name) async {
    // A failed login or name conflict may be retried on the same verified flow.
    if (!_verified) {
      _registered = await PhoneApi.verifySms(flowId: _id, code: code);
      _verified = true;
    }
    if (change) {
      final next = await PhoneApi.completeChange(_id);
      if (next != null) {
        newNumber = true;
        _id = next;
        _verified = false;
        step = PhoneStep.phone;
        return;
      }
      await SessionService.instance.forgetCurrent();
    } else {
      if (!_registered && name.isEmpty) {
        step = PhoneStep.name;
        return;
      }
      final session = _registered
          ? await AuthApi.login(_id)
          : await AuthApi.register(_id, name);
      await SessionService.instance.activate(session);
    }
    step = PhoneStep.done;
  }
}
