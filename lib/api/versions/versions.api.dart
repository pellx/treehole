import 'dart:io';

import '../../models/version_info.model.dart';
import '../core/api_client.dart';

abstract final class VersionsApi {
  static Future<List<VersionInfo>> getAllVersions({
    String platform = 'android',
  }) async {
    try {
      final data = await ApiClient.list(
        '/versions',
        query: {'platform': platform},
      );
      return data.map((item) => VersionInfo.fromJson(item)).toList();
    } catch (_) {
      return [];
    }
  }

  static Future<void> download(String url, File file, Duration timeout) async {
    await ApiClient.download(url, file, timeout);
  }
}
