abstract final class ApiConfig {
  static const origin = String.fromEnvironment(
    'API_ORIGIN',
    defaultValue: 'https://tree.leisure.xin',
  );
  static const prefix = '/node';
  static const base = '$origin$prefix';
  /// Public post-image directory. The server may keep a different physical
  /// storage directory behind this URL.
  static const mediaUploadBase = String.fromEnvironment(
    'MEDIA_BASE',
    defaultValue: 'https://tree.leisure.xin/resources/media/upload',
  );
  /// Android release root. A version directory and the standard APK filename
  /// are appended by the version detail page when the API omits download_url.
  static const apkReleaseBase = String.fromEnvironment(
    'APK_RELEASE_BASE',
    defaultValue: 'https://tree.leisure.xin/resources/releases/android',
  );
  static const timeout = Duration(seconds: 30);
}
