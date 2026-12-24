class VersionInfo {
  /// 当前 app 版本号，与 pubspec.yaml 保持一致
  static const String currentVersion = '1.2.0';

  final String id;
  final String versionNumber;
  final String platform;
  final String title;
  final String log;
  final String description;
  final String downloadUrl;
  final String releaseDate;

  const VersionInfo({
    required this.id,
    required this.versionNumber,
    required this.platform,
    required this.title,
    required this.log,
    required this.description,
    required this.downloadUrl,
    required this.releaseDate,
  });

  factory VersionInfo.fromJson(Map<String, dynamic> json) {
    return VersionInfo(
      id: _readId(json['id']),
      versionNumber:
          (json['versionNumber'] ?? json['version_number'] ?? json['version'] ?? '')
              as String,
      platform: (json['platform'] ?? '') as String,
      title: (json['title'] ?? '') as String,
      log: (json['log'] ?? '') as String,
      description: (json['description'] ?? '') as String,
      downloadUrl:
          (json['downloadUrl'] ?? json['download_url'] ?? '') as String,
      releaseDate:
          (json['releaseDate'] ?? json['release_date'] ?? '') as String,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'version_number': versionNumber,
    'platform': platform,
    'title': title,
    'log': log,
    'description': description,
    'download_url': downloadUrl,
    'release_date': releaseDate,
  };

  static String _readId(Object? value) {
    if (value is String && value.isNotEmpty) return value;
    if (value is int) return value.toString();
    return value?.toString() ?? '';
  }
}
