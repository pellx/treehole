import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:treehole/api/core/api_exception.dart';

void main() {
  test('设备账号达到上限时显示操作提示并保留服务端错误码', () {
    final request = RequestOptions(path: '/user/v1/auth/register');
    final error = ApiException.fromDio(
      DioException(
        requestOptions: request,
        response: Response(
          requestOptions: request,
          statusCode: 400,
          data: <String, dynamic>{'message': 'DEVICE_ACCOUNT_LIMIT'},
        ),
      ),
    );
    expect(error.code, 'DEVICE_ACCOUNT_LIMIT');
    expect(error.message, '本机已达到账号上限，请登录已有账号。');
  });
}
