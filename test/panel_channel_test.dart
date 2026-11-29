import 'package:flutter_test/flutter_test.dart';
import 'package:qixing/application/task_service.dart';
import 'package:qixing/domain/time_context.dart';
import 'package:qixing/repository/memory_task_repository.dart';
import 'package:qixing/scheduler/slack_scheduler.dart';
import 'package:qixing/ui/app_controller.dart';
import 'package:qixing/ui/panel_pages.dart';

/// 应用 → 面板的反向通道（docs/sockets/delivery.md）在控制器这一层的口径：
/// `expandOverlay` 的参数与失败判定、日签定位的"今天才高亮"、页定位。
/// App 内没有可退的清单：失败只回 false，提示由调用方发起。
void main() {
  AppController make() => AppController(
        service: TaskService(
          repo: MemoryTaskRepository(),
          scheduler: const SlackScheduler(),
          workRule: WorkTimeRule.standard,
        ),
        taskDir: 'ignored',
      );

  test('expandOverlay 把三个参数原样交给装配点', () async {
    final controller = make();
    String? gotTask;
    String? gotNote;
    String? gotPage;

    controller.panelExpander = ({
      String? focusTaskId,
      String? focusNoteDay,
      String? page,
    }) async {
      gotTask = focusTaskId;
      gotNote = focusNoteDay;
      gotPage = page;
      return true;
    };

    final ok = await controller.expandOverlay(
      focusTaskId: 't1',
      focusNoteDay: '2026-11-28',
      page: 'plan',
    );

    expect(ok, isTrue);
    expect(gotTask, 't1');
    expect(gotNote, '2026-11-28');
    expect(gotPage, 'plan');
  });

  test('expandOverlay 回 false / 没装配：只回 false，提示由调用方发起', () async {
    final controller = make();

    expect(await controller.expandOverlay(), isFalse,
        reason: '桌面与测试没有装配反向通道');
    expect(controller.pendingNotice, isNull,
        reason: '控制器不替调用方决定"要不要提示"');

    final other = make();
    other.panelExpander = ({
      String? focusTaskId,
      String? focusNoteDay,
      String? page,
    }) async =>
        false;
    expect(await other.expandOverlay(focusTaskId: 't'), isFalse);

    other.reportPanelUnavailable();
    expect(other.pendingNotice, panelUnavailableNotice);
    expect(other.consumeNotice(), panelUnavailableNotice);
    expect(other.pendingNotice, isNull, reason: '读一次即清');
  });

  test('日签定位：今天设高亮并落今日页；不是今天只落页', () {
    final controller = make();

    controller.locateNoteDay(DateTime.now());
    expect(controller.focusPage, PanelPage.today.index);
    expect(controller.focusedNoteDay, isNotNull);

    controller.clearNoteFocus();
    expect(controller.focusedNoteDay, isNull);

    controller.locateNoteDay(DateTime.now().subtract(const Duration(days: 1)));
    expect(controller.focusPage, PanelPage.today.index);
    expect(controller.focusedNoteDay, isNull,
        reason: '不是今天只落今日页，不设高亮');
  });

  test('页定位：反向通道的 page 落到对应的页序号', () {
    final controller = make();

    controller.requestPanelPage(PanelPage.notes);
    expect(controller.focusPage, PanelPage.notes.index);

    // 编排覆盖页盖在今日页上：悬浮壳那一路先落今日页、再开覆盖页。
    controller.requestPanelPage(PanelPage.today);
    controller.openPlan();
    expect(controller.focusPage, PanelPage.today.index);
    expect(controller.planOpen, isTrue);
  });
}
