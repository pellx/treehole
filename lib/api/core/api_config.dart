abstract final class ApiConfig {
  static const origin = String.fromEnvironment(
    'API_ORIGIN',
    defaultValue: 'https://tree.leisure.xin',
  );
  static const prefix = '/node';
  static const base = '$origin$prefix';
  static const originals = String.fromEnvironment(
    'MEDIA_BASE',
    defaultValue: 'https://www.leisure.xin:33433/upload',
  );
  static const timeout = Duration(seconds: 30);
}
