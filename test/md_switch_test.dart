import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qixing/ui/theme.dart';
import 'package:qixing/ui/widgets/md_switch.dart';

/// 开关是自绘的（ui-interaction.md §8）：轨道 34×14、圆钮 20dp、两端各越出 3dp。
///
/// 没有 Material 兜底，尺寸、点击与禁用都得自己守——这一颗是整个应用里唯一
/// 的开关，换回 M3 的 52×32 就是从这份断言上踩过去。
void main() {
  Future<void> pump(
    WidgetTester tester, {
    required bool value,
    ValueChanged<bool>? onChanged,
  }) async {
    await tester.pumpWidget(MaterialApp(
      theme: buildAppTheme(Brightness.light),
      home: Scaffold(
        body: Center(
          child: MdSwitch(value: value, onChanged: onChanged),
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  Finder thumb() => find.descendant(
        of: find.byType(AnimatedAlign),
        matching: find.byType(Container),
      );

  testWidgets('轨道 34×14、圆钮 20dp，整颗 40×20', (tester) async {
    await pump(tester, value: false, onChanged: (_) {});
    expect(tester.getSize(find.byType(MdSwitch)), const Size(40, 20));
    expect(
      tester.getSize(find.byType(AnimatedContainer)),
      const Size(MdSwitch.trackWidth, MdSwitch.trackHeight),
    );
    expect(tester.getSize(thumb()), const Size(20, 20));
  });

  testWidgets('圆钮两态各越出轨道一端 3dp', (tester) async {
    double dx() =>
        tester.getTopLeft(thumb()).dx -
        tester.getTopLeft(find.byType(MdSwitch)).dx;

    await pump(tester, value: false, onChanged: (_) {});
    final off = dx();
    await pump(tester, value: true, onChanged: (_) {});
    final on = dx();

    expect(off, 0, reason: '关：圆钮贴左，左沿比轨道多出 3dp');
    expect(on, 20, reason: '开：圆钮推到右，右沿比轨道多出 3dp');
    expect(on - off, 20, reason: '行程 = 20dp');
  });

  testWidgets('点一下把「取反后的值」报上去', (tester) async {
    bool? got;
    await pump(tester, value: false, onChanged: (v) => got = v);
    await tester.tap(find.byType(MdSwitch));
    expect(got, isTrue);

    await pump(tester, value: true, onChanged: (v) => got = v);
    await tester.tap(find.byType(MdSwitch));
    expect(got, isFalse);
  });

  testWidgets('禁用：不接手势（onChanged 为空就没有 onTap）', (tester) async {
    await pump(tester, value: false);
    final gesture = tester.widget<GestureDetector>(
      find.descendant(
        of: find.byType(MdSwitch),
        matching: find.byType(GestureDetector),
      ),
    );
    expect(gesture.onTap, isNull);
  });

  testWidgets('开关行：点标题那一侧也切换，点开关本身只切一次', (tester) async {
    final taps = <bool>[];
    await tester.pumpWidget(MaterialApp(
      theme: buildAppTheme(Brightness.light),
      home: Scaffold(
        body: MdSwitchTile(
          secondary: const Icon(Icons.alarm),
          title: const Text('闹钟'),
          subtitle: const Text('到点响一次'),
          value: false,
          onChanged: taps.add,
        ),
      ),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.text('闹钟'));
    expect(taps, [true], reason: '点整行 = 切换一次');

    await tester.tap(find.byType(MdSwitch));
    expect(taps, [true, true], reason: '点开关本身也只切一次，不叠成两次');
  });
}
