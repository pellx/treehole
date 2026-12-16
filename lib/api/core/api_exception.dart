import 'package:dio/dio.dart';

class ApiException implements Exception {
  final String message;
  final String? code;
  final int? status;
  final Map<String, dynamic> details;
  const ApiException(
    this.message, {
    this.code,
    this.status,
    this.details = const {},
  });
  const ApiException.signedOut()
    : this('登录已失效，请重新登录', code: 'SESSION_INVALID', status: 401);
  DateTime? get nextRenameAt =>
      DateTime.tryParse(details['next_rename_at']?.toString() ?? '');
  bool get isNetwork => code == 'NETWORK' || code == 'TIMEOUT';
  factory ApiException.fromDio(DioException e) {
    final status = e.response?.statusCode;
    if (status == null) {
      final timeout = const {
        DioExceptionType.sendTimeout,
        DioExceptionType.connectionTimeout,
        DioExceptionType.receiveTimeout,
      }.contains(e.type);
      if (e.error is FormatException) {
        return const ApiException('响应格式错误', code: 'INVALID_RESPONSE');
      }
      return timeout
          ? const ApiException('服务器响应超时，请重试', code: 'TIMEOUT')
          : const ApiException('网络连接失败', code: 'NETWORK');
    }
    final data = e.response?.data;
    final body = data is Map<String, dynamic>
        ? data
        : const <String, dynamic>{};
    final raw = body['message'];
    final message = raw is List
        ? raw.join('；')
        : raw is String
        ? raw
        : '请求失败 ($status)';
    final code = body['code']?.toString() ?? message;
    return ApiException(
      code == 'DEVICE_ACCOUNT_LIMIT' ? '本机已达到账号上限，请登录已有账号。' : message,
      status: status,
      code: code,
      details: body,
    );
  }
  @override
  String toString() => message;
}
