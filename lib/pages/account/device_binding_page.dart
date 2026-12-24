import 'package:flutter/material.dart';

import '../../api/user/device.api.dart';
import '../../models/account/device.model.dart';
import '../../services/account/session.service.dart';
import '../../widgets/account/device_card.dart';
import '../../widgets/app_app_bar.dart';
import '../../widgets/app_toast.dart';

class DeviceBindingPage extends StatefulWidget {
  const DeviceBindingPage({super.key});
  @override
  State<DeviceBindingPage> createState() => _DeviceBindingPageState();
}

class _DeviceBindingPageState extends State<DeviceBindingPage> {
  late Future<List<DeviceBinding>> _devices = DeviceApi.bindings();
  bool _busy = false;
  Future<void> _change(DeviceBinding item, {String? name}) async {
    if (_busy) return;
    _busy = true;
    try {
      if (name != null) {
        await DeviceApi.rename(item.id, name);
      } else if (await DeviceApi.unbind(item.id)) {
        await SessionService.instance.forgetCurrent();
        if (mounted) Navigator.pop(context);
        return;
      }
      if (mounted) {
        setState(() {
          _devices = DeviceApi.bindings();
        });
      }
    } catch (e) {
      if (mounted) showAppToast(context, message: e.toString());
    } finally {
      _busy = false;
    }
  }

  @override
  Widget build(BuildContext context) => AppScaffold(
    title: '设备绑定',
    body: FutureBuilder<List<DeviceBinding>>(
      future: _devices,
      builder: (context, s) {
        if (s.hasError) {
          return Center(
            child: TextButton(
              onPressed: () => setState(() {
                _devices = DeviceApi.bindings();
              }),
              child: Text('${s.error}，点击重试'),
            ),
          );
        }
        if (!s.hasData) return const Center(child: CircularProgressIndicator());
        final devices = s.data!.where((e) => e.status != 'unbound');
        if (devices.isEmpty) return const Center(child: Text('暂无绑定设备'));
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            for (final item in devices)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: DeviceCard(
                  key: ValueKey(item.id),
                  data: DeviceCardData(
                    displayName: item.name,
                    platform: item.platform,
                    deviceModel: item.deviceModel,
                    systemVersion: item.systemVersion,
                    lastSeen: item.lastSeen,
                    isCurrent: item.current,
                  ),
                  onRenameSubmit: (name) => _change(item, name: name),
                  onDelete: () => _change(item),
                ),
              ),
          ],
        );
      },
    ),
  );
}
