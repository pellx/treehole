import 'package:flutter/material.dart';

import '../../api/versions/versions.api.dart';
import '../../models/version_info.model.dart';
import '../../storage/version.storage.dart';
import '../../theme/common/app_colors.dart';
import '../../theme/post/post_card_theme.dart';
import '../../widgets/app_app_bar.dart';
import '../../widgets/version_card.dart';
import 'version_detail_page.dart';

class VersionPage extends StatefulWidget {
  const VersionPage({super.key});

  @override
  State<VersionPage> createState() => _VersionPageState();
}

class _VersionPageState extends State<VersionPage> {
  List<VersionInfo> _versions = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final cached = VersionStorage.getCachedVersions();
    if (cached.isNotEmpty && mounted) {
      setState(() {
        _versions = cached;
        _loading = false;
      });
    }
    final remote = await VersionsApi.getAllVersions();
    if (mounted) {
      if (remote.isNotEmpty) {
        await VersionStorage.saveVersions(remote);
        setState(() {
          _versions = remote;
          _loading = false;
          _error = null;
        });
      } else if (cached.isEmpty) {
        setState(() {
          _loading = false;
          _error = '加载失败';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<AppColors>()!;

    Widget content;
    if (_loading) {
      content = const Center(child: CircularProgressIndicator());
    } else if (_error != null) {
      content = Center(
        child: Text(
          _error!,
          style: TextStyle(color: colors.common.trailingIcon),
        ),
      );
    } else if (_versions.isEmpty) {
      content = Center(
        child: Text(
          '暂无版本记录',
          style: TextStyle(color: colors.common.trailingIcon),
        ),
      );
    } else {
      content = ListView.builder(
        padding: const EdgeInsets.symmetric(
          horizontal: PostCardTheme.cardHPadding,
          vertical: 12,
        ),
        itemCount: _versions.length,
        itemBuilder: (_, i) => VersionCard(
          version: _versions[i],
          isLatest: i == 0,
          onTap: () => Navigator.push(
            context,
            PageRouteBuilder(
              pageBuilder: (_, __, ___) =>
                  VersionDetailPage(version: _versions[i]),
              transitionsBuilder: (_, animation, __, child) => SlideTransition(
                position:
                    Tween<Offset>(
                      begin: const Offset(0, 1),
                      end: Offset.zero,
                    ).animate(
                      CurvedAnimation(parent: animation, curve: Curves.easeOut),
                    ),
                child: child,
              ),
              transitionDuration: const Duration(milliseconds: 300),
            ),
          ),
        ),
      );
    }

    return AppScaffold(title: '版本更新', body: content);
  }
}
