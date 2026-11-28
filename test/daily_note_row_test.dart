import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qixing/application/logbook_service.dart';
import 'package:qixing/application/task_service.dart';
import 'package:qixing/domain/time_context.dart';
import 'package:qixing/repository/memory_logbook_repository.dart';
import 'package:qixing/repository/markdown_task_repository.dart';
import 'package:qixing/scheduler/slack_scheduler.dart';
import 'package:qixing/ui/app_controller.dart';
import 'package:qixing/ui/panels/today_panel.dart';
import 'package:qixing/ui/widgets/task_selection.dart';

/// 今日页日期行下面那一行（panels/today.md『日期行下面的日签行』）：
/// 只在提醒开着、且过了设定时刻才出现；写完仍可看可改。
void main() {
  Future<AppController> build(WidgetTester tester) async {
    final tmp = Directory.systemTemp.createTempSync('gtd_note_row');
    addTearDown(() {
      try {
        if (tmp.existsSync()) tmp.deleteSync(recursive: true);
      } catch (_) {}
    });
    final svc = TaskService(
      repo: MarkdownTaskRepository(tmp.path),
      scheduler: const SlackScheduler(),
      workRule: WorkTimeRule.standard,
    );
    final controller = AppController(
      service: svc,
      taskDir: tmp.path,
      logBookService: LogBookService(repo: MemoryLogBookRepository()),
    );
    return controller;
  }

  Future<void> pump(WidgetTester tester, AppController controller) async {
    final selection = TaskSelection();
    addTearDown(selection.dispose);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: AnimatedBuilder(
          animation: controller,
          builder: (_, _) =>
              TodayPanel(controller: controller, selection: selection),
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('提醒关掉：那一行不出现', (tester) async {
    final controller = await build(tester);
    await controller
        .updateSettings(controller.settings.copyWith(noteReminderEnabled: false));
    await pump(tester, controller);

    expect(find.text('今天一句话…'), findsNothing);
  });

  testWidgets('开着且过了时刻：空着是灰字；写完原地变，行不消失', (tester) async {
    final controller = await build(tester);
    // 时刻设成 0 点：一天里任何时刻都算"过了"，测试不挑运行钟点。
    await controller.updateSettings(controller.settings.copyWith(
      noteReminderEnabled: true,
      noteReminderMinutes: 0,
    ));
    await pump(tester, controller);

    expect(find.text('今天一句话…'), findsOneWidget);

    await tester.tap(find.text('今天一句话…'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '一天都在外面');
    await tester.tap(find.text('完成'));
    await tester.pumpAndSettle();

    expect(controller.noteTextOf(DateTime.now()), '一天都在外面');
    expect(find.text('一天都在外面'), findsOneWidget, reason: '写完仍在，可看可改');
    expect(find.text('今天一句话…'), findsNothing);
  });

  testWidgets('定位到日签：高亮一次后自己清掉（用完即清）', (tester) async {
    final controller = await build(tester);
    await controller.updateSettings(controller.settings.copyWith(
      noteReminderEnabled: true,
      noteReminderMinutes: 0,
    ));
    await pump(tester, controller);

    controller.locateNoteDay(DateTime.now());
    await tester.pump();
    expect(controller.focusedNoteDay, isNotNull);
    expect(find.text('今天一句话…'), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 1300));
    await tester.pump();
    expect(controller.focusedNoteDay, isNull,
        reason: '定位是"看这里"的提示，不是常驻选中态');
  });
}
