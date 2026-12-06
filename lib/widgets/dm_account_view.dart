import 'package:flutter/material.dart';

import '../services/account_display.dart';
import '../services/phone_account_store.dart';
import 'app_app_bar.dart';

/// A message route remains tied to the account that opened it.
class DmAccountView extends StatefulWidget {
  final String accountKey;
  final Widget child;

  const DmAccountView({
    super.key,
    required this.accountKey,
    required this.child,
  });

  @override
  State<DmAccountView> createState() => _DmAccountViewState();
}

class _DmAccountViewState extends State<DmAccountView> {
  bool _closed = false;
  bool _confirmed = false;

  @override
  void initState() {
    super.initState();
    accountDisplayEpoch.addListener(_checkAccount);
    _checkAccount();
  }

  Future<void> _checkAccount() async {
    if (_closed) return;
    final epoch = accountDisplayEpoch.value;
    var matches = false;
    try {
      final account = await PhoneAccountStore.current();
      matches =
          account != null && widget.accountKey == 'user:${account.userId}';
    } catch (_) {
      // Keep private content hidden if the current account cannot be read.
    }
    if (!mounted || epoch != accountDisplayEpoch.value || _closed) return;
    if (!matches || !_confirmed) {
      setState(() {
        _confirmed = matches;
        _closed = !matches;
      });
    }
  }

  @override
  void dispose() {
    accountDisplayEpoch.removeListener(_checkAccount);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_confirmed) return widget.child;
    return AppScaffold(
      title: '消息',
      body: _closed
          ? const Center(child: Text('当前账号已变化或不可用，请返回消息页'))
          : const SizedBox.shrink(),
    );
  }
}
