import 'package:hive/hive.dart';

import 'post.storage.dart';

abstract final class StorageInitializer {
  static Future<void> init() async {
    await Future.wait([
      Hive.openBox('id_list'),
      Hive.openBox('posts'),
      Hive.openBox('thumbnails'),
      Hive.openBox('comments'),
      Hive.openBox('custom_colors'),
      Hive.openBox('versions'),
      Hive.openBox('account'),
      Hive.openBox('search_history'),
      Hive.openBox('post_draft'),
    ]);
    await PostStorage.restoreVisibility();
  }
}
