import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:treehole/services/account/device_credential_store.dart';
import 'package:treehole/models/session.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});
    await DeviceCredentialStore.init();
  });
  final s = Session(1, 7, 'first', '7.refresh', DateTime.utc(2030));
  test('installation id and full session survive restart', () async {
    final installation = DeviceCredentialStore.installationId;
    await DeviceCredentialStore.select(s);
    await DeviceCredentialStore.init();
    expect(DeviceCredentialStore.installationId, installation);
    expect(DeviceCredentialStore.current!.toJson(), s.toJson());
  });
  test(
    'logout clears only the active account and never auto-selects another',
    () async {
      await DeviceCredentialStore.select(s);
      await DeviceCredentialStore.select(
        Session(2, 8, 'other', '8.refresh', DateTime.utc(2030)),
      );
      await DeviceCredentialStore.select(null, remove: 2);
      await DeviceCredentialStore.init();
      expect(DeviceCredentialStore.current, isNull);
      expect(DeviceCredentialStore.saved(1)!.id, 7);
      expect(DeviceCredentialStore.saved(2), isNull);
    },
  );
  test('a pending refresh write cannot restore a logged out account', () async {
    await Future.wait([
      DeviceCredentialStore.select(s),
      DeviceCredentialStore.select(null, remove: 1),
    ]);
    await DeviceCredentialStore.init();
    expect(DeviceCredentialStore.current, isNull);
    expect(DeviceCredentialStore.saved(1), isNull);
  });
}
