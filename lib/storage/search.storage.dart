import 'package:hive/hive.dart';

import 'credential.storage.dart';

abstract final class SearchStorage {
  static Box get _searchHistoryBox => Hive.box('search_history');
  static String get _key => CredentialStorage.localKey('queries');

  // ---- 搜索历史 ----

  static List<String> getSearchHistory() {
    final raw = _searchHistoryBox.get(_key);
    if (raw == null) return [];
    return List<String>.from(raw as List);
  }

  static Future<void> saveSearchHistory(List<String> queries) async {
    await _searchHistoryBox.put(_key, queries);
  }

  static Future<void> addSearchHistory(String query) async {
    final q = query.trim();
    if (q.isEmpty) return;
    final history = getSearchHistory();
    history.remove(q);
    history.insert(0, q);
    if (history.length > 20) history.removeLast();
    await saveSearchHistory(history);
  }

  static Future<void> clearSearchHistory() async {
    await _searchHistoryBox.delete(_key);
  }

  static Future<void> removeSearchHistory(String query) async {
    final history = getSearchHistory();
    history.remove(query);
    await saveSearchHistory(history);
  }
}
