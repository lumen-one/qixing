import '../domain/logbook.dart';

/// 界面上的日期/段文案（`app-home.md`、日签 sheet）。
///
/// 只放"怎么读"：月份节头、星期、日行日期、段起止。时间（`18:00`）仍走
/// `ui/time_format.dart`，这里不另造一套——`dialogs/` 与 `shells/` 都从这拿，
/// 所以它住在 `ui/` 根，不归某一类页面。

const List<String> _weeks = ['一', '二', '三', '四', '五', '六', '日'];

String weekdayLabel(DateTime d) => '周${_weeks[d.weekday - 1]}';

/// 一天里的写法（`11月26日`）：首屏一行要塞「日期 周几 · 完成 N 件」，
/// 日期里那两个字之间的空格会让段卡折行，所以紧凑写。
String monthDayLabel(DateTime d) => '${d.month}月${d.day}日';

/// 月份节头的月份部分：今年只写 `11 月`，跨年写成 `2025 年 11 月`。
String monthLabel(DateTime month, {DateTime? now}) {
  final ref = now ?? DateTime.now();
  return month.year == ref.year
      ? '${month.month} 月'
      : '${month.year} 年 ${month.month} 月';
}

/// 一天怎么读：今天带前缀，其余只写月日与星期。
String dayTitle(DateTime d, {DateTime? now}) {
  final ref = now ?? DateTime.now();
  final isToday =
      d.year == ref.year && d.month == ref.month && d.day == ref.day;
  final label = '${monthDayLabel(d)} · ${weekdayLabel(d)}';
  if (isToday) return '今天 · $label';
  // 跨年时详情页/AppBar 也要能认出是哪一年（首页的日行有月份节头兜着）。
  return d.year == ref.year ? label : '${d.year} 年 $label';
}

/// 段起止日：同一天只写一个日期；跨年才带年。
String segmentRange(LogSegment s) {
  if (isSameDay(s.start, s.end)) return monthDayLabel(s.start);
  if (s.start.year == s.end.year) {
    return '${monthDayLabel(s.start)} – ${monthDayLabel(s.end)}';
  }
  return '${s.start.year}年${monthDayLabel(s.start)} – '
      '${s.end.year}年${monthDayLabel(s.end)}';
}
