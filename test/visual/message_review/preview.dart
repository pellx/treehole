// 消息设计预览只使用内存样本，独立于登录、存储和消息同步。
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:treehole/theme/common/app_colors.dart';
import 'package:treehole/widgets/app_app_bar.dart';
import 'package:treehole/widgets/app_empty_state.dart';

import 'chat.dart';
import 'inbox.dart';
import 'settings.dart';

void main() => runApp(const ReviewApp());

class ReviewApp extends StatefulWidget {
  const ReviewApp({super.key, this.dark = false, this.fontFamily});

  final bool dark;
  final String? fontFamily;

  @override
  State<ReviewApp> createState() => _ReviewAppState();
}

class _ReviewAppState extends State<ReviewApp> {
  late bool _dark = widget.dark;

  ThemeData _theme(bool dark) {
    final colors = dark ? AppColors.dark : AppColors.light;
    final common = colors.common;
    return ThemeData(
      platform: TargetPlatform.android,
      fontFamily: widget.fontFamily,
      colorScheme: (dark ? const ColorScheme.dark() : const ColorScheme.light())
          .copyWith(
            primary: common.green,
            surface: common.surface,
            onSurface: common.onSurface,
          ),
      scaffoldBackgroundColor: common.background,
      bottomSheetTheme: BottomSheetThemeData(
        modalBackgroundColor: common.surface,
      ),
      extensions: [colors],
    );
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: '树通 · 消息离线预览',
    debugShowCheckedModeBanner: false,
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    supportedLocales: const [Locale('zh', 'CN')],
    themeMode: _dark ? ThemeMode.dark : ThemeMode.light,
    theme: _theme(false),
    darkTheme: _theme(true),
    scrollBehavior: const MaterialScrollBehavior().copyWith(
      dragDevices: {...PointerDeviceKind.values},
      scrollbars: false,
    ),
    builder: (context, child) => CallbackShortcuts(
      bindings: {
        const SingleActivator(
          LogicalKeyboardKey.keyD,
          control: true,
          includeRepeats: false,
        ): () =>
            setState(() => _dark = !_dark),
      },
      child: child!,
    ),
    home: const _MessagePreview(),
  );
}

class _MessagePreview extends StatefulWidget {
  const _MessagePreview();

  @override
  State<_MessagePreview> createState() => _MessagePreviewState();
}

class _MessagePreviewState extends State<_MessagePreview> {
  final _mailbox = ReviewMailbox();
  final _preferences = ReviewPreferences();

  @override
  void dispose() {
    _mailbox.notices.dispose();
    super.dispose();
  }

  void _blocked() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (page) => AppScaffold(
          title: '黑名单',
          appBarBackgroundColor: Theme.of(page).colorScheme.surface,
          body: StatefulBuilder(
            builder: (context, refresh) {
              final blocked = _mailbox.threads.where((t) => t.blocked);
              if (blocked.isEmpty) {
                return const AppEmptyState(
                  message: '黑名单里还没有人',
                  icon: Icons.person_off_outlined,
                );
              }
              return SafeArea(
                top: false,
                child: ListView(
                  children: [
                    for (final thread in blocked)
                      ListTile(
                        leading: CircleAvatar(
                          backgroundImage: AssetImage(thread.avatar),
                        ),
                        title: Text(thread.name),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () async {
                          await Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) =>
                                  ReviewChatSettings(thread: thread),
                            ),
                          );
                          if (context.mounted) refresh(() {});
                        },
                      ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  Future<void> _messageSettings() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ReviewMessageSettings(
          preferences: _preferences,
          onBlocked: _blocked,
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  // 只在独立预览的消息主页模拟新公告，不启动真实登录、定时器或推送。
  void _newAnnouncement() {
    if (ModalRoute.of(context)?.isCurrent != true) return;
    const title = '校园摄影展今晚开放';
    final now = DateTime.now();
    final login = _mailbox.notices.signedInAt;
    final fresh = _mailbox.notices.receiveAnnouncement(
      id: 'photo-exhibition',
      // 即使模拟时钟未走动，本快捷键模拟的也是登录后发布的新公告。
      publishedAt: now.isAfter(login)
          ? now
          : login.add(const Duration(microseconds: 1)),
      title: title,
      text: '今晚 19:00，老礼堂一楼展厅将开放校园摄影展，欢迎前来观展。',
    );
    if (!fresh) return;
    setState(() {});
    if (_preferences.alertForAnnouncements) {
      ScaffoldMessenger.of(context)
        ..removeCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text('新公告 · $title')));
    }
  }

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
    bindings: {
      const SingleActivator(
        LogicalKeyboardKey.keyN,
        control: true,
        includeRepeats: false,
      ): _newAnnouncement,
    },
    child: Focus(
      autofocus: true,
      child: ReviewInbox(
        mailbox: _mailbox,
        notify: _preferences.notify,
        onSettings: _messageSettings,
        onChange: setState,
      ),
    ),
  );
}
