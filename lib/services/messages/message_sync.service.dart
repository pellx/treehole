import '../../storage/message.storage.dart';

typedef MessageTransport =
    Future<Map<String, dynamic>> Function(
      String namespace,
      String path, {
      Map<String, dynamic>? body,
    });

class MessageSyncService {
  final MessageStorage cache;
  final MessageTransport transport;
  MessageSyncService(this.cache, this.transport);

  static const key = 'messages-v1';
  static final _running = <String, Future<Map<String, dynamic>>>{};
  static List<Map<String, dynamic>> rows(dynamic value) =>
      (value as List? ?? []).cast<Map<String, dynamic>>();
  static int order(Map<String, dynamic> a, Map<String, dynamic> b) {
    if ((a['pinned'] == true) != (b['pinned'] == true)) {
      return a['pinned'] == true ? -1 : 1;
    }
    String time(Map<String, dynamic> c) =>
        c['last_message']?['created_at'] ?? c['updated_at'] ?? '';
    final diff = time(b).compareTo(time(a));
    return diff != 0 ? diff : (b['id'] as int).compareTo(a['id'] as int);
  }

  Map<String, dynamic>? cached(String ns, String path) {
    final state = cache.read(key);
    return state == null ? null : view(state, ns, path);
  }

  // 只有首包和连续翻页能确定边界。旧缓存可能混有其他设备读过的零散旧通知，
  // 从每类第 50 条重新核对，不能沿用旧的 done 标记或最小 ID。
  static Map<String, dynamic> _systemCursors(Map<String, dynamic> state) {
    final saved = state['system_before'];
    if (saved != null) return saved as Map<String, dynamic>;
    final cursors = <String, dynamic>{};
    final counts = <String, int>{};
    for (final item in rows(state['system_messages'])) {
      final category = item['category'] as String;
      final count = counts[category] = (counts[category] ?? 0) + 1;
      if (count == 50) cursors[category] = item['id'];
    }
    return state['system_before'] = cursors;
  }

  Map<String, dynamic> view(
    Map<String, dynamic> state,
    String ns,
    String path,
  ) {
    final uri = Uri.parse(path);
    final all = rows(state['conversations']);
    final visible = all.where((c) => c['hidden'] != true).toList()..sort(order);
    final counts = state['counts'] as Map<String, dynamic>;
    final systems = rows(state['system_messages']);
    if (ns == 'system') {
      if (path == 'summary') return {'counts': counts};
      final category = uri.queryParameters['category'];
      final items = systems.where((m) => m['category'] == category).toList();
      return {
        'items': items,
        'next_before_id': _systemCursors(state)[category],
      };
    }
    if (path == 'unread') {
      final total =
          counts.values.fold<int>(0, (v, c) => v + (c as int)) +
          visible
              .where((c) => c['is_request'] != true && c['muted'] != true)
              .fold<int>(0, (v, c) => v + (c['unread_count'] as int));
      return {'unread_count': total, 'total_unread_count': total};
    }
    if (uri.path == 'conversations') {
      final security = systems
          .where((m) => m['category'] == 'security')
          .firstOrNull;
      return {
        'user_id': state['user_id'],
        'items': visible,
        'security': security,
        'unread_count': view(state, 'dm', 'unread')['unread_count'],
        'counts': counts,
      };
    }
    final id = int.parse(uri.pathSegments[1]);
    final c = all.where((c) => c['id'] == id).firstOrNull;
    if (c == null) {
      return {'items': <Map<String, dynamic>>[], 'user_id': state['user_id']};
    }
    return {...c, 'user_id': state['user_id'], 'items': rows(c['items'])};
  }

  static int _generation = 0;
  static void invalidate() {
    _generation++;
  }

  Future<Map<String, dynamic>> refresh() {
    return _running.putIfAbsent(
      cache.scope,
      () => _drain().whenComplete(() {
        _running.remove(cache.scope);
      }),
    );
  }

  Future<Map<String, dynamic>> _drain() async {
    while (true) {
      final generation = _generation;
      final result = await cache.serial(key, () async {
        final state = cache.read(key) ?? <String, dynamic>{};
        final version = state['version'];
        // 临时禁言自然到期不会产生数据库写入，请服务端重新计算权限。
        final refreshPermissions = rows(state['conversations']).any((item) {
          if (item['send_disabled'] != true || item['permanent'] == true) {
            return false;
          }
          final until = DateTime.tryParse(
            item['banned_until']?.toString() ?? '',
          );
          return until != null && !until.isAfter(DateTime.now());
        });
        final data = await transport(
          'dm',
          version == null
              ? 'sync/bootstrap'
              : 'sync?version=$version${refreshPermissions ? '&permissions=1' : ''}',
        );
        if (data['version'] == null ||
            state['user_id'] != null && data['user_id'] != state['user_id']) {
          throw StateError('消息同步身份或版本不匹配');
        }
        if (data['version'] == version && !refreshPermissions) return state;
        final conversations = {
          for (final c in rows(state['conversations'])) c['id']: c,
        };
        // 手动恢复可能已拿到游标之后的消息，合并时保留这段记录的本机删除选择。
        final previousSeq = <int, int>{};
        for (final c in rows(data['conversations'])) {
          final current = conversations.putIfAbsent(
            c['id'],
            () => <String, dynamic>{'items': <Map<String, dynamic>>[]},
          );
          final old = current['last_seq'] as int?;
          previousSeq[c['id'] as int] = old ?? 0;
          final preview = current['last_message'];
          current.addAll(c);
          if (old == c['last_seq'] && preview == null) {
            current['last_message'] = null;
          }
          if (old != c['last_seq']) current.remove('hidden');
        }
        final grouped = <int, List<Map<String, dynamic>>>{};
        for (final m in rows(data['messages'])) {
          (grouped[m['conversation_id'] as int] ??= []).add(m);
        }
        for (final e in grouped.entries) {
          final c = conversations[e.key]!;
          final items = {for (final m in rows(c['items'])) m['seq']: m};
          for (final m in e.value) {
            final seq = m['seq'] as int;
            final known = seq <= (previousSeq[e.key] ?? 0);
            if ((known || m['update_only'] == true) &&
                !items.containsKey(seq)) {
              continue;
            }
            items[seq] = m;
          }
          c['items'] = items.values.toList()..sort(_bySeq);
        }
        if (version != null) _systemCursors(state);
        state.addAll({
          'user_id': data['user_id'],
          'version': data['version'],
          'counts': data['counts'],
          'system_messages': _mergeSystem(
            rows(state['system_messages']),
            rows(data['system_messages']),
          ),
          'conversations': conversations.values.toList(),
        });
        if (version == null) _systemCursors(state);
        await cache.write(key, state);
        return state;
      });
      if (generation == _generation) return result;
    }
  }

  static List<Map<String, dynamic>> _mergeSystem(
    List<Map<String, dynamic>> older,
    List<Map<String, dynamic>> newer,
  ) {
    final system = {for (final item in older) item['id']: item};
    for (final item in newer) {
      final id = item['id'];
      system[id] = system[id]?['is_read'] == true && item['is_read'] != true
          ? {...item, 'is_read': true}
          : item;
    }
    return system.values.toList()..sort(_byId);
  }

  static int _bySeq(Map a, Map b) =>
      (b['seq'] as int).compareTo(a['seq'] as int);
  static int _byId(Map a, Map b) => (b['id'] as int).compareTo(a['id'] as int);
  Future<Map<String, dynamic>> load(String ns, String path) async {
    if (path.endsWith('/unread')) return transport(ns, path);
    final state = await refresh();
    if (ns == 'system' && path.contains('before_id=')) {
      final query = Uri.parse(path).queryParameters;
      final category = query['category']!;
      final before = int.parse(query['before_id']!);
      if (_systemCursors(state)[category] != before) {
        return view(state, ns, path);
      }
      final data = await transport(ns, path);
      return cache.serial(key, () async {
        final latest = cache.read(key)!;
        final cursors = _systemCursors(latest);
        // 另一请求可能已经翻到更早的一页，迟到的响应不能倒退游标。
        if (cursors[category] != before) return view(latest, ns, path);
        final next = data['next_before_id'] as int?;
        if (next != null && next >= before) throw StateError('通知游标未前进');
        latest['system_messages'] = _mergeSystem(
          rows(data['items']),
          rows(latest['system_messages']),
        );
        cursors[category] = next;
        await cache.write(key, latest);
        return view(latest, ns, path);
      });
    }
    return view(state, ns, path);
  }

  Future<void> local(
    int id,
    String action, {
    int? seq,
  }) => cache.serial(key, () async {
    final state = cache.read(key)!;
    final c = rows(state['conversations']).firstWhere((c) => c['id'] == id);
    if (action == 'hide') {
      c['hidden'] = true;
    } else if (action == 'restore') {
      final messages = <int, Map<String, dynamic>>{
        for (final m in rows(c['items'])) m['seq'] as int: m,
      };
      int? before = c['restore_before'] as int?;
      do {
        final page = await transport(
          'dm',
          'conversations/$id/messages${before == null ? '' : '?before_seq=$before'}',
        );
        for (final m in rows(page['items'])) {
          messages[m['seq'] as int] = m;
        }
        final next = page['next_before_seq'] as int?;
        if (next != null && before != null && next >= before) {
          throw StateError('历史游标未前进');
        }
        // 每页单独落盘；下一页断网时，本机删除仍以已下载的最大序号为准。
        final items = messages.values.toList()..sort(_bySeq);
        c['items'] = items;
        final latest = items.firstOrNull?['seq'] as int?;
        if (latest != null && latest > (c['last_seq'] as int? ?? 0)) {
          c['last_seq'] = latest;
        }
        c['last_message'] = items.firstOrNull;
        before = next;
        c['restore_before'] = next;
        if (next == null) c.remove('hidden');
        await cache.write(key, state);
      } while (before != null);
      return;
    } else if (action == 'clear' || action == 'delete') {
      c.remove('restore_before');
      c['items'] = rows(
        c['items'],
      ).where((m) => action == 'delete' && m['seq'] != seq).toList();
      if (action == 'clear' || seq == c['last_seq']) c['last_message'] = null;
    } else {
      throw ArgumentError(action);
    }
    await cache.write(key, state);
  });
}
