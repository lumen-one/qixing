import 'dart:math' as math;

import 'package:flutter/material.dart';

/// 居中弹窗外壳：**任务详情卡与日历弹窗共用这一份尺寸与圆角**。
///
/// 从底部滑出的 sheet 在桌面壳里铺满整个窗口宽度、在 240dp 的窄栏里是一条压到底
/// 的横带；一张居中卡片在三种壳下观感一致，也才配得上"一次性的小决定"这件事。
/// **新建流程不用它**：那张表要摆月历，贴着窄面板根本放不下（取舍见
/// `docs/decisions/2026-11-01-dialog-presentation.md`）。
///
/// 高度上限与日历同一套：至多屏高的 78%，键盘抬起后按剩余高度再让 40dp——输入法
/// 占掉小半屏时卡片跟着缩，而不是被顶出屏幕。
class AppDialog extends StatelessWidget {
  /// 弹窗内容。滚不滚由内容自己决定（长备注要滚，月历不滚）。
  final Widget child;

  /// 以收起时的卡片高度计算顶部位置，内容在下方展开时顶部留在原位。
  /// 键盘出现时改用键盘上方的实际空间居中。
  final double? centeredHeight;

  const AppDialog({super.key, required this.child, this.centeredHeight});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final size = MediaQuery.sizeOf(context);
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final availableH = size.height - keyboard;
    // 下限 160：键盘几乎占满屏时宁可卡片矮到只剩标题行，也不要一个负的上限
    // （BoxConstraints 收到负值会直接断言）。
    final maxH = math.max(160.0, math.min(size.height * 0.78, availableH - 40));
    final horizontalInset = size.width < 480 ? 16.0 : 40.0;

    return LayoutBuilder(
      builder: (context, constraints) {
        final height = centeredHeight;
        final anchorTop = height != null && keyboard == 0;
        final topInset = anchorTop
            ? math.max(24.0, (constraints.maxHeight - height) / 2)
            : 24.0;
        return Dialog(
          alignment: anchorTop ? Alignment.topCenter : null,
          insetAnimationDuration: anchorTop ? Duration.zero : const Duration(milliseconds: 100),
          backgroundColor: theme.cardTheme.color,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          insetPadding: EdgeInsets.fromLTRB(
            horizontalInset, topInset, horizontalInset, 24,
          ),
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: maxH, maxWidth: 420),
            child: child,
          ),
        );
      },
    );
  }
}
