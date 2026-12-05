import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:qixing/application/day_history.dart';
import 'package:qixing/application/task_service.dart';
import 'package:qixing/application/timeline.dart';
import 'package:qixing/domain/logbook.dart';
import 'package:qixing/domain/task.dart';
import 'package:qixing/domain/time_context.dart';
import 'package:qixing/platform/file_day_history_port.dart';
import 'package:qixing/repository/memory_task_repository.dart';
import 'package:qixing/scheduler/slack_scheduler.dart';
import 'package:qixing/ui/app_controller.dart';

void main() {
  test('跨日重启保留昨天清单，完成与改期保留历史标题和截止时间', () async {
    final dir = await Directory.systemTemp.createTemp('qixing-day-history-');
    addTearDown(() => dir.delete(recursive: true));
    final repo = MemoryTaskRepository();
    final yesterday = DateTime(2026, 12, 5);
    var now = DateTime(2026, 12, 5, 12);
    final due = Task(
      id: 'due',
      title: '准备回家礼物',
      created: now,
      deadline: DateTime(2026, 12, 5, 18),
    );
    final overdue = Task(
      id: 'overdue',
      title: '昨天已逾期',
      created: DateTime(2026, 12, 4),
      deadline: DateTime(2026, 12, 4, 20),
    );
    await repo.save(due);
    await repo.save(overdue);

    Future<AppController> start() async {
      final service = TaskService(
        repo: repo,
        scheduler: const SlackScheduler(),
        workRule: WorkTimeRule.standard,
        clock: () => now,
      );
      await service.refreshSchedule();
      final controller = AppController(
        service: service,
        taskDir: dir.path,
        dayHistory: DayHistory(FileDayHistoryPort(dir.path)),
      );
      await controller.bootstrap();
      return controller;
    }

    final first = await start();
    final expected = first.dayHistory!.forDay(yesterday)!;
    expect(expected, unfinishedTasks([overdue, due]));
    first.dispose();

    now = DateTime(2026, 12, 6, 9);
    final second = await start();
    addTearDown(second.dispose);
    await second.complete(due.id);
    await repo.save(
      overdue.copyWith(title: '已改名', deadline: DateTime(2026, 12, 8, 20)),
    );
    await second.refresh();
    final reloaded = await FileDayHistoryPort(dir.path).load();

    final detail = buildDayDetail(
      book: LogBook.empty,
      tasks: second.tasks,
      day: yesterday,
      now: now,
      todayView: second.todayView,
      savedUnfinished: second.dayHistory!.forDay(yesterday),
    );
    expect(detail.unfinished, expected);
    expect(detail.completed, isEmpty);
    expect(reloaded[yesterday], expected);
    expect(reloaded[dayOf(now)], isEmpty);

    now = DateTime(2026, 12, 7, 9);
    final history = DayHistory(FileDayHistoryPort(dir.path));
    await history.load();
    final timeline = buildTimeline(
      book: LogBook.empty,
      tasks: const [],
      now: now,
      todayRemaining: 0,
      unfinishedDays: history.daysWithTasks,
    );
    expect(timeline.items.whereType<TimelineDay>().single.day, yesterday);
  });
}
