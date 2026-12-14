import '../core/api_client.dart';

typedef DeviceBinding = ({
  int id,
  int deviceId,
  String name,
  bool current,
  String status,
  String? platform,
  DateTime? lastSeen,
});
typedef DeviceAccount = ({int id, String name, bool current, String? avatar});
typedef DeviceSession = ({
  int id,
  int? deviceId,
  String? name,
  String? platform,
  bool current,
  DateTime lastSeen,
});

abstract final class DeviceApi {
  static Future<List<DeviceBinding>> bindings() async {
    final data = await ApiClient.get('/user/v1/device/bindings', signed: true);
    return [
      for (final row in data['bindings'] as List)
        (
          id: row['binding_id'] as int,
          deviceId: row['device_id'] as int,
          name:
              (row['device_display_name'] ??
                      row['device_name'] ??
                      row['platform'] ??
                      '未知设备')
                  as String,
          current: row['is_current'] as bool,
          status: row['status'] as String,
          platform: row['platform'] as String?,
          lastSeen: DateTime.tryParse(row['last_seen_at']?.toString() ?? ''),
        ),
    ];
  }

  static Future<List<DeviceAccount>> accounts() async {
    final data = await ApiClient.get('/user/v1/device/accounts', signed: true);
    return [
      for (final row in data['users'] as List)
        (
          id: row['user_id'] as int,
          name: row['user_display_id'] as String? ?? '未命名',
          current: row['is_current'] as bool,
          avatar: row['avatar_url'] as String?,
        ),
    ];
  }

  static Future<List<DeviceSession>> sessions() async {
    final data = await ApiClient.get('/user/v1/device/sessions', signed: true);
    return [
      for (final row in data['sessions'] as List)
        (
          id: row['id'] as int,
          deviceId: row['device_id'] as int?,
          name: row['device_name'] as String?,
          platform: row['platform'] as String?,
          current: row['is_current'] as bool,
          lastSeen: DateTime.parse(row['last_seen_at'] as String),
        ),
    ];
  }

  static Future<bool> unbind(int bindingId) async =>
      (await ApiClient.post('/user/v1/device/unbind', {
            'binding_id': bindingId,
          }, signed: true))['is_current']
          as bool;
  static Future<void> rename(int bindingId, String name) async {
    await ApiClient.post('/user/binding/rename', {
      'id': bindingId,
      'new_name': name,
    }, signed: true);
  }
}
