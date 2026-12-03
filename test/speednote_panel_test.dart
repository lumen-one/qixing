import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qixing/application/speednote_service.dart';
import 'package:qixing/application/task_service.dart';
import 'package:qixing/domain/speednote.dart';
import 'package:qixing/domain/time_context.dart';
import 'package:qixing/repository/memory_speednote_repository.dart';
import 'package:qixing/repository/memory_task_repository.dart';
import 'package:qixing/scheduler/slack_scheduler.dart';
import 'package:qixing/ui/app_controller.dart';
import 'package:qixing/ui/panels/speednote_panel.dart';
import 'package:qixing/ui/widgets/notes_blocks.dart';

/// 速记覆盖页（§6.13）：标签栏、折叠、新建、删除。
void main() {
  final epoch = DateTime(2026, 11, 4, 16);

  AppController makeController(List<SpeedNote> notes) {
    final tasks = TaskService(
      repo: MemoryTaskRepository(),
      scheduler: const SlackScheduler(),
      workRule: WorkTimeRule.standard,
      clock: () => DateTime(2026, 11, 4, 9),
    );
    return AppController(
      service: tasks,
      taskDir: '/tmp/tasks',
      speedNoteService:
          SpeedNoteService(repo: MemorySpeedNoteRepository(notes)),
    );
  }

  Future<void> pumpOverlay(WidgetTester tester, AppController c) async {
    await c.refreshSpeedNotes();
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SizedBox(
          width: 320,
          height: 620,
          child: SpeedNoteOverlay(controller: c, onClose: () async {}),
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  /// 正文里的标题（目录条上也有同名文字，那不是折叠头）。
  Finder heading(String text) => find.descendant(
        of: find.byType(NotesBlockView),
        matching: find.text(text),
      );

  List<SpeedNote> twoNotes() => [
        SpeedNote(
          id: 'a',
          title: '甲',
          created: epoch,
          body: '# 一\n\n- 第一项\n\n## 二\n\n- 第二项',
        ),
        SpeedNote(
          id: 'b',
          title: '乙',
          created: epoch,
          body: '第二条正文',
        ),
      ];

  testWidgets('标签栏摆出全部速记，计数是总条数', (tester) async {
    final c = makeController(twoNotes());
    await pumpOverlay(tester, c);

    expect(find.text('甲'), findsOneWidget);
    expect(find.text('乙'), findsOneWidget);
    expect(find.text('2 条'), findsOneWidget);
  });

  testWidgets('点标签换一条', (tester) async {
    final c = makeController(twoNotes());
    await pumpOverlay(tester, c);

    expect(find.text('第一项'), findsOneWidget);
    await tester.tap(find.text('乙'));
    await tester.pumpAndSettle();

    expect(find.text('第一项'), findsNothing);
    expect(find.text('第二条正文'), findsOneWidget);
  });

  testWidgets('点标题收起这一节，再点展开', (tester) async {
    final c = makeController(twoNotes());
    await pumpOverlay(tester, c);

    // 一级标题收起时连它下面的二级标题一起收。
    await tester.tap(heading('一'));
    await tester.pumpAndSettle();
    expect(find.text('第一项'), findsNothing);
    expect(find.text('第二项'), findsNothing);

    await tester.tap(heading('一'));
    await tester.pumpAndSettle();
    expect(find.text('第一项'), findsOneWidget);

    // 只收二级，一级下面的正文还在。
    await tester.tap(heading('二'));
    await tester.pumpAndSettle();
    expect(find.text('第一项'), findsOneWidget);
    expect(find.text('第二项'), findsNothing);
  });

  testWidgets('加号新建一条并直接进编辑态', (tester) async {
    final c = makeController(twoNotes());
    await pumpOverlay(tester, c);

    await tester.tap(find.byTooltip('新建速记'));
    await tester.pumpAndSettle();

    expect(find.text('3 条'), findsOneWidget);
    expect(find.byType(TextField), findsOneWidget);
    expect(c.speedNotes, hasLength(3));
    expect(c.speedNoteTabId, c.speedNotes.last.id);
  });

  testWidgets('✕ 删掉当前这条，标签栏跟着少一条', (tester) async {
    final c = makeController(twoNotes());
    await pumpOverlay(tester, c);

    await tester.tap(find.byTooltip('删除这条速记'));
    await tester.pumpAndSettle();

    expect(find.text('1 条'), findsOneWidget);
    expect(find.text('甲'), findsNothing);
    expect(c.speedNotes.single.id, 'b');
    expect(find.text('撤销'), findsOneWidget);
    await tester.pumpAndSettle(const Duration(seconds: 5));

    expect(find.text('撤销'), findsNothing);
    expect(c.speedNotes.single.id, 'b');
  });

  testWidgets('撤销删除标签前先保存当前标签的改动', (tester) async {
    final notes = twoNotes();
    final c = makeController(notes);
    await pumpOverlay(tester, c);

    await tester.tap(find.byTooltip('删除这条速记'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('编辑'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '修改了乙的正文');
    await tester.pumpAndSettle();
    await tester.tap(find.text('撤销'));
    await tester.pumpAndSettle();

    expect(c.speedNotes.map((note) => note.id), ['a', 'b']);
    expect(c.speedNotes.last.body, '修改了乙的正文');
    expect(c.currentSpeedNote!.body, notes.first.body);
    expect(find.byType(TextField), findsNothing);
  });

  testWidgets('删除正文小节后，撤销提示也会自动消失', (tester) async {
    final c = makeController(twoNotes());
    await pumpOverlay(tester, c);

    await tester.longPress(heading('二'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除这一节'));
    await tester.pumpAndSettle();

    expect(find.text('第二项'), findsNothing);
    expect(find.text('撤销'), findsOneWidget);
    await tester.pumpAndSettle(const Duration(seconds: 5));

    expect(find.text('撤销'), findsNothing);
    expect(find.text('第二项'), findsNothing);
  });

  testWidgets('关页时自己落盘并放焦点，不等页面被卸载', (tester) async {
    final c = makeController(twoNotes());
    await pumpOverlay(tester, c);

    await tester.tap(find.byTooltip('编辑'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '# 改过的');
    await tester.pumpAndSettle();
    expect(tester.testTextInput.hasAnyClients, isTrue);

    // 这一页在真实装配里是覆盖页的子节点，200ms 退场动画跑完才卸载；悬浮壳更早
    // 摘窗口。这里不 settle，就是要看"关页这一刻"页面自己做到了什么。
    await c.closeSpeedNote();
    await tester.pump();

    expect(c.speedNoteOpen, isFalse);
    expect(c.currentSpeedNote!.body, '# 改过的');
    // 输入法连接已关：键盘不会留到别的页上去。
    expect(tester.testTextInput.hasAnyClients, isFalse);
  });

  testWidgets('正文左右横滑切标签：左滑下一条、右滑回上一条', (tester) async {
    final c = makeController(twoNotes());
    await pumpOverlay(tester, c);

    expect(find.text('第一项'), findsOneWidget);

    await tester.drag(find.text('第一项'), const Offset(-160, 0));
    await tester.pumpAndSettle();

    expect(c.speedNoteTabId, 'b');
    expect(find.text('第二条正文'), findsOneWidget);
    expect(find.text('第一项'), findsNothing);

    await tester.drag(find.text('第二条正文'), const Offset(160, 0));
    await tester.pumpAndSettle();

    expect(c.speedNoteTabId, 'a');
    expect(find.text('第一项'), findsOneWidget);
  });

  testWidgets('横滑到头：第一条再向右滑，不动并说一声', (tester) async {
    final c = makeController(twoNotes());
    await pumpOverlay(tester, c);

    await tester.drag(find.text('第一项'), const Offset(160, 0));
    await tester.pumpAndSettle();

    expect(find.text('已经是第一条'), findsOneWidget);
    expect(c.speedNoteTabId, 'a');
    expect(find.text('第一项'), findsOneWidget);
  });

  testWidgets('横滑到头：最后一条再向左滑，不动并说一声', (tester) async {
    final c = makeController(twoNotes());
    await pumpOverlay(tester, c);

    await tester.tap(find.text('乙'));
    await tester.pumpAndSettle();
    await tester.drag(find.text('第二条正文'), const Offset(-160, 0));
    await tester.pumpAndSettle();

    expect(find.text('已经是最后一条'), findsOneWidget);
    expect(c.speedNoteTabId, 'b');
    expect(find.text('第二条正文'), findsOneWidget);
  });

  testWidgets('编辑态不接横滑：那里的横向拖动是移光标', (tester) async {
    final c = makeController(twoNotes());
    await pumpOverlay(tester, c);

    await tester.tap(find.byTooltip('编辑'));
    await tester.pumpAndSettle();

    await tester.drag(find.byType(TextField), const Offset(-160, 0));
    await tester.pumpAndSettle();

    // 没换条，也没退出编辑态
    expect(c.speedNoteTabId, 'a');
    expect(find.byType(TextField), findsOneWidget);
    expect(find.byTooltip('完成'), findsOneWidget);
  });
}
