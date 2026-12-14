import '../../models/post/comment.model.dart';
import '../../models/post/post.model.dart';
import '../../models/post/post_draft.model.dart';
import '../core/api_client.dart';

abstract final class PostsApi {
  static Future<Json> list(Map<String, String> filters) =>
      ApiClient.get('/posts/idListv2', query: filters);
  static Future<Json> post(int id) => ApiClient.get('/posts/v2/$id');
  static Future<Json> comment(int id) => ApiClient.get('/posts/comment/$id');
  static Future<Post> createPost(PostDraft draft) async => Post.fromJson(
    await ApiClient.post('/posts/v2', draft.toJson(), publish: true),
  );
  static Future<Comment> createComment({
    required int postId,
    required String content,
    bool isAnonymous = false,
  }) async => Comment.fromJson(
    await ApiClient.post('/posts/v2/comment', {
      'postId': postId,
      'content': content,
      'is_anonymous': isAnonymous,
    }, publish: true),
  );
}
