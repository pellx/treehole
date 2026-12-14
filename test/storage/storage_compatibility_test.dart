import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:treehole/storage/account.storage.dart';
import 'package:treehole/storage/draft.storage.dart';
import 'package:treehole/storage/image.storage.dart';
import 'package:treehole/storage/post.storage.dart';
import 'package:treehole/storage/search.storage.dart';
import 'package:treehole/storage/settings.storage.dart';
import 'package:treehole/storage/storage_initializer.dart';

void main() {
  test('拆分存储后沿用旧 Box，读写草稿、主题和用户偏好互不覆盖', () async {
    final dir = await Directory.systemTemp.createTemp('treehole_storage_');
    Hive.init(dir.path);
    addTearDown(() async {
      await Hive.close();
      await dir.delete(recursive: true);
    });
    await (await Hive.openBox(
      'account',
    )).putAll({'display_name': '测试账号', 'theme_mode': 'dark'});
    await (await Hive.openBox('custom_colors')).put('user_name', '旧昵称');
    await (await Hive.openBox('comments')).put('draft_42', '评论');
    await (await Hive.openBox('post_draft')).put('draft', {'title': '标题'});
    await (await Hive.openBox('search_history')).put('queries', ['旧搜索']);
    await (await Hive.openBox(
      'thumbnails',
    )).put('thumb_a', Uint8List.fromList([1, 2]));
    await Hive.close();

    await StorageInitializer.init();
    expect(AccountStorage.getDisplayName(), '测试账号');
    expect(AccountStorage.getUserName(), '旧昵称');
    expect(SettingsStorage.getThemeMode(), ThemeMode.dark);
    expect(DraftStorage.getCommentDraft(42), '评论');
    expect(DraftStorage.getPostDraft()?['title'], '标题');
    expect(ImageStorage.getThumbnail('a')?.bytes, [1, 2]);
    await SettingsStorage.saveThemeMode(ThemeMode.light);
    await SearchStorage.addSearchHistory('新搜索');
    await PostStorage.applyHidden(posts: [42]);
    await Hive.close();
    await StorageInitializer.init();
    expect(Hive.box('account').get('theme_mode'), 'light');
    expect(AccountStorage.getDisplayName(), '测试账号');
    expect(SearchStorage.getSearchHistory(), ['新搜索', '旧搜索']);
    expect(DraftStorage.getCommentDraft(42), isNull);
    expect(DraftStorage.getPostDraft()?['title'], '标题');
  });
}
