import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import '../../models/upload_result.dart';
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
      ApiClient.bytes('${ApiConfig.originals}/$name');
  static Future<ThumbnailData?> downloadThumbnail(String fileName) async {
    try {
      final bytes = fileName.toLowerCase().endsWith('.gif')
          ? await original(fileName)
          : await ApiClient.bytes(
              '${ApiConfig.base}/file-processor/convert/2webp/upload/$fileName',
            );
      final dims = _readImageSize(bytes) ?? await _decodeSize(bytes);
      return ThumbnailData(bytes: bytes, width: dims.$1, height: dims.$2);
    } catch (_) {
      return null;
    }
  }

  static Future<(int, int)> _decodeSize(Uint8List bytes) async {
    final codec = await ui.instantiateImageCodec(bytes);
    final frame = await codec.getNextFrame();
    final w = frame.image.width;
    final h = frame.image.height;
    frame.image.dispose();
    codec.dispose();
    return (w, h);
  }

  /// 从图片头读取宽高（PNG/JPEG/GIF/WebP），比整图解码快得多；识别失败返回 null
  static (int, int)? _readImageSize(Uint8List bytes) {
    final b = bytes;
    if (b.length < 12) return null;
    // PNG：签名 + IHDR，宽高在偏移 16..24（大端）
    if (b[0] == 0x89 &&
        b[1] == 0x50 &&
        b[2] == 0x4E &&
        b[3] == 0x47 &&
        b.length >= 24) {
      return (
        (b[16] << 24) | (b[17] << 16) | (b[18] << 8) | b[19],
        (b[20] << 24) | (b[21] << 16) | (b[22] << 8) | b[23],
      );
    }
    // GIF：宽高在偏移 6..10（小端）
    if (b[0] == 0x47 && b[1] == 0x49 && b[2] == 0x46 && b.length >= 10) {
      return (b[6] | (b[7] << 8), b[8] | (b[9] << 8));
    }
    // JPEG：逐个扫描段，直到 SOF 段取出宽高
    if (b[0] == 0xFF && b[1] == 0xD8) {
      var i = 2;
      while (i + 9 < b.length) {
        if (b[i] != 0xFF) {
          i++;
          continue;
        }
        final marker = b[i + 1];
        // SOI/EOI 无长度段
        if (marker == 0xD8 || marker == 0xD9) {
          i += 2;
          continue;
        }
        // TEM/RSTn 等无长度段标记，直接跳过
        if (marker == 0x01 || (marker >= 0xD0 && marker <= 0xD7)) {
          i += 2;
          continue;
        }
        // SOS：其后为熵编码数据，不再有段结构
        if (marker == 0xDA) break;
        // SOF0-SOF15（排除 DHT/DAC 等）带精度+高+宽
        if (marker >= 0xC0 &&
            marker <= 0xCF &&
            marker != 0xC4 &&
            marker != 0xC8 &&
            marker != 0xCC) {
          final h = (b[i + 5] << 8) | b[i + 6];
          final w = (b[i + 7] << 8) | b[i + 8];
          return (w, h);
        }
        final len = (b[i + 2] << 8) | b[i + 3];
        i += 2 + len;
      }
    }
    // WebP：RIFF....WEBP，按 VP8X / VP8L / VP8 三种 chunk 解析
    if (b[0] == 0x52 &&
        b[1] == 0x49 &&
        b[2] == 0x46 &&
        b[3] == 0x46 &&
        b[8] == 0x57 &&
        b[9] == 0x45 &&
        b[10] == 0x42 &&
        b[11] == 0x50) {
      final chunk = String.fromCharCodes(b.sublist(12, 16));
      if (chunk == 'VP8X' && b.length >= 30) {
        return (
          1 + (b[24] | (b[25] << 8) | (b[26] << 16)),
          1 + (b[27] | (b[28] << 8) | (b[29] << 16)),
        );
      }
      if (chunk == 'VP8L' && b.length >= 25) {
        final bits = b[21] | (b[22] << 8) | (b[23] << 16) | (b[24] << 24);
        return (1 + (bits & 0x3FFF), 1 + ((bits >> 14) & 0x3FFF));
      }
      if (chunk == 'VP8 ' && b.length >= 30) {
        return (b[26] | (b[27] << 8), b[28] | (b[29] << 8));
      }
    }
    return null;
  }
}

class ThumbnailData {
  final Uint8List bytes;
  final int width;
  final int height;
  const ThumbnailData({
    required this.bytes,
    required this.width,
    required this.height,
  });
}
