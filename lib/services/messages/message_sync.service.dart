import '../../storage/message.storage.dart';

part 'message_sync_inbox.dart';

typedef _Json = Map<String, dynamic>;
typedef MessageTransport =
    Future<Map<String, dynamic>> Function(
      String namespace,
      String path, {
      Map<String, dynamic>? body,
    });

class MessageSyncService {
  final MessageStorage cache;
  final MessageTransport transport;
  final int? userId;
  final int? sessionId;
  final void Function()? checkSession;
  MessageSyncService(
    this.cache,
    this.transport, {
    this.userId,
    this.sessionId,
    this.checkSession,
  });

  int _replyGeneration = 0;
  int? _nextReply;
  final _verifiedReplies = <int, _Json>{};

  static const key = 'messages-v1';
  // 磁盘按账号串行，网络请求只合并同一次登录，避免新会话复用旧登录的响应。
  static final _running = <(String, int?), Future<_Json>>{};
  bool _newSession(_Json state) =>
      sessionId != null && state['sync_session_id'] != sessionId;

  _Json? _read() {
    checkSession?.call();
    final data = cache.read(key);
    if (data != null && userId != null && data['user_id'] != userId) {
      throw StateError('消息缓存身份不匹配');
    }
    if (data != null) {
      final inbox = _SystemInbox(data);
      if (inbox.missingLogin && (inbox.counts['announcement'] ?? 0) != 0) {
        inbox.silenceAnnouncements();
      }
    }
    return data;
  }

  Future<void> _save(_Json data) {
    checkSession?.call();
    return cache.write(key, data);
  }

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
    final state = _read();
    if (state == null) return null;
    if (_newSession(state)) {
      // 同账号重登时只能先展示旧历史，旧登录的公告角标不能闪回。
      _SystemInbox(state).silenceAnnouncements();
    }
    return view(state, ns, path);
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
    final inbox = _SystemInbox(state);
    final counts = inbox.counts;
    final systems = inbox.items;
    if (ns == 'system') {
      if (path == 'summary') return {'counts': counts};
      if (path == 'notification-snapshot') {
        return {
          'counts': counts,
          'system_messages': systems.map(_SystemInbox.metadata).toList(),
        };
      }
      final category = uri.queryParameters['category'];
      final items = systems.where((m) => m['category'] == category);
      return {
        'items': category == 'reply'
            ? items.map(_SystemInbox.metadata).toList()
            : items.toList(),
        'next_before_id': _systemCursors(state)[category],
        'unread_count': counts[category] ?? 0,
      };
    }
    final all = rows(state['conversations']);
    final visible = all.where((c) => c['hidden'] != true).toList()..sort(order);
    if (path == 'unread') {
      var count = counts.values.fold<int>(0, (v, c) => v + (c as int));
      var total = count;
      for (final c in visible) {
        final unread = c['unread_count'] as int? ?? 0;
        total += unread;
        if (c['is_request'] != true && c['muted'] != true) count += unread;
      }
      return {'unread_count': count, 'total_unread_count': total};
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
    final scope = (cache.scope, sessionId);
    return _running.putIfAbsent(
      scope,
      () => _drain().whenComplete(() {
        _running.remove(scope);
      }),
    );
  }

  Future<_Json> _pull(_Json state, bool force) async {
    final version = state['version'];
    final data = await transport(
      'dm',
      version == null
          ? 'sync/bootstrap'
          : 'sync?version=$version${force ? '&permissions=1' : ''}',
    );
    checkSession?.call();
    if (data['version'] == null ||
        data['user_id'] is! int ||
        (userId != null && data['user_id'] != userId) ||
        (state['user_id'] != null && data['user_id'] != state['user_id'])) {
      throw StateError('消息同步身份或版本不匹配');
    }
    return data;
  }

  Future<Map<String, dynamic>> _drain() async {
    while (true) {
      final generation = _generation;
      final result = await cache.serial(key, () async {
        final state = _read() ?? <String, dynamic>{};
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
        final force = refreshPermissions || _newSession(state);
        var data = await _pull(state, force);
        final inbox = _SystemInbox(state);
        if (data['version'] == version && !force) {
          final cutoffChanged =
              data.containsKey('announcement_cutoff_ms') &&
              (!state.containsKey('announcement_cutoff_ms') ||
                  data['announcement_cutoff_ms'] !=
                      state['announcement_cutoff_ms']);
          final hasDeletes = inbox.newDeletes(data).isNotEmpty;
          if (!cutoffChanged && !hasDeletes) return state;
          // 无变化的轻量包不含 counts，不能沿用上一次登录的未读数。
          if (data['counts'] == null) data = await _pull(state, true);
        }
        if (data['counts'] is! _Json) throw StateError('消息同步缺少未读统计');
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
          previousSeq[c['id'] as int] =
              current.remove('synced_seq') as int? ?? old ?? 0;
          final preview = current['last_message'];
          current.addAll(c);
          final latest = c['last_seq'] as int? ?? 0;
          if (old != null && latest < old) {
            // 重登刷新可能落后于已确认的发送或恢复，不能倒退本机序号或取消隐藏。
            current['last_seq'] = old;
            current['last_message'] = preview;
            current['synced_seq'] = latest;
          } else if (old == latest && preview == null) {
            current['last_message'] = null;
          } else if (latest > (old ?? 0)) {
            current.remove('hidden');
          }
        }
        final grouped = <int, List<Map<String, dynamic>>>{};
        for (final m in rows(data['messages'])) {
          (grouped[m['conversation_id'] as int] ??= []).add(m);
        }
        for (final e in grouped.entries) {
          final c = conversations[e.key]!;
          final items = {for (final m in rows(c['items'])) m['seq']: m};
          final removed = (c.remove('deleted_ahead') as List? ?? [])
              .cast<int>()
              .toSet();
          final synced = c['synced_seq'] as int?;
          if (synced != null && removed.isNotEmpty) {
            c['deleted_ahead'] = removed.where((seq) => seq > synced).toList();
          }
          final cleared = c['cleared_through_seq'] as int? ?? 0;
          for (final m in e.value) {
            final seq = m['seq'] as int;
            final known =
                seq <= (previousSeq[e.key] ?? 0) ||
                seq <= cleared ||
                removed.contains(seq);
            if ((known || m['update_only'] == true) &&
                !items.containsKey(seq)) {
              continue;
            }
            items[seq] = m;
          }
          c['items'] = items.values.toList()..sort(_bySeq);
        }
        for (final id in previousSeq.keys) {
          _applyClear(conversations[id]!, data['user_id'] as int);
        }
        if (version != null) _systemCursors(state);
        state.addAll({
          'user_id': data['user_id'],
          'version': data['version'],
          if (sessionId != null) 'sync_session_id': sessionId,
          'counts': Map<String, dynamic>.of(data['counts'] as _Json),
          'conversations': conversations.values.toList(),
        });
        inbox.sync(data);
        if (version == null) _systemCursors(state);
        await _save(state);
        return state;
      });
      if (generation == _generation) return result;
    }
  }

  // 清空只影响本机。增量包含截止后每条消息，不能把云端汇总简单减去
  // 清空时的数字（对方撤回、本人发送、其他设备刚读过都会令它失真）。
  static void _applyClear(_Json c, int user, {bool synced = true}) {
    final cutoff = c['cleared_through_seq'] as int?;
    if (cutoff == null) return;
    final items = rows(c['items']);
    if ((c['last_seq'] as int? ?? 0) <= cutoff && items.isEmpty) {
      c['last_message'] = null;
    }
    final read = c['last_read_seq'] as int? ?? 0;
    if (synced && read >= cutoff) {
      c.remove('cleared_through_seq');
      return;
    }
    c['unread_count'] = items.where((m) {
      final seq = m['seq'] as int;
      return seq > cutoff &&
          seq > read &&
          m['sender_id'] != user &&
          m['recalled_at'] == null;
    }).length;
  }

  static int _bySeq(Map a, Map b) =>
      (b['seq'] as int).compareTo(a['seq'] as int);
  static int _byId(Map a, Map b) => (b['id'] as int).compareTo(a['id'] as int);
  Future<Map<String, dynamic>> load(String ns, String path) async {
    if (path.endsWith('/unread')) {
      final id = int.parse(Uri.parse(path).pathSegments[1]);
      final current = rows(
        _read()?['conversations'],
      ).where((c) => c['id'] == id).firstOrNull;
      final cutoff = current?['cleared_through_seq'] as int?;
      return transport(ns, cutoff == null ? path : '$path?after_seq=$cutoff');
    }
    final state = await refresh();
    checkSession?.call();
    if (ns == 'system' && path.contains('before_id=')) {
      final query = Uri.parse(path).queryParameters;
      final category = query['category']!;
      final before = int.parse(query['before_id']!);
      if (_systemCursors(state)[category] != before) {
        return view(state, ns, path);
      }
      final data = await transport(ns, path);
      return cache.serial(key, () async {
        final latest = _read()!;
        final cursors = _systemCursors(latest);
        // 另一请求可能已经翻到更早的一页，迟到的响应不能倒退游标。
        if (cursors[category] != before) return view(latest, ns, path);
        final next = data['next_before_id'] as int?;
        if (next != null && next >= before) throw StateError('通知游标未前进');
        _SystemInbox(latest).merge(rows(data['items']), page: true);
        cursors[category] = next;
        await _save(latest);
        return view(latest, ns, path);
      });
    }
    return view(state, ns, path);
  }

  Future<void> local(int id, String action, {int? seq}) {
    // 排队的增量可能先落盘；只清到用户点击时本机已知的序号。
    int? boundary = seq;
    if (action == 'clear' && boundary == null) {
      final current = rows(
        _read()?['conversations'],
      ).where((c) => c['id'] == id).firstOrNull;
      boundary = current?['last_seq'] as int?;
    }
    return cache.serial(key, () async {
      final state = _read();
      if (state == null) throw StateError('会话尚未同步，请刷新后再操作');
      final c = rows(
        state['conversations'],
      ).where((c) => c['id'] == id).firstOrNull;
      if (c == null) throw StateError('会话尚未同步，请刷新后再操作');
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
          if ((page['id'] != null && page['id'] != id) ||
              (page['user_id'] != null &&
                  page['user_id'] != state['user_id'])) {
            throw StateError('历史消息身份不匹配');
          }
          for (final m in rows(page['items'])) {
            if (m['conversation_id'] != null && m['conversation_id'] != id) {
              throw StateError('历史消息会话不匹配');
            }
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
            // 第一次恢复可能一次跨过 50 条以上新消息；失败重连时同步仍须填补中间缺口。
            c['synced_seq'] ??= c['last_seq'] ?? 0;
            c['last_seq'] = latest;
          }
          c['last_message'] = items.firstOrNull;
          _applyClear(c, state['user_id'] as int, synced: false);
          before = next;
          c['restore_before'] = next;
          if (next == null) c.remove('hidden');
          await _save(state);
        } while (before != null);
        return;
      } else if (action == 'clear' || action == 'delete') {
        c.remove('restore_before');
        final items = rows(c['items']);
        if (action == 'clear') {
          final last = c['last_seq'] as int? ?? 0;
          // 发送回执可领先增量；以清空确认框打开时已收到的服务端序号为准。
          final cutoff = boundary ?? last;
          c['items'] = items.where((m) => (m['seq'] as int) > cutoff).toList();
          if (cutoff > (c['cleared_through_seq'] as int? ?? 0)) {
            c['cleared_through_seq'] = cutoff;
          }
          if (cutoff >= last) {
            c['last_seq'] = cutoff;
            c['last_message'] = null;
          }
        } else {
          c['items'] = items.where((m) => m['seq'] != seq).toList();
          if (seq == c['last_seq']) c['last_message'] = null;
          final synced = c['synced_seq'] as int?;
          if (synced != null && seq != null && seq > synced) {
            (c['deleted_ahead'] ??= <int>[]).add(seq);
          }
        }
        _applyClear(c, state['user_id'] as int, synced: false);
      } else {
        throw ArgumentError(action);
      }
      await _save(state);
    });
  }
}
