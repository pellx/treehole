import 'package:flutter_test/flutter_test.dart';
import 'package:treehole/models/account/user_profile.model.dart';

void main() {
  test('只接受四位末号，兼容旧接口，拒绝展示完整号码和异常字段', () {
    expect(UserProfileResult.fromJson({}).phoneLast4, isNull);
    for (final value in [null, '12345678901', '0abc', 1234, '123']) {
      expect(
        UserProfileResult.fromJson({'phone_last4': value}).phoneLast4,
        isNull,
      );
    }
    expect(
      UserProfileResult.fromJson({'phone_last4': '0012'}).phoneLast4,
      '0012',
    );
  });
}
