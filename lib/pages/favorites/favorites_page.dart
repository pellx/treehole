import 'package:flutter/material.dart';

import '../../widgets/app_app_bar.dart';
import '../../widgets/app_empty_state.dart';
import '../../widgets/page_prompt.dart';

class FavoritesPage extends StatelessWidget {
  const FavoritesPage({super.key});

  @override
  Widget build(BuildContext context) {
    return const AppScaffold(
      title: '收藏',
      body: PagePrompt(
        child: AppEmptyState(message: '收藏功能即将上线', icon: Icons.star_border),
      ),
    );
  }
}
