import '../../api/user/auth.api.dart';
import '../../api/user/phone.api.dart';
import '../../models/account/session.model.dart';
import '../../models/account/sms_send_result.model.dart';
import '../../storage/credential.storage.dart';
import 'device_fingerprint.service.dart';
import 'session.service.dart';

enum PhoneStep { captcha, phone, code, name, done }

class PhoneAuthService {
  // 与 AuthRegisterDto 的 MaxLength(100) 一致，按 Unicode 码点计数。
  static String? nicknameError(String value) {
    if (value.isEmpty) return null;
    final name = value.trim();
    if (name.isEmpty) return '昵称不能全是空格';
    if (name.runes.length > 100) return '昵称不能超过 100 个字符';
    return null;
  }

  final bool change;
  final Future<void> Function(Session) _activate;
  PhoneAuthService({
    this.change = false,
    Future<void> Function(Session)? activate,
  }) : _activate = activate ?? SessionService.instance.activate;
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

  Future<RecoveryOptions> findAccounts() {
    if (step != PhoneStep.name || !_verified || _registered || change) {
      throw StateError('请先验证新手机号');
    }
    return AuthApi.recoverable(_id);
  }

  Future<RecoveryProfile> recoveryProfile(String candidate, String code) {
    if (step != PhoneStep.name || !_verified || _registered || change) {
      throw StateError('请先验证新手机号');
    }
    return AuthApi.recoveryProfile(_id, candidate, code);
  }

  Future<void> recover(String candidate, String? code) async {
    if (step != PhoneStep.name || !_verified || _registered || change) {
      throw StateError('请先验证新手机号');
    }
    final session = await AuthApi.bind(_id, candidate, code);
    await _activate(session);
    step = PhoneStep.done;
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
      await _activate(session);
    }
    step = PhoneStep.done;
  }
}
