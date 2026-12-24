typedef DeviceBinding = ({
  int id,
  int deviceId,
  String name,
  bool current,
  String status,
  String? platform,
  String? deviceModel,
  String? systemVersion,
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
