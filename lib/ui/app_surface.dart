import 'package:flutter/material.dart';

import 'theme.dart';

/// App 四屏共用的表面语言（`docs/panels/app-home.md`『视觉』）：
/// 纸底 + 纯白卡 + 1px 描边 + 极淡影，明暗两套只换值、不换规则。
///
/// 首页与当天详情都从这里取色。各写一份的话，两份一旦漂移，同一张卡在两个页面
/// 就不再是同一张卡了。
class AppSurface {
  const AppSurface._();

  static bool isDark(ThemeData t) => t.brightness == Brightness.dark;

  static Color page(ThemeData t) => t.scaffoldBackgroundColor;

  static Color card(ThemeData t) => t.cardTheme.color ?? t.colorScheme.surface;

  /// 本月大卡：比页底浅一档，比卡片低一格（浅色下 55% 白叠在纸上）。
  static Color bigCard(ThemeData t) =>
      Color.alphaBlend(card(t).withValues(alpha: 0.55), page(t));

  /// 强调色淡底：今天卡、当天的日签卡。整屏只有这一块带色。
  static Color tint(ThemeData t) => Color.alphaBlend(
      AppColors.accent.withValues(alpha: isDark(t) ? 0.08 : 0.09), card(t));

  /// 卡片描边：从卡片色往正文色压一点点，换主题、换明暗都跟着走。
  static Color edge(ThemeData t) =>
      Color.alphaBlend(t.colorScheme.onSurface.withValues(alpha: 0.08), card(t));

  /// 发丝线与竖轴。比描边淡，压在页底上。
  static Color hair(ThemeData t) =>
      t.colorScheme.onSurface.withValues(alpha: isDark(t) ? 0.16 : 0.11);

  static Color muted(ThemeData t) => t.colorScheme.onSurfaceVariant;

  static List<BoxShadow>? cardShadow(ThemeData t) => isDark(t)
      ? null
      : const [
          BoxShadow(
            color: Color(0x0D46321E),
            blurRadius: 6,
            offset: Offset(0, 1),
          ),
        ];

  static List<BoxShadow>? bigShadow(ThemeData t) => isDark(t)
      ? null
      : const [
          BoxShadow(
            color: Color(0x1246321E),
            blurRadius: 24,
            offset: Offset(0, 6),
          ),
        ];
}

/// 虚线圆角框：这一条没有写下来的字时用它（`app-home.md`『首页』）。
///
/// 段卡、日行、当天详情的空态卡共用一套笔触——虚线在首尾两页说的是同一件事。
class DashedBorderPainter extends CustomPainter {
  final Color color;
  final double radius;

  const DashedBorderPainter({required this.color, required this.radius});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    canvas.drawPath(outline(size, radius), paint);
  }

  static Path outline(Size size, double radius) {
    final path = Path()
      ..addRRect(RRect.fromRectAndRadius(
        Offset.zero & size,
        Radius.circular(radius),
      ));
    final dashes = Path();
    for (final metric in path.computeMetrics()) {
      var at = 0.0;
      while (at < metric.length) {
        final end = (at + 5).clamp(0.0, metric.length);
        dashes.addPath(metric.extractPath(at, end), Offset.zero);
        at = end + 4;
      }
    }
    return dashes;
  }

  @override
  bool shouldRepaint(covariant DashedBorderPainter old) =>
      old.color != color || old.radius != radius;
}
