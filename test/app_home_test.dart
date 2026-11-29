import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qixing/application/logbook_service.dart';
import 'package:qixing/application/task_service.dart';
import 'package:qixing/domain/task.dart';
import 'package:qixing/domain/time_context.dart';
import 'package:qixing/repository/memory_logbook_repository.dart';
import 'package:qixing/repository/memory_task_repository.dart';
import 'package:qixing/scheduler/slack_scheduler.dart';
import 'package:qixing/ui/app_controller.dart';
import 'package:qixing/ui/shells/android_shell.dart';
import 'package:qixing/ui/shells/app_day.dart';
import 'package:qixing/ui/shells/app_home.dart';
import 'package:qixing/ui/shells/app_index.dart';

import 'test_app.dart';

/// App 四屏（app-home.md）：首页时间流 / 当天详情 / 索引 / 设置。
void main() {
  Future<AppController> make() async {
    final controller = AppController(
      service: TaskService(
        repo: MemoryTaskRepository(),
        scheduler: const SlackScheduler(),
        workRule: WorkTimeRule.standard,
      ),
      taskDir: 'ignored',
      logBookService: LogBookService(repo: MemoryLogBookRepository()),
    );
    await controller.logBookService!.load();
    return controller;
  }

  DateTime dayBefore(int days) {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day)
        .subtract(Duration(days: days));
  }

  Future<void> pumpHome(
    WidgetTester tester,
    AppController controller, {
    ValueChanged<DateTime>? onOpenDetail,
    ValueChanged<DateTime>? onOpenIndex,
    ValueNotifier<DateTime?>? scroll,
  }) async {
    final request = scroll ?? ValueNotifier<DateTime?>(null);
    if (scroll == null) addTearDown(request.dispose);
    await tester.pumpWidget(testApp(
      home: Scaffold(
        body: AppHome(
          controller: controller,
          scrollRequest: request,
          onOpenDetail: onOpenDetail ?? (_) {},
          onOpenIndex: onOpenIndex ?? (_) {},
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('首页空态：只有今天块，没有月份节', (tester) async {
    final controller = await make();
    await pumpHome(tester, controller);

    expect(find.textContaining('今天 · '), findsOneWidget);
    expect(find.text('今天完成 0 件 · 还剩 0 件'), findsOneWidget);
    expect(find.textContaining('月 · '), findsNothing,
        reason: '什么记录都没有时，不造假月份节');
  });

  testWidgets('今天块原地写日签：回车落盘，写完仍在', (tester) async {
    final controller = await make();
    await pumpHome(tester, controller);

    await tester.tap(find.text('今天一句话…'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), ' 今天这一句 ');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    expect(controller.dailyNoteToday, '今天这一句');
    expect(find.text('今天这一句'), findsOneWidget);
    expect(find.text('今天一句话…'), findsNothing);
  });

  testWidgets('历史日行：日期 + 正文 + 摘要；点行去当天详情', (tester) async {
    final controller = await make();
    final y = dayBefore(1);
    await controller.setDailyNote(y, '昨天写的那句');
    DateTime? opened;
    await pumpHome(tester, controller, onOpenDetail: (d) => opened = d);

    expect(find.text('昨天写的那句'), findsOneWidget);
    expect(find.textContaining(' · 周'), findsWidgets);
    await tester.tap(find.text('昨天写的那句'));
    await tester.pumpAndSettle();
    expect(opened, y);
  });

  testWidgets('段卡：默认收起；展开列出段内日签；点日签行去当天详情', (tester) async {
    final controller = await make();
    final end = dayBefore(1);
    final start = dayBefore(3);
    await controller.addLog(start: start, end: end, text: '三天在外面');
    await controller.setDailyNote(end, '路上这句');
    DateTime? opened;
    await pumpHome(tester, controller, onOpenDetail: (d) => opened = d);

    expect(find.text('三天在外面'), findsOneWidget);
    expect(find.text('1 条'), findsOneWidget);
    expect(find.text('路上这句'), findsNothing, reason: '默认收起');
    expect(find.text('展开'), findsOneWidget);

    await tester.tap(find.text('展开'));
    await tester.pumpAndSettle();
    expect(find.text('路上这句'), findsOneWidget);
    expect(find.text('收起'), findsOneWidget);

    await tester.tap(find.text('路上这句'));
    await tester.pumpAndSettle();
    expect(opened, end);
  });

  testWidgets('段内零条日签：段卡照出，不摆"展开"', (tester) async {
    final controller = await make();
    await controller.addLog(
      start: dayBefore(3),
      end: dayBefore(2),
      text: '只圈了日期',
    );
    await pumpHome(tester, controller);

    expect(find.text('只圈了日期'), findsOneWidget);
    expect(find.text('0 条'), findsOneWidget);
    expect(find.text('展开'), findsNothing);
  });

  testWidgets('段内那天的完成件照样出行：不重复段里那句，点行去当天详情', (tester) async {
    final controller = await make();
    final end = dayBefore(1);
    final start = dayBefore(3);
    await controller.addLog(start: start, end: end, text: '三天在外面');
    await controller.setDailyNote(end, '路上这句');
    await controller.service.repo.save(Task(
      id: 'done-in-seg',
      title: '路上办完的一件',
      created: start,
      estimatedWork: 30,
      remainingWork: 0,
      status: TaskStatus.completed,
      completedAt: DateTime(end.year, end.month, end.day, 12, 0),
    ));
    await controller.refresh();
    DateTime? opened;
    await pumpHome(tester, controller, onOpenDetail: (d) => opened = d);

    expect(find.text('路上这句'), findsNothing, reason: '段卡默认收起');
    final row = find.text('完成 1 件');
    expect(row, findsOneWidget, reason: '段内那天的完成件仍出行');
    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(opened, end);
  });

  testWidgets('月节头：点它去索引页那个月', (tester) async {
    final controller = await make();
    final y = dayBefore(1);
    await controller.setDailyNote(y, '有一句');
    DateTime? month;
    await pumpHome(tester, controller, onOpenIndex: (m) => month = m);

    final label = '${y.month} 月 · 1 天';
    expect(find.textContaining(label), findsOneWidget);
    await tester.tap(find.textContaining(label));
    await tester.pumpAndSettle();
    expect(month, DateTime(y.year, y.month));
  });

  testWidgets('索引页：点有内容的那天回传日期；空月点不动', (tester) async {
    final controller = await make();
    final y = dayBefore(1);
    await controller.setDailyNote(y, '有一句');
    DateTime? picked;
    await tester.pumpWidget(testApp(
      home: Scaffold(
        body: AppIndex(
          controller: controller,
          initialMonth: DateTime(y.year, y.month),
          onPickDay: (d) => picked = d,
        ),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.textContaining('${y.month} 月 · 1 天'), findsOneWidget);
    await tester.tap(
      find.byKey(ValueKey('index-day-${y.year}-${y.month}-${y.day}')),
    );
    await tester.pumpAndSettle();
    expect(picked, y);

    // 下个月是空月：整月灰着，点不动。
    picked = null;
    await tester.tap(find.byKey(const ValueKey('index-next')));
    await tester.pumpAndSettle();
    final next = DateTime(y.year, y.month + 1);
    expect(find.textContaining('${next.month} 月 · 0 天'), findsOneWidget);
    await tester.tap(
      find.byKey(ValueKey('index-day-${next.year}-${next.month}-1')),
    );
    await tester.pumpAndSettle();
    expect(picked, isNull);
  });

  testWidgets('当天详情：日签可改、完成与没做完、记录段都只读', (tester) async {
    final controller = await make();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    await controller.setDailyNote(today, '今天一句');
    await controller.addLog(start: today, end: today, text: '那天的记录');
    final done = await controller.service.createTask(
      title: '做完的',
      deadline: DateTime(today.year, today.month, today.day, 9, 0),
      type: TaskType.flex,
    );
    await controller.service.completeTask(done.id);
    final todo = await controller.service.createTask(
      title: '还没交的',
      deadline: DateTime(today.year, today.month, today.day, 18, 0),
      type: TaskType.flex,
    );

    Task? tapped;
    await tester.pumpWidget(testApp(
      home: Scaffold(
        body: AppDayDetail(
          controller: controller,
          day: today,
          onTaskTap: (t) => tapped = t,
        ),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('今天一句'), findsOneWidget);
    expect(find.text('那天的记录'), findsOneWidget);
    expect(find.text('做完的'), findsOneWidget);
    expect(find.text('还没交的'), findsOneWidget);
    expect(find.text('完成的事'), findsOneWidget);
    expect(find.text('没做完的'), findsOneWidget);

    await tester.tap(find.text('还没交的'));
    await tester.pumpAndSettle();
    expect(tapped?.id, todo.id);

    await tester.tap(find.text('今天一句'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '改成这句');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(controller.noteTextOf(today), '改成这句');
  });

  testWidgets('壳：首页右上角进设置屏，返回回首页', (tester) async {
    final controller = await make();
    controller.markPanelUnavailable(); // 抽屉兜底形态
    await tester.pumpWidget(testApp(home: AndroidShell(controller: controller)));
    await tester.pumpAndSettle();

    expect(find.text('启行'), findsOneWidget);
    await tester.tap(find.byTooltip('设置'));
    await tester.pumpAndSettle();
    expect(find.text('整理内核属性文件'), findsOneWidget);
    expect(find.text('设置'), findsOneWidget);

    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();
    expect(find.text('启行'), findsOneWidget);
  });

  testWidgets('壳：索引页点某天 → 回首页并滚到那天', (tester) async {
    final controller = await make();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    // 最近 15 天各一句：保证首页比一屏长，滚到最老那天才有意义。
    final days = <DateTime>[];
    for (var i = 1; i <= 15; i++) {
      final d = today.subtract(Duration(days: i));
      days.add(d);
      await controller.setDailyNote(d, '第 $i 天');
    }
    final oldest = days.last;
    final oldestMonthCount =
        days.where((d) => d.year == oldest.year && d.month == oldest.month).length;
    controller.markPanelUnavailable();
    await tester.binding.setSurfaceSize(const Size(400, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(testApp(home: AndroidShell(controller: controller)));
    await tester.pumpAndSettle();

    final label = '${oldest.month} 月 · $oldestMonthCount 天';
    await tester.scrollUntilVisible(find.textContaining(label), 400,
        scrollable: find.byType(Scrollable).first);
    await tester.tap(find.textContaining(label));
    await tester.pumpAndSettle();

    await tester.tap(
      find.byKey(ValueKey('index-day-${oldest.year}-${oldest.month}-${oldest.day}')),
    );
    await tester.pumpAndSettle();

    expect(find.text('启行'), findsOneWidget);
    final rect = tester.getRect(find.text('第 15 天'));
    expect(rect.top, greaterThanOrEqualTo(0));
    expect(rect.bottom, lessThanOrEqualTo(800));
  });

  testWidgets('索引点段内某天：回首页先展开那段再滚过去', (tester) async {
    final controller = await make();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final end = today.subtract(const Duration(days: 1));
    final start = today.subtract(const Duration(days: 3));
    await controller.addLog(start: start, end: end, text: '段正文');
    await controller.setDailyNote(end, '段内那句');
    controller.markPanelUnavailable();
    await tester.binding.setSurfaceSize(const Size(400, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(testApp(home: AndroidShell(controller: controller)));
    await tester.pumpAndSettle();

    // 首页的月份节头（段卡落在这个月）→ 索引。
    await tester.tap(find.textContaining('${end.month} 月 · ').first);
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(ValueKey('index-day-${end.year}-${end.month}-${end.day}')),
    );
    await tester.pumpAndSettle();

    expect(find.text('启行'), findsOneWidget);
    expect(find.text('段内那句'), findsOneWidget,
        reason: '段内那天没有日行，首页要先展开段卡再滚到那一行');
  });

  testWidgets('索引点段内某天（只有完成件）：滚到日行，不展开段卡', (tester) async {
    final controller = await make();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final end = today.subtract(const Duration(days: 1));
    final start = today.subtract(const Duration(days: 3));
    final day = today.subtract(const Duration(days: 2));
    await controller.addLog(start: start, end: end, text: '段正文');
    await controller.setDailyNote(end, '段内那句');
    await controller.service.repo.save(Task(
      id: 'done-in-seg-2',
      title: '段里办完的',
      created: start,
      estimatedWork: 30,
      remainingWork: 0,
      status: TaskStatus.completed,
      completedAt: DateTime(day.year, day.month, day.day, 12, 0),
    ));
    await controller.refresh();
    controller.markPanelUnavailable();
    await tester.binding.setSurfaceSize(const Size(400, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(testApp(home: AndroidShell(controller: controller)));
    await tester.pumpAndSettle();

    await tester.tap(find.textContaining('${end.month} 月 · ').first);
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(ValueKey('index-day-${day.year}-${day.month}-${day.day}')),
    );
    await tester.pumpAndSettle();

    expect(find.text('启行'), findsOneWidget);
    expect(find.text('完成 1 件'), findsOneWidget);
    expect(find.text('展开'), findsOneWidget,
        reason: '那天只有完成件、没有日签，段卡不该被展开');
    expect(find.text('段内那句'), findsNothing, reason: '段卡仍是收起的');
  });

  testWidgets('壳：详情里点任务 → 面板不可用就开抽屉定位', (tester) async {
    final controller = await make();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final task = await controller.service.createTask(
      title: '今天要交的',
      deadline: DateTime(today.year, today.month, today.day, 23, 59),
      type: TaskType.fixed,
    );
    controller.markPanelUnavailable();
    await tester.pumpWidget(testApp(home: AndroidShell(controller: controller)));
    await tester.pumpAndSettle();

    // 首页今天摘要行 → 当天详情。
    await tester.tap(find.textContaining('今天完成 '));
    await tester.pumpAndSettle();
    expect(find.text('今天要交的'), findsOneWidget);

    // 详情里点任务：没有 panelExpander → 展开失败 → 回首页 + 开抽屉。
    await tester.tap(find.text('今天要交的'));
    await tester.pumpAndSettle();

    expect(controller.panelUnavailable, isTrue);
    expect(find.byType(TabBar), findsOneWidget, reason: '抽屉作为兜底已打开');
    expect(task.id, isNotEmpty);
  });

  testWidgets('壳：点日行进当天详情，返回回首页', (tester) async {
    final controller = await make();
    final y = dayBefore(1);
    await controller.setDailyNote(y, '昨天那句');
    controller.markPanelUnavailable();
    await tester.pumpWidget(testApp(home: AndroidShell(controller: controller)));
    await tester.pumpAndSettle();

    await tester.tap(find.text('昨天那句'));
    await tester.pumpAndSettle();
    expect(find.text('完成的事'), findsOneWidget);

    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();
    expect(find.text('启行'), findsOneWidget);
  });
}
