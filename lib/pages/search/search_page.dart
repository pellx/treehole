import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../models/post/comment.model.dart';
import '../../models/post/post.model.dart';
import '../../models/post/post_meta.model.dart';
import '../../services/post/post.service.dart';
import '../../storage/credential.storage.dart';
import '../../storage/post.storage.dart';
import '../../storage/search.storage.dart';
import '../../theme/common/app_colors.dart';
import '../../theme/common/layout_theme.dart';
import '../../theme/search/search_theme.dart';
import '../../theme/square/square_top_bar_theme.dart';
import '../../widgets/app_confirm_dialog.dart';
import '../../widgets/app_empty_state.dart';
import '../../widgets/app_error_state.dart';
import '../../widgets/app_loading_indicator.dart';
import '../../widgets/live_pop_scope.dart';
import '../../widgets/post/image_overlay.dart';
import '../../widgets/post/post_card.dart';

/// 搜索页：顶部输入栏 + 搜索历史
class SearchPage extends StatelessWidget {
  const SearchPage({super.key});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<int?>(
    valueListenable: CredentialStorage.owner,
    builder: (_, owner, _) => _AccountSearch(key: ValueKey(owner)),
  );
}

class _AccountSearch extends StatefulWidget {
  const _AccountSearch({super.key});

  @override
  State<_AccountSearch> createState() => _SearchPageState();
}

class _SearchPageState extends State<_AccountSearch> {
  final _controller = TextEditingController();
  final _focusNode = FocusNode();
  final _scrollController = ScrollController();

  List<Post> _posts = [];
  bool _loading = false;
  String? _error;
  String _query = '';
  List<String> _history = [];
  int _deletingIndex = -1;
  final Map<int, List<Comment>> _comments = {};
  final Set<int> _postsNeedCommentRefresh = {};
  final _categories = ['默认', '问答', '资料', '兴趣', '梗图'];
  int _selectedCategoryIndex = 0;

  final _sortOptions = ['默认排序', '最新发布', '最新回复', '回复最多'];
  final _timeOptions = ['不限时间', '最近一天', '最近一月', '最近半年'];
  int _selectedSortIndex = 0;
  int _selectedTimeIndex = 0;
  bool _filterPanelExpanded = false;
  bool _searchCommitted = false;
  DateTime? _customStart;
  DateTime? _customEnd;

  void _purgeHidden() {
    if (!mounted) return;
    setState(() {
      _posts.removeWhere((post) => PostStorage.isPostHidden(post.id));
      _comments.removeWhere((id, _) => PostStorage.isPostHidden(id));
      for (final entry in _comments.entries.toList()) {
        _comments[entry.key] = entry.value
            .where((c) => !PostStorage.isCommentHidden(c.id))
            .toList();
      }
    });
  }

  @override
  void initState() {
    super.initState();
    PostStorage.visibilityRevision.addListener(_purgeHidden);
    _controller.addListener(() => setState(() {}));
    _loadHistory();
    // 进入页面后自动聚焦，唤出键盘
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focusNode.requestFocus();
    });
  }

  @override
  void dispose() {
    PostStorage.visibilityRevision.removeListener(_purgeHidden);
    _controller.removeListener(() => setState(() {}));
    _controller.dispose();
    _focusNode.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _onNeedCommentRefresh(int postId) {
    if (!_postsNeedCommentRefresh.contains(postId)) return;
    final post = _posts.firstWhere((p) => p.id == postId);
    _refreshPostComments(post);
    _postsNeedCommentRefresh.remove(postId);
  }

  Future<void> _refreshPostComments(Post post) async {
    List<int> newIds;
    try {
      final fresh = await PostService.getPostV2(post.id);
      if (fresh != null) {
        await PostStorage.savePost(fresh);
        final idx = _posts.indexWhere((p) => p.id == post.id);
        if (idx >= 0) {
          _posts[idx] = fresh;
        }
        newIds = fresh.comments;
      } else {
        newIds = post.comments;
      }
    } catch (_) {
      newIds = post.comments;
    }
    if (newIds.isEmpty) return;

    final existingIds = _comments[post.id]?.map((c) => c.id).toSet() ?? {};
    final missingIds = newIds.where((id) => !existingIds.contains(id)).toList();

    if (missingIds.isEmpty) {
      if (_comments[post.id] == null ||
          _comments[post.id]!.length != newIds.length) {
        _comments[post.id] = PostStorage.getComments(newIds);
        await PostStorage.updatePostCommentIds(post.id, newIds);
        if (mounted) setState(() {});
      }
      return;
    }

    final futures = missingIds.map((id) async {
      final cmt = await PostService.getComment(id);
      if (cmt != null) await PostStorage.saveComment(cmt);
      return cmt;
    });
    final newCmts = (await Future.wait(futures)).whereType<Comment>().toList();

    final existing = _comments[post.id] ?? PostStorage.getComments(newIds);
    final merged = <Comment>[...existing];
    for (final cmt in newCmts) {
      if (!merged.any((e) => e.id == cmt.id)) merged.add(cmt);
    }
    merged.sort((a, b) => newIds.indexOf(a.id).compareTo(newIds.indexOf(b.id)));

    await PostStorage.updatePostCommentIds(post.id, newIds);
    if (mounted) setState(() => _comments[post.id] = merged);
  }

  String _formatDateIso(DateTime d) {
    final m = d.month.toString().padLeft(2, '0');
    final day = d.day.toString().padLeft(2, '0');
    return '${d.year}-$m-$day';
  }

  static int _compareDateTimeDesc(DateTime? a, DateTime? b) {
    if (a == null || b == null) return 0;
    return b.compareTo(a);
  }

  List<PostMeta> _sortMeta(List<PostMeta> items) {
    final copy = List<PostMeta>.from(items);
    switch (_selectedSortIndex) {
      case 2: // 最新回复：按 update_at 倒序
        copy.sort((a, b) {
          final cmp = _compareDateTimeDesc(
            DateTime.tryParse(a.updateAt),
            DateTime.tryParse(b.updateAt),
          );
          if (cmp != 0) return cmp;
          return _compareDateTimeDesc(
            DateTime.tryParse(a.createdAt),
            DateTime.tryParse(b.createdAt),
          );
        });
      case 3: // 回复最多：按 reply_times 倒序
        copy.sort((a, b) {
          final cmp = b.replyTimes.compareTo(a.replyTimes);
          if (cmp != 0) return cmp;
          return _compareDateTimeDesc(
            DateTime.tryParse(a.createdAt),
            DateTime.tryParse(b.createdAt),
          );
        });
      case 0: // 默认排序
      case 1: // 最新发布
      default:
        copy.sort(
          (a, b) => _compareDateTimeDesc(
            DateTime.tryParse(a.createdAt),
            DateTime.tryParse(b.createdAt),
          ),
        );
    }
    return copy;
  }

  Future<void> _loadHistory() async {
    if (!mounted) return;
    final history = SearchStorage.getSearchHistory();
    setState(() {
      _history = history;
      _deletingIndex = -1;
    });
  }

  Future<void> _deleteSingleHistory(String query) async {
    await SearchStorage.removeSearchHistory(query);
    _loadHistory();
  }

  Future<void> _showClearHistoryConfirm() async {
    final owner = CredentialStorage.current?.userId;
    final confirmed = await showAppConfirmDialog(
      context,
      title: '清空搜索历史',
      message: '确定要清空所有搜索历史吗？此操作无法恢复。',
      cancelText: '取消',
      confirmText: '清空',
    );
    if (mounted &&
        confirmed == true &&
        owner == CredentialStorage.current?.userId) {
      _clearHistory();
    }
  }

  Future<void> _addHistory(String query) async {
    await SearchStorage.addSearchHistory(query);
    _loadHistory();
  }

  Future<void> _clearHistory() async {
    await SearchStorage.clearSearchHistory();
    _loadHistory();
  }

  String _formatDate(DateTime d) {
    return '${d.year}年${d.month}月${d.day}日';
  }

  Future<void> _pickDate({required bool isStart}) async {
    final now = DateTime.now();
    final initial = isStart
        ? (_customStart ?? now.subtract(const Duration(days: 7)))
        : (_customEnd ?? now);
    final firstDate = isStart
        ? DateTime(2000)
        : (_customStart ?? DateTime(2000));
    final lastDate = isStart ? (_customEnd ?? now) : now;
    final safeInitial = initial.isBefore(firstDate)
        ? firstDate
        : (initial.isAfter(lastDate) ? lastDate : initial);

    final picked = await showDatePicker(
      context: context,
      initialDate: safeInitial,
      firstDate: firstDate,
      lastDate: lastDate,
    );
    if (picked == null || !mounted) return;

    setState(() {
      if (isStart) {
        _customStart = DateTime(picked.year, picked.month, picked.day);
      } else {
        _customEnd = DateTime(
          picked.year,
          picked.month,
          picked.day,
          23,
          59,
          59,
        );
      }
      _selectedTimeIndex = -1;
    });
    if (_query.isNotEmpty || _searchCommitted) _loadPosts();
  }

  Future<void> _loadPosts() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final category = _selectedCategoryIndex == 0
          ? null
          : _categories[_selectedCategoryIndex];
      final result = await PostService.getIdListV2(
        search: _query.isEmpty ? null : _query,
        category: category,
        dateStart: _customStart != null ? _formatDateIso(_customStart!) : null,
        dateEnd: _customEnd != null ? _formatDateIso(_customEnd!) : null,
      );
      var items = result.items;

      // 发布时间筛选（基于元数据，客户端）
      final now = DateTime.now();
      if (_selectedTimeIndex > 0) {
        final days = _selectedTimeIndex == 1
            ? 1
            : _selectedTimeIndex == 2
            ? 30
            : 180;
        items = items.where((m) {
          final created = DateTime.tryParse(m.createdAt);
          if (created == null) return true;
          return now.difference(created).inDays <= days;
        }).toList();
      }

      // 排序方式（基于元数据）
      items = _sortMeta(items);

      final ids = items.take(30).map((m) => m.id).toList();
      final posts = <Post>[];
      await Future.wait(
        ids.map((id) async {
          final post = await PostService.getPostV2(id);
          if (post != null) posts.add(post);
        }),
      );
      // 保持排序后的顺序
      posts.sort((a, b) => ids.indexOf(a.id).compareTo(ids.indexOf(b.id)));

      for (final post in posts) {
        _comments[post.id] ??= PostStorage.getComments(post.comments);
        _postsNeedCommentRefresh.add(post.id);
      }
      if (mounted) {
        setState(() {
          _posts = posts;
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = '加载失败：$e';
        });
      }
    }
  }

  void _onSearch() {
    final query = _controller.text.trim();
    _query = query;
    _searchCommitted = true;
    _focusNode.unfocus();
    if (query.isNotEmpty) {
      HapticFeedback.lightImpact();
      _addHistory(query);
    }
    _loadPosts();
  }

  void _onHistoryTap(String query) {
    _controller.text = query;
    _controller.selection = TextSelection.collapsed(offset: query.length);
    _onSearch();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<AppColors>()!;
    final onSurface = Theme.of(context).colorScheme.onSurface;
    final isLight = Theme.of(context).brightness == Brightness.light;

    return LivePopScope(
      recomputeTrigger: ImageOverlay.isOpen,
      canPop: () => ImageOverlay.currentEntry == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) ImageOverlay.closeCurrent();
      },
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle(
          statusBarColor: colors.common.surface,
          statusBarIconBrightness: isLight ? Brightness.dark : Brightness.light,
        ),
        child: Scaffold(
          backgroundColor: colors.common.background,
          resizeToAvoidBottomInset: true,
          body: SafeArea(
            bottom: false,
            child: Column(
              children: [
                _buildSearchBar(colors, onSurface),
                if (_query.isNotEmpty || _searchCommitted)
                  _buildCategoryBar(colors, onSurface),
                _buildSearchHistory(colors, onSurface),
                Expanded(
                  child: Stack(
                    children: [
                      GestureDetector(
                        behavior: HitTestBehavior.translucent,
                        onTap: () {
                          if (_filterPanelExpanded) {
                            setState(() => _filterPanelExpanded = false);
                          }
                        },
                        child: _buildBody(colors),
                      ),
                      if ((_query.isNotEmpty || _searchCommitted) &&
                          _filterPanelExpanded)
                        Positioned(
                          top: SearchTheme.filterPanel.overlayTop,
                          left: SearchTheme.filterPanel.overlayLeft,
                          right: SearchTheme.filterPanel.overlayRight,
                          child: _buildFilterPanel(colors, onSurface),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSearchBar(AppColors colors, Color onSurface) {
    return Container(
      color: colors.common.surface,
      padding: const EdgeInsets.fromLTRB(
        SearchTheme.barHorizontalPadding,
        SearchTheme.barVerticalPadding,
        SearchTheme.barTrailingPadding,
        SearchTheme.barVerticalPadding,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          IconButton(
            icon: Icon(
              Icons.chevron_left,
              color: onSurface,
              size: SearchTheme.backIconSize,
            ),
            onPressed: () => Navigator.of(context).maybePop(),
          ),
          Expanded(
            child: GestureDetector(
              onTap: () => _focusNode.requestFocus(),
              child: Container(
                height: SearchTheme.input.searchBarHeight,
                decoration: BoxDecoration(
                  color: colors.common.surface,
                  borderRadius: BorderRadius.circular(
                    SearchTheme.input.borderRadius,
                  ),
                  border: Border.all(
                    color: colors.common.divider,
                    width: SearchTheme.input.borderWidth,
                  ),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    SizedBox(width: SearchTheme.input.searchIconLeftPadding),
                    Icon(
                      Icons.search,
                      color: colors.common.trailingIcon,
                      size: SearchTheme.input.prefixIconSize,
                    ),
                    SizedBox(width: SearchTheme.input.searchIconToTextGap),
                    Expanded(
                      child: TextField(
                        controller: _controller,
                        focusNode: _focusNode,
                        textInputAction: TextInputAction.search,
                        onSubmitted: (_) => _onSearch(),
                        cursorColor: SearchTheme.searchAccent,
                        textAlignVertical: TextAlignVertical.center,
                        style: TextStyle(
                          color: onSurface,
                          fontSize: SearchTheme.input.textFontSize,
                        ),
                        decoration: InputDecoration.collapsed(
                          hintText: _searchCommitted
                              ? null
                              : SearchTheme.input.hint,
                          hintStyle: TextStyle(
                            color: colors.common.trailingIcon,
                            fontSize: SearchTheme.input.hintFontSize,
                          ),
                        ),
                      ),
                    ),
                    if (_controller.text.isNotEmpty || _searchCommitted)
                      GestureDetector(
                        onTap: () {
                          setState(() {
                            _query = '';
                            _searchCommitted = false;
                          });
                          _controller.clear();
                          _focusNode.unfocus();
                        },
                        child: Padding(
                          padding: const EdgeInsets.only(
                            left: 8,
                            right: SearchTheme.clearIconRightPadding,
                          ),
                          child: Icon(
                            Icons.clear,
                            color: colors.common.trailingIcon,
                            size: SearchTheme.input.clearIconSize,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: SearchTheme.searchButtonLeftGap),
          TextButton(
            onPressed: _onSearch,
            style: TextButton.styleFrom(
              padding: EdgeInsets.zero,
              foregroundColor: SearchTheme.searchButtonColor,
              minimumSize: const Size(
                SearchTheme.searchButtonMinWidth,
                SearchTheme.searchButtonMinHeight,
              ),
            ),
            child: Text(
              SearchTheme.button.text,
              style: TextStyle(
                fontSize: SearchTheme.button.fontSize,
                fontWeight: SearchTheme.button.fontWeight,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCategoryBar(AppColors colors, Color onSurface) {
    final bg = Theme.of(context).brightness == Brightness.light
        ? Colors.white
        : colors.common.surface;

    return Container(
      color: bg,
      height: SquareTopBarTheme.tab.height,
      child: Row(
        children: [
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: _categories.asMap().entries.map((entry) {
                  final index = entry.key;
                  final label = entry.value;
                  final selected = index == _selectedCategoryIndex;
                  return GestureDetector(
                    onTap: () {
                      if (_selectedCategoryIndex == index) return;
                      setState(() => _selectedCategoryIndex = index);
                      if (_query.isNotEmpty) _loadPosts();
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: SquareTopBarTheme.itemHorizontalPadding,
                      ),
                      alignment: Alignment.bottomCenter,
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          Text(
                            label,
                            style: TextStyle(
                              fontSize: SquareTopBarTheme.tab.fontSize,
                              fontWeight: selected
                                  ? SquareTopBarTheme.tab.selectedFontWeight
                                  : SquareTopBarTheme.tab.unselectedFontWeight,
                              color: selected
                                  ? colors.common.green
                                  : onSurface.withValues(alpha: 0.7),
                            ),
                          ),
                          SizedBox(
                            height: SquareTopBarTheme.indicator.topSpacing,
                          ),
                          Container(
                            width: SquareTopBarTheme.indicator.width,
                            height: SquareTopBarTheme.indicator.height,
                            decoration: BoxDecoration(
                              color: selected
                                  ? colors.common.green
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(
                                SquareTopBarTheme.indicator.borderRadius,
                              ),
                            ),
                          ),
                          SizedBox(
                            height: SquareTopBarTheme.indicator.bottomSpacing,
                          ),
                        ],
                      ),
                    ),
                  );
                }).toList(),
              ),
            ),
          ),
          GestureDetector(
            onTap: () =>
                setState(() => _filterPanelExpanded = !_filterPanelExpanded),
            child: Container(
              color: bg,
              padding: const EdgeInsets.symmetric(
                horizontal: SearchTheme.filterButtonHorizontalPadding,
              ),
              alignment: Alignment.center,
              child: Icon(
                Icons.filter_alt_outlined,
                size: SearchTheme.filterButton.iconSize,
                color: onSurface.withValues(
                  alpha: SearchTheme.filterButton.iconAlpha,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFilterPanel(AppColors colors, Color onSurface) {
    final bg = Theme.of(context).brightness == Brightness.light
        ? Colors.white
        : colors.common.surface;

    Widget sectionTitle(String title) {
      return Padding(
        padding: const EdgeInsets.only(
          bottom: SearchTheme.filterPanelTitleBottomGap,
        ),
        child: Text(
          title,
          style: TextStyle(
            fontSize: SearchTheme.filterPanel.titleFontSize,
            fontWeight: SearchTheme.filterPanel.titleFontWeight,
            color: onSurface.withValues(alpha: 0.9),
          ),
        ),
      );
    }

    Widget chipGrid({
      required List<String> options,
      required int selectedIndex,
      required ValueChanged<int> onSelected,
      required double chipHeight,
    }) {
      final children = <Widget>[];
      for (var i = 0; i < options.length; i++) {
        final label = options[i];
        final selected = i == selectedIndex;
        if (i > 0) {
          children.add(SizedBox(width: SearchTheme.filterChip.spacing));
        }
        children.add(
          Expanded(
            child: GestureDetector(
              onTap: () {
                if (selected) return;
                onSelected(i);
                setState(() {});
                if (_query.isNotEmpty || _searchCommitted) _loadPosts();
              },
              child: Container(
                height: chipHeight,
                alignment: Alignment.center,
                padding: const EdgeInsets.symmetric(
                  horizontal: SearchTheme.filterPanelChipHorizontalPadding,
                  vertical: SearchTheme.filterPanelChipVerticalPadding,
                ),
                decoration: BoxDecoration(
                  color: selected
                      ? SearchTheme.searchAccent.withValues(alpha: 0.1)
                      : bg,
                  borderRadius: BorderRadius.circular(
                    SearchTheme.filterChip.borderRadius,
                  ),
                  border: Border.all(
                    color: selected
                        ? SearchTheme.searchAccent
                        : colors.common.divider,
                    width: selected
                        ? SearchTheme.filterChip.filterPanelSelectedBorderWidth
                        : SearchTheme.filterChip.filterPanelUnselectedBorderWidth,
                  ),
                ),
                child: Text(
                  label,
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: SearchTheme.filterChip.fontSize,
                    color: selected
                        ? SearchTheme.searchAccent
                        : onSurface.withValues(alpha: 0.75),
                    fontWeight: selected ? FontWeight.w500 : FontWeight.normal,
                  ),
                ),
              ),
            ),
          ),
        );
      }
      return Row(children: children);
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final panelInnerWidth =
            constraints.maxWidth -
            SearchTheme.filterPanel.padding.left -
            SearchTheme.filterPanel.padding.right;
        final chipWidth =
            (panelInnerWidth -
                (SearchTheme.filterChip.crossAxisCount - 1) *
                    SearchTheme.filterChip.spacing) /
            SearchTheme.filterChip.crossAxisCount;
        final chipHeight =
            chipWidth / SearchTheme.filterChip.childAspectRatio;

        return Container(
          width: double.infinity,
          padding: SearchTheme.filterPanel.padding,
          decoration: BoxDecoration(
            color: bg,
            border: Border(
              bottom: BorderSide(
                color: colors.common.divider,
                width: SearchTheme.filterPanel.bottomBorderWidth,
              ),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              sectionTitle('排序方式'),
              chipGrid(
                options: _sortOptions,
                selectedIndex: _selectedSortIndex,
                onSelected: (i) => _selectedSortIndex = i,
                chipHeight: chipHeight,
              ),
              SizedBox(height: SearchTheme.filterPanel.sectionSpacing),
              sectionTitle('发布时间'),
              chipGrid(
                options: _timeOptions,
                selectedIndex: _selectedTimeIndex,
                onSelected: (i) {
                  _selectedTimeIndex = i;
                  _customStart = null;
                  _customEnd = null;
                },
                chipHeight: chipHeight,
              ),
              SizedBox(height: SearchTheme.dateRange.topGap),
              _buildDateRangeRow(
                colors: colors,
                onSurface: onSurface,
                bg: bg,
                chipHeight: chipHeight,
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildDateRangeRow({
    required AppColors colors,
    required Color onSurface,
    required Color bg,
    required double chipHeight,
  }) {
    Widget chip({
      required String label,
      required DateTime? date,
      required VoidCallback onTap,
    }) {
      final selected = date != null;
      return Expanded(
        child: GestureDetector(
          onTap: onTap,
          child: Container(
            height: chipHeight,
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(
              vertical: SearchTheme.filterPanelChipVerticalPadding,
            ),
            decoration: BoxDecoration(
              color: selected
                  ? SearchTheme.searchAccent.withValues(alpha: 0.1)
                  : bg,
              borderRadius: BorderRadius.circular(
                SearchTheme.filterChip.borderRadius,
              ),
              border: Border.all(
                color: selected
                    ? SearchTheme.searchAccent
                    : colors.common.divider,
                width: selected
                    ? SearchTheme.filterChip.filterPanelSelectedBorderWidth
                    : SearchTheme.filterChip.filterPanelUnselectedBorderWidth,
              ),
            ),
            child: Text(
              date != null ? _formatDate(date) : label,
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: SearchTheme.filterChip.fontSize,
                color: selected
                    ? SearchTheme.searchAccent
                    : onSurface.withValues(alpha: 0.75),
                fontWeight: selected ? FontWeight.w500 : FontWeight.normal,
              ),
            ),
          ),
        ),
      );
    }

    return Row(
      children: [
        chip(
          label: '开始日期',
          date: _customStart,
          onTap: () => _pickDate(isStart: true),
        ),
        Padding(
          padding: EdgeInsets.symmetric(
            horizontal: SearchTheme.dateRange.chipSpacing,
          ),
          child: Text(
            SearchTheme.dateRange.middleText,
            style: TextStyle(
              fontSize: SearchTheme.filterChip.fontSize,
              color: onSurface.withValues(alpha: 0.6),
            ),
          ),
        ),
        chip(
          label: '结束日期',
          date: _customEnd,
          onTap: () => _pickDate(isStart: false),
        ),
      ],
    );
  }

  Widget _buildSearchHistory(AppColors colors, Color onSurface) {
    if (_query.isNotEmpty || _searchCommitted || _history.isEmpty) {
      return const SizedBox.shrink();
    }
    final chipBg = SearchTheme.chipBg(context);

    return Container(
      color: colors.common.surface,
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(
        SearchTheme.historySectionHorizontalPadding,
        SearchTheme.historySectionTopPadding,
        SearchTheme.historySectionHorizontalPadding,
        SearchTheme.historySectionBottomPadding,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Text(
                SearchTheme.history.title,
                style: TextStyle(
                  fontSize: SearchTheme.history.titleFontSize,
                  fontWeight: SearchTheme.history.titleFontWeight,
                  color: onSurface,
                ),
              ),
              const SizedBox(width: 8),
              IconButton(
                icon: Icon(
                  Icons.delete_outline,
                  size: SearchTheme.history.clearIconSize,
                  color: onSurface.withValues(
                    alpha: SearchTheme.history.clearIconAlpha,
                  ),
                ),
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(
                  minWidth: SearchTheme.historyIconButtonSize,
                  minHeight: SearchTheme.historyIconButtonSize,
                ),
                onPressed: _showClearHistoryConfirm,
              ),
            ],
          ),
          SizedBox(height: SearchTheme.history.titleChipGap),
          Wrap(
            spacing: SearchTheme.history.wrapSpacing,
            runSpacing: SearchTheme.history.wrapRunSpacing,
            children: _history.asMap().entries.map((entry) {
              final index = entry.key;
              final q = entry.value;
              final showDelete = _deletingIndex == index;
              return GestureDetector(
                onTap: () => _onHistoryTap(q),
                onLongPress: () => setState(() => _deletingIndex = index),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: SearchTheme.historyChipHorizontalPadding,
                    vertical: SearchTheme.historyChipVerticalPadding,
                  ),
                  decoration: BoxDecoration(
                    color: chipBg,
                    borderRadius: BorderRadius.circular(
                      SearchTheme.historyChip.borderRadius,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Text(
                        q,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: SearchTheme.historyChip.fontSize,
                          color: onSurface.withValues(
                            alpha: SearchTheme.historyChip.textAlpha,
                          ),
                        ),
                      ),
                      if (showDelete)
                        GestureDetector(
                          onTap: () => _deleteSingleHistory(q),
                          child: Padding(
                            padding: const EdgeInsets.only(left: 6),
                            child: Icon(
                              Icons.close,
                              size: 16,
                              color: onSurface.withValues(alpha: 0.6),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              );
            }).toList(),
          ),
        ],
      ),
    );
  }

  Widget _buildBody(AppColors colors) {
    if (_query.isEmpty && !_searchCommitted) {
      return const SizedBox.shrink();
    }
    if (_loading) {
      return const AppLoadingCenter(message: '加载中...');
    }
    if (_error != null) {
      return AppErrorState(message: _error!, onRetry: _loadPosts);
    }
    final posts = _posts;
    if (posts.isEmpty) {
      return const AppEmptyState(
        message: '没有找到相关帖子',
        icon: Icons.search_off_outlined,
      );
    }
    return ListView.builder(
      controller: _scrollController,
      padding: EdgeInsets.fromLTRB(
        LayoutTheme.list.paddingLeft,
        LayoutTheme.list.paddingTop,
        LayoutTheme.list.paddingRight,
        LayoutTheme.list.paddingBottom,
      ),
      itemCount: posts.length,
      itemBuilder: (_, index) {
        final post = posts[index];
        return PostCard(
          key: ValueKey(post.id),
          post: post,
          comments: _comments[post.id] ?? [],
          onNeedCommentRefresh: () => _onNeedCommentRefresh(post.id),
          onCommentCreated: (cmt) {
            setState(() {
              _comments[post.id] ??= [];
              _comments[post.id] = [..._comments[post.id]!, cmt];
            });
          },
        );
      },
    );
  }
}
