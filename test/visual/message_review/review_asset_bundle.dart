import 'dart:io';

import 'package:flutter/services.dart';

/// 只对可选预览照片兜底；损坏文件和其他资源错误仍由测试报告。
class ReviewAssetBundle extends CachingAssetBundle {
  static final _avatar = RegExp(
    r'^test/visual/message_review/avatars/[0-9]*([0-9])\.jpg$',
  );

  @override
  Future<ByteData> load(String key) async {
    final avatar = _avatar.firstMatch(key);
    if (avatar == null) return rootBundle.load(key);
    // 组件测试使用模拟时钟，同步读取本地文件，不等待异步文件 IO。
    final file = File(key);
    if (file.existsSync()) return ByteData.sublistView(file.readAsBytesSync());
    return rootBundle.load('assets/numbers/${avatar[1]}.png');
  }
}
