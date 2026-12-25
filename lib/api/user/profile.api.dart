import 'dart:io';

import 'package:uuid/uuid.dart';

import '../../models/account/user_profile.model.dart';
import '../core/api_client.dart';
import '../core/api_exception.dart';

abstract final class ProfileApi {
  static Future<UserProfileResult> show() async => UserProfileResult.fromJson(
    await ApiClient.get('/user/v1/profile/show', signed: true),
  );
  static Future<RenameResult> rename(String name) async {
    final data = await ApiClient.post('/user/v1/profile/rename', {
      'new_name': name,
    }, publish: true);
    return RenameResult(
      userDisplayId: data['user_display_id'] as String,
      displayIdChangedAt: DateTime.tryParse(
        data['display_id_changed_at']?.toString() ?? '',
      ),
    );
  }

  static Future<String> uploadAvatar(File file) async {
    if (await file.length() > 5 * 1024 * 1024) {
      throw const ApiException('头像不能超过 5MB');
    }
    // 每次头像审核都必须是新的尝试。同一文件被误判后允许用户重新提交，
    // 不能复用按文件内容生成的发布幂等键。
    final data = await ApiClient.upload(
      '/user/v1/profile/avatar',
      file,
      publishKey: 'avatar:${const Uuid().v4()}',
    );
    final url = data['avatar_url'];
    if (url is! String || url.isEmpty) throw const ApiException('响应缺少头像地址');
    return url;
  }
}
