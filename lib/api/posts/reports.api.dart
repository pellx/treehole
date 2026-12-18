import '../../storage/credential.storage.dart';
import '../core/api_client.dart';

abstract final class ReportsApi {
  static Future<Json> visibility(List<int> posts, List<int> comments) =>
      ApiClient.post(
        '/posts/visibility',
        {'post_ids': posts, 'comment_ids': comments},
        signed: CredentialStorage.current != null,
        sessionId: CredentialStorage.current?.id,
      );
  static Future<Json> report(
    String type,
    int id,
    String reason,
    int sessionId,
  ) => ApiClient.post(
    '/posts/reports',
    {'target_type': type, 'target_id': id, 'reason': reason},
    signed: true,
    sessionId: sessionId,
  );
}
