import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:treehole/models/account/session.model.dart';
import 'package:treehole/storage/credential.storage.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});
    await CredentialStorage.init();
  });
  final s = Session(1, 7, 'first', '7.refresh', DateTime.utc(2030));
  test('installation id and full session survive restart', () async {
    final installation = CredentialStorage.installationId;
    await CredentialStorage.select(s);
    await CredentialStorage.init();
    expect(CredentialStorage.installationId, installation);
    expect(CredentialStorage.current!.toJson(), s.toJson());
  });
  test(
    'logout clears only the active account and never auto-selects another',
    () async {
      await CredentialStorage.select(s);
      await CredentialStorage.select(
        Session(2, 8, 'other', '8.refresh', DateTime.utc(2030)),
      );
      await CredentialStorage.select(null, remove: 2);
      await CredentialStorage.init();
      expect(CredentialStorage.current, isNull);
      expect(CredentialStorage.saved(1)!.id, 7);
      expect(CredentialStorage.saved(2), isNull);
    },
  );
  test('a pending refresh write cannot restore a logged out account', () async {
    await Future.wait([
      CredentialStorage.select(s),
      CredentialStorage.select(null, remove: 1),
    ]);
    await CredentialStorage.init();
    expect(CredentialStorage.current, isNull);
    expect(CredentialStorage.saved(1), isNull);
  });
}
