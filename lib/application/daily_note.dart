import '../domain/logbook.dart';
import '../domain/schedule.dart';
import '../domain/task.dart';
import 'today_view.dart';

/// **每天一句话（日签）的提醒**（ui-interaction.md §7.2 / 决定卡 2026-11-28）：
/// 设定时刻只在"那一天还没写日签"时响一次。
///
/// 它走站点表，是 `ReminderDispatcher` 的第五个提醒源——与编排、每日收尾一样，
/// 站点 id 不对应任何任务，查不到是正常的。仿 `plan|` / `daily|` 的前缀，这个串
/// 只在挂闹钟那一趟里认人，不落盘、不进任务文件。
const String dailyNotePrefix = 'note|';

String dailyNoteId(DateTime day) => '$dailyNotePrefix${dayMark(day)}';

bool isNoteStationId(String id) => id.startsWith(dailyNotePrefix);

/// 站点 id → 要提醒的那一天；认不出 → null。
DateTime? dailyNoteDayOf(String id) {
  if (!isNoteStationId(id)) return null;
  final raw = id.substring(dailyNotePrefix.length);
  final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(raw);
  if (m == null) return null;
  return DateTime(
    int.parse(m.group(1)!),
    int.parse(m.group(2)!),
    int.parse(m.group(3)!),
  );
}

/// 一次日签提醒的定稿：站点 id、到点时刻与文案。
class DailyNoteReminder {
  final String id;

  /// 下一次设定时刻（今天还没到就是今天，过了或今天已写就排明天）。
  final DateTime at;

  /// 这一站是不是"今天"那一站。**只有今天那一站带数字**：明天的站在挂站时还
  /// 不知道明天会完成几件，跨日借今天的快照会报出昨天的数。
  final bool isToday;

  final String title;

  final String? body;

  const DailyNoteReminder({
    required this.id,
    required this.at,
    required this.isToday,
    required this.title,
    this.body,
  });
}

/// 排下一次日签提醒：从今天起找到第一个"时刻还没到、那天又没写"的日子。
///
/// 今天已经写了 → 直接排明天（明天的站不带数字）；今天过了点还没写 → 过点不补，
/// 也排明天。找不到（未来几天都写过了）→ null。
DailyNoteReminder? buildDailyNoteReminder({
  required LogBook book,
  required List<Task> tasks,
  required ScheduleResult? schedule,
  required DateTime now,
  required int minutesOfDay,
  ScheduleMode scheduleMode = ScheduleMode.standard,
  int horizonDays = 7,
}) {
  final hour = minutesOfDay ~/ 60;
  final minute = minutesOfDay % 60;
  for (var i = 0; i <= horizonDays; i++) {
    final at = DateTime(now.year, now.month, now.day + i, hour, minute);
    if (!at.isAfter(now)) continue;
    final day = dayOf(at);
    final note = book.noteOf(day);
    if (note != null && note.text.isNotEmpty) continue;
    if (i == 0) {
      return _todayReminder(
        day: day,
        at: at,
        tasks: tasks,
        schedule: schedule,
        scheduleMode: scheduleMode,
      );
    }
    return DailyNoteReminder(
      id: dailyNoteId(day),
      at: at,
      isToday: false,
      title: '今天过完了，记一句',
    );
  }
  return null;
}

/// 到点那一刻现算（桌面 Timer 只回传站点 id、没有草案可照）：只报今天。
/// 今天已经写了 → null，什么也不弹。
DailyNoteReminder? buildDailyNoteNow({
  required LogBook book,
  required List<Task> tasks,
  required ScheduleResult? schedule,
  required DateTime now,
  ScheduleMode scheduleMode = ScheduleMode.standard,
}) {
  final day = dayOf(now);
  final note = book.noteOf(day);
  if (note != null && note.text.isNotEmpty) return null;
  return _todayReminder(
    day: day,
    at: now,
    tasks: tasks,
    schedule: schedule,
    scheduleMode: scheduleMode,
  );
}

/// 今天那一站：报今天的账。完成数按 `completedAt` 落在同一天算，剩余数 =
/// 今日页的编号条目（与每日收尾同一口径）。
DailyNoteReminder _todayReminder({
  required DateTime day,
  required DateTime at,
  required List<Task> tasks,
  required ScheduleResult? schedule,
  required ScheduleMode scheduleMode,
}) {
  final done = buildCompletedView(tasks: tasks, now: at).today.length;
  final left = buildTodayView(
    tasks: tasks,
    schedule: schedule,
    now: at,
    scheduleMode: scheduleMode,
  ).count;
  return DailyNoteReminder(
    id: dailyNoteId(day),
    at: at,
    isToday: true,
    title: '今天完成 $done 件，还剩 $left 件',
    body: '睡前记一句今天',
  );
}
