import '../core/api_client.dart';

abstract final class DmApi {
  static Future<Json> request(int sessionId, String path, {Json? body}) {
    final route = '/messages/dm/$path';
    return body == null
        ? ApiClient.get(route, signed: true, sessionId: sessionId)
        : ApiClient.post(route, body, signed: true, sessionId: sessionId);
  }
}
