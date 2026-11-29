import 'package:flutter/material.dart';

import '../theme.dart';

/// MD1 那颗开关（ui-interaction.md §8）：轨道 34×14、圆钮 20dp、两端各越出 3dp。
///
/// 为什么不改 `switchTheme`：那条只能换颜色。Material 的 `Switch` 把轨道尺寸写在
/// 组件里（M3 是 52×32 的圆角胶囊），没有任何主题参数能把它压成 14dp 的细条。
/// 全应用只有这一种开关，自绘比改 Material 便宜。
///
/// **不出水波纹**：14dp 的轨道上画一圈 ripple 只会糊住圆钮。按下反馈由所在的
/// [MdSwitchTile] 给——整行都是热区，点行内任何地方都切换。
class MdSwitch extends StatelessWidget {
  final bool value;

  /// null = 禁用：灰掉、不响应（沿用 `Switch` 的约定）。
  final ValueChanged<bool>? onChanged;

  const MdSwitch({super.key, required this.value, this.onChanged});

  /// 轨道尺寸（MD1 的 switch 规格）。
  static const double trackWidth = 34;
  static const double trackHeight = 14;

  /// 圆钮直径：比轨道高一档，于是两端各越出 (20 − 14) / 2 = 3dp。
  static const double thumbSize = 20;
  static const double _overhang = (thumbSize - trackHeight) / 2;

  static const Duration _slide = Duration(milliseconds: 150);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final enabled = onChanged != null;
    final ink = theme.colorScheme.onSurface;

    final Color track;
    final Color thumb;
    if (!enabled) {
      track = ink.withValues(alpha: 0.10);
      thumb = dark ? const Color(0xFF5A5248) : const Color(0xFFE6E0D8);
    } else if (value) {
      // 轨道取半透明主色：MD1 的开态就是"主色 50% 的轨道 + 实心主色圆钮"。
      track = AppColors.primary.withValues(alpha: 0.50);
      thumb = AppColors.primary;
    } else {
      track = ink.withValues(alpha: 0.26);
      thumb = dark ? const Color(0xFFC9C0B6) : Colors.white;
    }

    return Semantics(
      toggled: value,
      enabled: enabled,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: enabled ? () => onChanged!(!value) : null,
        child: SizedBox(
          width: trackWidth + _overhang * 2,
          height: thumbSize,
          child: Stack(
            alignment: Alignment.center,
            children: [
              AnimatedContainer(
                duration: _slide,
                curve: Curves.easeOut,
                width: trackWidth,
                height: trackHeight,
                decoration: BoxDecoration(
                  color: track,
                  borderRadius: BorderRadius.circular(trackHeight / 2),
                ),
              ),
              AnimatedAlign(
                duration: _slide,
                curve: Curves.easeOut,
                alignment: value ? Alignment.centerRight : Alignment.centerLeft,
                child: Container(
                  width: thumbSize,
                  height: thumbSize,
                  decoration: BoxDecoration(
                    color: thumb,
                    shape: BoxShape.circle,
                    boxShadow: const [
                      BoxShadow(
                        color: Colors.black26,
                        blurRadius: 2,
                        offset: Offset(0, 1),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 开关列表行（替 `SwitchListTile`）：最右那颗是 [MdSwitch]，点整行也切换。
///
/// 只包一层 [ListTile]，不重写它的排版——图标位、两行副标题、禁用态的灰化都还是
/// Material 那一套，换掉的只有开关的形状。参数名沿用 `SwitchListTile` 的
/// `secondary`，于是各处替换只是换了个类名。
class MdSwitchTile extends StatelessWidget {
  final Widget? secondary;
  final Widget title;
  final Widget? subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;
  final EdgeInsetsGeometry? contentPadding;

  const MdSwitchTile({
    super.key,
    this.secondary,
    required this.title,
    this.subtitle,
    required this.value,
    required this.onChanged,
    this.contentPadding,
  });

  @override
  Widget build(BuildContext context) => ListTile(
        leading: secondary,
        title: title,
        subtitle: subtitle,
        contentPadding: contentPadding,
        enabled: onChanged != null,
        trailing: MdSwitch(value: value, onChanged: onChanged),
        onTap: onChanged == null ? null : () => onChanged!(!value),
      );
}
