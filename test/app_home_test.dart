import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qixing/application/day_history.dart';
import 'package:qixing/application/logbook_service.dart';
import 'package:qixing/application/plan_service.dart';
import 'package:qixing/application/task_service.dart';
import 'package:qixing/domain/logbook.dart';
import 'package:qixing/domain/plan.dart';
import 'package:qixing/domain/task.dart';
import 'package:qixing/domain/time_context.dart';
import 'package:qixing/repository/memory_logbook_repository.dart';
import 'package:qixing/repository/memory_plan_repository.dart';
import 'package:qixing/repository/memory_task_repository.dart';
import 'package:qixing/scheduler/slack_scheduler.dart';
import 'package:qixing/ui/app_controller.dart';
import 'package:qixing/ui/app_format.dart';
import 'package:qixing/ui/shells/android_shell.dart';
import 'package:qixing/ui/shells/app_day.dart';
import 'package:qixing/ui/shells/app_home.dart';
import 'package:qixing/ui/shells/app_review.dart';

import 'test_app.dart';

/// App 四屏（app-home.md）：首页 / 当天详情 / 月度回顾 / 设置。
void main() {
  Future<AppController> make({
    MemoryLogBookRepository? logBookRepo,
    DayHistory? dayHistory,
  }) async {
    final controller = AppController(
      service: TaskService(
        repo: MemoryTaskRepository(),
        scheduler: const SlackScheduler(),
        workRule: WorkTimeRule.standard,
      ),
      taskDir: 'ignored',
      dayHistory: dayHistory,
      logBookService: LogBookService(
        repo: logBookRepo ?? MemoryLogBookRepository(),
      ),
      planService: PlanService(repo: MemoryPlanRepository()),
      dailyRecordService: PlanService(repo: MemoryPlanRepository()),
    );
    await controller.logBookService!.load();
    return controller;
  }

  DateTime dayBefore(int days) {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day)
        .subtract(Duration(days: days));
  }

  /// 本月内的一天。1 号跑的时候 [dayBefore] 的"昨天"已经落到上个月，
  /// 而月度回顾只统计当月——这两处要点的是本月里的日子。
  DateTime dayThisMonth() {
    final now = DateTime.now();
    return now.day > 1 ? dayBefore(1) : DateTime(now.year, now.month, now.day);
  }

  Future<void> pumpHome(
    WidgetTester tester,
    AppController controller, {
    ValueChanged<DateTime>? onOpenDetail,
    ValueChanged<DateTime>? onOpenIndex,
    VoidCallback? onOpenSettings,
    ValueNotifier<DateTime?>? scroll,
  }) async {
    final request = scroll ?? ValueNotifier<DateTime?>(null);
    if (scroll == null) addTearDown(request.dispose);
    await tester.binding.setSurfaceSize(const Size(400, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(testApp(
      home: Scaffold(
        body: AppHome(
          controller: controller,
          scrollRequest: request,
          onOpenDetail: onOpenDetail ?? (_) {},
          onOpenIndex: onOpenIndex ?? (_) {},
          onOpenSettings: onOpenSettings ?? () {},
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('空态：只有本月卡，不摆"近期活动"', (tester) async {
    final controller = await make();
    await pumpHome(tester, controller);

    expect(find.text('启行'), findsOneWidget);
    expect(find.textContaining('今天 · '), findsOneWidget);
    expect(find.text('写一句月记'), findsOneWidget);
    expect(find.text('完成 0 件 · 还剩 0 件'), findsOneWidget);
    expect(find.text('近期活动'), findsNothing,
        reason: '一条记录都没有时不摆空的时间轴');
  });

  testWidgets('今天卡原地写日签：回车落盘，写完仍在', (tester) async {
    final controller = await make();
    await pumpHome(tester, controller);

    final placeholder = find.text('今天一句话…');
    final placeholderStyle = tester.widget<Text>(placeholder).style!;
    expect(placeholderStyle.fontWeight, FontWeight.w400);
    expect(placeholderStyle.color!.a, lessThan(1));

    await tester.tap(placeholder);
    await tester.pumpAndSettle();
    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.decoration!.hintStyle, placeholderStyle);
    expect(field.style!.fontWeight, FontWeight.w700);
    await tester.enterText(find.byType(TextField), ' 今天这一句 ');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    expect(controller.dailyNoteToday, '今天这一句');
    expect(find.text('今天这一句'), findsOneWidget);
    expect(find.text('今天一句话…'), findsNothing);
  });

  testWidgets('本月月记：显示月记那句；整张卡点进月度回顾', (tester) async {
    final controller = await make();
    final now = DateTime.now();
    await controller.setMonthNote(now.year, now.month, '软硬一体项目结合');
    DateTime? month;
    await pumpHome(tester, controller, onOpenIndex: (m) => month = m);

    expect(find.text('${now.month} 月月记'), findsOneWidget);
    expect(find.text('软硬一体项目结合'), findsOneWidget);
    await tester.tap(find.text('软硬一体项目结合'));
    await tester.pumpAndSettle();
    expect(month, DateTime(now.year, now.month));
  });

  testWidgets('历史日行：日期 + 一行正文；点行去当天详情', (tester) async {
    final controller = await make();
    final y = dayBefore(1);
    await controller.setDailyNote(y, '昨天写的那句');
    DateTime? opened;
    await pumpHome(tester, controller, onOpenDetail: (d) => opened = d);

    expect(find.text('昨天写的那句'), findsOneWidget);
    expect(find.textContaining(' 周'), findsWidgets);
    await tester.ensureVisible(find.text('昨天写的那句'));
    await tester.pumpAndSettle();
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
    expect(find.text('共 3 天'), findsOneWidget);
    expect(find.text('路上这句'), findsNothing, reason: '默认收起');

    await tester.tap(find.text('共 3 天'));
    await tester.pumpAndSettle();
    expect(find.text('路上这句'), findsOneWidget);

    await tester.ensureVisible(find.text('路上这句'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('路上这句'));
    await tester.pumpAndSettle();
    expect(opened, end);
  });

  testWidgets('段内没有可展开的行：天数紧跟日期，不给折叠箭头', (tester) async {
    final controller = await make();
    final start = dayBefore(3);
    final end = dayBefore(2);
    await controller.addLog(
      start: start,
      end: end,
      text: '只圈了日期',
    );
    await pumpHome(tester, controller);
    await tester.binding.setSurfaceSize(const Size(360, 800));
    await tester.pumpAndSettle();

    expect(find.text('只圈了日期'), findsOneWidget);
    final dayCount = find.text('共 2 天');
    final range = segmentRange(LogSegment.range(start: start, end: end));
    final title = find.ancestor(
      of: dayCount,
      matching: find.byWidgetPredicate(
        (widget) =>
            widget is Text &&
            widget.textSpan?.toPlainText(includePlaceholders: false) == range,
      ),
    );
    expect(title, findsOneWidget);
    final countStyle = tester.widget<Text>(dayCount).style!;
    final dateStyle = tester.widget<Text>(title).style!;
    expect(countStyle.fontSize, lessThan(dateStyle.fontSize!));
    expect(countStyle.fontWeight!.index, lessThan(dateStyle.fontWeight!.index));
    expect(find.byIcon(Icons.expand_more), findsNothing);

    final normalHeight = tester.getRect(dayCount).height;
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpAndSettle();
    expect(tester.getRect(dayCount).height, closeTo(normalHeight * 1.5, 1));
  });

  testWidgets('段内那天的完成件收进段卡：默认收起，展开后点行去当天详情', (tester) async {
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
    expect(find.textContaining('完成 1 件'), findsNothing,
        reason: '段内的完成件不再单独出行');
    expect(find.text('共 3 天'), findsOneWidget);

    await tester.tap(find.text('共 3 天'));
    await tester.pumpAndSettle();
    final row = find.textContaining('完成 1 件');
    expect(row, findsOneWidget);

    await tester.ensureVisible(row);
    await tester.pumpAndSettle();
    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(opened, end);
  });

  testWidgets('段外只有完成件的日行：仍在流里，点行去当天详情', (tester) async {
    final controller = await make();
    final day = dayBefore(1);
    await controller.service.repo.save(Task(
      id: 'done-outside',
      title: '段外干完的',
      created: day,
      estimatedWork: 30,
      remainingWork: 0,
      status: TaskStatus.completed,
      completedAt: DateTime(day.year, day.month, day.day, 10, 0),
    ));
    await controller.refresh();
    DateTime? opened;
    await pumpHome(tester, controller, onOpenDetail: (d) => opened = d);

    final row = find.textContaining('完成 1 件');
    expect(row, findsOneWidget);
    await tester.ensureVisible(row);
    await tester.pumpAndSettle();
    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(opened, day);
  });

  testWidgets('往月分隔：月份 + 目标卡 + 当月事实，整块点进那个月的回顾', (tester) async {
    final controller = await make();
    // 上个月的最后一天（dayBefore(1) 可能还在本月）。
    final prev = DateTime(DateTime.now().year, DateTime.now().month, 1)
        .subtract(const Duration(days: 1));
    final month = DateTime(prev.year, prev.month);
    await controller.setMonthNote(month.year, month.month, '上个月的目标');
    await controller.setDailyNote(prev, '上个月那句');
    await controller.service.repo.save(Task(
      id: 'done-prev-month',
      title: '上个月办完的',
      created: prev,
      estimatedWork: 30,
      remainingWork: 0,
      status: TaskStatus.completed,
      completedAt: DateTime(prev.year, prev.month, prev.day, 10, 0),
    ));
    await controller.refresh();
    DateTime? opened;
    await pumpHome(tester, controller, onOpenIndex: (m) => opened = m);

    expect(find.text('${month.month} 月月记'), findsOneWidget);
    expect(find.text('上个月的目标'), findsOneWidget);
    expect(find.text('0 段 · 1 件'), findsOneWidget);

    await tester.ensureVisible(find.text('上个月的目标'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('上个月的目标'));
    await tester.pumpAndSettle();
    expect(opened, month);
  });

  testWidgets('月度回顾：保存月记，选日留在回顾页，首页定位单独触发', (tester) async {
    final controller = await make();
    final now = DateTime.now();
    final month = DateTime(now.year, now.month);
    await controller.setDailyNote(dayThisMonth(), '有一句');
    DateTime? picked;
    await tester.pumpWidget(
      testApp(
        home: Scaffold(
          body: AppMonthReview(
            controller: controller,
            initialMonth: month,
            onLocateInHome: (d) => picked = d,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('日签 1 天'), findsOneWidget);

    await tester.tap(find.text('写一句月记'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '这个月要做的事');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    expect(
      controller.logBook.monthNoteOf(month.year, month.month)?.text,
      '这个月要做的事',
    );
    expect(find.text('这个月要做的事'), findsOneWidget);

    final y = dayThisMonth();
    await tester.tap(
      find.byKey(ValueKey('index-day-${y.year}-${y.month}-${y.day}')),
    );
    await tester.pumpAndSettle();
    expect(picked, isNull);
    expect(find.text('有一句'), findsOneWidget);
    await tester.ensureVisible(find.text('在首页定位'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('在首页定位'));
    await tester.pumpAndSettle();
    expect(picked, y);
  });

  testWidgets('月度回顾：编排可单独回看，切换日期更新编排和记录', (tester) async {
    final controller = await make();
    final now = DateTime.now();
    final month = DateTime(now.year, now.month - 1);
    final recordDay = DateTime(month.year, month.month, 3);
    final planDay = DateTime(month.year, month.month, 4);
    await controller.setDailyNote(recordDay, '记录这一天');
    await controller.addLog(
      start: recordDay,
      end: recordDay,
      text: '这一段的记录',
    );
    await controller.setPlanEntries(recordDay, const [
      PlanEntry(title: '这一天的编排'),
    ]);
    await controller.setPlanEntries(
        recordDay,
        const [
          PlanEntry(title: '实际做完的事', minutesOfDay: 540),
        ],
        dailyRecord: true);
    await controller.setPlanEntries(planDay, const [
      PlanEntry(title: '有时刻的编排', minutesOfDay: 510),
      PlanEntry(title: '无时刻的编排'),
    ]);
    await tester.pumpWidget(
      testApp(
        home: Scaffold(
          body: AppMonthReview(
            controller: controller,
            initialMonth: month,
            onLocateInHome: (_) {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('编排 2 天'), findsOneWidget);
    expect(find.text('08:30'), findsOneWidget);
    expect(find.text('有时刻的编排'), findsOneWidget);
    expect(find.text('无时刻的编排'), findsOneWidget);
    expect(find.text('实际做完的事'), findsNothing);
    expect(find.text('在首页定位'), findsNothing);

    await tester.tap(
      find.byKey(ValueKey('index-day-${month.year}-${month.month}-3')),
    );
    await tester.pumpAndSettle();
    expect(find.text('有时刻的编排'), findsNothing);
    expect(find.text('每日记录'), findsOneWidget);
    expect(find.text('记录这一天'), findsOneWidget);
    expect(find.text('实际做完的事'), findsOneWidget);
    final sections = [
      find.text('记录这一天'),
      find.text('段记录'),
      find.text('这一段的记录'),
      find.text('每日记录'),
      find.text('实际做完的事'),
      find.text('每日编排'),
      find.text('这一天的编排'),
    ];
    for (var i = 1; i < sections.length; i++) {
      expect(
        tester.getTopLeft(sections[i - 1]).dy,
        lessThan(tester.getTopLeft(sections[i]).dy),
      );
    }

    await tester.tap(find.byKey(const ValueKey('index-next')));
    await tester.pumpAndSettle();
    expect(find.text('记录这一天'), findsNothing);
    expect(find.text('添加日签'), findsOneWidget);
  });

  testWidgets('月度回顾：为选中的空白日期添加、修改与清空日签', (tester) async {
    final controller = await make(logBookRepo: _FailOnceLogBookRepository());
    final now = DateTime.now();
    final day = DateTime(now.year, now.month - 1, 6);
    await tester.binding.setSurfaceSize(const Size(400, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(testApp(
      home: Scaffold(
        body: AppMonthReview(
          controller: controller,
          initialMonth: day,
          onLocateInHome: (_) {},
        ),
      ),
    ));
    await tester.pumpAndSettle();

    final cell = find.byKey(ValueKey('index-day-${day.year}-${day.month}-6'));
    await tester.tap(cell);
    await tester.pumpAndSettle();
    await tester.tap(find.text('添加日签'));
    await tester.pumpAndSettle();
    expect(find.text('${day.month}月6日 · 日签'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '补写这一天');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(controller.logBook.noteOf(day), isNull);
    expect(find.text('保存失败，请重试'), findsOneWidget);
    expect(find.text('补写这一天'), findsOneWidget);
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    expect(controller.logBook.noteOf(day)?.text, '补写这一天');
    expect(find.text('日签 1 天'), findsOneWidget);
    expect(tester.widget<Semantics>(cell).properties.label, contains('有日签'));

    await tester.tap(find.text('补写这一天'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '改写这一天');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(controller.logBook.noteOf(day)?.text, '改写这一天');

    await tester.tap(find.text('改写这一天'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(controller.logBook.noteOf(day), isNull);
    expect(find.text('日签 0 天'), findsOneWidget);
    expect(find.text('添加日签'), findsOneWidget);
    expect(tester.widget<Semantics>(cell).properties.selected, isTrue);
  });

  testWidgets('月度回顾：未来日期不可选', (tester) async {
    final controller = await make();
    final now = DateTime.now();
    DateTime? picked;
    await tester.pumpWidget(
      testApp(
        home: Scaffold(
          body: AppMonthReview(
            controller: controller,
            initialMonth: DateTime(now.year, now.month + 1),
            onLocateInHome: (d) => picked = d,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final next = DateTime(now.year, now.month + 1);
    await tester.tap(
      find.byKey(ValueKey('index-day-${next.year}-${next.month}-1')),
    );
    await tester.pumpAndSettle();
    expect(picked, isNull);
    expect(find.text('这个月还没开始'), findsOneWidget);
    expect(find.text('添加日签'), findsNothing);
  });

  testWidgets('滚到某天：直接把那条滚进视野', (tester) async {
    final controller = await make();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final days = <DateTime>[];
    for (var i = 1; i <= 15; i++) {
      final d = today.subtract(Duration(days: i));
      days.add(d);
      await controller.setDailyNote(d, '第 $i 天');
    }
    final oldest = days.last;
    await tester.binding.setSurfaceSize(const Size(400, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final scroll = ValueNotifier<DateTime?>(null);
    addTearDown(scroll.dispose);
    await pumpHome(tester, controller, scroll: scroll);

    scroll.value = oldest;
    await tester.pumpAndSettle();
    final rect = tester.getRect(find.text('第 15 天'));
    expect(rect.top, greaterThanOrEqualTo(0));
    expect(rect.bottom, lessThanOrEqualTo(800));
  });

  testWidgets('当天详情：日签标题加粗，空白提示弱化', (tester) async {
    final controller = await make();
    addTearDown(controller.dispose);
    await tester.pumpWidget(testApp(
      home: Scaffold(
        body: AppDayDetail(
          controller: controller,
          day: DateTime.now(),
          onTaskTap: (_) {},
        ),
      ),
    ));
    await tester.pumpAndSettle();

    final label = find.text('日签');
    final placeholder = find.text('写一句…');
    final theme = Theme.of(tester.element(label));
    final hintColor = theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.72);
    expect(tester.widget<Text>(label).style!.fontWeight, FontWeight.w700);
    expect(tester.widget<Text>(label).style!.color, theme.colorScheme.onSurface);
    expect(tester.widget<Text>(placeholder).style!.fontWeight, FontWeight.w400);
    expect(tester.widget<Text>(placeholder).style!.color, hintColor);

    await tester.tap(placeholder);
    await tester.pumpAndSettle();
    final hint = tester.widget<TextField>(find.byType(TextField))
        .decoration!.hintStyle!;
    expect(hint.fontWeight, FontWeight.w400);
    expect(hint.color, hintColor);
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

    String? tapped;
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
    expect(tapped, todo.id);

    await tester.tap(find.text('今天一句'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '改成这句');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(controller.noteTextOf(today), '改成这句');
  });

  testWidgets('壳：首页齿轮进设置屏，返回回首页', (tester) async {
    final controller = await make();
    await tester.pumpWidget(testApp(home: AndroidShell(controller: controller)));
    await tester.pumpAndSettle();

    expect(find.text('启行'), findsOneWidget);
    await tester.tap(find.byTooltip('设置'));
    await tester.pumpAndSettle();
    final title = tester.widget<Text>(find.text('设置'));
    expect(title.style?.fontSize, 28);
    expect(title.style?.fontWeight, FontWeight.w700);
    expect(title.style?.letterSpacing, 2);
    final cleanup = find.text('清理无用的任务属性文件');
    await tester.scrollUntilVisible(
      cleanup,
      240,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(cleanup, findsOneWidget);

    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();
    expect(find.text('启行'), findsOneWidget);
  });

  testWidgets('壳：本月卡进月度回顾，定位按钮回首页', (tester) async {
    final controller = await make();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    await controller.setMonthNote(now.year, now.month, '本月那句');
    await controller.setDailyNote(today, '今天一句');
    await tester.binding.setSurfaceSize(const Size(400, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      testApp(home: AndroidShell(controller: controller)),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('本月那句'));
    await tester.pumpAndSettle();
    expect(find.text('月度回顾'), findsOneWidget);
    expect(find.text('日签 1 天'), findsOneWidget);

    await tester.tap(
      find.byKey(
        ValueKey('index-day-${today.year}-${today.month}-${today.day}'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('今天一句'), findsOneWidget);
    expect(find.text('每日记录'), findsNothing);
    await tester.ensureVisible(find.text('在首页定位'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('在首页定位'));
    await tester.pumpAndSettle();
    expect(find.text('启行'), findsOneWidget);
  });

  testWidgets('壳：点日行进当天详情，返回回首页', (tester) async {
    final controller = await make();
    final y = dayBefore(1);
    await controller.setDailyNote(y, '昨天那句');
    await tester.pumpWidget(testApp(home: AndroidShell(controller: controller)));
    await tester.pumpAndSettle();

    // 壳顶栏 + 本月卡 + 今天卡占掉大半屏，日行常在首屏之外；月初时它还落在
    // 往月那一段，更要先滚进来——不然 tap 打的是屏幕外一个点。
    await tester.ensureVisible(find.text('昨天那句'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('昨天那句'));
    await tester.pumpAndSettle();
    expect(find.text('完成的事'), findsOneWidget);

    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();
    expect(find.text('启行'), findsOneWidget);
  });

  testWidgets('月度回顾：往月只有未完成快照时默认选中该日，可定位到首页', (tester) async {
    final now = DateTime.now();
    final day = DateTime(now.year, now.month - 1, 5);
    final history = DayHistory(_StoredDayHistory({
      day: [(id: 'gift', title: '准备回家礼物', deadline: null)],
    }));
    await history.load();
    final controller = await make(dayHistory: history);
    addTearDown(controller.dispose);
    DateTime? located;
    await tester.pumpWidget(testApp(
      home: Scaffold(
        body: AppMonthReview(
          controller: controller,
          initialMonth: day,
          onLocateInHome: (date) => located = date,
        ),
      ),
    ));
    await tester.pumpAndSettle();

    final locate = find.text('在首页定位');
    await tester.ensureVisible(locate);
    await tester.pumpAndSettle();
    await tester.tap(locate);
    await tester.pumpAndSettle();
    expect(located, day);
  });

  testWidgets('壳：只有未完成快照的历史日也能点进详情', (tester) async {
    final yesterday = dayBefore(1);
    final deadline = yesterday.add(const Duration(hours: 18));
    final history = DayHistory(_StoredDayHistory({
      yesterday: [(id: 'gift', title: '准备回家礼物', deadline: deadline)],
    }));
    await history.load();
    final controller = await make(dayHistory: history);
    addTearDown(controller.dispose);
    await tester.pumpWidget(testApp(home: AndroidShell(controller: controller)));
    await tester.pumpAndSettle();

    final row = find.text(
      '${monthDayLabel(yesterday)} ${weekdayLabel(yesterday)}',
    );
    await tester.ensureVisible(row);
    await tester.pumpAndSettle();
    await tester.tap(row);
    await tester.pumpAndSettle();

    expect(find.text('没做完的'), findsOneWidget);
    expect(find.text('准备回家礼物'), findsOneWidget);
  });

  testWidgets('壳：详情里点任务 → 面板打不开就留在原地提示', (tester) async {
    final controller = await make();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    await controller.service.createTask(
      title: '今天要交的',
      deadline: DateTime(today.year, today.month, today.day, 23, 59),
      type: TaskType.fixed,
    );
    await tester.pumpWidget(testApp(home: AndroidShell(controller: controller)));
    await tester.pumpAndSettle();

    // 本月卡那一行 → 当天详情。
    await tester.tap(find.textContaining('完成 0 件 · 还剩 '));
    await tester.pumpAndSettle();
    expect(find.text('今天要交的'), findsOneWidget);

    await tester.tap(find.text('今天要交的'));
    await tester.pumpAndSettle();

    expect(find.text(panelUnavailableNotice), findsOneWidget);
    expect(find.text('今天要交的'), findsOneWidget,
        reason: '不跳首页、不开抽屉，留在原地');
    expect(find.byType(TabBar), findsNothing, reason: 'App 内没有四页清单');
  });
}


class _FailOnceLogBookRepository extends MemoryLogBookRepository {
  bool _fail = true;

  @override
  Future<void> save(LogBook book) async {
    if (_fail) {
      _fail = false;
      throw StateError('test write failure');
    }
    await super.save(book);
  }
}

class _StoredDayHistory implements DayHistoryPort {
  _StoredDayHistory(this.days);

  final Map<DateTime, List<UnfinishedTask>> days;

  @override
  Future<Map<DateTime, List<UnfinishedTask>>> load() async => days;

  @override
  Future<void> save(DateTime day, List<UnfinishedTask> tasks) async {
    days[day] = tasks;
  }
}
