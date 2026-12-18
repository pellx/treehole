import 'dart:async';

import 'package:flutter/material.dart';

import '../../services/messages/dm.service.dart';
import '../../services/messages/dm_inbox.service.dart';
import '../../services/realtime.service.dart';
import '../../widgets/app_app_bar.dart';
import '../../widgets/app_toast.dart';

class SystemInboxPage extends StatefulWidget {
  final DmService api;
  final String category;
  final String title;
  final Map<String, dynamic>? initialData;
  final bool refreshOnOpen;
  const SystemInboxPage({
    super.key,
    required this.api,
    required this.category,
    required this.title,
    this.initialData,
    this.refreshOnOpen = false,
  });
  @override
  State<SystemInboxPage> createState() => _SystemInboxPageState();
}

class _SystemInboxPageState extends State<SystemInboxPage>
    with WidgetsBindingObserver {
  final List<Map<String, dynamic>> _items = [];
  final _reading = <int>{};
  // 已读不可撤销，迟到的列表快照不能覆盖本页已确认的结果。
  final _confirmedReads = <int>{};
  int? _next;
  bool _busy = false;
  bool _initializing = true;
  bool _failed = false;
  bool _pending = false;
  StreamSubscription? _events;

  @override
  void initState() {
    super.initState();
    if (widget.initialData != null) {
      _items.addAll(
        (widget.initialData!['items'] as List).cast<Map<String, dynamic>>(),
      );
      _next = widget.initialData!['next_before_id'] as int?;
      _initializing = false;
    }
    WidgetsBinding.instance.addObserver(this);
    _events = RealtimeService.instance.dmEvents.listen((event) {
      if (event.sessionId == widget.api.sessionId &&
          (event.conversationId == null || event.conversationId == 0)) {
        if (_busy) {
          _pending = true;
        } else {
          _load(reset: true, silent: true);
        }
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && (widget.initialData == null || widget.refreshOnOpen)) {
        _load(reset: true, silent: true);
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      if (_busy) {
        _pending = true;
      } else {
        _load(reset: true, silent: true);
      }
    }
  }

  Future<void> _load({bool reset = false, bool silent = false}) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _failed = false;
    });
    try {
      if (_items.isEmpty) {
        try {
          final cached = await widget.api.cachedInbox(widget.category);
          if (mounted && cached != null) {
            setState(() {
              _items
                ..clear()
                ..addAll(
                  (cached['items'] as List).cast<Map<String, dynamic>>(),
                );
              _next = cached['next_before_id'] as int?;
            });
          }
        } catch (_) {}
      }
      final data = await widget.api.inbox(
        widget.category,
        reset ? null : _next,
      );
      if (!mounted) return;
      setState(() {
        _items.clear();
        _items.addAll((data['items'] as List).cast<Map<String, dynamic>>());
        _next = data['next_before_id'] as int?;
      });
    } catch (error) {
      if (mounted) {
        setState(() {
          _failed = true;
          if (error is DmException && error.requiresLogin) _items.clear();
        });
        if (!silent) showAppToast(context, message: error.toString());
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _initializing = false;
        });
        if (_pending) {
          _pending = false;
          _load(reset: true, silent: true);
        }
      }
    }
  }

  bool _isRead(Map<String, dynamic> item) =>
      item['is_read'] == true || _confirmedReads.contains(item['id']);

  Future<void> _markRead(Map<String, dynamic> item) async {
    if (!mounted || _isRead(item)) return;
    final id = item['id'] as int;
    if (!_reading.add(id)) return;
    try {
      final result = await widget.api.readNotification(id);
      if (result['success'] != true) throw const DmException('服务器未确认已读');
      if (mounted) setState(() => _confirmedReads.add(id));
      await DmInboxService.refresh();
    } finally {
      _reading.remove(id);
    }
  }

  Future<void> _open(Map<String, dynamic> item) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => _SystemMessageDetail(
          api: widget.api,
          item: item,
          category: widget.category,
          onRead: () => _markRead(item),
        ),
      ),
    );
    if (mounted) await _load(reset: true, silent: true);
  }

  @override
  void dispose() {
    _events?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AppScaffold(
    title: widget.title,
    trailing: IconButton(
      tooltip: '刷新',
      onPressed: _busy ? null : () => _load(reset: true),
      icon: const Icon(Icons.refresh),
    ),
    body: _items.isEmpty
        ? Center(
            child: _busy || _initializing
                ? const SizedBox.shrink()
                : _failed
                ? TextButton(
                    onPressed: () => _load(reset: true),
                    child: const Text('获取失败，点击重试'),
                  )
                : Text('暂无${widget.title}'),
          )
        : RefreshIndicator(
            onRefresh: () => _load(reset: true),
            child: ListView.builder(
              physics: const AlwaysScrollableScrollPhysics(),
              itemCount: _items.length + (_next == null ? 0 : 1),
              itemBuilder: (context, index) {
                if (index == _items.length) {
                  return TextButton(
                    onPressed: _busy ? null : () => _load(),
                    child: const Text('查看更多'),
                  );
                }
                final item = _items[index];
                return ListTile(
                  leading: Badge(
                    isLabelVisible: !_isRead(item),
                    child: const Icon(Icons.article_outlined),
                  ),
                  title: Text(item['title'] as String),
                  subtitle: Text(
                    item['content'] as String,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  onTap: () => _open(item),
                );
              },
            ),
          ),
  );
}

class _SystemMessageDetail extends StatefulWidget {
  final DmService api;
  final Map<String, dynamic> item;
  final String category;
  final Future<void> Function() onRead;
  const _SystemMessageDetail({
    required this.onRead,
    required this.api,
    required this.item,
    required this.category,
  });
  @override
  State<_SystemMessageDetail> createState() => _SystemMessageDetailState();
}

class _SystemMessageDetailState extends State<_SystemMessageDetail> {
  late Map<String, dynamic> _item;
  StreamSubscription? _events;
  Future<void> _refresh() async {
    try {
      final data = await widget.api.inbox(widget.category);
      final matches = (data['items'] as List)
          .cast<Map<String, dynamic>>()
          .where((row) => row['id'] == widget.item['id']);
      if (mounted && matches.isNotEmpty) setState(() => _item = matches.first);
    } catch (_) {}
  }

  @override
  void dispose() {
    _events?.cancel();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _item = widget.item;
    _events = RealtimeService.instance.dmEvents.listen((event) {
      if (event.sessionId == widget.api.sessionId &&
          (event.conversationId == null || event.conversationId == 0)) {
        _refresh();
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _read());
  }

  Future<void> _read() async {
    try {
      if (mounted) await widget.onRead();
    } catch (error) {
      if (mounted) showAppToast(context, message: '标记已读失败：$error');
    }
  }

  @override
  Widget build(BuildContext context) {
    final item = _item;
    final date = DateTime.tryParse(
      item['created_at']?.toString() ?? '',
    )?.toLocal();
    return AppScaffold(
      title: item['title'] as String,
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (date != null)
              Text(
                date.toString().split('.').first,
                style: Theme.of(context).textTheme.labelMedium,
              ),
            const SizedBox(height: 16),
            SelectableText(item['content'] as String),
            if (item['post_id'] != null)
              Padding(
                padding: const EdgeInsets.only(top: 16),
                child: SelectableText('关联帖子 #${item['post_id']}'),
              ),
          ],
        ),
      ),
    );
  }
}
