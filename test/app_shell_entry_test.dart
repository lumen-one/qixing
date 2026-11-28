import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qixing/application/delivery.dart';
import 'package:qixing/application/settings.dart';
import 'package:qixing/application/task_service.dart';
import 'package:qixing/domain/task.dart';
import 'package:qixing/domain/time_context.dart';
import 'package:qixing/repository/memory_task_repository.dart';
import 'package:qixing/scheduler/slack_scheduler.dart';
import 'package:qixing/ui/app_controller.dart';
import 'package:qixing/ui/panel_pages.dart';
import 'package:qixing/ui/shells/android_shell.dart';

/// App 内的入口（ui-interaction.md §6.0 / §10 第 12 条）。
///
/// 侧边栏本体只有系统级悬浮面板那一套：贴屏把手恒开（**前台也显示**），App 内
/// **没有**自己的一份把手与滑出面板，也没有右下角那颗『侧边栏』FAB。
/// 抽屉按 `canUsePanel` 条件化：有可用面板时只有程序化兜底，没有菜单按钮；
/// 没权限 / 本次运行展开失败过才露出菜单。
void main() {
  final now = DateTime(2026, 10, 7, 10, 0);

  Future<AppController> pumpShell(
    WidgetTester tester, {
    String? defaultPage,
    bool overlay = false,
  }) async {
    final svc = TaskService(
      repo: MemoryTaskRepository(),
      scheduler: const SlackScheduler(),
      workRule: WorkTimeRule.standard,
      clock: () => now,
    );
    final controller = AppController(
      service: svc,
      taskDir: 'ignored',
      // guideSeen：否则首次展开会弹引导对话框，干扰后面的断言。
      settingsPort: _MemorySettingsPort(
          AppSettings.defaults.copyWith(guideSeen: true, defaultPage: defaultPage)),
      permissions: _Permissions(overlay: overlay),
    );
    await tester.binding.setSurfaceSize(const Size(400, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.runAsync(controller.bootstrap);
    await tester
        .pumpWidget(MaterialApp(home: AndroidShell(controller: controller)));
    await tester.pumpAndSettle();
    return controller;
  }

  /// 抽屉当前停在哪一页：读 TabBarView 头上那个控制器，比"哪段文字在屏幕上"
  /// 靠谱——TabBarView 会留着相邻页，文字只能证明它在树里。
  int drawerPage(WidgetTester tester) =>
      DefaultTabController.of(tester.element(find.byType(TabBarView))).index;

  testWidgets('设置页没有『侧边栏』FAB（v1.31 撤掉的那颗）', (tester) async {
    await pumpShell(tester);

    final scaffold = tester.widget<Scaffold>(find.byType(Scaffold).first);
    expect(scaffold.floatingActionButton, isNull);
    // 面板右下角那对 FAB（日历 / +）是另一回事：按文案排掉，只查入口这颗。
    expect(find.widgetWithText(FloatingActionButton, '侧边栏'), findsNothing);
  });

  testWidgets('抽屉那条路还在：点菜单仍能呼出四页', (tester) async {
    await pumpShell(tester);

    await tester.tap(find.byIcon(Icons.menu));
    await tester.pumpAndSettle();

    expect(find.byType(TabBar), findsOneWidget, reason: '抽屉已展开');
  });

  testWidgets('抽屉起手页 = 设置里的默认页（§9 第 12 条）', (tester) async {
    final controller = await pumpShell(tester, defaultPage: 'completed');

    controller.requestOpenPanel();
    await tester.pumpAndSettle();

    expect(drawerPage(tester), PanelPage.completed.index,
        reason: '设成已完成，抽屉就该落在已完成页');
  });

  testWidgets('点通知定位压过默认页：落在目标页', (tester) async {
    final controller = await pumpShell(tester, defaultPage: 'completed');

    final task = await controller.service.createTask(
      title: '交水电费',
      deadline: DateTime(2026, 10, 7, 14, 0),
      type: TaskType.fixed,
    );
    controller.locateTask(task.id);
    await tester.pumpAndSettle();

    expect(drawerPage(tester), PanelPage.today.index,
        reason: '今天的件定位到今日清单，不被默认页（已完成）盖掉');
  });

  testWidgets('点收尾提醒：同样压过默认页，落今日清单', (tester) async {
    final controller = await pumpShell(tester, defaultPage: 'pool');

    // 收尾提醒没有具体任务可定位，只给目标页（决定卡 2026-11-26）。
    controller.openTodayFromNotification();
    await tester.pumpAndSettle();

    expect(drawerPage(tester), PanelPage.today.index);
  });

  testWidgets('有悬浮窗权限：没有菜单按钮，边缘滑动也关掉', (tester) async {
    await pumpShell(tester, overlay: true);

    expect(find.byIcon(Icons.menu), findsNothing,
        reason: '有可用面板时任务只能从把手拉出面板进');
    final scaffold = tester.widget<Scaffold>(find.byType(Scaffold).first);
    expect(scaffold.drawerEnableOpenDragGesture, isFalse,
        reason: '第二条入口不能靠边缘滑动偷偷留着');
    expect(scaffold.drawer, isNotNull,
        reason: '抽屉本体要留着：expandOverlay 失败时还要程序化打开定位');
  });

  testWidgets('expandOverlay 回 false：抽屉入口立刻回来', (tester) async {
    final controller = await pumpShell(tester, overlay: true);
    expect(find.byIcon(Icons.menu), findsNothing);

    controller.panelExpander = ({
      String? focusTaskId,
      String? focusNoteDay,
      String? page,
    }) async =>
        false;
    final ok = await controller.expandOverlay(focusTaskId: 't1');
    await tester.pumpAndSettle();

    expect(ok, isFalse);
    expect(controller.panelUnavailable, isTrue);
    expect(controller.canUsePanel, isFalse);
    expect(find.byIcon(Icons.menu), findsOneWidget,
        reason: '面板展开失败 = 没有可用入口，必须把抽屉露出来');
  });
}

/// 悬浮窗权限的假端口：其余权限一律视为已授予。
class _Permissions implements PermissionPort {
  _Permissions({required this.overlay});

  bool overlay;

  @override
  Future<bool> ensure(PermissionKind kind) async => granted(kind);

  @override
  Future<bool> granted(PermissionKind kind) async =>
      kind == PermissionKind.overlayWindow ? overlay : true;
}

/// 内存版 SettingsPort：测试里不碰磁盘（bootstrap 只用它读一次）。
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
