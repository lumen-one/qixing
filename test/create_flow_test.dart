import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qixing/application/settings.dart';
import 'package:qixing/application/task_service.dart';
import 'package:qixing/domain/schedule.dart';
import 'package:qixing/domain/time_context.dart';
import 'package:qixing/repository/memory_task_repository.dart';
import 'package:qixing/scheduler/slack_scheduler.dart';
import 'package:qixing/ui/app_controller.dart';
import 'package:qixing/ui/dialogs/create_task_sheet.dart';
import 'package:qixing/ui/panel_pages.dart';
import 'package:qixing/ui/panels/side_panel.dart';

import 'test_app.dart';

/// 新建流程（ui-interaction.md §5.1）：**先问什么时候，再填内容**。
///
/// 锁四条边界：『+』不再跳过日期直接落三无（那是它以前的默认态）；第 1 页是
/// 月历，点某天先弹时刻、确定才翻页；时刻取消退回月历（不替人拍 18:00）；
/// 『不排期』仍能建成长期任务——这条显式入口断了，桌面上就没有建三无的路
/// （快记只在系统级悬浮把手）。
void main() {
  Future<AppController> pumpShell(WidgetTester tester,
      {ScheduleMode mode = ScheduleMode.manual,
      bool askImportance = false}) async {
    final svc = TaskService(
      repo: MemoryTaskRepository(),
      scheduler: const SlackScheduler(),
      workRule: WorkTimeRule.standard,
      clock: () => DateTime(2026, 10, 7, 10, 0),
    );
    final controller = AppController(
      service: svc,
      taskDir: 'ignored',
      settingsPort: _MemorySettingsPort(
        AppSettings.defaults.copyWith(
            guideSeen: true,
            scheduleMode: mode,
            askImportance: askImportance),
      ),
    );
    await tester.binding.setSurfaceSize(const Size(420, 860));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.runAsync(controller.bootstrap);
    // 新建流程走面板右下角那双钮：这里用与桌面左栏同一套 [SidePanel] 当宿主
    // （App 内没有抽屉，四页只在面板里）。
    final pageCtrl =
        PageController(initialPage: defaultPanelPageIndex(controller.settings));
    addTearDown(pageCtrl.dispose);
    await tester.pumpWidget(
      testApp(
        home: Scaffold(
          body: SidePanel(
            controller: controller,
            pageCtrl: pageCtrl,
            onOpenCalendar: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return controller;
  }

  /// 点右下角「+」→ 落到日期页。
  Future<void> openCreateFlow(WidgetTester tester) async {
    await tester.tap(find.widgetWithIcon(FloatingActionButton, Icons.add));
    await tester.pumpAndSettle();
  }

  /// 月历上某天那一格（组件给每天的格子挂了 `day-y-m-d` 的 key）。
  Finder dayCell(DateTime d) =>
      find.byKey(ValueKey('day-${d.year}-${d.month}-${d.day}'));

  /// 点某天 + 在时刻弹层里点『确定』（初值即默认整点）。
  Future<void> tapDay(WidgetTester tester, DateTime d) async {
    await tester.tap(dayCell(d));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '确定'));
    await tester.pumpAndSettle();
  }

  testWidgets('点「+」先打开屏幕居中的月历，标题框还没出现', (tester) async {
    await pumpShell(tester);
    await openCreateFlow(tester);

    expect(find.text('什么时候？'), findsOneWidget);
    expect(find.text('标题'), findsNothing, reason: '日期没定之前不问内容');
    expect(dayCell(DateTime.now()), findsOneWidget, reason: '第 1 页是月历');
    expect(find.widgetWithText(TextButton, '不排期'), findsOneWidget);
    final card = find.descendant(
      of: find.byType(Dialog),
      matching: find.byWidgetPredicate((widget) =>
          widget is Material && widget.type == MaterialType.card),
    );
    expect(tester.getCenter(card), const Offset(210, 430));
  });

  testWidgets('点某天先弹时刻：标题带日期，确定才翻页', (tester) async {
    await pumpShell(tester);
    await openCreateFlow(tester);

    final today = DateTime.now();
    await tester.tap(dayCell(today));
    await tester.pumpAndSettle();

    expect(find.textContaining('几点？'), findsOneWidget,
        reason: '滚轮盖住了月历，标题得说清是哪天');
    expect(find.textContaining(RegExp(r'^\d+-\d+ 周')),
        findsOneWidget);
    expect(find.text('标题'), findsNothing, reason: '时刻没定之前还是不问内容');
    expect(
      find.descendant(
          of: find.byType(ListWheelScrollView), matching: find.text('18')),
      findsOneWidget,
      reason: '截止型默认落 18:00（月历里也有个 18 号，得限定在滚轮里）',
    );

    await tester.tap(find.widgetWithText(FilledButton, '确定'));
    await tester.pumpAndSettle();
    expect(find.text('标题'), findsOneWidget);
    expect(find.textContaining('18:00'), findsWidgets);
  });

  testWidgets('时刻取消：退回月历，那天仍高亮，不替人拍默认值', (tester) async {
    await pumpShell(tester);
    await openCreateFlow(tester);

    final today = DateTime.now();
    await tester.tap(dayCell(today));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, '取消'));
    await tester.pumpAndSettle();

    expect(find.text('什么时候？'), findsOneWidget, reason: '还在第 1 页');
    expect(find.text('标题'), findsNothing);
    final cell = tester.widget<Text>(
      find.descendant(of: dayCell(today), matching: find.text('${today.day}')),
    );
    expect(cell.style?.color, Colors.white, reason: '取消后那天仍是选中的');
  });

  testWidgets('点今天那格：日期落 18:00，填完标题即建', (tester) async {
    final controller = await pumpShell(tester);
    await openCreateFlow(tester);

    await tapDay(tester, DateTime.now());

    expect(find.text('标题'), findsOneWidget);
    // 只认日期行本身（「截止型」也是含"截止"的文本）
    expect(find.textContaining(RegExp(r'^截止 \d')), findsOneWidget);
    expect(find.textContaining('18:00'), findsWidgets);

    await tester.enterText(find.byType(TextField).first, '写周报');
    await tester.pumpAndSettle();
    await tester.tap(find.text('✱ 创建'));
    await tester.pumpAndSettle();

    final task = controller.tasks.single;
    expect(task.title, '写周报');
    expect(task.deadline!.hour, 18);
    expect(task.deadline!.day, DateTime.now().day);
    expect(task.isLongTerm, isFalse, reason: '有截止 → 按时长，缺省 30 分钟');
    expect(task.estimatedWork, 30);
    expect(task.alarmEnabled, isFalse,
        reason: '新建的『闹钟』默认关：普通提醒本来就有声（§7.0）');
  });

  testWidgets('切『开始型』：时刻不被改掉（时刻已经由弹层定过）', (tester) async {
    final controller = await pumpShell(tester);
    await openCreateFlow(tester);

    final today = DateTime.now();
    await tapDay(tester, today);
    expect(find.textContaining('18:00'), findsWidgets);

    await tester.tap(find.text('开始型'));
    await tester.pumpAndSettle();

    expect(find.textContaining(RegExp(r'^开始 \d')), findsOneWidget,
        reason: '日期行的文案跟着类型走');
    expect(find.textContaining('18:00'), findsWidgets,
        reason: '时刻不因切类型而变');
    expect(find.text('12:00'), findsNothing);

    await tester.enterText(find.byType(TextField).first, '开会');
    await tester.pumpAndSettle();
    await tester.tap(find.text('✱ 创建'));
    await tester.pumpAndSettle();

    final task = controller.tasks.single;
    expect(task.type.name, 'fixed');
    expect(task.deadline, DateTime(today.year, today.month, today.day, 18));
  });

  // 问多少由档位与开关决定（§5.1 / §7.0）：新建表单按档位裁行，重要度另看
  // 『问重要度』。『闹钟』按"这件会不会走到时点提醒"裁：开始型一直摆，截止型
  // 只在无排序档摆（标准档的截止型走软提醒，开了也没处用）。
  testWidgets('无排序档只问标题和日期：工时与重要度不出现，闹钟照摆', (tester) async {
    await pumpShell(tester); // 新装默认 = 无排序
    await openCreateFlow(tester);
    await tapDay(tester, DateTime.now());

    expect(find.text('工作强度'), findsNothing);
    expect(find.text('重要度'), findsNothing);
    expect(find.text('闹钟'), findsOneWidget);
  });

  testWidgets('标准档多问工时；截止型不摆闹钟（走软提醒）', (tester) async {
    await pumpShell(tester, mode: ScheduleMode.standard);
    await openCreateFlow(tester);
    await tapDay(tester, DateTime.now());

    expect(find.text('工作强度'), findsOneWidget);
    expect(find.text('重要度'), findsNothing);
    expect(find.text('闹钟'), findsNothing,
        reason: '标准档的截止型走软提醒，闹钟只能给时点提醒');
  });

  testWidgets('标准档切开始型：闹钟那一行出现', (tester) async {
    await pumpShell(tester, mode: ScheduleMode.standard);
    await openCreateFlow(tester);
    await tapDay(tester, DateTime.now());

    expect(find.text('闹钟'), findsNothing);
    await tester.tap(find.text('开始型'));
    await tester.pumpAndSettle();
    expect(find.text('闹钟'), findsOneWidget, reason: '开始型到点是时点提醒');
  });

  testWidgets('打开『问重要度』才问；截止型仍不摆闹钟', (tester) async {
    await pumpShell(tester, mode: ScheduleMode.standard, askImportance: true);
    await openCreateFlow(tester);
    await tapDay(tester, DateTime.now());

    expect(find.text('工作强度'), findsOneWidget);
    expect(find.text('重要度'), findsOneWidget);
    expect(find.text('闹钟'), findsNothing);
  });

  testWidgets('『改日期』退回月历：那天保持高亮，再点只换日不再弹时刻', (tester) async {
    await pumpShell(tester);
    await openCreateFlow(tester);

    final today = DateTime.now();
    await tapDay(tester, today);
    await tester.enterText(find.byType(TextField).first, '写周报');
    await tester.pumpAndSettle();

    await tester.tap(find.text('改日期'));
    await tester.pumpAndSettle();

    expect(find.text('什么时候？'), findsOneWidget);
    // 格子里的数字被强调圈选中时是白色（选中态），未选中取默认色。
    final cell = tester.widget<Text>(
      find.descendant(of: dayCell(today), matching: find.text('${today.day}')),
    );
    expect(cell.style?.color, Colors.white, reason: '回月历时那天仍是选中的');

    final other = today.day == 1
        ? today.add(const Duration(days: 1))
        : DateTime(today.year, today.month, 1);
    await tester.tap(dayCell(other));
    await tester.pumpAndSettle();
    expect(find.textContaining('几点？'), findsNothing,
        reason: '『改日期』只换日：时刻已经定过，不再弹一层');
    expect(find.textContaining('18:00'), findsWidgets,
        reason: '换日沿用原来那一刻');
    expect(find.text('写周报'), findsOneWidget, reason: '已填的标题不丢');
  });

  testWidgets('『不排期』建成长期任务：无截止、不估工时、不弹时刻', (tester) async {
    final controller = await pumpShell(tester);
    await openCreateFlow(tester);

    await tester.tap(find.widgetWithText(TextButton, '不排期'));
    await tester.pumpAndSettle();

    expect(find.text('不排期（散件）'), findsOneWidget);
    expect(find.textContaining('几点？'), findsNothing, reason: '没有日期可配');

    await tester.enterText(find.byType(TextField).first, '学一门外语');
    await tester.pumpAndSettle();
    await tester.tap(find.text('✱ 创建'));
    await tester.pumpAndSettle();

    final task = controller.tasks.single;
    expect(task.deadline, isNull);
    expect(task.estimatedWork, isNull);
    expect(task.isLongTerm, isTrue);
  });
  testWidgets('面板最矮的 240×320：第 1 页不溢出', (tester) async {
    await tester.binding.setSurfaceSize(const Size(240, 320));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final controller = AppController(
      service: TaskService(
        repo: MemoryTaskRepository(),
        scheduler: const SlackScheduler(),
        workRule: WorkTimeRule.standard,
      ),
      taskDir: 'ignored',
    );
    await tester.pumpWidget(testApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => Center(
            child: TextButton(
              onPressed: () => showCreateFlow(context, controller),
              child: const Text('加'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('加'));
    await tester.pumpAndSettle();

    expect(find.text('什么时候？'), findsOneWidget);
    expect(tester.takeException(), isNull, reason: '可用高度不够时压格子，不溢出');

    // 最窄的窗口里，日期仍可点，叠上来的时刻滚轮也得放得下。
    await tester.tap(dayCell(DateTime.now()));
    await tester.pumpAndSettle();
    expect(find.textContaining('几点？'), findsOneWidget);
    expect(tester.takeException(), isNull, reason: '三列滚轮在 240 宽里不溢出');
  });
}

class _MemorySettingsPort implements SettingsPort {
  AppSettings current;

  _MemorySettingsPort(this.current);

  @override
  Future<AppSettings> load() async => current;

  @override
  Future<void> save(AppSettings settings) async {
    current = settings;
  }
}
