abstract final class ServerTime {
  static const double serverOffsetHours = 8;

  /// 解析 API 返回的时间字符串。无时区时按服务器本地时区解析。
  static DateTime? parse(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    final dt = DateTime.tryParse(raw);
    if (dt == null) return null;
    if (dt.isUtc) return dt;
    return toUtc(dt);
  }

  static DateTime toUtc(DateTime serverLocal) {
    final serverOffset = Duration(minutes: (serverOffsetHours * 60).round());
    return DateTime.utc(
      serverLocal.year,
      serverLocal.month,
      serverLocal.day,
      serverLocal.hour,
      serverLocal.minute,
      serverLocal.second,
      serverLocal.millisecond,
      serverLocal.microsecond,
    ).subtract(serverOffset);
  }
}
