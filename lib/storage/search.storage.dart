import 'package:hive/hive.dart';

abstract final class SearchStorage {
  static Box get _searchHistoryBox => Hive.box('search_history');

  // ---- 搜索历史 ----

  static List<String> getSearchHistory() {
    final raw = _searchHistoryBox.get('queries');
    if (raw == null) return [];
    return (raw as List).cast<String>();
  }

  static Future<void> saveSearchHistory(List<String> queries) async {
    await _searchHistoryBox.put('queries', queries);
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
    await _searchHistoryBox.delete('queries');
  }

  static Future<void> removeSearchHistory(String query) async {
    final history = getSearchHistory();
    history.remove(query);
    await saveSearchHistory(history);
  }
}
