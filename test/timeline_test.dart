import 'package:flutter_test/flutter_test.dart';
import 'package:qixing/application/timeline.dart';
import 'package:qixing/application/today_view.dart';
import 'package:qixing/domain/logbook.dart';
import 'package:qixing/domain/task.dart';

/// 首页时间流 / 当天详情 / 索引页的纯查询口径（app-home.md / 决定卡 note-flow）。
void main() {
  final now = DateTime(2026, 11, 28, 20, 0);
  final today = DateTime(2026, 11, 28);

  LogBook book({
    List<LogSegment> segments = const [],
    List<DailyNote> notes = const [],
    List<MonthNote> months = const [],
  }) =>
      LogBook(segments: segments, dailyNotes: notes, months: months);

  DailyNote note(int month, int day, String text) =>
      DailyNote(day: DateTime(2026, month, day), text: text);

  LogSegment segment(int m1, int d1, int m2, int d2, [String text = '']) =>
      LogSegment.range(
        start: DateTime(2026, m1, d1),
        end: DateTime(2026, m2, d2),
        text: text,
      );

  Timeline build(LogBook b, {List<Task> tasks = const [], int left = 0}) =>
      buildTimeline(book: b, tasks: tasks, now: now, todayRemaining: left);

  test('什么都没有：只有今天块，没有月份节', () {
    final t = build(book());
    expect(t.items, hasLength(1));
    final todayItem = t.items.single as TimelineToday;
    expect(todayItem.day, today);
    expect(todayItem.note, '');
    expect(todayItem.completed, 0);
    expect(todayItem.remaining, 0);
  });

  test('今天只写了一句：当前月成节，节头 1 天，今天块在节头下', () {
    final t = build(book(notes: [note(11, 28, '今天这句')]));
    expect(t.items, hasLength(2));
    final header = t.items[0] as TimelineMonthHeader;
    expect(header.month, DateTime(2026, 11));
    expect(header.noteDays, 1);
    final todayItem = t.items[1] as TimelineToday;
    expect(todayItem.note, '今天这句');
  });

  test('历史日行：有日签或完成件才出行，月内倒序；空白日跳过', () {
    final done = Task(
      id: 't1',
      title: '交水电费',
      status: TaskStatus.completed,
      completedAt: DateTime(2026, 11, 26, 15, 0),
    );
    final t = build(
      book(notes: [note(11, 27, '写第三章'), note(11, 25, '出门')]),
      tasks: [done],
    );
    // 今天块 + 11 月节头 + 27 / 26（只有完成件）/ 25 三条日行。
    expect(t.items.whereType<TimelineDay>().map((d) => d.day), [
      DateTime(2026, 11, 27),
      DateTime(2026, 11, 26),
      DateTime(2026, 11, 25),
    ]);
    final nov26 = t.items.whereType<TimelineDay>().firstWhere((d) => d.day.day == 26);
    expect(nov26.note, '');
    expect(nov26.completed, 1);
    final header = t.items.whereType<TimelineMonthHeader>().single;
    expect(header.noteDays, 2, reason: '只有完成件的那天不算"有日签的天"');
  });

  test('段里的日签只归段卡：不单独出行、不计入节头；段卡按结束日落位', () {
    final t = build(book(
      segments: [segment(11, 20, 11, 22, '三天在外面')],
      notes: [note(11, 21, '路上')],
    ));
    final segmentItem = t.items.whereType<TimelineSegment>().single;
    expect(segmentItem.segment.end, DateTime(2026, 11, 22));
    expect(segmentItem.count, 1);
    expect(segmentItem.ongoing, isFalse);
    expect(t.items.whereType<TimelineDay>(), isEmpty);
    final header = t.items.whereType<TimelineMonthHeader>().single;
    expect(header.noteDays, 0);
  });

  test('跨月段：10 月不因段内日签成节，段卡只在结束月（11 月）', () {
    final t = build(book(
      segments: [segment(10, 28, 11, 2, '跨月的一段')],
      notes: [note(10, 30, '十月这句')],
    ));
    final headers = t.items.whereType<TimelineMonthHeader>().toList();
    expect(headers.map((h) => h.month), [DateTime(2026, 11)]);
    expect(headers.single.noteDays, 0);
    expect(t.items.whereType<TimelineSegment>().single.notes, hasLength(1));
  });

  test('进行中的段：排今天块之后、标 ongoing、列表不含今天；不占月份节', () {
    final t = build(book(
      segments: [segment(11, 26, 12, 3, '还在继续')],
      notes: [note(11, 27, '昨天'), note(11, 28, '今天')],
    ));
    // 当前月只有今天的日签（段外），所以 11 月成节；段卡在节头与今天之间？
    // 规则是今天块之后、月内条目之前。
    final idxToday = t.items.indexWhere((i) => i is TimelineToday);
    final idxSeg = t.items.indexWhere((i) => i is TimelineSegment);
    expect(idxSeg, greaterThan(idxToday));
    final seg = t.items[idxSeg] as TimelineSegment;
    expect(seg.ongoing, isTrue);
    expect(seg.notes.map((n) => n.day), [DateTime(2026, 11, 27)],
        reason: '不含今天');
    expect(t.items.whereType<TimelineMonthHeader>().single.noteDays, 1);
  });

  test('整段都在未来：不出现，也不成节', () {
    final t = build(book(segments: [segment(12, 1, 12, 3, '还没开始')]));
    expect(t.items.whereType<TimelineSegment>(), isEmpty);
    expect(t.items.whereType<TimelineMonthHeader>(), isEmpty);
  });

  test('未来日签不进食间流、不计入节头', () {
    final t = build(book(notes: [note(11, 30, '未来')]));
    expect(t.items.whereType<TimelineDay>(), isEmpty);
    expect(t.items.whereType<TimelineMonthHeader>(), isEmpty);
  });

  test('段内零条日签：段卡照出，count 0', () {
    final t = build(book(segments: [segment(11, 20, 11, 21, '只圈了日期')]));
    final seg = t.items.whereType<TimelineSegment>().single;
    expect(seg.count, 0);
  });

  test('只写月记的月份也成节：节头 0 天，题记带着那句话', () {
    final t = build(book(months: [MonthNote(year: 2026, month: 10, text: '十月一句')]));
    final headers = t.items.whereType<TimelineMonthHeader>().toList();
    expect(headers.map((h) => h.month), [DateTime(2026, 10)]);
    expect(headers.single.noteDays, 0);
    expect(headers.single.monthNote, '十月一句');
  });

  test('今天完成后：今天块报完成数，剩余数用传入值', () {
    final done = Task(
      id: 't1',
      title: '做完一件',
      status: TaskStatus.completed,
      completedAt: DateTime(2026, 11, 28, 9, 0),
    );
    final t = build(book(), tasks: [done], left: 3);
    final todayItem = t.items.single as TimelineToday;
    expect(todayItem.completed, 1);
    expect(todayItem.remaining, 3);
  });

  test('nearestOnOrBefore：取不晚于目标的最晚一条；段内日子能被段卡找到', () {
    final t = build(book(
      segments: [segment(11, 20, 11, 22)],
      notes: [note(11, 25, '二十五')],
    ));
    final nearest = t.nearestOnOrBefore(DateTime(2026, 11, 24));
    expect(nearest, isA<TimelineSegment>());
    expect((nearest as TimelineSegment).segment.end, DateTime(2026, 11, 22));
    final nearestDay = t.nearestOnOrBefore(DateTime(2026, 11, 26));
    expect(nearestDay, isA<TimelineDay>());
    expect((nearestDay as TimelineDay).day, DateTime(2026, 11, 25));
    expect(t.segmentCovering(DateTime(2026, 11, 21))?.segment.end,
        DateTime(2026, 11, 22));

    final earliest = t.nearestOnOrBefore(DateTime(2026, 11, 1));
    expect(earliest, isA<TimelineSegment>());
    expect((earliest as TimelineSegment).segment.end, DateTime(2026, 11, 22),
        reason: '目标早于所有条目时取最早的一条，不是列表第一条（今天）');
  });

  test('当天详情：完成按时刻倒序；今天用准确剩余；历史日按当天到期近似', () {
    final done1 = Task(
      id: 'a',
      title: '早上',
      status: TaskStatus.completed,
      completedAt: DateTime(2026, 11, 27, 8, 0),
    );
    final done2 = Task(
      id: 'b',
      title: '晚上',
      status: TaskStatus.completed,
      completedAt: DateTime(2026, 11, 27, 21, 0),
    );
    final due = Task(
      id: 'c',
      title: '当天到期',
      deadline: DateTime(2026, 11, 27, 18, 0),
    );
    final b = book(
      segments: [segment(11, 26, 11, 27, '这一段')],
      notes: [note(11, 27, '当天这句')],
    );

    final history = buildDayDetail(
      book: b,
      tasks: [done1, done2, due],
      day: DateTime(2026, 11, 27),
      now: now,
      todayView: TodayView(day: DateTime(2026, 11, 27)),
    );
    expect(history.completed.map((t) => t.id), ['b', 'a']);
    expect(history.unfinished.map((t) => t.id), ['c']);
    expect(history.note, '当天这句');
    expect(history.segments.single.start, DateTime(2026, 11, 26));
    expect(history.isToday, isFalse);

    final todayView = TodayView(day: today, flex: [due]);
    final todayDetail = buildDayDetail(
      book: b,
      tasks: [due],
      day: today,
      now: now,
      todayView: todayView,
    );
    expect(todayDetail.isToday, isTrue);
    expect(todayDetail.unfinished.single.id, 'c');
  });

  test('索引月：段外日签打点、段覆盖的日子画带；未来日与未来段都不显示', () {
    final b = book(
      segments: [segment(11, 20, 11, 25)],
      notes: [note(11, 18, '段外'), note(11, 22, '段内'), note(11, 30, '未来')],
    );
    final nov = buildIndexMonth(book: b, month: DateTime(2026, 11), now: now);
    expect(nov.noteDays, 1);
    expect(nov.noteDots, {18});
    expect(nov.segmentBands.keys, containsAll([20, 21, 22, 23, 24, 25]));
    expect(nov.segmentBands.keys, isNot(contains(30)));
    expect(nov.hasContent, isTrue);

    final dec = buildIndexMonth(book: b, month: DateTime(2026, 12), now: now);
    expect(dec.hasContent, isFalse);
    expect(dec.noteDays, 0);
  });

  test('索引月：今天不进段，今天的日签仍然打点', () {
    final b = book(
      segments: [segment(11, 26, 12, 2)],
      notes: [note(11, 28, '今天')],
    );
    final nov = buildIndexMonth(book: b, month: DateTime(2026, 11), now: now);
    expect(nov.noteDots, {28});
    expect(nov.noteDays, 1);
    expect(nov.segmentBands.containsKey(28), isTrue, reason: '色带照画，记录页一致');
  });

  test('段内那天的完成件照常出行：行上不带日签、节头不数它', () {
    final done = Task(
      id: 't1',
      title: '在路上办完',
      status: TaskStatus.completed,
      completedAt: DateTime(2026, 11, 21, 15, 0),
    );
    final t = build(
      book(
        segments: [segment(11, 20, 11, 22, '三天在外面')],
        notes: [note(11, 21, '路上')],
      ),
      tasks: [done],
    );
    final row = t.items.whereType<TimelineDay>().single;
    expect(row.day, DateTime(2026, 11, 21));
    expect(row.completed, 1);
    expect(row.note, '', reason: '段内那句归段卡，日行不重复显示');
    expect(t.items.whereType<TimelineSegment>().single.notes, hasLength(1));
    expect(t.items.whereType<TimelineMonthHeader>().single.noteDays, 0,
        reason: '节头只数段外日签');
  });

  test('进行中的段覆盖最近几天：那几天完成的件仍出行', () {
    final done = Task(
      id: 't1',
      title: '段里完成的',
      status: TaskStatus.completed,
      completedAt: DateTime(2026, 11, 26, 10, 0),
    );
    final t = build(
      book(segments: [segment(11, 25, 12, 2, '还在继续')]),
      tasks: [done],
    );
    final row = t.items.whereType<TimelineDay>().single;
    expect(row.day, DateTime(2026, 11, 26));
    final seg = t.items.whereType<TimelineSegment>().single;
    expect(seg.ongoing, isTrue);
    expect(t.items.indexOf(row), greaterThan(t.items.indexOf(seg)),
        reason: '进行中的段插在今天块之后、月内条目之前');
  });
}
