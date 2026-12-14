part of 'dm_api.dart';

extension SystemApi on DmApi {
  Future<Json> summary() => systemRequest('summary');
  Future<Json?> cachedSummary() => cached('system', 'summary');
  Future<Json?> cachedInbox(String category) =>
      cached('system', '?category=$category');
  Future<Json> inbox(String category, [int? before]) => systemRequest(
    '?category=$category${before == null ? '' : '&before_id=$before'}',
  );
  Future<Json> readNotification(int id) => systemRequest('$id/read', body: {});
}
