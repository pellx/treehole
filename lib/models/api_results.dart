import '../services/timezone_service.dart';

class UserProfileResult {
  final String userDisplayId;
  final String? avatarUrl;
  final DateTime? displayIdChangedAt;

  const UserProfileResult({
    required this.userDisplayId,
    this.avatarUrl,
    this.displayIdChangedAt,
  });

  factory UserProfileResult.fromJson(Map<String, dynamic> json) {
    return UserProfileResult(
      avatarUrl: json['avatar_url'] as String?,
      userDisplayId: json['user_display_id'] as String? ?? '',
      displayIdChangedAt: TimezoneService.parseServerDateTime(
        json['display_id_changed_at'],
      ),
    );
  }
}

/// POST /user/v1/profile/rename 成功返回
class RenameResult {
  final String userDisplayId;
  final DateTime? displayIdChangedAt;

  const RenameResult({required this.userDisplayId, this.displayIdChangedAt});
}
