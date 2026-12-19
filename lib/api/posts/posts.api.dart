import '../../storage/credential.storage.dart';
import '../../models/post/comment.model.dart';
import '../../models/post/post.model.dart';
import '../../models/post/post_draft.model.dart';
import '../core/api_client.dart';

abstract final class PostsApi {
  static Future<Json> _read(String path, {Json? query}) async {
    final session = await CredentialStorage.getSessionId();
    return ApiClient.get(
      path,
      query: query,
      signed: session != null,
      sessionId: session,
    );
  }

  static Future<Json> list(Map<String, String> filters) =>
      _read('/posts/idListv2', query: filters);
  static Future<Json> post(int id) => _read('/posts/v2/$id');
  static Future<Json> comment(int id) => _read('/posts/comment/$id');
  static Future<Post> createPost(PostDraft draft) async => Post.fromJson(
    await ApiClient.post('/posts/v2', draft.toJson(), publish: true),
  );
  static Future<Comment> createComment({
    required int postId,
    required String content,
    bool isAnonymous = false,
    int? sessionId,
  }) async => Comment.fromJson(
    await ApiClient.post(
      '/posts/v2/comment',
      {'postId': postId, 'content': content, 'is_anonymous': isAnonymous},
      publish: true,
      sessionId: sessionId,
    ),
  );
}
