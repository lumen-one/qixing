import 'package:flutter_test/flutter_test.dart';
import 'package:qixing/application/timeline.dart';
import 'package:qixing/application/today_view.dart';
import 'package:qixing/domain/logbook.dart';
import 'package:qixing/domain/task.dart';

/// 首页时间流 / 当天详情 / 月度回顾的纯查询口径（app-home.md / 决定卡
/// 2026-11-30-app-home-month-card）。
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

  MonthNote goal(int month, String text) =>
      MonthNote(year: 2026, month: month, text: text);

  LogSegment segment(int m1, int d1, int m2, int d2, [String text = '']) =>
      LogSegment.range(
        start: DateTime(2026, m1, d1),
        end: DateTime(2026, m2, d2),
        text: text,
      );

  Task done(int month, int day) => Task(
        id: 'done-$month-$day',
        title: '完成了的',
        status: TaskStatus.completed,
        completedAt: DateTime(2026, month, day, 12, 0),
      );

  Timeline build(LogBook b, {List<Task> tasks = const [], int left = 0}) =>
      buildTimeline(book: b, tasks: tasks, now: now, todayRemaining: left);

  TimelineMonthCard cardOf(Timeline t) =>
      t.items.whereType<TimelineMonthCard>().single;

  test('什么都没有：只有本月卡，没有时间轴条目', () {
    final t = build(book());
    expect(t.items, hasLength(1));
    final card = cardOf(t);
    expect(card.month, DateTime(2026, 11));
    expect(card.goal, '');
    expect(card.today.day, today);
    expect(card.today.note, '');
    expect(card.today.completed, 0);
    expect(card.today.remaining, 0);
    expect(t.hasEntries, isFalse, reason: '首页据此不摆"近期活动"这一节');
  });

  test('本月卡：剩几天与时间进度都算到今天为止', () {
    final card = cardOf(build(book()));
    expect(card.daysLeft, 3, reason: '11 月 28 日到月底含今天还有 3 天');
    expect(card.elapsed, closeTo(27 / 30, 1e-9));
  });

  test('本月目标就是月记：写在本月卡上，不另起分隔', () {
    final t = build(book(months: [goal(11, '软硬一体项目结合')]));
    expect(cardOf(t).goal, '软硬一体项目结合');
    expect(t.items.whereType<TimelineMonthDivider>(), isEmpty);
  });

  test('今天那句只属于本月卡；今天不出日行', () {
    final t = build(book(notes: [note(11, 28, '今天这句')]));
    expect(cardOf(t).today.note, '今天这句');
    expect(t.items.whereType<TimelineDay>(), isEmpty);
    expect(t.hasEntries, isFalse);
  });

  test('历史日行：有日签或完成件才出行，月内倒序；空白日跳过', () {
    final t = build(
      book(notes: [note(11, 27, '写第三章'), note(11, 25, '出门')]),
      tasks: [done(11, 26)],
    );
    expect(t.items.whereType<TimelineDay>().map((d) => d.day), [
      DateTime(2026, 11, 27),
      DateTime(2026, 11, 26),
      DateTime(2026, 11, 25),
    ]);
    final nov26 =
        t.items.whereType<TimelineDay>().firstWhere((d) => d.day.day == 26);
    expect(nov26.note, '');
    expect(nov26.completed, 1);
    expect(t.items.whereType<TimelineMonthDivider>(), isEmpty,
        reason: '本月不设分隔');
  });

  test('段里的日签只归段卡：不单独出行；段卡按结束日落位', () {
    final t = build(book(
      segments: [segment(11, 20, 11, 22, '三天在外面')],
      notes: [note(11, 21, '路上')],
    ));
    final item = t.items.whereType<TimelineSegment>().single;
    expect(item.segment.end, DateTime(2026, 11, 22));
    expect(item.count, 1);
    expect(item.hasRows, isTrue);
    expect(item.hasWords, isTrue);
    expect(item.notes.single.text, '路上');
    expect(item.ongoing, isFalse);
    expect(t.items.whereType<TimelineDay>(), isEmpty);
  });

  test('段内日签行带着那天的完成件数；那天的完成件不再另出行', () {
    final t = build(
      book(
        segments: [segment(11, 20, 11, 22, '三天在外面')],
        notes: [note(11, 21, '路上')],
      ),
      tasks: [done(11, 21)],
    );
    final item = t.items.whereType<TimelineSegment>().single;
    expect(item.notes.single.completed, 1);
    expect(item.notes.single.text, '路上');
    expect(t.items.whereType<TimelineDay>(), isEmpty,
        reason: '段覆盖的日子由段卡接管，不再单独出行');
  });

  test('段内只有完成件的那天也进段卡：有行可展开，但没有字仍是虚线卡', () {
    final t = build(
      book(segments: [segment(11, 20, 11, 22)]),
      tasks: [done(11, 20), done(11, 22)],
    );
    final item = t.items.whereType<TimelineSegment>().single;
    expect(item.count, 2);
    expect(item.notes.map((n) => n.day),
        [DateTime(2026, 11, 22), DateTime(2026, 11, 20)]);
    expect(item.notes.every((n) => n.text.isEmpty), isTrue);
    expect(item.hasRows, isTrue);
    expect(item.hasWords, isFalse, reason: '完成件不算字');
    expect(t.items.whereType<TimelineDay>(), isEmpty);
  });

  test('段内一天内容都没有：无行可展开，白卡只看那段写没写字', () {
    final blank = build(book(segments: [segment(11, 20, 11, 21)]));
    final a = blank.items.whereType<TimelineSegment>().single;
    expect(a.count, 0);
    expect(a.hasRows, isFalse);
    expect(a.hasWords, isFalse, reason: '一个字没写：虚线卡 + 灰细环');

    final written =
        build(book(segments: [segment(11, 20, 11, 21, '只圈了日期')]));
    final b = written.items.whereType<TimelineSegment>().single;
    expect(b.count, 0);
    expect(b.hasRows, isFalse);
    expect(b.hasWords, isTrue, reason: '段正文写了字：白卡 + 橙环');
  });

  test('段外只有完成件的那天仍出日行', () {
    final t = build(
      book(segments: [segment(11, 20, 11, 22)]),
      tasks: [done(11, 25)],
    );
    final row = t.items.whereType<TimelineDay>().single;
    expect(row.day, DateTime(2026, 11, 25));
    expect(row.completed, 1);
    expect(row.note, '');
  });

  test('进行中的段：排在本月卡之后、本月条目之前，标 ongoing、不含今天', () {
    final t = build(book(
      segments: [segment(11, 26, 12, 3, '还在继续')],
      notes: [note(11, 27, '昨天'), note(11, 28, '今天')],
    ));
    final idxCard = t.items.indexWhere((i) => i is TimelineMonthCard);
    final idxSeg = t.items.indexWhere((i) => i is TimelineSegment);
    expect(idxSeg, greaterThan(idxCard));
    final seg = t.items[idxSeg] as TimelineSegment;
    expect(seg.ongoing, isTrue);
    expect(seg.notes.map((n) => n.day), [DateTime(2026, 11, 27)],
        reason: '不含今天');
  });

  test('整段都在未来：不出现', () {
    final t = build(book(segments: [segment(12, 1, 12, 3, '还没开始')]));
    expect(t.items.whereType<TimelineSegment>(), isEmpty);
  });

  test('未来日签不进食间流', () {
    final t = build(book(notes: [note(11, 30, '未来')]));
    expect(t.items.whereType<TimelineDay>(), isEmpty);
  });

  test('往月分隔：只写了目标的月份也露头，段数与件数都是 0', () {
    final t = build(book(months: [goal(10, '十月一句')]));
    final divider = t.items.whereType<TimelineMonthDivider>().single;
    expect(divider.month, DateTime(2026, 10));
    expect(divider.goal, '十月一句');
    expect(divider.segmentCount, 0);
    expect(divider.completedCount, 0);
    expect(divider.hasFacts, isFalse);
    expect(t.items.whereType<TimelineDay>(), isEmpty);
  });

  test('往月分隔：段数按落位到那个月的段卡数，件数按那个月完成的件数', () {
    final t = build(
      book(segments: [
        segment(10, 1, 10, 3, '第一段'),
        segment(10, 10, 10, 12, '第二段'),
      ]),
      tasks: [done(10, 2), done(10, 3), done(10, 20)],
    );
    final divider = t.items.whereType<TimelineMonthDivider>().single;
    expect(divider.month, DateTime(2026, 10));
    expect(divider.segmentCount, 2);
    expect(divider.completedCount, 3);
    expect(divider.hasFacts, isTrue);
    final idxDivider = t.items.indexOf(divider);
    expect(
      t.items.skip(idxDivider + 1).whereType<TimelineSegment>().length,
      2,
      reason: '分隔在它那几条条目之前',
    );
  });

  test('跨月段：上个月不因段内日签成节，段卡只在结束月', () {
    final t = build(book(
      segments: [segment(10, 28, 11, 2, '跨月的一段')],
      notes: [note(10, 30, '十月这句')],
    ));
    expect(t.items.whereType<TimelineMonthDivider>(), isEmpty,
        reason: '十月只有段内日签，不成节');
    expect(t.items.whereType<TimelineSegment>().single.notes, hasLength(1));
  });

  test('月份分隔按年月倒序', () {
    final t = build(book(notes: [note(9, 3, '九月'), note(10, 3, '十月')]));
    final dividers = t.items.whereType<TimelineMonthDivider>().toList();
    expect(dividers.map((d) => d.month), [
      DateTime(2026, 10),
      DateTime(2026, 9),
    ]);
  });

  test('nearestOnOrBefore：跳过月份分隔，取不晚于目标的最晚一条', () {
    final t = build(book(
      segments: [segment(11, 20, 11, 22)],
      notes: [note(11, 25, '二十五'), note(10, 3, '十月三号')],
    ));
    final nearest = t.nearestOnOrBefore(DateTime(2026, 11, 24));
    expect(nearest, isA<TimelineSegment>());
    expect((nearest as TimelineSegment).segment.end, DateTime(2026, 11, 22));

    final nearestDay = t.nearestOnOrBefore(DateTime(2026, 11, 26));
    expect(nearestDay, isA<TimelineDay>());
    expect((nearestDay as TimelineDay).day, DateTime(2026, 11, 25));

    // 早于所有条目：取最早的一条（不是本月卡）。
    final earliest = t.nearestOnOrBefore(DateTime(2026, 1, 1));
    expect(earliest, isA<TimelineDay>());
    expect((earliest as TimelineDay).day, DateTime(2026, 10, 3));

    expect(t.segmentCovering(DateTime(2026, 11, 21))?.segment.end,
        DateTime(2026, 11, 22));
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
      created: DateTime(2026, 11, 27),
      deadline: DateTime(2026, 11, 27, 18, 0),
    );
    final finishedLater = Task(
      id: 'd',
      title: '隔天才完成',
      created: DateTime(2026, 11, 26),
      deadline: DateTime(2026, 11, 27, 20),
      status: TaskStatus.completed,
      completedAt: DateTime(2026, 11, 28),
    );
    final b = book(
      segments: [segment(11, 26, 11, 27, '这一段')],
      notes: [note(11, 27, '当天这句')],
    );

    final history = buildDayDetail(
      book: b,
      tasks: [done1, done2, due, finishedLater],
      day: DateTime(2026, 11, 27),
      now: now,
      todayView: TodayView(day: DateTime(2026, 11, 27)),
    );
    expect(history.completed.map((t) => t.id), ['b', 'a']);
    expect(history.unfinished.map((t) => t.id), ['c', 'd']);
    expect(history.note, '当天这句');
    expect(history.segments.single.start, DateTime(2026, 11, 26));
    expect(history.isToday, isFalse);

    final savedEmpty = buildDayDetail(
      book: b,
      tasks: [due, finishedLater],
      day: DateTime(2026, 11, 27),
      now: now,
      todayView: TodayView(day: today),
      savedUnfinished: const [],
    );
    expect(savedEmpty.unfinished, isEmpty);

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

  test('月度回顾：段内外日签都打点，未来日期不计入', () {
    final b = book(
      segments: [segment(11, 20, 11, 25), segment(11, 30, 12, 2)],
      notes: [note(11, 18, '段外'), note(11, 22, '段内'), note(11, 30, '未来')],
    );
    final nov = buildIndexMonth(
      book: b,
      tasks: const [],
      month: DateTime(2026, 11),
      now: now,
    );
    expect(nov.noteDays, 2);
    expect(nov.noteDots, {18, 22});
    expect(nov.segmentBands.keys, containsAll([20, 21, 22, 23, 24, 25]));
    expect(nov.segmentBands.keys, isNot(contains(30)));
    expect(nov.segmentCount, 1);

    final dec = buildIndexMonth(
      book: b,
      tasks: const [],
      month: DateTime(2026, 12),
      now: now,
    );
    expect(dec.segmentBands, isEmpty);
    expect(dec.noteDays, 0);
  });

  test('月度回顾：完成件数按那个月算，段数按覆盖到这个月的段去重', () {
    final b = book(segments: [segment(10, 28, 11, 2), segment(11, 10, 11, 12)]);
    final nov = buildIndexMonth(
      book: b,
      tasks: [done(11, 1), done(11, 20), done(10, 20), done(11, 30)],
      month: DateTime(2026, 11),
      now: now,
    );
    expect(nov.completedCount, 2);
    expect(nov.completedByDay, {1: 1, 20: 1});
    expect(nov.segmentCount, 2, reason: '跨月那段也算覆盖到这个月');

    final oct = buildIndexMonth(
      book: b,
      tasks: [done(11, 1), done(11, 20), done(10, 20)],
      month: DateTime(2026, 10),
      now: now,
    );
    expect(oct.completedCount, 1);
    expect(oct.segmentCount, 1);
  });

  test('月度回顾：今天同时标记日签和记录段', () {
    final b = book(
      segments: [segment(11, 26, 12, 2)],
      notes: [note(11, 28, '今天')],
    );
    final nov = buildIndexMonth(
      book: b,
      tasks: const [],
      month: DateTime(2026, 11),
      now: now,
    );
    expect(nov.noteDots, {28});
    expect(nov.noteDays, 1);
    expect(nov.segmentBands.containsKey(28), isTrue, reason: '色带照画，记录页一致');
  });
}
