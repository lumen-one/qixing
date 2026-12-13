import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qixing/application/task_service.dart';
import 'package:qixing/domain/task.dart';
import 'package:qixing/domain/time_context.dart';
import 'package:qixing/repository/memory_task_repository.dart';
import 'package:qixing/scheduler/slack_scheduler.dart';
import 'package:qixing/ui/app_controller.dart';
import 'package:qixing/ui/panels/completed_panel.dart';
import 'package:qixing/ui/widgets/task_selection.dart';
import 'package:qixing/ui/widgets/task_tile.dart';

void main() {
  Future<AppController> mount(WidgetTester tester, int earlierCount) async {
    final repo = MemoryTaskRepository();
    final now = DateTime.now();
    for (var i = 1; i <= earlierCount; i++) {
      await repo.save(
        Task(
          id: 'earlier-$i',
          title: '历史任务 $i',
          status: TaskStatus.completed,
          completedAt: DateTime(now.year, now.month, now.day - i - 1),
        ),
      );
    }
    await repo.save(
      Task(
        id: 'today',
        title: '今天的任务',
        status: TaskStatus.completed,
        completedAt: now,
      ),
    );
    final service = TaskService(
      repo: repo,
      scheduler: const SlackScheduler(),
      workRule: WorkTimeRule.standard,
    );
    await service.refreshSchedule();
    final controller = AppController(service: service, taskDir: '');
    final selection = TaskSelection();
    addTearDown(controller.dispose);
    addTearDown(selection.dispose);
    await tester.binding.setSurfaceSize(const Size(240, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListenableBuilder(
            listenable: controller,
            builder: (_, _) =>
                CompletedPanel(controller: controller, selection: selection),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return controller;
  }

  testWidgets('更早超过五条时可一次展开余下任务并收起', (tester) async {
    await mount(tester, 7);

    final expand = find.text('展开其余 2 条');
    expect(find.text('今天的任务'), findsOneWidget);
    for (var i = 1; i <= 5; i++) {
      expect(find.text('历史任务 $i'), findsOneWidget);
    }
    expect(find.text('历史任务 6'), findsNothing);
    expect(find.text('历史任务 7'), findsNothing);
    expect(find.text('废弃'), findsOneWidget);

    await tester.tap(expand);
    await tester.pumpAndSettle();
    expect(find.text('历史任务 6'), findsOneWidget);
    expect(find.text('历史任务 7'), findsOneWidget);

    await tester.tap(find.text('收起'));
    await tester.pumpAndSettle();
    expect(find.text('历史任务 5'), findsOneWidget);
    expect(find.text('历史任务 6'), findsNothing);
    expect(find.text('历史任务 7'), findsNothing);
    expect(expand, findsOneWidget);
  });

  testWidgets('更早刚好五条时没有展开按钮', (tester) async {
    await mount(tester, 5);

    expect(find.text('历史任务 5'), findsOneWidget);
    expect(find.byType(TextButton), findsNothing);
  });

  testWidgets('定位到折叠范围的任务时展开并保留高亮', (tester) async {
    final controller = await mount(tester, 6);
    final target = find.widgetWithText(TaskTile, '历史任务 6');
    expect(target, findsNothing);

    expect(controller.locateTask('earlier-6'), isTrue);
    await tester.pumpAndSettle();
    expect(tester.widget<TaskTile>(target).highlight, isTrue);

    await tester.tap(find.text('收起'));
    await tester.pumpAndSettle();
    expect(target, findsNothing);
    expect(find.text('展开其余 1 条'), findsOneWidget);
  });
}
