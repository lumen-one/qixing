import '../domain/logbook.dart';
import '../domain/task.dart';
import 'day_history.dart';
import 'today_view.dart';

/// App 首页时间流与月度回顾的**纯查询**（见 `docs/panels/app-home.md`）。
///
/// 这一层只做排序、折叠与计数：给月份、日签、记录段、任务和"今天"，产出一张
/// 可以直接渲染的平铺条目表。UI 不重排、不重新判断"这段算不算进行中"。
///
/// 口径（见 `docs/panels/app-home.md`）：
/// - 首页第一条恒为 [TimelineMonthCard]：本月 + 目标 + 今天；
/// - **段按结束日落位**；`end >= 今天` 且 `start <= 今天` 的段是"进行中"，排在本月卡
///   之后、本月其余条目之前，**不占任何月份分隔**；
/// - **今天的内容归今天卡**：段内展开的行不含今天；
/// - **段里的日签与完成件都归段管**：段内那天的字与完成的件都进段卡的行，不出日行；
/// - **历史日有日签、完成件或未完成快照**才出行，段内的日期由段卡接管；
/// - **往月靠 [TimelineMonthDivider]**：出现条件是那个月有日行、有段卡、或写了目标；
/// - 未来数据（未来日签、未来开始的段）不进时间流，也不进月度回顾。

/// 一条时间流条目。UI 只按运行时类型渲染，不再算顺序。
sealed class TimelineItem {
  const TimelineItem();

  /// 排序/滚动定位用的日期：本月卡是今天，日行是那天，段卡是本段结束日（进行中的段
  /// 用今天），月份分隔是当月 1 日。
  DateTime get date;
}

/// 本月卡：首页第一条，月名 + 月目标 + 今天卡。它同时是"月度回顾"的入口。
class TimelineMonthCard extends TimelineItem {
  final DateTime month;

  /// 这个月的目标一句（= `记录.md` 的月记）；没写 → 空串。
  final String goal;

  /// 含今天到月底还有几天（最后一天 = 1）。
  final int daysLeft;

  /// 本月已过的比例（0–1），画目标卡那条时间进度条。
  final double elapsed;

  final TimelineToday today;

  const TimelineMonthCard({
    required this.month,
    required this.goal,
    required this.daysLeft,
    required this.elapsed,
    required this.today,
  });

  @override
  DateTime get date => today.day;
}

/// 今天卡的内容：日期 + 日签 + 完成与还剩。它不是独立条目，住在 [TimelineMonthCard] 里。
class TimelineToday {
  final DateTime day;
  final String note;

  /// 今天完成的件数（`completedAt` 落在今天）。
  final int completed;

  /// 今天还剩几件（= `buildTodayView(...).count`，由 UI 传入）。
  final int remaining;

  const TimelineToday({
    required this.day,
    required this.note,
    required this.completed,
    required this.remaining,
  });
}

/// 历史日行：日期 + 完成数 + 日签正文。段覆盖的日子不出日行。
class TimelineDay extends TimelineItem {
  final DateTime day;
  final String note;

  /// 当天完成的件数。
  final int completed;

  const TimelineDay({
    required this.day,
    required this.note,
    required this.completed,
  });

  @override
  DateTime get date => day;
}

/// 段内的一天：那天的字，加那天的完成件数（行上要报"完成 N 件"）。
///
/// 只有完成件、没写日签的那天也在列表里——[text] 为空串，行上只显示日期与件数。
class SegmentNote {
  final DateTime day;
  final String text;
  final int completed;

  const SegmentNote({
    required this.day,
    required this.text,
    required this.completed,
  });
}

/// 段卡：按结束日插进月份；进行中的段排在本月卡之后。
class TimelineSegment extends TimelineItem {
  final LogSegment segment;

  /// 段内的行：**不含今天、不含未来**，展示顺序是最近的在前。日签与完成件都在这里，
  /// 只有完成件的那天 text 是空串。
  final List<SegmentNote> notes;

  final bool ongoing;

  /// 排序/滚动定位用的日期：已结束的段用结束日；进行中的段钉在本月卡之后，
  /// 用今天（**由调用方传入的 now**，不读系统钟——测试与跨日重算才可复现）。
  final DateTime sortDate;

  const TimelineSegment({
    required this.segment,
    required this.notes,
    required this.ongoing,
    required this.sortDate,
  });

  /// 行数（展开后是几行）。
  int get count => notes.length;

  /// 有没有可展开的行；没有就不给折叠箭头。
  bool get hasRows => notes.isNotEmpty;

  /// 卡片画成白卡还是虚线框：这一段有没有写下来的字（段正文、日签）。
  /// 只有完成件不算字——圆点粗细、卡片深浅、虚线框都只看这一个。
  bool get hasWords =>
      segment.text.trim().isNotEmpty || notes.any((n) => n.text.isNotEmpty);

  @override
  DateTime get date => sortDate;
}

/// 往月分隔：`10 月` + 一条线 + 那个月的目标卡。本月不设分隔，位置由
/// [TimelineMonthCard] 占着。
class TimelineMonthDivider extends TimelineItem {
  final DateTime month;

  /// 那个月的目标一句；没写 → 空串（分隔只剩标题与线，不摆卡）。
  final String goal;

  /// 那条分隔下面有几张段卡。
  final int segmentCount;

  /// 那个月完成的件数。
  final int completedCount;

  const TimelineMonthDivider({
    required this.month,
    required this.goal,
    required this.segmentCount,
    required this.completedCount,
  });

  bool get hasFacts => segmentCount > 0 || completedCount > 0;

  @override
  DateTime get date => month;
}

/// 一张平铺的时间流。`items` 的顺序就是渲染顺序。
class Timeline {
  final List<TimelineItem> items;

  const Timeline(this.items);

  /// 时间轴上有没有条目。本月卡恒在，不算——首页据此决定摆不摆"近期活动"这一节。
  bool get hasEntries =>
      items.any((i) => i is TimelineDay || i is TimelineSegment);

  /// 月度回顾点某天后，首页该滚到哪一条：取日期不晚于目标、且最晚的一条；
  /// 目标早于所有条目时取最早的一条。段内日子的"展开那段再滚"由首页自己处理
  /// （用 [segmentCovering] 先找段卡）。
  TimelineItem? nearestOnOrBefore(DateTime day) {
    final d = dayOf(day);
    TimelineItem? best;
    for (final item in items) {
      if (item is TimelineMonthDivider) continue;
      if (item.date.isAfter(d)) continue;
      if (best == null || item.date.isAfter(best.date)) best = item;
    }
    if (best != null) return best;
    // 目标早于所有条目：取**最早**的一条（不是列表里的第一条——第一条是本月卡）。
    TimelineItem? earliest;
    for (final item in items) {
      if (item is TimelineMonthDivider) continue;
      if (earliest == null || item.date.isBefore(earliest.date)) earliest = item;
    }
    return earliest;
  }

  /// 覆盖这一天的段卡（没有 → null）。月度回顾点段内某天时，首页先展开它。
  TimelineSegment? segmentCovering(DateTime day) {
    for (final item in items) {
      if (item is TimelineSegment && item.segment.covers(day)) return item;
    }
    return null;
  }
}

/// 聚合首页时间流（app-home.md『首页』）。
///
/// [todayRemaining] = `buildTodayView(...).count`，由 UI 算好传进来——这一层不碰
/// `ScheduleResult` 与调度模式，保持纯日期流。
Timeline buildTimeline({
  required LogBook book,
  required List<Task> tasks,
  required DateTime now,
  required int todayRemaining,
  Iterable<DateTime> unfinishedDays = const [],
}) {
  final today = dayOf(now);
  final yesterday = DateTime(today.year, today.month, today.day - 1);
  final segments = book.segmentsInOrder;

  final completedByDay = <DateTime, int>{};
  for (final task in tasks) {
    if (!task.isCompleted) continue;
    final at = task.completedAt;
    if (at == null) continue;
    final day = dayOf(at);
    if (day.isAfter(today)) continue;
    completedByDay[day] = (completedByDay[day] ?? 0) + 1;
  }

  final noteByDay = <DateTime, DailyNote>{};
  for (final note in book.dailyNotes) {
    if (note.text.isEmpty || note.day.isAfter(today)) continue;
    noteByDay[dayOf(note.day)] = note;
  }

  final activityDays = {
    ...noteByDay.keys,
    ...completedByDay.keys,
    ...unfinishedDays,
  };

  // 已开始的段（未来开始的整段不出现）。进行中 = 今天还在这段里。
  // 段内只列有内容的历史日期。
  final placed = <_PlacedSegment>[];
  for (final segment in segments) {
    if (segment.start.isAfter(today)) continue;
    final ongoing = !segment.end.isBefore(today);
    final lastVisible = ongoing ? yesterday : segment.end;
    final days = <DateTime>{
      for (final day in activityDays)
        if (!day.isBefore(segment.start) && !day.isAfter(lastVisible)) day,
    };
    final notes = <SegmentNote>[
      for (final day in days)
        SegmentNote(
          day: day,
          text: noteByDay[day]?.text ?? '',
          completed: completedByDay[day] ?? 0,
        ),
    ]..sort((a, b) => b.day.compareTo(a.day));
    placed.add(_PlacedSegment(
      segment: segment,
      ongoing: ongoing,
      notes: notes,
    ));
  }

  bool inSegment(DateTime day) {
    if (isSameDay(day, today)) return false; // 今天永远不进段
    for (final p in placed) {
      if (p.segment.covers(day)) return true;
    }
    return false;
  }

  // 节容器：月首日 → 节。
  final sections = <DateTime, _Section>{};
  _Section sectionOf(DateTime day) {
    final month = DateTime(day.year, day.month);
    return sections.putIfAbsent(month, () => _Section(month));
  }

  // 日行：有内容的段外历史日。
  final dayRows = <DateTime>{
    for (final day in activityDays)
      if (day.isBefore(today) && !inSegment(day)) day,
  };
  for (final day in dayRows) {
    sectionOf(day).entries.add(TimelineDay(
          day: day,
          note: noteByDay[day]?.text ?? '',
          completed: completedByDay[day] ?? 0,
        ));
  }

  // 已结束的段卡：按结束日落进对应月份节。
  for (final p in placed) {
    if (p.ongoing) continue;
    final section = sectionOf(p.segment.end);
    section.segmentCount++;
    section.entries.add(TimelineSegment(
      segment: p.segment,
      notes: p.notes,
      ongoing: false,
      sortDate: p.segment.end,
    ));
  }

  // 每个月完成的件数：分隔卡右端那句"N 段 · M 件"用它。
  for (final entry in completedByDay.entries) {
    sectionOf(entry.key).completedCount += entry.value;
  }

  // 目标（月记）：只收今天及以前的月份；本月那句进本月卡，不另起分隔。
  final currentMonth = DateTime(today.year, today.month);
  final goalByMonth = <DateTime, String>{};
  for (final note in book.monthsInOrder) {
    if (note.text.isEmpty) continue;
    final month = DateTime(note.year, note.month);
    if (month.isAfter(currentMonth)) continue;
    goalByMonth[month] = note.text;
  }
  // 只写了目标的月份也要露头：给它一个空节，分隔照出（否则那句话没有地方看）。
  for (final month in goalByMonth.keys) {
    sections.putIfAbsent(month, () => _Section(month));
  }

  final ongoing = [
    for (final p in placed)
      if (p.ongoing)
        TimelineSegment(
          segment: p.segment,
          notes: p.notes,
          ongoing: true,
          sortDate: today,
        ),
  ]..sort((a, b) => a.segment.end.compareTo(b.segment.end));

  final daysInMonth = DateTime(today.year, today.month + 1, 0).day;
  final items = <TimelineItem>[
    TimelineMonthCard(
      month: currentMonth,
      goal: goalByMonth[currentMonth] ?? '',
      daysLeft: daysInMonth - today.day + 1,
      elapsed: (today.day - 1) / daysInMonth,
      today: TimelineToday(
        day: today,
        note: noteByDay[today]?.text ?? '',
        completed: completedByDay[today] ?? 0,
        remaining: todayRemaining,
      ),
    ),
    ...ongoing,
  ];

  final current = sections[currentMonth];
  if (current != null) items.addAll(current.sortedEntries);

  final older = sections.keys.where((m) => m != currentMonth).toList()
    ..sort((a, b) => b.compareTo(a));
  for (final month in older) {
    final section = sections[month]!;
    items.add(TimelineMonthDivider(
      month: month,
      goal: goalByMonth[month] ?? '',
      segmentCount: section.segmentCount,
      completedCount: section.completedCount,
    ));
    items.addAll(section.sortedEntries);
  }

  return Timeline(List.unmodifiable(items));
}

class _PlacedSegment {
  final LogSegment segment;
  final bool ongoing;
  final List<SegmentNote> notes;

  const _PlacedSegment({
    required this.segment,
    required this.ongoing,
    required this.notes,
  });
}

class _Section {
  final DateTime month;
  int segmentCount = 0;
  int completedCount = 0;
  final List<TimelineItem> entries = [];

  _Section(this.month);

  List<TimelineItem> get sortedEntries =>
      [...entries]..sort((a, b) => b.date.compareTo(a.date));
}

/// 当天详情（app-home.md『当天详情』）。
class DayDetail {
  final DateTime day;

  /// 这一天的日签；没写 → 空串。
  final String note;

  /// 当天完成的件，按完成时刻倒序；没有完成时刻的手勾件不进这里（归不了日）。
  final List<Task> completed;

  /// 今天用实时清单，历史日优先使用当天保存的任务名和时刻。
  final List<UnfinishedTask> unfinished;

  /// 覆盖这一天的记录段（段不重叠，最多一段）。
  final List<LogSegment> segments;

  final bool isToday;

  const DayDetail({
    required this.day,
    required this.note,
    required this.completed,
    required this.unfinished,
    required this.segments,
    required this.isToday,
  });
}

/// 聚合当天详情。历史日有 [savedUnfinished] 时以它为准，空列表也有效。
DayDetail buildDayDetail({
  required LogBook book,
  required List<Task> tasks,
  required DateTime day,
  required DateTime now,
  required TodayView todayView,
  List<UnfinishedTask>? savedUnfinished,
}) {
  final d = dayOf(day);
  final isToday = isSameDay(d, now);

  final completed = <Task>[
    for (final task in tasks)
      if (task.isCompleted &&
          task.completedAt != null &&
          isSameDay(task.completedAt!, d))
        task,
  ]..sort((a, b) => b.completedAt!.compareTo(a.completedAt!));

  final unfinished = isToday
      ? unfinishedTasks(todayView.numbered)
      : savedUnfinished ?? _inferUnfinished(tasks, d);

  final segments = <LogSegment>[
    for (final segment in book.segmentsInOrder)
      if (segment.covers(d)) segment,
  ];

  return DayDetail(
    day: d,
    note: book.noteOf(d)?.text ?? '',
    completed: List.unmodifiable(completed),
    unfinished: List.unmodifiable(unfinished),
    segments: List.unmodifiable(segments),
    isToday: isToday,
  );
}

List<UnfinishedTask> _inferUnfinished(List<Task> tasks, DateTime day) {
  final nextDay = DateTime(day.year, day.month, day.day + 1);
  final due = tasks.where((task) {
    final deadline = task.deadline;
    final completedAt = task.completedAt;
    return deadline != null &&
        isSameDay(deadline, day) &&
        task.created.isBefore(nextDay) &&
        (!task.isCompleted ||
            (completedAt != null && !completedAt.isBefore(nextDay)));
  }).toList()
    ..sort((a, b) => a.deadline!.compareTo(b.deadline!));
  return unfinishedTasks(due);
}

/// 月度回顾的日签、记录段与完成件，按日号索引。
class IndexMonth {
  /// 有日签的日号（1–31），包括记录段内的日签。
  final Set<int> noteDots;

  /// 被记录段覆盖的日号 → 该段在全册段序里的下标（取色用）。
  final Map<int, int> segmentBands;

  /// 日号 → 当天完成的件数。
  final Map<int, int> completedByDay;

  const IndexMonth({
    required this.noteDots,
    required this.segmentBands,
    required this.completedByDay,
  });

  int get noteDays => noteDots.length;
  int get completedCount => completedByDay.values.fold(0, (a, b) => a + b);

  /// 覆盖到这个月的段数（同一个月里可能有好几段，取去重后的下标数）。
  int get segmentCount => segmentBands.values.toSet().length;
}

/// 聚合月度回顾的一个月。未来日签与未来段不显示（与首页时间流同一个口径）。
IndexMonth buildIndexMonth({
  required LogBook book,
  required List<Task> tasks,
  required DateTime month,
  required DateTime now,
}) {
  final today = dayOf(now);
  final daysInMonth = DateTime(month.year, month.month + 1, 0).day;
  final segments = book.segmentsInOrder;
  final dots = <int>{};
  final bands = <int, int>{};
  for (var day = 1; day <= daysInMonth; day++) {
    final date = DateTime(month.year, month.month, day);
    if (date.isAfter(today)) break;
    if (book.noteOf(date)?.text.isNotEmpty ?? false) dots.add(day);
    final segment = segments.indexWhere((segment) => segment.covers(date));
    if (segment >= 0) bands[day] = segment;
  }

  final completed = <int, int>{};
  for (final task in tasks) {
    final at = task.completedAt;
    if (!task.isCompleted || at == null) continue;
    if (at.year == month.year &&
        at.month == month.month &&
        !dayOf(at).isAfter(today)) {
      completed.update(at.day, (count) => count + 1, ifAbsent: () => 1);
    }
  }

  return IndexMonth(
    noteDots: Set.unmodifiable(dots),
    segmentBands: Map.unmodifiable(bands),
    completedByDay: Map.unmodifiable(completed),
  );
}
