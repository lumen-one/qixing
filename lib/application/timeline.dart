import '../domain/logbook.dart';
import '../domain/task.dart';
import 'today_view.dart';

/// App 首页时间流与当天详情的**纯查询**（见 `docs/panels/app-home.md`）。
///
/// 这一层只做排序、折叠与计数：给月份、日签、记录段、任务和"今天"，产出一张
/// 可以直接渲染的平铺条目表。UI 不重排、不重新判断"这段算不算进行中"。
///
/// 口径（与 [docs/decisions/2026-11-28-note-flow.md](../../docs/decisions/2026-11-28-note-flow.md) 同步）：
/// - **段按结束日落位**；`end >= 今天` 且 `start <= 今天` 的段是"进行中"，落在
///   今天块之后，不占任何月份节；
/// - **今天永远不进段**：段内日签列表与段卡数字都不含今天；
/// - **段里的日签只归段管**：段内那天的日签不进日行，也不计入月份节头的"N 天"；
///   节头只数段外日签（含今天）；
/// - **日行只给有内容的天**：有段外日签，或当天有完成件；两者都没有就跳过；今天恒有
///   今天块，不出日行。段只接管日签、不接管完成件——段内那天的完成件照样出行；
/// - 未来数据（未来日签、未来开始的段）不进食间流，也不进索引页；节头与段卡
///   的出现条件只看"已开始/已落位"的内容；
/// - 月份节按年月倒序；节内条目按日期倒序；进行中的段排在今天块之后。

/// 一条时间流条目。UI 只按运行时类型渲染，不再算顺序。
sealed class TimelineItem {
  const TimelineItem();

  /// 排序/滚动定位用的日期：月节头是当月 1 日，今天块是今天，日行是那天，
  /// 段卡是本段结束日（进行中的段用今天）。
  DateTime get date;
}

/// 月份节头：`11 月 · 18 天 ›`，下面可能跟一句月记（当题记）。
class TimelineMonthHeader extends TimelineItem {
  final DateTime month;

  /// 这个月**段外**有日签的天数（含今天，不含段内、不含未来）。
  final int noteDays;

  /// 这个月的月记；没写 → null（不占行）。
  final String? monthNote;

  const TimelineMonthHeader({
    required this.month,
    required this.noteDays,
    this.monthNote,
  });

  @override
  DateTime get date => month;
}

/// 今天块：日期行 + 日签输入位 + 摘要行。永远有一个，不进任何折叠。
class TimelineToday extends TimelineItem {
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

  @override
  DateTime get date => day;
}

/// 历史日行：日期 + 日签正文 + 摘要行（完成 N 件 ›）。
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

/// 段卡：按结束日插进月份节；进行中的段排在今天块之后。
class TimelineSegment extends TimelineItem {
  final LogSegment segment;

  /// 段内日签，**不含今天、不含未来**；展示顺序是最近的在前。
  final List<DailyNote> notes;

  /// 全册段序（`LogBook.segmentsInOrder` 的下标）：首页与记录页取同一套四色。
  final int colorIndex;

  final bool ongoing;

  /// 排序/滚动定位用的日期：已结束的段用结束日；进行中的段钉在今天块之后，
  /// 用今天（**由调用方传入的 now**，不读系统钟——测试与跨日重算才可复现）。
  final DateTime sortDate;

  const TimelineSegment({
    required this.segment,
    required this.notes,
    required this.colorIndex,
    required this.ongoing,
    required this.sortDate,
  });

  int get count => notes.length;

  @override
  DateTime get date => sortDate;
}

/// 一张平铺的时间流。`items` 的顺序就是渲染顺序。
class Timeline {
  final List<TimelineItem> items;

  const Timeline(this.items);

  /// 索引页点某天后，首页该滚到哪一条：取日期不晚于目标、且最晚的一条；
  /// 目标早于所有条目时取最早的一条。段内日子的"展开那段再滚"由首页自己处理
  /// （用 [segmentCovering] 先找段卡）。
  TimelineItem? nearestOnOrBefore(DateTime day) {
    final d = dayOf(day);
    TimelineItem? best;
    for (final item in items) {
      if (item is TimelineMonthHeader) continue;
      if (item.date.isAfter(d)) continue;
      if (best == null || item.date.isAfter(best.date)) best = item;
    }
    if (best != null) return best;
    // 目标早于所有条目：取**最早**的一条（不是列表里的第一条——第一条通常是今天）。
    TimelineItem? earliest;
    for (final item in items) {
      if (item is TimelineMonthHeader) continue;
      if (earliest == null || item.date.isBefore(earliest.date)) earliest = item;
    }
    return earliest;
  }

  /// 覆盖这一天的段卡（没有 → null）。索引页点段内某天时，首页先展开它。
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
}) {
  final today = dayOf(now);
  final yesterday = today.subtract(const Duration(days: 1));
  final segments = book.segmentsInOrder;

  // 已开始的段（未来开始的整段不出现）。进行中 = 今天还在这段里。
  final placed = <_PlacedSegment>[];
  for (var i = 0; i < segments.length; i++) {
    final segment = segments[i];
    if (segment.start.isAfter(today)) continue;
    final ongoing = !segment.end.isBefore(today);
    final lastVisible = ongoing ? yesterday : segment.end;
    final notes = <DailyNote>[
      for (final note in book.dailyNotes)
        if (note.text.isNotEmpty &&
            !note.day.isBefore(segment.start) &&
            !note.day.isAfter(lastVisible))
          note,
    ]..sort((a, b) => b.day.compareTo(a.day));
    placed.add(_PlacedSegment(
      segment: segment,
      colorIndex: i,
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

  final noteByDay = <DateTime, DailyNote>{};
  for (final note in book.dailyNotes) {
    if (note.text.isEmpty || note.day.isAfter(today)) continue;
    noteByDay[dayOf(note.day)] = note;
  }

  final completedByDay = <DateTime, int>{};
  for (final task in tasks) {
    if (!task.isCompleted) continue;
    final at = task.completedAt;
    if (at == null) continue;
    final day = dayOf(at);
    if (day.isAfter(today)) continue;
    completedByDay[day] = (completedByDay[day] ?? 0) + 1;
  }

  // 节容器：月首日 → 节。
  final sections = <DateTime, _Section>{};
  _Section sectionOf(DateTime day) {
    final month = DateTime(day.year, day.month);
    return sections.putIfAbsent(month, () => _Section(month));
  }

  // 日行：今天以前，有段外日签或完成件。**完成件不受段限制**——段卡只列日签，
  // 把段内那天的完成件一起藏掉，那些活就没有第二处能看见。
  final dayRows = <DateTime>{
    for (final day in noteByDay.keys)
      if (day.isBefore(today) && !inSegment(day)) day,
    for (final day in completedByDay.keys)
      if (day.isBefore(today)) day,
  };
  for (final day in dayRows) {
    final covered = inSegment(day);
    sectionOf(day).entries.add(TimelineDay(
          day: day,
          // 段内那天的日签归段卡：日行只报完成数，别把同一句显示两遍。
          note: covered ? '' : (noteByDay[day]?.text ?? ''),
          completed: completedByDay[day] ?? 0,
        ));
  }

  // 已结束的段卡：按结束日落进对应月份节。
  for (final p in placed) {
    if (p.ongoing) continue;
    sectionOf(p.segment.end).entries.add(TimelineSegment(
          segment: p.segment,
          notes: p.notes,
          colorIndex: p.colorIndex,
          ongoing: false,
          sortDate: p.segment.end,
        ));
  }

  // 节头计数：段外日签（含今天）；段里的日签归段卡。
  for (final entry in noteByDay.entries) {
    if (inSegment(entry.key)) continue;
    sectionOf(entry.key).noteDays++;
  }

  // 月记：只收今天及以前的月份；没有别的条目也照样成节（否则这句话没地方看）。
  for (final note in book.monthsInOrder) {
    if (note.text.isEmpty) continue;
    final month = DateTime(note.year, note.month);
    if (month.isAfter(DateTime(today.year, today.month))) continue;
    sectionOf(month).monthNote = note.text;
  }

  final ongoing = [
    for (final p in placed)
      if (p.ongoing)
        TimelineSegment(
          segment: p.segment,
          notes: p.notes,
          colorIndex: p.colorIndex,
          ongoing: true,
          sortDate: today,
        ),
  ]..sort((a, b) => a.segment.end.compareTo(b.segment.end));

  final currentMonth = DateTime(today.year, today.month);
  final current = sections[currentMonth];

  final items = <TimelineItem>[];
  final todayItem = TimelineToday(
    day: today,
    note: noteByDay[today]?.text ?? '',
    completed: completedByDay[today] ?? 0,
    remaining: todayRemaining,
  );

  if (current != null) {
    items.add(TimelineMonthHeader(
      month: current.month,
      noteDays: current.noteDays,
      monthNote: current.monthNote,
    ));
    items.add(todayItem);
    items.addAll(ongoing);
    items.addAll(current.sortedEntries);
  } else {
    items.add(todayItem);
    items.addAll(ongoing);
  }

  final older = sections.keys.where((m) => m != currentMonth).toList()
    ..sort((a, b) => b.compareTo(a));
  for (final month in older) {
    final section = sections[month]!;
    items.add(TimelineMonthHeader(
      month: month,
      noteDays: section.noteDays,
      monthNote: section.monthNote,
    ));
    items.addAll(section.sortedEntries);
  }

  return Timeline(List.unmodifiable(items));
}

class _PlacedSegment {
  final LogSegment segment;
  final int colorIndex;
  final bool ongoing;
  final List<DailyNote> notes;

  const _PlacedSegment({
    required this.segment,
    required this.colorIndex,
    required this.ongoing,
    required this.notes,
  });
}

class _Section {
  final DateTime month;
  int noteDays = 0;
  String? monthNote;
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

  /// 没做完的：今天用准确的今日剩余（`buildTodayView(...).count` 那批），
  /// 历史日近似为"当天到期、至今未完成"。
  final List<Task> unfinished;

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

/// 聚合当天详情。[todayView] 只在 [day] 是今天时用来取准确剩余；历史日忽略它。
DayDetail buildDayDetail({
  required LogBook book,
  required List<Task> tasks,
  required DateTime day,
  required DateTime now,
  required TodayView todayView,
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
      ? List<Task>.unmodifiable(todayView.numbered)
      : (<Task>[
          for (final task in tasks)
            if (!task.isCompleted &&
                task.deadline != null &&
                isSameDay(task.deadline!, d))
              task,
        ]..sort((a, b) => a.deadline!.compareTo(b.deadline!)));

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

/// 索引页的一个月：每天的小点（段外日签）与色带（记录段）。
class IndexMonth {
  final DateTime month;

  /// 这个月**段外**有日签的天数（含今天；与首页节头同一个口径）。
  final int noteDays;

  /// 有段外日签的日号（1–31）；索引页画小实心点。
  final Set<int> noteDots;

  /// 被记录段覆盖的日号 → 该段在全册段序里的下标（取色用）。
  final Map<int, int> segmentBands;

  /// 整月有没有可点的内容（段外日签或记录段）。没有 = 灰着、点不动。
  final bool hasContent;

  const IndexMonth({
    required this.month,
    required this.noteDays,
    required this.noteDots,
    required this.segmentBands,
    required this.hasContent,
  });
}

/// 聚合索引页的一个月。未来日签与未来段不显示（与首页时间流同一个口径）。
IndexMonth buildIndexMonth({
  required LogBook book,
  required DateTime month,
  required DateTime now,
}) {
  final today = dayOf(now);
  final first = DateTime(month.year, month.month);
  final daysInMonth = DateTime(month.year, month.month + 1, 0).day;
  final segments = book.segmentsInOrder;
  final placed = <int, LogSegment>{
    for (var i = 0; i < segments.length; i++)
      if (!segments[i].start.isAfter(today)) i: segments[i],
  };

  final dots = <int>{};
  var noteDays = 0;
  for (var day = 1; day <= daysInMonth; day++) {
    final date = DateTime(month.year, month.month, day);
    if (date.isAfter(today)) continue;
    // 今天永远不进段：与 buildTimeline 一致，今天的日签算段外。
    final inSegment = !isSameDay(date, today) &&
        placed.values.any((s) => s.covers(date));
    final note = book.noteOf(date);
    if (note != null && note.text.isNotEmpty && !inSegment) {
      dots.add(day);
      noteDays++;
    }
  }

  final bands = <int, int>{};
  for (final entry in placed.entries) {
    final segment = entry.value;
    for (var day = 1; day <= daysInMonth; day++) {
      final date = DateTime(month.year, month.month, day);
      if (date.isAfter(today)) continue;
      if (segment.covers(date)) bands[day] = entry.key;
    }
  }

  return IndexMonth(
    month: first,
    noteDays: noteDays,
    noteDots: Set.unmodifiable(dots),
    segmentBands: Map.unmodifiable(bands),
    hasContent: dots.isNotEmpty || bands.isNotEmpty,
  );
}
