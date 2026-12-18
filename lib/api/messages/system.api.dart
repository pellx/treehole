import '../core/api_client.dart';

abstract final class SystemApi {
  static Future<Json> request(int sessionId, String path, {Json? body}) {
    final route = '/messages/v1/system/$path';
    return body == null
        ? ApiClient.get(route, signed: true, sessionId: sessionId)
        : ApiClient.post(route, body, signed: true, sessionId: sessionId);
  }
}
