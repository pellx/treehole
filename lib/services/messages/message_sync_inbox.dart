part of 'message_sync.service.dart';

/// 与私信共用一个账号快照。回复正文与署名可能随可见性变化，磁盘只保留通知元数据。
class _SystemInbox {
  final _Json state;
  _SystemInbox(this.state);

  _Json get counts => state['counts'] as _Json;
  // 服务端明确返回 null 代表旧会话缺失登录时间，不能拿设备时间推算。
  bool get missingLogin =>
      state.containsKey('announcement_cutoff_ms') &&
      state['announcement_cutoff_ms'] == null;
  List<_Json> get items => MessageSyncService.rows(state['system_messages']);
  Set<int> get deleted =>
      (state['deleted_system_ids'] as List? ?? []).cast<int>().toSet();
  Iterable<int> newDeletes(_Json data) {
    final removed = deleted;
    return (data['deleted_system_ids'] as List? ?? []).cast<int>().where(
      (id) => !removed.contains(id),
    );
  }

  static _Json metadata(_Json item) => {
    for (final key in ['id', 'category', 'created_at', 'is_read', 'is_silent'])
      if (item.containsKey(key)) key: item[key],
  };

  static bool _read(_Json? row) =>
      row?['real_read'] as bool? ??
      (row?['is_read'] == true && row?['is_silent'] != true);

  void silenceAnnouncements() {
    counts['announcement'] = 0;
    for (final item in items) {
      if (item['category'] == 'announcement') {
        item['real_read'] = _read(item);
        item['is_read'] = item['is_silent'] = true;
      }
    }
  }

  void sync(_Json data) {
    if (data.containsKey('announcement_cutoff_ms')) {
      state['announcement_cutoff_ms'] = data['announcement_cutoff_ms'];
    }
    if (missingLogin) counts['announcement'] = 0;
    final deletions = newDeletes(data).toList();
    if (deletions.isNotEmpty) {
      state['deleted_system_ids'] = [...deleted, ...deletions];
    }
    merge(MessageSyncService.rows(data['system_messages']));
  }

  void merge(List<_Json> incoming, {bool page = false}) {
    final removed = deleted;
    final before = state['system_read_through'] as _Json?;
    final cutoff = state['announcement_cutoff_ms'] as int?;
    final byId = <int, _Json>{};
    void add(_Json row) {
      final id = row['id'] as int;
      final category = row['category'] as String;
      if (category == 'reply' && removed.contains(id)) return;
      final item = category == 'reply'
          ? metadata(row)
          : Map<String, dynamic>.of(row);
      final read = _read(row) || _read(byId[id]);
      if (category == 'announcement') {
        // 历史静默是本次登录的视图，不是另一个会话也应看到的真实已读。
        final date = DateTime.tryParse(item['created_at']?.toString() ?? '');
        final silent =
            missingLogin ||
            (cutoff != null &&
                (date == null || date.millisecondsSinceEpoch <= cutoff));
        final readAfter = before?['announcement_cutoff_ms'] as int?;
        final covered =
            id <= (before?[category] as int? ?? 0) &&
            (readAfter == null ||
                (date != null && date.millisecondsSinceEpoch > readAfter));
        item['real_read'] = read || covered;
        item['is_silent'] = silent;
        item['is_read'] = read || covered || silent;
      } else {
        item['is_read'] = read || id <= (before?[category] as int? ?? 0);
      }
      byId[id] = item;
    }

    // 迟到的分页不能替换更新的同步项；真实已读只前进不倒退。
    if (page) incoming.forEach(add);
    items.forEach(add);
    if (!page) incoming.forEach(add);
    state['system_messages'] = byId.values.toList()
      ..sort(MessageSyncService._byId);
  }

  void apply(String path, _Json body) {
    final all = items;
    if (path == 'read-category') {
      final category = body['category'] as String;
      final matches = all.where((row) => row['category'] == category);
      for (final row in matches) {
        if (row['is_silent'] == true) continue;
        row['is_read'] = true;
        if (category == 'announcement') row['real_read'] = true;
      }
      counts[category] = 0;
      // 未加载的旧页也已经由服务端标记；只覆盖请求前存在的 ID。
      if (matches.isNotEmpty && !(category == 'announcement' && missingLogin)) {
        final through = state['system_read_through'] ??= <String, dynamic>{};
        through[category] = matches.first['id'];
        if (category == 'announcement') {
          through['announcement_cutoff_ms'] = state['announcement_cutoff_ms'];
        }
      }
    } else {
      final id = int.parse(path.split('/').first);
      final row = all.where((m) => m['id'] == id).firstOrNull;
      if (path.endsWith('/delete-reply')) {
        if (row != null && row['category'] != 'reply') {
          throw StateError('通知类型不匹配');
        }
        state['deleted_system_ids'] = (deleted..add(id)).toList();
        state['system_messages'] = all.where((m) => m['id'] != id).toList();
      }
      if (row != null && row['is_read'] != true) {
        final category = row['category'];
        final count = counts[category] as int? ?? 0;
        if (count > 0) counts[category] = count - 1;
        row['is_read'] = true;
        if (category == 'announcement') row['real_read'] = true;
      }
    }
    state['system_action'] = (state['system_action'] as int? ?? 0) + 1;
  }
}

extension SystemSyncActions on MessageSyncService {
  Future<Map<String, dynamic>> systemAction(
    String path,
    Map<String, dynamic> body,
  ) => cache.serial(MessageSyncService.key, () async {
    final state = _read();
    final result = await transport('system', path, body: body);
    checkSession?.call();
    if (result['success'] != true || state == null) return result;
    // 锁住读取到确认的快照，避免将网络往返期间随后发布的新消息也清成已读。
    MessageSyncService._systemCursors(state);
    _SystemInbox(state).apply(path, body);
    await _save(state);
    return result;
  });

  /// 首次与重刷只展示这次签名列表确认过的内容，不逐条查原帖。
  /// 这里的游标从 GET 的第一页开始，不能借用同步首包的第 50 条。
  Future<Map<String, dynamic>> verifiedReplies(String path) async {
    final before = Uri.parse(path).queryParameters['before_id'];
    if (before == null) {
      _replyGeneration++;
      _nextReply = null;
      _verifiedReplies.clear();
    } else if (_nextReply != int.parse(before)) {
      throw StateError('回复分页已更新，请刷新');
    }
    final generation = _replyGeneration;
    final initial = await refresh();
    checkSession?.call();
    final data = await transport('system', path);
    return cache.serial(MessageSyncService.key, () async {
      final state = _read()!;
      if (generation != _replyGeneration ||
          (before != null && int.parse(before) != _nextReply)) {
        throw StateError('回复分页已更新，请刷新');
      }
      final next = data['next_before_id'] as int?;
      if (next != null && before != null && next >= int.parse(before)) {
        throw StateError('通知游标未前进');
      }
      final incoming = MessageSyncService.rows(data['items']);
      if (incoming.any((row) => row['category'] != 'reply')) {
        throw StateError('通知类型不匹配');
      }
      final inbox = _SystemInbox(state);
      inbox.merge(incoming, page: true);
      // 迟到的列表可能仍含已删除或已读的回复，其未读数也不能覆盖本机确认结果。
      final unread = {
        for (final row in inbox.items)
          if (row['category'] == 'reply' && row['is_read'] != true) row['id'],
      };
      if (initial['version'] == state['version'] &&
          initial['system_action'] == state['system_action'] &&
          incoming.every(
            (row) => row['is_read'] == true || unread.contains(row['id']),
          ) &&
          data['unread_count'] is int) {
        inbox.counts['reply'] = data['unread_count'];
      }
      await _save(state);
      checkSession?.call();
      if (generation != _replyGeneration) throw StateError('回复分页已更新，请刷新');
      for (final row in incoming) {
        _verifiedReplies[row['id'] as int] = row;
      }
      _nextReply = next;
      final visible = <_Json>[];
      for (final row in inbox.items) {
        final verified = _verifiedReplies[row['id']];
        if (verified != null && row['category'] == 'reply') {
          visible.add({...verified, ...row});
        }
      }
      return {
        'items': visible,
        'next_before_id': next,
        'unread_count': inbox.counts['reply'] ?? 0,
      };
    });
  }
}
