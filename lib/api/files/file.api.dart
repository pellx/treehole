import 'dart:io';
import 'dart:typed_data';

import '../../models/files/upload_result.model.dart';
import '../core/api_client.dart';
import '../core/api_config.dart';

abstract final class FileApi {
  static Future<UploadResult> uploadFile(PostUploadType type, File file) async {
    final data = await ApiClient.upload(
      '/file-processor/upload',
      file,
      type: type.apiValue,
    );
    return UploadResult(
      type: type,
      original: data['originalName'] as String? ?? file.uri.pathSegments.last,
      filename: data['filename'] as String,
    );
  }

  static Future<Uint8List> original(String name) =>
      ApiClient.bytes('${ApiConfig.mediaUploadBase}/$name');

  static Future<Uint8List> thumbnail(String fileName) => ApiClient.bytes(
    '${ApiConfig.base}/file-processor/convert/2webp/upload/$fileName',
  );
}
