import 'dart:io';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';

import '../../api/versions/versions.api.dart';
import '../../api/core/api_config.dart';
import '../../models/version_info.model.dart';
import '../../theme/account/account_theme.dart';
import '../../theme/common/app_colors.dart';
import '../../theme/post/post_create_theme.dart';
import '../../theme/settings/settings_theme.dart';
import '../../widgets/app_toast.dart';

class VersionDetailPage extends StatefulWidget {
  final VersionInfo version;

  const VersionDetailPage({super.key, required this.version});

  @override
  State<VersionDetailPage> createState() => _VersionDetailPageState();
}

class _VersionDetailPageState extends State<VersionDetailPage> {
  static const _installChannel = MethodChannel('treehole/apk_install');
  static const _downloadTimeout = Duration(minutes: 5);

  bool _downloading = false;

  Future<String?> _getApkUrl() async {
    final v = widget.version;
    if (!RegExp(r'^[0-9]+\.[0-9]+\.[0-9]+$').hasMatch(v.versionNumber)) {
      return null;
    }
    final configured = v.downloadUrl.trim();
    if (configured.isNotEmpty &&
        Uri.tryParse(configured)?.path.toLowerCase().endsWith('.apk') == true) {
      return configured;
    }
    final root = ApiConfig.apkReleaseBase.replaceFirst(RegExp(r'/+$'), '');
    final base = configured.isEmpty
        ? '$root/v${v.versionNumber}/'
        : configured.endsWith('/')
        ? configured
        : '$configured/';

    if (Platform.isAndroid) {
      final info = await DeviceInfoPlugin().androidInfo;
      final abis = info.supportedAbis;
      const priority = ['arm64-v8a', 'armeabi-v7a', 'x86_64'];
      for (final abi in priority) {
        if (abis.contains(abi)) {
          return '${base}treehole-v${v.versionNumber}-$abi.apk';
        }
      }
    }
    return '${base}treehole-v${v.versionNumber}-all.apk';
  }

  void _toast(String message) {
    if (!mounted) return;
    showAppToast(
      context,
      message: message,
      duration: const Duration(seconds: 5),
    );
  }

  Future<bool> _ensureInstallAllowed() async {
    if (!Platform.isAndroid) return true;
    try {
      final allowed = await _installChannel.invokeMethod<bool>(
        'canRequestPackageInstalls',
      );
      if (allowed == true) return true;
    } catch (e) {
      debugPrint('[VersionDetail] canRequestPackageInstalls: $e');
    }

    if (!mounted) return false;
    final colors = Theme.of(context).extension<AppColors>()!;
    final onSurface = Theme.of(context).colorScheme.onSurface;
    final go = await showDialog<bool>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: colors.common.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AccountTheme.dialog.radius),
        ),
        child: Padding(
          padding: const EdgeInsets.all(AccountTheme.dialogPadding),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '请允许本应用「安装未知应用」，否则无法完成更新。打开设置后请开启开关，再返回重试。',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: AccountTheme.dialog.messageFontSize,
                  height: AccountTheme.dialog.messageLineHeight,
                  color: onSurface,
                ),
              ),
              const SizedBox(height: AccountTheme.dialogActionsTopGap),
              Row(
                children: [
                  Expanded(
                    child: SizedBox(
                      height: AccountTheme.dialog.actionHeight,
                      child: TextButton(
                        onPressed: () => Navigator.of(ctx).pop(false),
                        style: TextButton.styleFrom(
                          foregroundColor: onSurface.withValues(
                            alpha: AccountTheme.dialog.cancelTextAlpha,
                          ),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          padding: const EdgeInsets.symmetric(
                            horizontal: AccountTheme.dialogActionHPadding,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(
                              AccountTheme.dialog.actionRadius,
                            ),
                          ),
                          textStyle: const TextStyle(
                            fontSize: AccountTheme.dialogActionFontSize,
                          ),
                        ),
                        child: const Text('取消'),
                      ),
                    ),
                  ),
                  const SizedBox(width: AccountTheme.dialogActionGap),
                  Expanded(
                    child: SizedBox(
                      height: AccountTheme.dialog.actionHeight,
                      child: ElevatedButton(
                        onPressed: () => Navigator.of(ctx).pop(true),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: colors.postCreate.submitBg,
                          foregroundColor: colors.postCreate.submitText,
                          elevation: 0,
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          padding: const EdgeInsets.symmetric(
                            horizontal: AccountTheme.dialogActionHPadding,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(
                              AccountTheme.dialog.actionRadius,
                            ),
                          ),
                          textStyle: const TextStyle(
                            fontSize: AccountTheme.dialogActionFontSize,
                          ),
                        ),
                        child: const Text('去设置'),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (go != true) return false;

    try {
      await _installChannel.invokeMethod('openUnknownAppSettings');
    } catch (e) {
      debugPrint('[VersionDetail] openUnknownAppSettings: $e');
      _toast('无法打开设置，请手动在系统设置中允许安装未知应用');
      return false;
    }
    _toast('开启权限后请再点一次「更新」');
    return false;
  }

  Future<void> _install() async {
    if (_downloading) return;
    setState(() => _downloading = true);
    try {
      if (!await _ensureInstallAllowed()) return;

      final url = await _getApkUrl();
      if (url == null) {
        _toast('未配置下载地址');
        return;
      }
      debugPrint('[VersionDetail] 开始下载: $url');

      final dir = await getApplicationDocumentsDirectory();
      final file = File('${dir.path}/treehole_update.apk');
      await _downloadToFile(url, file);
      if (!mounted) return;

      final result = await OpenFilex.open(
        file.path,
        type: 'application/vnd.android.package-archive',
      );
      debugPrint(
        '[VersionDetail] OpenFilex type=${result.type} message=${result.message}',
      );
      if (result.type == ResultType.done) {
        _toast('已打开安装界面，请确认安装');
      } else {
        _toast(result.message.isNotEmpty ? result.message : '无法打开安装包');
      }
    } catch (e, st) {
      debugPrint('[VersionDetail] 更新失败: $e\n$st');
      _toast('更新失败：$e');
    } finally {
      if (mounted) setState(() => _downloading = false);
    }
  }

  Future<void> _downloadToFile(String url, File file) =>
      VersionsApi.download(url, file, _downloadTimeout);

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<AppColors>()!;
    final isCurrent =
        widget.version.versionNumber == VersionInfo.currentVersion;

    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      body: Column(
        children: [
          Container(
            color: colors.postCreate.topBarBg,
            child: SafeArea(
              bottom: false,
              child: SizedBox(
                height: SettingsTheme.settingsBarHeight,
                child: Row(
                  children: [
                    IconButton(
                      icon: Icon(
                        Icons.arrow_back,
                        color: colors.common.barText,
                      ),
                      onPressed: () => Navigator.pop(context),
                    ),
                    Expanded(
                      child: Text(
                        'v${widget.version.versionNumber} ${widget.version.title}',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w500,
                          color: colors.common.barText,
                        ),
                      ),
                    ),
                    Padding(
                      padding: EdgeInsets.only(
                        right: PostCreateTheme.postCreate.submitMarginRight,
                      ),
                      child: SizedBox(
                        height: PostCreateTheme.submit.height,
                        child: ElevatedButton(
                          onPressed: isCurrent || _downloading
                              ? null
                              : _install,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: colors.postCreate.submitBg,
                            foregroundColor: colors.postCreate.submitText,
                            elevation: 0,
                            minimumSize: Size.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            padding: EdgeInsets.symmetric(
                              horizontal: PostCreateTheme.submit.horizontalPadding,
                              vertical: 0,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(
                                PostCreateTheme.submit.radius,
                              ),
                            ),
                            textStyle: TextStyle(
                              fontSize: PostCreateTheme.submit.fontSize,
                            ),
                          ),
                          child: Text(
                            isCurrent
                                ? '已是最新'
                                : _downloading
                                ? '下载中...'
                                : '更新',
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Text(
                widget.version.description.isNotEmpty
                    ? widget.version.description
                    : '暂无详细说明',
                style: TextStyle(
                  fontSize: 15,
                  color: colors.common.onSurface,
                  height: 1.7,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
