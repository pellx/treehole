import 'package:flutter/material.dart';

import '../../api/core/api_exception.dart';
import '../../api/user/device.api.dart';
import '../../models/account/device.model.dart';
import '../../services/account/session.service.dart';
import '../../widgets/account/account_card.dart';
import '../../widgets/app_app_bar.dart';
import '../../widgets/app_confirm_dialog.dart';
import '../../widgets/app_toast.dart';
import 'register_page.dart';

class SwitchAccountPage extends StatefulWidget {
  const SwitchAccountPage({super.key});
  @override
  State<SwitchAccountPage> createState() => _SwitchAccountPageState();
}

class _SwitchAccountPageState extends State<SwitchAccountPage> {
  late Future<List<DeviceAccount>> _accounts = DeviceApi.accounts();
  bool _busy = false;
  Future<void> _login() async {
    final ok = await Navigator.of(
      context,
    ).push<bool>(MaterialPageRoute(builder: (_) => const RegisterPage()));
    if (ok == true && mounted) Navigator.pop(context);
  }

  Future<void> _switch(DeviceAccount a) async {
    if (_busy || a.current) return;
    if (await showAppConfirmDialog(context, message: '切换到「${a.name}」？') !=
            true ||
        !mounted) {
      return;
    }
    _busy = true;
    try {
      await SessionService.instance.switchAccount(a.id);
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (!mounted) return;
      if (e is ApiException && e.status == 401) {
        await _login();
      } else {
        showAppToast(context, message: e.toString());
      }
    } finally {
      _busy = false;
    }
  }

  @override
  Widget build(BuildContext context) => AppScaffold(
    title: '账户切换',
    body: FutureBuilder<List<DeviceAccount>>(
      future: _accounts,
      builder: (context, s) => ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (s.hasError)
            TextButton(
              onPressed: () => setState(() {
                _accounts = DeviceApi.accounts();
              }),
              child: Text('${s.error}，点击重试'),
            ),
          if (s.hasData)
            for (final a in s.data!)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: AccountCard(
                  data: AccountCardData(
                    userId: a.id,
                    displayId: a.name,
                    isCurrent: a.current,
                  ),
                  onTap: () => _switch(a),
                ),
              ),
          TextButton(onPressed: _login, child: const Text('登录其他账户')),
        ],
      ),
    ),
  );
}
