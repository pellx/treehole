import 'dart:typed_data';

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
