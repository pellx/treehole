import '../../utils/server_time.dart';

class UserProfileResult {
  final String? phoneLast4;
  final String userDisplayId;
  final String? avatarUrl;
  final DateTime? displayIdChangedAt;

  const UserProfileResult({
    this.phoneLast4,
    required this.userDisplayId,
    this.avatarUrl,
    this.displayIdChangedAt,
  });

  factory UserProfileResult.fromJson(Map<String, dynamic> json) {
    final suffix = json['phone_last4'];
    return UserProfileResult(
      phoneLast4: suffix is String && RegExp(r'^[0-9]{4}$').hasMatch(suffix)
          ? suffix
          : null,
      avatarUrl: json['avatar_url'] as String?,
      userDisplayId: json['user_display_id'] as String? ?? '',
      displayIdChangedAt: ServerTime.parse(json['display_id_changed_at']),
    );
  }
}

/// POST /user/v1/profile/rename 成功返回
class RenameResult {
  final String userDisplayId;
  final DateTime? displayIdChangedAt;

  const RenameResult({required this.userDisplayId, this.displayIdChangedAt});
}
