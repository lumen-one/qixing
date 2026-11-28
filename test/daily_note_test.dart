import 'package:flutter_test/flutter_test.dart';
import 'package:qixing/application/daily_note.dart';
import 'package:qixing/application/settings.dart';
import 'package:qixing/application/task_service.dart';
import 'package:qixing/domain/logbook.dart';
import 'package:qixing/domain/schedule.dart';
import 'package:qixing/domain/time_context.dart';
import 'package:qixing/repository/memory_task_repository.dart';
import 'package:qixing/scheduler/slack_scheduler.dart';

/// 日签提醒（ui-interaction.md §7.2 / 决定卡 2026-11-28）：站点 id、文案与"哪天该响"。
void main() {
  var now = DateTime(2026, 11, 28, 20, 0);
  late TaskService svc;

  setUp(() {
    now = DateTime(2026, 11, 28, 20, 0);
    svc = TaskService(
      repo: MemoryTaskRepository(),
      scheduler: const SlackScheduler(),
      workRule: WorkTimeRule.standard,
      clock: () => now,
    );
  });

  LogBook bookWith(DateTime day, String text) =>
      LogBook(dailyNotes: [DailyNote(day: day, text: text)]);

  DailyNoteReminder? build({
    LogBook? book,
    DateTime? at,
    int minutes = defaultNoteReminderMinutes,
  }) =>
      buildDailyNoteReminder(
        book: book ?? LogBook.empty,
        tasks: svc.tasks,
        schedule: svc.lastSchedule,
        now: at ?? now,
        minutesOfDay: minutes,
        scheduleMode: ScheduleMode.manual,
      );

  test('站点 id 就是"要提醒的那一天"，认不出的返回 null', () {
    expect(dailyNoteId(DateTime(2026, 11, 28)), 'note|2026-11-28');
    expect(isNoteStationId('note|2026-11-28'), isTrue);
    expect(isNoteStationId('daily|2026-11-28'), isFalse);
    expect(dailyNoteDayOf('note|2026-11-28'), DateTime(2026, 11, 28));
    expect(dailyNoteDayOf('note|乱七八糟'), isNull);
  });

  group('排下一次', () {
    test('今天没写、还没到点：挂今天，报今天的账', () async {
      await svc.updateScheduleMode(ScheduleMode.manual);
      final done = await svc.createTask(title: '已做完');
      await svc.completeTask(done.id);
      await svc.createTask(title: '还没做', deadline: DateTime(2026, 11, 28, 23));

      final r = build()!;
      expect(r.id, 'note|2026-11-28');
      expect(r.at, DateTime(2026, 11, 28, 22, 0));
      expect(r.isToday, isTrue);
      expect(r.title, '今天完成 1 件，还剩 1 件');
    });

    test('今天已经写了：直接排明天，明天那站不带数字', () {
      final r = build(book: bookWith(DateTime(2026, 11, 28), '一天都在外面'))!;
      expect(r.id, 'note|2026-11-29');
      expect(r.at, DateTime(2026, 11, 29, 22, 0));
      expect(r.isToday, isFalse);
      expect(r.title, '今天过完了，记一句');
      expect(r.body, isNull, reason: '跨日不能借今天的快照');
    });

    test('今天过了点还没写：过点不补，排明天', () {
      final r = build(at: DateTime(2026, 11, 28, 22, 30))!;
      expect(r.id, 'note|2026-11-29');
      expect(r.isToday, isFalse);
    });

    test('未来几天都写过：找不到可挂的那一站', () {
      final book = LogBook(dailyNotes: [
        for (var d = 28; d <= 30; d++)
          DailyNote(day: DateTime(2026, 11, d), text: '写了'),
      ]);
      // 今天已写 → 29、30 也写了；12 月 1 日没写，仍在 7 天窗口里。
      final r = build(book: book)!;
      expect(r.id, 'note|2026-12-01');
    });

    test('改时刻就按新时刻算；一天只挂一站', () {
      final r = build(minutes: 21 * 60 + 30)!;
      expect(r.at, DateTime(2026, 11, 28, 21, 30));
    });
  });

  group('到点现算（桌面没有草案）', () {
    test('今天没写：报此刻的账', () async {
      await svc.updateScheduleMode(ScheduleMode.manual);
      final done = await svc.createTask(title: '做完的');
      await svc.completeTask(done.id);

      final r = buildDailyNoteNow(
        book: LogBook.empty,
        tasks: svc.tasks,
        schedule: svc.lastSchedule,
        now: now,
        scheduleMode: ScheduleMode.manual,
      )!;
      expect(r.id, 'note|2026-11-28');
      expect(r.title, '今天完成 1 件，还剩 0 件');
    });

    test('今天已经写了：什么也不弹', () {
      final r = buildDailyNoteNow(
        book: bookWith(DateTime(2026, 11, 28), '写过了'),
        tasks: svc.tasks,
        schedule: svc.lastSchedule,
        now: now,
      );
      expect(r, isNull);
    });
  });

  group('设置：note_reminder_*', () {
    test('缺键 = 开、22:00；往返不丢；越界夹回一天之内', () {
      expect(AppSettings.defaults.noteReminderEnabled, isTrue);
      expect(AppSettings.defaults.noteReminderMinutes, 22 * 60);
      expect(AppSettings.fromJson({}).noteReminderEnabled, isTrue);
      expect(AppSettings.fromJson({}).noteReminderMinutes, 22 * 60);
      expect(
        AppSettings.fromJson({'note_reminder_enabled': false})
            .noteReminderEnabled,
        isFalse,
      );
      expect(
        AppSettings.fromJson({'note_reminder_minutes': 9999})
            .noteReminderMinutes,
        24 * 60 - 1,
      );
      expect(
        AppSettings.fromJson({'note_reminder_minutes': 'x'}).noteReminderMinutes,
        22 * 60,
      );

      final back = decodeSettings(encodeSettings(const AppSettings(
        noteReminderEnabled: false,
        noteReminderMinutes: 7 * 60 + 5,
      )));
      expect(back.noteReminderEnabled, isFalse);
      expect(back.noteReminderMinutes, 7 * 60 + 5);
    });
  });
}
