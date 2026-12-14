/// 一个固定偏移的时区选项（暂不考虑夏令时）。
class Timezone {
  final String name;
  final String label;
  final double offsetHours;

  const Timezone({
    required this.name,
    required this.label,
    required this.offsetHours,
  });

  Duration get offset => Duration(minutes: (offsetHours * 60).round());
}
