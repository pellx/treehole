import 'package:flutter/material.dart';

import '../models/version_info.model.dart';
import '../theme/common/app_colors.dart';
import '../theme/post/post_card_theme.dart';
import '../theme/settings/settings_theme.dart';

class VersionCard extends StatelessWidget {
  final VersionInfo version;
  final bool isLatest;
  final VoidCallback? onTap;

  const VersionCard({super.key, required this.version, this.isLatest = false, this.onTap});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<AppColors>()!;

    return GestureDetector(
      onTap: onTap,
      child: Padding(
      padding: EdgeInsets.only(bottom: SettingsTheme.versionCard.bottomMargin),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Padding(
                padding: EdgeInsets.only(left: SettingsTheme.versionCard.versionPaddingLeft),
                child: Text(
                  'v${version.versionNumber}',
                  style: TextStyle(
                    fontSize: SettingsTheme.versionCard.versionFontSize,
                    fontWeight: FontWeight.bold,
                    color: colors.versionCard.version,
                  ),
                ),
              ),
              if (isLatest) ...[
                SizedBox(width: SettingsTheme.versionCard.badgeGap),
                Container(
                  padding: EdgeInsets.symmetric(
                    horizontal: SettingsTheme.versionCard.badgeHPadding,
                    vertical: SettingsTheme.versionCard.badgeVPadding,
                  ),
                  decoration: BoxDecoration(
                    color: colors.versionCard.badgeBg,
                    borderRadius: BorderRadius.circular(SettingsTheme.versionCard.badgeRadius),
                  ),
                  child: Text(
                    'New',
                    style: TextStyle(
                      fontSize: SettingsTheme.versionCard.badgeFontSize,
                      color: colors.versionCard.badgeText,
                    ),
                  ),
                ),
              ],
            ],
          ),
          SizedBox(height: SettingsTheme.versionCard.rowToBoxGap),
          Container(
            width: double.infinity,
            constraints: BoxConstraints(maxHeight: SettingsTheme.versionCard.maxHeight),
            decoration: BoxDecoration(
              color: colors.versionCard.boxBg,
              borderRadius: BorderRadius.circular(PostCardTheme.card.borderRadius),
              border: isLatest
                  ? Border.all(color: colors.versionCard.latestBorder, width: SettingsTheme.versionCard.latestBorderWidth)
                  : null,
            ),
            padding: EdgeInsets.all(SettingsTheme.versionCard.boxPadding),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (version.title.isNotEmpty)
                  Padding(
                    padding: EdgeInsets.only(left: SettingsTheme.versionCard.titlePaddingLeft),
                    child: Text(
                      version.title,
                      style: TextStyle(
                        fontSize: SettingsTheme.versionCard.titleFontSize,
                        fontWeight: FontWeight.w600,
                        color: colors.versionCard.title,
                      ),
                    ),
                  ),
                if (version.log.isNotEmpty) ...[
                  if (version.title.isNotEmpty) SizedBox(height: SettingsTheme.versionCard.titleLogGap),
                  Text(
                    version.log,
                    maxLines: SettingsTheme.versionCard.logMaxLines,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: SettingsTheme.versionCard.logFontSize,
                      color: colors.versionCard.log,
                      height: 1.5,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
      ),
    );
  }
}
