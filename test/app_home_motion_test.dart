import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qixing/application/logbook_service.dart';
import 'package:qixing/application/task_service.dart';
import 'package:qixing/domain/time_context.dart';
import 'package:qixing/repository/memory_logbook_repository.dart';
import 'package:qixing/repository/memory_task_repository.dart';
import 'package:qixing/scheduler/slack_scheduler.dart';
import 'package:qixing/ui/app_controller.dart';
import 'package:qixing/ui/shells/app_home.dart';

import 'test_app.dart';

/// 首页动效（app-home.md「动效」）：入场要把内容交代出来，展开要把位置还回去。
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

  Future<void> pumpHome(WidgetTester tester, AppController controller) async {
    await tester.binding.setSurfaceSize(const Size(400, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final scroll = ValueNotifier<DateTime?>(null);
    addTearDown(scroll.dispose);
    await tester.pumpWidget(testApp(
      home: Scaffold(
        body: AppHome(
          controller: controller,
          scrollRequest: scroll,
          onOpenDetail: (_) {},
          onOpenIndex: (_) {},
          onOpenSettings: () {},
        ),
      ),
    ));
  }

  /// 入场给每一项套的那层：[Opacity] 里夹一个 [Transform]。
  List<double> introOpacity(WidgetTester tester) => tester
      .widgetList<Opacity>(find.byType(Opacity))
      .where((w) => w.child is Transform)
      .map((w) => w.opacity)
      .toList();

  testWidgets('首帧入场：中途在过渡，收束后每一项都不透明', (tester) async {
    final controller = await make();
    await controller.setDailyNote(dayBefore(1), '昨天那句');
    await pumpHome(tester, controller);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 90));

    final mid = introOpacity(tester);
    expect(mid, isNotEmpty, reason: '入场层在');
    expect(mid.any((o) => o > 0 && o < 0.95), isTrue, reason: '中途该有半透明的项');

    await tester.pumpAndSettle();
    expect(introOpacity(tester).every((o) => o == 1), isTrue,
        reason: '收束后不能留下透明的内容');
  });

  testWidgets('段卡展开把下面顶下去，收起后原样还回来', (tester) async {
    final controller = await make();
    await controller.addLog(
      start: dayBefore(3),
      end: dayBefore(1),
      text: '三天在外面',
    );
    await controller.setDailyNote(dayBefore(1), '路上这句');
    await controller.setDailyNote(dayBefore(6), '更早那句');
    await pumpHome(tester, controller);
    await tester.pumpAndSettle();

    final below = find.text('更早那句');
    expect(below, findsOneWidget);
    final before = tester.getTopLeft(below).dy;

    await tester.tap(find.text('共 1 天'));
    await tester.pumpAndSettle();
    expect(find.text('路上这句'), findsOneWidget);
    expect(tester.getTopLeft(below).dy, greaterThan(before),
        reason: '展开的行把下面的条目顶下去');

    await tester.tap(find.text('共 1 天'));
    await tester.pumpAndSettle();
    expect(find.text('路上这句'), findsNothing);
    expect(tester.getTopLeft(below).dy, before, reason: '收起后几何回到原样');
  });
}
