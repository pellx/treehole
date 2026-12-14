import 'package:hive/hive.dart';

import '../models/version_info.model.dart';

abstract final class VersionStorage {
  static Box get _versionBox => Hive.box('versions');

  // ---- 版本历史 ----

  static List<VersionInfo> getCachedVersions() {
    final raw = _versionBox.get('list');
    if (raw == null) return [];
    final list = raw as List;
    return list
        .map((j) => VersionInfo.fromJson(Map<String, dynamic>.from(j as Map)))
        .toList();
  }

  static Future<void> saveVersions(List<VersionInfo> versions) async {
    await _versionBox.put('list', versions.map((v) => v.toJson()).toList());
  }

  static VersionInfo? getLatestCachedVersion() {
    final versions = getCachedVersions();
    return versions.isNotEmpty ? versions.first : null;
  }

  static Future<void> saveLatestVersion(VersionInfo version) async {
    final existing = getCachedVersions();
    final ids = existing.map((v) => v.id).toSet();
    if (!ids.contains(version.id)) {
      existing.insert(0, version);
      await saveVersions(existing);
    }
  }
}
