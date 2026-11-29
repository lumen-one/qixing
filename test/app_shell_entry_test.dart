import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qixing/application/settings.dart';
import 'package:qixing/application/task_service.dart';
import 'package:qixing/domain/time_context.dart';
import 'package:qixing/repository/memory_task_repository.dart';
import 'package:qixing/scheduler/slack_scheduler.dart';
import 'package:qixing/ui/app_controller.dart';
import 'package:qixing/ui/shells/android_shell.dart';

/// App 壳的入口（ui-interaction.md §6.0 / §10）。
///
/// 侧边栏本体只有系统级悬浮面板那一套：贴屏把手恒开（**前台也显示**），App 内
/// **没有**自己的一份把手与滑出面板、没有右下角那颗『侧边栏』FAB，也没有抽屉
/// ——四页只在面板里，面板起不来时 App 只提示一句。
void main() {
  final now = DateTime(2026, 10, 7, 10, 0);

  Future<AppController> pumpShell(WidgetTester tester) async {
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
          AppSettings.defaults.copyWith(guideSeen: true)),
    );
    await tester.binding.setSurfaceSize(const Size(400, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.runAsync(controller.bootstrap);
    await tester
        .pumpWidget(MaterialApp(home: AndroidShell(controller: controller)));
    await tester.pumpAndSettle();
    return controller;
  }

  testWidgets('首页没有『侧边栏』FAB，也没有标题栏菜单', (tester) async {
    await pumpShell(tester);

    final scaffold = tester.widget<Scaffold>(find.byType(Scaffold).first);
    expect(scaffold.floatingActionButton, isNull);
    expect(scaffold.drawer, isNull, reason: '抽屉已撤：App 内不摆第二套清单');
    expect(find.byIcon(Icons.menu), findsNothing,
        reason: '把手是四页的唯一入口');
    // 面板右下角那对 FAB（日历 / +）是另一回事：它们不在 App 壳里。
    expect(find.widgetWithText(FloatingActionButton, '侧边栏'), findsNothing);
  });

  testWidgets('面板起不来：App 只提示一句，不留任何清单入口', (tester) async {
    final controller = await pumpShell(tester);
    controller.panelExpander = ({
      String? focusTaskId,
      String? focusNoteDay,
      String? page,
    }) async =>
        false;

    final ok = await controller.expandOverlay(focusTaskId: 't1');
    controller.reportPanelUnavailable();
    await tester.pumpAndSettle();

    expect(ok, isFalse);
    expect(find.text(panelUnavailableNotice), findsOneWidget);
    expect(find.byType(TabBar), findsNothing);
    expect(find.byIcon(Icons.menu), findsNothing);

    // 提示要给出下一步：设置屏第一个区就是权限引导。
    expect(find.widgetWithText(SnackBarAction, '去设置'), findsOneWidget);
    await tester.tap(find.text('去设置'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('返回'), findsOneWidget, reason: '已经落在设置屏');
  });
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
