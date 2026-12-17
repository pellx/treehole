import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:treehole/models/account/session.model.dart';
import 'package:treehole/storage/account.storage.dart';
import 'package:treehole/storage/credential.storage.dart';
import 'package:treehole/storage/draft.storage.dart';
import 'package:treehole/storage/image.storage.dart';
import 'package:treehole/storage/post.storage.dart';
import 'package:treehole/storage/search.storage.dart';
import 'package:treehole/storage/settings.storage.dart';
import 'package:treehole/storage/storage_initializer.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});
    await CredentialStorage.init();
    final dir = await Directory.systemTemp.createTemp('treehole_storage_');
    Hive.init(dir.path);
    addTearDown(() async {
      await Hive.close();
      await dir.delete(recursive: true);
    });
  });

  test('旧版无归属数据保留但不自动展示，主题与偏好继续可用', () async {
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
    expect(DraftStorage.getCommentDraft(42), isNull);
    expect(DraftStorage.getPostDraft(), isNull);
    expect(SearchStorage.getSearchHistory(), isEmpty);
    expect(Hive.box('comments').get('draft_42'), '评论');
    expect(ImageStorage.getThumbnail('a')?.bytes, [1, 2]);
    await SettingsStorage.saveThemeMode(ThemeMode.light);
    await SearchStorage.addSearchHistory('新搜索');
    await PostStorage.applyHidden(posts: [42]);
    await Hive.close();
    await StorageInitializer.init();
    expect(Hive.box('account').get('theme_mode'), 'light');
    expect(AccountStorage.getDisplayName(), '测试账号');
    expect(SearchStorage.getSearchHistory(), ['新搜索']);
    expect(Hive.box('search_history').get('queries'), ['旧搜索']);
    expect(DraftStorage.getCommentDraft(42), isNull);
    expect(Hive.box('post_draft').get('draft')['title'], '标题');
    expect(Hive.box('comments').get('draft_42'), isNull);
  });

  test('切号、重启、退出和重新登录时草稿与搜索按用户隔离', () async {
    await StorageInitializer.init();
    Session session(int user, int id) =>
        Session(user, id, 'mock', 'mock', DateTime.utc(2030));
    Future<void> save(String label) async {
      await DraftStorage.savePostDraft({'title': label});
      await DraftStorage.saveCommentDraft(7, label);
      await SearchStorage.addSearchHistory(label);
    }

    void check(String? label) {
      expect(DraftStorage.getPostDraft()?['title'], label);
      expect(DraftStorage.getCommentDraft(7), label);
      expect(SearchStorage.getSearchHistory(), [if (label != null) label]);
    }

    await save('游客');
    await CredentialStorage.select(session(1, 10));
    check(null);
    await save('甲');
    await CredentialStorage.select(session(2, 20));
    check(null);
    await save('乙');
    await Hive.close();
    await CredentialStorage.init();
    await StorageInitializer.init();
    check('乙');
    await DraftStorage.clearPostDraft();
    await DraftStorage.saveCommentDraft(7, '');
    await SearchStorage.clearSearchHistory();
    check(null);
    await CredentialStorage.select(CredentialStorage.saved(1)!);
    check('甲');
    await CredentialStorage.select(null, remove: 1);
    check('游客');
    await CredentialStorage.select(session(1, 30));
    check('甲');
    await PostStorage.applyHidden(posts: [7]);
    expect(DraftStorage.getCommentDraft(7), isNull);
    await CredentialStorage.select(null);
    expect(DraftStorage.getCommentDraft(7), isNull);
  });
}
