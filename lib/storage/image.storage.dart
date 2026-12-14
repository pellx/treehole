import 'dart:io';
import 'dart:typed_data';

import 'package:hive/hive.dart';
import 'package:path_provider/path_provider.dart';

import '../models/files/thumbnail.model.dart';

abstract final class ImageStorage {
  static Box get _thumbBox => Hive.box('thumbnails');

  static final Set<String> _hiddenMedia = {};
  static Future<void> hide(String name) async {
    _hiddenMedia.add(name);
    await _thumbBox.delete('thumb_$name');
    try {
      if (!name.contains('/') && !name.contains('\\')) {
        final file = File('${(await _pngCacheDir()).path}/$name');
        if (await file.exists()) await file.delete();
      }
    } catch (_) {}
  }

  // ---- 缩略图 ----

  static ThumbnailData? getThumbnail(String fileName) {
    final raw = _thumbBox.get('thumb_$fileName');
    if (raw == null) return null;
    if (raw is Uint8List) {
      return ThumbnailData(bytes: raw, width: 0, height: 0);
    }
    final map = raw as Map;
    return ThumbnailData(
      bytes: map['bytes'] as Uint8List,
      width: map['w'] as int,
      height: map['h'] as int,
    );
  }

  static Future<void> saveThumbnail(String fileName, ThumbnailData data) async {
    if (_hiddenMedia.contains(fileName)) return;
    await _thumbBox.put('thumb_$fileName', {
      'bytes': data.bytes,
      'w': data.width,
      'h': data.height,
    });
  }

  // ---- PNG 原图文件缓存 ----

  static Future<Directory> _pngCacheDir() async {
    final dir = Directory('${(await getTemporaryDirectory()).path}/png_cache');
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  static Future<Uint8List?> getPng(String fileName) async {
    final file = File('${(await _pngCacheDir()).path}/$fileName');
    if (await file.exists()) return await file.readAsBytes();
    return null;
  }

  static Future<void> savePng(String fileName, Uint8List bytes) async {
    if (_hiddenMedia.contains(fileName)) return;
    final file = File('${(await _pngCacheDir()).path}/$fileName');
    await file.writeAsBytes(bytes);
  }
}
